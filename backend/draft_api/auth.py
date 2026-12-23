"""Phone OTP, session and profile API. No secret or personal data is logged."""
import hashlib
import hmac
import json
import os
import re
import secrets
from io import BytesIO
from datetime import timedelta, timezone
from urllib.request import Request as UrlRequest, urlopen

from fastapi import APIRouter, Depends, File, HTTPException, Request, Response, UploadFile
from PIL import Image
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .db import get_session
from .tables import Artisan, AuthSession, OtpChallenge, now


router = APIRouter()
OTP_LIFETIME = timedelta(minutes=5)
SESSION_LIFETIME = timedelta(days=30)


def normalize_phone(value: str) -> str:
    digits = re.sub(r"[\s()+-]", "", value)
    if re.fullmatch(r"0[789][01]\d{8}", digits):
        return "234" + digits[1:]
    if re.fullmatch(r"234[789][01]\d{8}", digits):
        return digits
    raise HTTPException(status_code=422, detail="Enter a valid Nigerian mobile number")


def auth_secret() -> bytes:
    secret = os.getenv("AUTH_SECRET", "")
    if len(secret) < 32:
        raise HTTPException(status_code=503, detail="Authentication is unavailable")
    return secret.encode()


def digest(value: str) -> str:
    return hmac.new(auth_secret(), value.encode(), hashlib.sha256).hexdigest()


def token_digest(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


class TermiiSender:
    def send(self, phone: str, code: str) -> None:
        key = os.getenv("TERMII_API_KEY")
        sender = os.getenv("TERMII_SENDER_ID")
        base = os.getenv("TERMII_BASE_URL", "https://api.ng.termii.com")
        if not key or not sender or not base.startswith("https://"):
            raise HTTPException(status_code=503, detail="SMS delivery is unavailable")
        payload = json.dumps({
            "to": phone, "from": sender,
            "sms": f"Your Artisan Quote code is {code}. It expires in 5 minutes.",
            "type": "plain", "channel": "dnd", "api_key": key,
        }).encode()
        request = UrlRequest(base.rstrip("/") + "/api/sms/send", data=payload,
                             headers={"Content-Type": "application/json"}, method="POST")
        try:
            with urlopen(request, timeout=10) as response:
                result = json.load(response)
            if not result.get("message_id"):
                raise ValueError("No message id")
        except Exception:
            raise HTTPException(status_code=503, detail="SMS delivery is unavailable") from None


def get_sms_sender() -> TermiiSender:
    return TermiiSender()


class PhoneRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    phone: str = Field(min_length=10, max_length=24)


class VerifyRequest(PhoneRequest):
    code: str = Field(pattern=r"^\d{6}$")


class ProfilePatch(BaseModel):
    model_config = ConfigDict(extra="forbid")
    business_name: str = Field(min_length=1, max_length=200)
    trade: str = Field(min_length=1, max_length=100)


def session_for(request: Request, session: Session) -> AuthSession:
    header = request.headers.get("authorization", "")
    if not header.startswith("Bearer ") or len(header) < 15:
        raise HTTPException(status_code=401, detail="Sign in required")
    token = header[7:]
    if not re.fullmatch(r"[A-Za-z0-9_-]{40,100}", token):
        raise HTTPException(status_code=401, detail="Sign in required")
    row = session.scalar(select(AuthSession).where(AuthSession.token_hash == token_digest(token)))
    current = now()
    if row is None or row.revoked_at is not None or row.expires_at.replace(tzinfo=timezone.utc) <= current:
        raise HTTPException(status_code=401, detail="Sign in required")
    return row


def get_current_artisan_id(request: Request, session: Session = Depends(get_session)) -> str:
    return session_for(request, session).artisan_id


@router.post("/auth/otp")
def request_otp(body: PhoneRequest, request: Request,
                session: Session = Depends(get_session),
                sender: TermiiSender = Depends(get_sms_sender)) -> dict:
    phone = normalize_phone(body.phone)
    ip = request.client.host if request.client else "unknown"
    ip_hash = digest("ip:" + ip)
    current = now()
    hour_ago = current - timedelta(hours=1)
    # Serialize requests even before a phone has its first challenge row.
    if session.get_bind().dialect.name == "postgresql":
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("otp-phone:" + phone))))
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("otp-ip:" + ip_hash))))
    recent_phone = session.scalars(select(OtpChallenge).where(
        OtpChallenge.phone == phone, OtpChallenge.created_at >= hour_ago
    ).order_by(OtpChallenge.created_at.desc())).all()
    recent_ip = session.scalar(select(func.count()).select_from(OtpChallenge).where(
        OtpChallenge.ip_hash == ip_hash, OtpChallenge.created_at >= hour_ago
    ))
    if (len(recent_phone) >= 5 or recent_ip >= 20 or
            recent_phone and current - recent_phone[0].created_at.replace(tzinfo=timezone.utc) < timedelta(seconds=60)):
        raise HTTPException(status_code=429, detail="Wait before requesting another code")
    code = f"{secrets.randbelow(1_000_000):06d}"
    challenge = OtpChallenge(phone=phone, ip_hash=ip_hash,
                             code_hash=digest("otp:" + phone + ":" + code),
                             attempts=0, created_at=current,
                             expires_at=current + OTP_LIFETIME)
    sender.send(phone, code)
    session.add(challenge)
    session.commit()
    return {"expires_in": 300, "resend_in": 60}


