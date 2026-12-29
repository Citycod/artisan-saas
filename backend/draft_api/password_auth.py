"""Email/PIN sign-in, legacy password migration and one-use recovery links."""
import base64
import hashlib
import hmac
import os
import re
import secrets
import threading
from datetime import timedelta
from html import escape
from urllib.parse import quote

from fastapi import APIRouter, Depends, Form, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import func, select, update
from sqlalchemy.orm import Session

from .auth import (ACCESS_LIFETIME, EmailSender, _new_tokens, _tokens_response,
                   _utc, digest, get_current_artisan_id, get_email_sender,
                   normalize_email, profile as artisan_profile, token_digest)
from .db import get_session
from .tables import Artisan, AuthSession, PasswordLoginFailure, PasswordReset, now

router = APIRouter()
_hash_slots = threading.BoundedSemaphore(1)
_reset_lifetime = timedelta(minutes=30)
_dummy_hash = "scrypt:131072:8:1:" + base64.urlsafe_b64encode(b"dummy-salt-16byt").decode() + ":" + "0" * 64


class PasswordCredentials(BaseModel):
    model_config = ConfigDict(extra="forbid")
    email: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=1, max_length=128)


class SetPassword(BaseModel):
    model_config = ConfigDict(extra="forbid")
    password: str = Field(min_length=4, max_length=128)


class PinCredentials(BaseModel):
    model_config = ConfigDict(extra="forbid")
    email: str = Field(min_length=3, max_length=254)
    pin: str = Field(pattern=r"^[0-9]{4}$")


class SetPin(BaseModel):
    model_config = ConfigDict(extra="forbid")
    pin: str = Field(pattern=r"^[0-9]{4}$")


class ResetRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    email: str = Field(min_length=3, max_length=254)


def _hash_password(password: str, salt: bytes | None = None) -> str:
    salt = salt or secrets.token_bytes(16)
    is_pin = bool(re.fullmatch(r"[0-9]{4}", password))
    material = digest("sign-in-pin:" + password) if is_pin else password
    with _hash_slots:
        result = hashlib.scrypt(material.encode("utf-8"), salt=salt, n=131072,
                                r=8, p=1, dklen=32, maxmem=256 * 1024 * 1024)
    scheme = "scrypt-pin" if is_pin else "scrypt"
    return scheme + ":131072:8:1:" + base64.urlsafe_b64encode(salt).decode() + ":" + result.hex()


def _verify_password(password: str, encoded: str | None) -> bool:
    if encoded is None:
        return False
    try:
        scheme, n, r, p, salt, expected = encoded.split(":")
        if scheme not in {"scrypt", "scrypt-pin"} or (n, r, p) != ("131072", "8", "1"):
            return False
        if scheme == "scrypt-pin" and not re.fullmatch(r"[0-9]{4}", password):
            return False
        actual = _hash_password(password, base64.urlsafe_b64decode(salt)).split(":")[-1]
        return hmac.compare_digest(actual, expected)
    except (ValueError, TypeError):
        return False


def _valid_new_password(password: str) -> None:
    if not (re.fullmatch(r"[0-9]{4}", password) or
            15 <= len(password) <= 128 and len(password.encode("utf-8")) <= 512):
        raise HTTPException(status_code=422, detail="Use a 4-digit PIN")


def _ip_hash(request: Request) -> str:
    return digest("ip:" + (request.client.host if request.client else "unknown"))


@router.post("/auth/password/set")
def set_password(body: SetPassword, artisan_id: str = Depends(get_current_artisan_id),
                 session: Session = Depends(get_session)) -> dict:
    _valid_new_password(body.password)
    artisan = session.get(Artisan, artisan_id, with_for_update=True)
    if artisan.email is None or artisan.email_verified_at is None:
        raise HTTPException(status_code=403, detail="Verify your email first")
    if artisan.password_hash is not None and (artisan.password_hash.startswith("scrypt-pin:") or
                                              not re.fullmatch(r"[0-9]{4}", body.password)):
        raise HTTPException(status_code=409, detail="PIN is already set")
    artisan.password_hash = _hash_password(body.password)
    session.commit()
    return {"ok": True}


@router.post("/auth/pin/set")
def set_pin(body: SetPin, artisan_id: str = Depends(get_current_artisan_id),
            session: Session = Depends(get_session)) -> dict:
    set_password(SetPassword(password=body.pin), artisan_id, session)
    return artisan_profile(artisan_id, session)


@router.post("/auth/password/login")
def password_login(body: PasswordCredentials, request: Request,
                   session: Session = Depends(get_session)) -> dict:
    email = normalize_email(body.email)
    email_hash, ip_hash = digest("password-email:" + email), _ip_hash(request)
    current, hour_ago = now(), now() - timedelta(hours=1)
    if session.get_bind().dialect.name == "postgresql":
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("password:" + email_hash))))
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("password-ip:" + ip_hash))))
    by_email = session.scalar(select(func.count()).select_from(PasswordLoginFailure).where(
        PasswordLoginFailure.email_hash == email_hash, PasswordLoginFailure.created_at >= hour_ago))
    by_ip = session.scalar(select(func.count()).select_from(PasswordLoginFailure).where(
        PasswordLoginFailure.ip_hash == ip_hash, PasswordLoginFailure.created_at >= hour_ago))
    if by_email >= 5 or by_ip >= 20:
        raise HTTPException(status_code=429, detail="Wait before trying again")
    artisan = session.scalar(select(Artisan).where(Artisan.email == email))
    valid = _verify_password(body.password, artisan.password_hash if artisan else _dummy_hash)
    if artisan is None or not valid:
        session.add(PasswordLoginFailure(email_hash=email_hash, ip_hash=ip_hash,
                                         created_at=current))
        session.commit()
        raise HTTPException(status_code=401, detail="Email or PIN is incorrect")
    row = AuthSession(artisan_id=artisan.id, token_hash="", created_at=current,
                      expires_at=current + ACCESS_LIFETIME)
    access, refresh = _new_tokens(row, current)
    session.add(row)
    session.commit()
    return _tokens_response(access, refresh, bool(artisan.business_name and artisan.trade))