@router.post("/auth/verify")
def verify_otp(body: VerifyRequest, session: Session = Depends(get_session)) -> dict:
    phone = normalize_phone(body.phone)
    challenge = session.scalar(select(OtpChallenge).where(
        OtpChallenge.phone == phone
    ).order_by(OtpChallenge.created_at.desc()).with_for_update())
    current = now()
    if (challenge is None or challenge.consumed_at is not None or
            challenge.expires_at.replace(tzinfo=timezone.utc) <= current or
            challenge.attempts >= 5):
        raise HTTPException(status_code=400, detail="Code is invalid or expired")
    challenge.attempts += 1
    if not hmac.compare_digest(challenge.code_hash, digest("otp:" + phone + ":" + body.code)):
        session.commit()
        raise HTTPException(status_code=400, detail="Code is invalid or expired")
    challenge.consumed_at = current
    artisan = session.scalar(select(Artisan).where(Artisan.phone == phone))
    if artisan is None:
        artisan = Artisan(phone=phone)
        session.add(artisan)
        session.flush()
    token = secrets.token_urlsafe(32)
    session.add(AuthSession(artisan_id=artisan.id, token_hash=token_digest(token),
                            created_at=current, expires_at=current + SESSION_LIFETIME))
    session.commit()
    return {"token": token, "expires_in": int(SESSION_LIFETIME.total_seconds()),
            "profile_complete": bool(artisan.business_name and artisan.trade)}


@router.post("/auth/logout")
def logout(request: Request, session: Session = Depends(get_session)) -> dict:
    row = session_for(request, session)
    row.revoked_at = now()
    session.commit()
    return {"ok": True}


@router.get("/profile")
def profile(artisan_id: str = Depends(get_current_artisan_id),
            session: Session = Depends(get_session)) -> dict:
    artisan = session.get(Artisan, artisan_id)
    return {"business_name": artisan.business_name, "trade": artisan.trade,
            "has_logo": bool(artisan.logo_bytes or artisan.logo_url)}


@router.patch("/profile")
def update_profile(body: ProfilePatch, artisan_id: str = Depends(get_current_artisan_id),
                   session: Session = Depends(get_session)) -> dict:
    artisan = session.get(Artisan, artisan_id)
    artisan.business_name = body.business_name.strip()
    artisan.trade = body.trade.strip()
    if not artisan.business_name or not artisan.trade:
        raise HTTPException(status_code=422, detail="Business name and trade are required")
    session.commit()
    return profile(artisan_id, session)


@router.post("/profile/logo")
async def upload_logo(file: UploadFile = File(...),
                      artisan_id: str = Depends(get_current_artisan_id),
                      session: Session = Depends(get_session)) -> dict:
    data = await file.read(256 * 1024 + 1)
    await file.close()
    if len(data) > 256 * 1024:
        raise HTTPException(status_code=413, detail="Logo is too large")
    try:
        with Image.open(BytesIO(data)) as image:
            if image.format not in {"PNG", "JPEG"} or max(image.size) > 2048:
                raise ValueError
            image.verify()
    except (OSError, ValueError, Image.DecompressionBombError):
        raise HTTPException(status_code=415, detail="Use a PNG or JPEG logo") from None
    artisan = session.get(Artisan, artisan_id)
    artisan.logo_bytes = data
    artisan.logo_url = None
    session.commit()
    return {"has_logo": True}


@router.get("/profile/logo")
def get_logo(artisan_id: str = Depends(get_current_artisan_id),
             session: Session = Depends(get_session)) -> Response:
    artisan = session.get(Artisan, artisan_id)
    if not artisan.logo_bytes:
        raise HTTPException(status_code=404, detail="Logo not found")
    with Image.open(BytesIO(artisan.logo_bytes)) as image:
        media_type = "image/png" if image.format == "PNG" else "image/jpeg"
    return Response(content=artisan.logo_bytes, media_type=media_type,
                    headers={"Cache-Control": "private, no-store"})