@router.post("/auth/pin/login")
def pin_login(body: PinCredentials, request: Request,
              session: Session = Depends(get_session)) -> dict:
    return password_login(PasswordCredentials(email=body.email, password=body.pin), request, session)


@router.post("/auth/password/forgot")
def forgot_password(body: ResetRequest, request: Request,
                    session: Session = Depends(get_session),
                    sender: EmailSender = Depends(get_email_sender)) -> dict:
    email = normalize_email(body.email)
    email_hash, ip_hash = digest("reset-email:" + email), _ip_hash(request)
    current, hour_ago = now(), now() - timedelta(hours=1)
    if session.get_bind().dialect.name == "postgresql":
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("reset:" + email_hash))))
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("reset-ip:" + ip_hash))))
    recent_email = session.scalars(select(PasswordReset).where(
        PasswordReset.email_hash == email_hash, PasswordReset.created_at >= hour_ago)).all()
    recent_ip = session.scalar(select(func.count()).select_from(PasswordReset).where(
        PasswordReset.ip_hash == ip_hash, PasswordReset.created_at >= hour_ago))
    if (len(recent_email) >= 5 or recent_ip >= 20 or
            recent_email and current - _utc(max(x.created_at for x in recent_email)) < timedelta(seconds=60)):
        raise HTTPException(status_code=429, detail="Wait before trying again")
    artisan = session.scalar(select(Artisan).where(Artisan.email == email))
    token = secrets.token_urlsafe(32)
    row = PasswordReset(artisan_id=artisan.id if artisan and artisan.password_hash else None,
                        email_hash=email_hash, ip_hash=ip_hash,
                        token_hash=token_digest(token), created_at=current,
                        expires_at=current + _reset_lifetime)
    session.add(row)
    session.commit()
    if row.artisan_id is not None:
        base = os.getenv("PUBLIC_BASE_URL", "").rstrip("/")
        if not base.startswith("https://") and not (os.getenv("APP_ENV") == "development" and base.startswith("http://")):
            raise HTTPException(status_code=503, detail="PIN recovery is unavailable")
        sender.send_reset(email, f"{base}/auth/password/reset?token={quote(token)}")
    return {"ok": True}


def _reset_row(session: Session, token: str, lock: bool = False) -> PasswordReset:
    if not 40 <= len(token) <= 100:
        raise HTTPException(status_code=400, detail="Reset link is invalid or expired")
    query = select(PasswordReset).where(PasswordReset.token_hash == token_digest(token))
    row = session.scalar(query.with_for_update() if lock else query)
    if row is None or row.artisan_id is None or row.consumed_at is not None or _utc(row.expires_at) <= now():
        raise HTTPException(status_code=400, detail="Reset link is invalid or expired")
    return row


def _page(title: str, content: str) -> HTMLResponse:
    response = HTMLResponse(f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{title}</title><style>body{{font:16px Arial,sans-serif;background:#f2f7f3;color:#123327;padding:24px}}main{{max-width:440px;margin:60px auto;background:white;padding:30px;border-radius:18px}}input,button{{display:block;box-sizing:border-box;width:100%;padding:14px;margin:12px 0;border-radius:8px}}button{{background:#087b45;color:white;border:0;font-weight:bold}}</style></head><body><main><h1>{title}</h1>{content}</main></body></html>''')
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'"
    return response


@router.get("/auth/password/reset", response_class=HTMLResponse)
def reset_form(token: str, session: Session = Depends(get_session)) -> HTMLResponse:
    try:
        _reset_row(session, token)
    except HTTPException:
        return _page("Link expired", "<p>Request a new PIN reset link in the app.</p>")
    return _page("Choose a new PIN", f'''<form method="post" action="/auth/password/reset">
<input type="hidden" name="token" value="{escape(token, quote=True)}">
<label>New 4-digit PIN<input type="password" name="password" inputmode="numeric" pattern="[0-9]{{4}}" minlength="4" maxlength="4" autocomplete="new-password" required></label>
<label>Confirm PIN<input type="password" name="confirm" inputmode="numeric" pattern="[0-9]{{4}}" minlength="4" maxlength="4" autocomplete="new-password" required></label>
<button type="submit">Save PIN</button></form>''')


@router.post("/auth/password/reset", response_class=HTMLResponse)
def reset_password(token: str = Form(), password: str = Form(), confirm: str = Form(),
                   session: Session = Depends(get_session)) -> HTMLResponse:
    if password != confirm or not re.fullmatch(r"[0-9]{4}", password):
        return _page("Check your PIN", "<p>PINs must match and contain exactly four digits. Open the link again to retry.</p>")
    row = _reset_row(session, token, lock=True)
    _valid_new_password(password)
    artisan = session.get(Artisan, row.artisan_id, with_for_update=True)
    artisan.password_hash = _hash_password(password)
    row.consumed_at = now()
    session.execute(update(AuthSession).where(AuthSession.artisan_id == artisan.id,
                AuthSession.revoked_at.is_(None)).values(revoked_at=now()))
    session.commit()
    return _page("PIN updated", "<p>Return to Artisan Quote and sign in with your new PIN.</p>")
