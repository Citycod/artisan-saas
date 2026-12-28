"""Phone OTP, session and profile API. No secret or personal data is logged."""
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import smtplib
import ssl
from email.message import EmailMessage
from email.utils import formataddr
from datetime import datetime
from io import BytesIO
from datetime import timedelta, timezone
from typing import Protocol
from urllib.request import Request as UrlRequest, urlopen

from fastapi import APIRouter, Depends, File, HTTPException, Request, Response, UploadFile
from PIL import Image
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .db import get_session
from .email_templates import verification_email, reset_email
from .tables import Artisan, AuthSession, Draft, EmailChallenge, EmailLoginChallenge, OtpChallenge, SmsSpend, SourceFile, now


router = APIRouter()
OTP_LIFETIME = timedelta(minutes=5)
ACCESS_LIFETIME = timedelta(minutes=15)
REFRESH_LIFETIME = timedelta(days=30)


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


class SmsSender(Protocol):
    def send(self, phone: str, code: str) -> None: ...


class EmailSender(Protocol):
    def send(self, email: str, code: str) -> None: ...
    def send_reset(self, email: str, url: str) -> None: ...


class FakeSmsSender:
    """Local development sender; tests inject their own instance."""
    def __init__(self) -> None:
        self.sent: list[tuple[str, str]] = []

    def send(self, phone: str, code: str) -> None:
        self.sent.append((phone, code))


class BulkSmsNigeriaSender:
    def send(self, phone: str, code: str) -> None:
        key = os.getenv("BULKSMS_NIGERIA_API_TOKEN")
        sender = os.getenv("BULKSMS_NIGERIA_SENDER_ID")
        if not key or not sender or len(sender) > 11:
            raise HTTPException(status_code=503, detail="SMS delivery is unavailable")
        payload = json.dumps({
            "to": phone, "from": sender, "body": f"Your Artisan Quote code is {code}. It expires in 5 minutes.",
            "gateway": "otp",
        }).encode()
        request = UrlRequest("https://www.bulksmsnigeria.com/api/v2/sms", data=payload,
                             headers={"Content-Type": "application/json", "Accept": "application/json",
                                      "Authorization": f"Bearer {key}"}, method="POST")
        try:
            with urlopen(request, timeout=10) as response:
                result = json.load(response)
            if result.get("status") != "success":
                raise ValueError("SMS rejected")
        except Exception:
            raise HTTPException(status_code=503, detail="SMS delivery is unavailable") from None


class FakeEmailSender:
    def __init__(self) -> None:
        self.sent: list[tuple[str, str]] = []

    def send(self, email: str, code: str) -> None:
        self.sent.append((email, code))

    def send_reset(self, email: str, url: str) -> None:
        self.sent.append((email, url))


class GmailSmtpSender:
    def send(self, email: str, code: str) -> None:
        self._send(email, "Your Artisan Quote code", *verification_email(code))

    def send_reset(self, email: str, url: str) -> None:
        self._send(email, "Reset your Artisan Quote PIN", *reset_email(url))

    def _send(self, email: str, subject: str, html: str, text: str) -> None:
        username = os.getenv("SMTP_USERNAME")
        password = os.getenv("SMTP_APP_PASSWORD")
        if not username or not password:
            raise HTTPException(status_code=503, detail="Email delivery is unavailable")
        message = EmailMessage()
        message["From"] = formataddr(("Artisan Quote", username))
        message["To"] = email
        message["Subject"] = subject
        message.set_content(text)
        message.add_alternative(html, subtype="html")
        try:
            with smtplib.SMTP_SSL("smtp.gmail.com", 465, context=ssl.create_default_context(), timeout=10) as smtp:
                smtp.login(username, password)
                smtp.send_message(message)
        except Exception:
            raise HTTPException(status_code=503, detail="Email delivery is unavailable") from None


class MailjetEmailSender:
    """Send OTP through Mailjet's HTTPS API for hosts that block SMTP."""
    def send(self, email: str, code: str) -> None:
        self._send(email, "Your Artisan Quote code", *verification_email(code))

    def send_reset(self, email: str, url: str) -> None:
        self._send(email, "Reset your Artisan Quote PIN", *reset_email(url))

    def _send(self, email: str, subject: str, html: str, plain: str) -> None:
        api_key = os.getenv("MAILJET_API_KEY", "")
        secret_key = os.getenv("MAILJET_SECRET_KEY", "")
        sender = os.getenv("MAILJET_FROM_EMAIL", "")
        if not api_key or not secret_key or not sender:
            raise HTTPException(status_code=503, detail="Email delivery is unavailable")
        payload = json.dumps({"Messages": [{
            "From": {"Email": sender, "Name": "Artisan Quote"},
            "To": [{"Email": email}],
            "Subject": subject,
            "TextPart": plain,
            "HTMLPart": html,
        }]}).encode()
        credentials = base64.b64encode(f"{api_key}:{secret_key}".encode()).decode()
        request = UrlRequest("https://api.mailjet.com/v3.1/send", data=payload,
                             headers={"Content-Type": "application/json",
                                      "Authorization": f"Basic {credentials}"}, method="POST")
        try:
            with urlopen(request, timeout=10) as response:
                result = json.load(response)
            if result["Messages"][0]["Status"] != "success":
                raise ValueError("Email rejected")
        except Exception:
            raise HTTPException(status_code=503, detail="Email delivery is unavailable") from None


_dev_sms = FakeSmsSender()
_dev_email = FakeEmailSender()


def phone_otp_enabled() -> bool:
    if os.getenv("APP_ENV", "production") == "development":
        return True
    return (os.getenv("PHONE_OTP_ENABLED", "false").lower() == "true" and
            bool(os.getenv("BULKSMS_NIGERIA_API_TOKEN") and os.getenv("BULKSMS_NIGERIA_SENDER_ID")))


def email_delivery_ready() -> bool:
    provider = os.getenv("EMAIL_DELIVERY_PROVIDER", "smtp").lower()
    if provider == "mailjet":
        return all(os.getenv(key) for key in (
            "MAILJET_API_KEY", "MAILJET_SECRET_KEY", "MAILJET_FROM_EMAIL"))
    if provider == "smtp":
        return bool(os.getenv("SMTP_USERNAME") and os.getenv("SMTP_APP_PASSWORD"))
    return False


def validate_delivery_config() -> None:
    if os.getenv("APP_ENV", "production") == "development":
        return
    if len(os.getenv("AUTH_SECRET", "")) < 32:
        raise RuntimeError("AUTH_SECRET is not configured")
    sms = phone_otp_enabled()
    if os.getenv("EMAIL_DELIVERY_PROVIDER", "smtp").lower() not in {"smtp", "mailjet"}:
        raise RuntimeError("Unknown email delivery provider")
    email = email_delivery_ready()
    if not sms and not email:
        raise RuntimeError("No production OTP delivery sender is configured")
    if sms and (not os.getenv("SMS_DAILY_CAP_KOBO") or not os.getenv("SMS_MAX_COST_KOBO")):
        raise RuntimeError("SMS spending cap is not configured")


def get_sms_sender() -> SmsSender:
    if os.getenv("APP_ENV", "production") == "development":
        return _dev_sms
    return BulkSmsNigeriaSender()


def get_email_sender() -> EmailSender:
    if os.getenv("APP_ENV", "production") == "development":
        return _dev_email
    if os.getenv("EMAIL_DELIVERY_PROVIDER", "smtp").lower() == "mailjet":
        return MailjetEmailSender()
    return GmailSmtpSender()


@router.get("/auth/methods")
def auth_methods() -> dict:
    return {"email": os.getenv("APP_ENV", "production") == "development" or
            email_delivery_ready(),
            "phone": phone_otp_enabled()}


class PhoneRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    phone: str = Field(min_length=10, max_length=24)


class VerifyRequest(PhoneRequest):
    code: str = Field(pattern=r"^\d{6}$")


class ProfilePatch(BaseModel):
    model_config = ConfigDict(extra="forbid")
    business_name: str = Field(min_length=1, max_length=200)
    trade: str = Field(min_length=1, max_length=100)
    bank_name: str | None = Field(default=None, max_length=100)
    account_name: str | None = Field(default=None, max_length=200)
    account_number: str | None = Field(default=None, pattern=r"^\d{10}$")


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=40, max_length=100)


class EmailRequest(BaseModel):
    email: str = Field(min_length=3, max_length=254)


class EmailVerifyRequest(EmailRequest):
    code: str = Field(pattern=r"^\d{6}$")


def normalize_email(value: str) -> str:
    email = value.strip().lower()
    if not re.fullmatch(r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", email):
        raise HTTPException(status_code=422, detail="Enter a valid email address")
    return email


def email_send_limits(session: Session, email: str, ip_hash: str, current: datetime) -> None:
    hour_ago = current - timedelta(hours=1)
    if session.get_bind().dialect.name == "postgresql":
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("email:" + email))))
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("email-ip:" + ip_hash))))
    profile_rows = session.scalars(select(EmailChallenge).where(
        EmailChallenge.email == email, EmailChallenge.created_at >= hour_ago)).all()
    login_rows = session.scalars(select(EmailLoginChallenge).where(
        EmailLoginChallenge.email == email, EmailLoginChallenge.created_at >= hour_ago)).all()
    ip_profile = session.scalar(select(func.count()).select_from(EmailChallenge).where(
        EmailChallenge.ip_hash == ip_hash, EmailChallenge.created_at >= hour_ago))
    ip_login = session.scalar(select(func.count()).select_from(EmailLoginChallenge).where(
        EmailLoginChallenge.ip_hash == ip_hash, EmailLoginChallenge.created_at >= hour_ago))
    latest = max((row.created_at for row in [*profile_rows, *login_rows]), default=None)
    if (len(profile_rows) + len(login_rows) >= 5 or ip_profile + ip_login >= 20 or
            latest is not None and current - _utc(latest) < timedelta(seconds=60)):
        raise HTTPException(status_code=429, detail="Wait before requesting another code")


def _utc(value: datetime) -> datetime:
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value


def _new_tokens(row: AuthSession, current: datetime) -> tuple[str, str]:
    access = secrets.token_urlsafe(32)
    refresh = secrets.token_urlsafe(32)
    row.token_hash = token_digest(access)
    row.expires_at = current + ACCESS_LIFETIME
    row.refresh_token_hash = token_digest(refresh)
    row.refresh_expires_at = current + REFRESH_LIFETIME
    return access, refresh


def _tokens_response(access: str, refresh: str, profile_complete: bool) -> dict:
    return {"access_token": access, "refresh_token": refresh,
            "expires_in": int(ACCESS_LIFETIME.total_seconds()),
            "profile_complete": profile_complete}


class PrivacyChoice(BaseModel):
    model_config = ConfigDict(extra="forbid")
    agreed: bool
    keep_media: bool = False


def session_for(request: Request, session: Session) -> AuthSession:
    header = request.headers.get("authorization", "")
    if not header.startswith("Bearer ") or len(header) < 15:
        raise HTTPException(status_code=401, detail="Sign in required")
    token = header[7:]
    if not re.fullmatch(r"[A-Za-z0-9_-]{40,100}", token):
        raise HTTPException(status_code=401, detail="Sign in required")
    row = session.scalar(select(AuthSession).where(AuthSession.token_hash == token_digest(token)))
    current = now()
    if (row is None or row.revoked_at is not None or row.refresh_token_hash is None or
            _utc(row.expires_at) <= current):
        raise HTTPException(status_code=401, detail="Sign in required")
    return row


def get_current_artisan_id(request: Request, session: Session = Depends(get_session)) -> str:
    return session_for(request, session).artisan_id


@router.post("/auth/otp")
def request_otp(body: PhoneRequest, request: Request,
                session: Session = Depends(get_session),
                sender: SmsSender = Depends(get_sms_sender)) -> dict:
    if not phone_otp_enabled():
        raise HTTPException(status_code=503, detail="Phone sign-in is unavailable")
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
            recent_phone and current - _utc(recent_phone[0].created_at) < timedelta(seconds=60)):
        raise HTTPException(status_code=429, detail="Wait before requesting another code")
    # One transaction lock serializes the global daily budget across workers.
    if session.get_bind().dialect.name == "postgresql":
        session.execute(select(func.pg_advisory_xact_lock(func.hashtext("sms-daily-budget"))))
    try:
        cap = int(os.getenv("SMS_DAILY_CAP_KOBO", "100000"))
        estimate = int(os.getenv("SMS_MAX_COST_KOBO", "1000"))
    except ValueError:
        raise HTTPException(status_code=503, detail="SMS delivery is unavailable") from None
    if cap <= 0 or estimate <= 0:
        raise HTTPException(status_code=503, detail="SMS delivery is unavailable")
    day_start = current.replace(hour=0, minute=0, second=0, microsecond=0)
    spent = session.scalar(select(func.coalesce(func.sum(SmsSpend.cost_kobo), 0)).where(
        SmsSpend.created_at >= day_start))
    if spent + estimate > cap:
        raise HTTPException(status_code=429, detail="SMS limit reached for today")
    code = f"{secrets.randbelow(1_000_000):06d}"
    challenge = OtpChallenge(phone=phone, ip_hash=ip_hash,
                             code_hash=digest("otp:" + phone + ":" + code),
                             attempts=0, created_at=current,
                             expires_at=current + OTP_LIFETIME)
    session.add(challenge)
    session.add(SmsSpend(created_at=current, cost_kobo=estimate))
    session.commit()
    # Reserve before the external call: a provider timeout can still mean delivery.
    sender.send(phone, code)
    return {"expires_in": 300, "resend_in": 60}


@router.post("/auth/verify")
def verify_otp(body: VerifyRequest, session: Session = Depends(get_session)) -> dict:
    phone = normalize_phone(body.phone)
    challenge = session.scalar(select(OtpChallenge).where(
        OtpChallenge.phone == phone
    ).order_by(OtpChallenge.created_at.desc()).with_for_update())
    current = now()
    if (challenge is None or challenge.consumed_at is not None or
            _utc(challenge.expires_at) <= current or challenge.attempts >= 3):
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
    row = AuthSession(artisan_id=artisan.id, token_hash="", created_at=current,
                      expires_at=current + ACCESS_LIFETIME)
    access, refresh = _new_tokens(row, current)
    session.add(row)
    session.commit()
    return _tokens_response(access, refresh, bool(artisan.business_name and artisan.trade))


@router.post("/auth/refresh")
def refresh_session(body: RefreshRequest, session: Session = Depends(get_session)) -> dict:
    row = session.scalar(select(AuthSession).where(
        AuthSession.refresh_token_hash == token_digest(body.refresh_token)).with_for_update())
    current = now()
    if row is None or row.revoked_at is not None or row.refresh_expires_at is None or _utc(row.refresh_expires_at) <= current:
        raise HTTPException(status_code=401, detail="Sign in required")
    artisan = session.get(Artisan, row.artisan_id)
    access, refresh = _new_tokens(row, current)
    session.commit()
    return _tokens_response(access, refresh, bool(artisan.business_name and artisan.trade))


@router.post("/auth/email/otp")
def request_login_email_code(body: EmailRequest, request: Request,
                             session: Session = Depends(get_session),
                             sender: EmailSender = Depends(get_email_sender)) -> dict:
    email = normalize_email(body.email)
    existing = session.scalar(select(Artisan).where(Artisan.email == email))
    if existing is not None and existing.password_hash is not None:
        raise HTTPException(status_code=409, detail="Sign in with your PIN")
    ip_hash = digest("ip:" + (request.client.host if request.client else "unknown"))
    current = now()
    email_send_limits(session, email, ip_hash, current)
    code = f"{secrets.randbelow(1_000_000):06d}"
    session.add(EmailLoginChallenge(email=email, ip_hash=ip_hash,
                                    code_hash=digest("email-login:" + email + ":" + code),
                                    attempts=0, created_at=current, expires_at=current + OTP_LIFETIME))
    session.commit()
    sender.send(email, code)
    return {"expires_in": 300, "resend_in": 60}


@router.post("/auth/email/verify")
def verify_login_email_code(body: EmailVerifyRequest,
                            session: Session = Depends(get_session)) -> dict:
    email = normalize_email(body.email)
    challenge = session.scalar(select(EmailLoginChallenge).where(
        EmailLoginChallenge.email == email
    ).order_by(EmailLoginChallenge.created_at.desc()).with_for_update())
    current = now()
    if (challenge is None or challenge.consumed_at is not None or
            _utc(challenge.expires_at) <= current or challenge.attempts >= 3):
        raise HTTPException(status_code=400, detail="Code is invalid or expired")
    challenge.attempts += 1
    if not hmac.compare_digest(challenge.code_hash, digest("email-login:" + email + ":" + body.code)):
        session.commit()
        raise HTTPException(status_code=400, detail="Code is invalid or expired")
    challenge.consumed_at = current
    artisan = session.scalar(select(Artisan).where(Artisan.email == email))
    if artisan is not None and artisan.password_hash is not None:
        raise HTTPException(status_code=400, detail="Code is invalid or expired")
    if artisan is None:
        artisan = Artisan(email=email, email_verified_at=current)
        session.add(artisan)
        session.flush()
    row = AuthSession(artisan_id=artisan.id, token_hash="", created_at=current,
                      expires_at=current + ACCESS_LIFETIME)
    access, refresh = _new_tokens(row, current)
    session.add(row)
    session.commit()
    return _tokens_response(access, refresh, bool(artisan.business_name and artisan.trade))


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
            "has_logo": bool(artisan.logo_bytes or artisan.logo_url),
            "email": artisan.email, "email_verified": artisan.email_verified_at is not None,
            "has_password": artisan.password_hash is not None,
            "has_pin": bool(artisan.password_hash and artisan.password_hash.startswith("scrypt-pin:")),
            "bank_name": artisan.bank_name, "account_name": artisan.account_name,
            "account_number": artisan.account_number,
            "consented": artisan.media_consent_at is not None,
            "keep_media": artisan.media_retention_days is None}


@router.patch("/profile")
def update_profile(body: ProfilePatch, artisan_id: str = Depends(get_current_artisan_id),
                   session: Session = Depends(get_session)) -> dict:
    artisan = session.get(Artisan, artisan_id)
    artisan.business_name = body.business_name.strip()
    artisan.trade = body.trade.strip()
    if "bank_name" in body.model_fields_set:
        artisan.bank_name = body.bank_name.strip() if body.bank_name else None
    if "account_name" in body.model_fields_set:
        artisan.account_name = body.account_name.strip() if body.account_name else None
    if "account_number" in body.model_fields_set:
        artisan.account_number = body.account_number
    if not artisan.business_name or not artisan.trade:
        raise HTTPException(status_code=422, detail="Business name and trade are required")
    if any((artisan.bank_name, artisan.account_name, artisan.account_number)) and not all(
        (artisan.bank_name, artisan.account_name, artisan.account_number)):
        raise HTTPException(status_code=422, detail="Complete all bank details or leave them blank")
    session.commit()
    return profile(artisan_id, session)


@router.post("/profile/email/otp")
def request_email_code(body: EmailRequest, request: Request,
                       artisan_id: str = Depends(get_current_artisan_id),
                       session: Session = Depends(get_session),
                       sender: EmailSender = Depends(get_email_sender)) -> dict:
    email = normalize_email(body.email)
    owner = session.scalar(select(Artisan).where(Artisan.email == email))
    if owner is not None and owner.id != artisan_id:
        raise HTTPException(status_code=409, detail="Email already in use")
    ip_hash = digest("ip:" + (request.client.host if request.client else "unknown"))
    current = now()
    email_send_limits(session, email, ip_hash, current)
    code = f"{secrets.randbelow(1_000_000):06d}"
    session.add(EmailChallenge(artisan_id=artisan_id, email=email, ip_hash=ip_hash,
                               code_hash=digest("email:" + artisan_id + ":" + email + ":" + code),
                               attempts=0, created_at=current, expires_at=current + OTP_LIFETIME))
    session.commit()
    sender.send(email, code)
    return {"expires_in": 300, "resend_in": 60}


@router.post("/profile/email/verify")
def verify_email_code(body: EmailVerifyRequest,
                      artisan_id: str = Depends(get_current_artisan_id),
                      session: Session = Depends(get_session)) -> dict:
    email = normalize_email(body.email)
    challenge = session.scalar(select(EmailChallenge).where(
        EmailChallenge.artisan_id == artisan_id, EmailChallenge.email == email
    ).order_by(EmailChallenge.created_at.desc()).with_for_update())
    current = now()
    if (challenge is None or challenge.consumed_at is not None or
            _utc(challenge.expires_at) <= current or challenge.attempts >= 3):
        raise HTTPException(status_code=400, detail="Code is invalid or expired")
    challenge.attempts += 1
    if not hmac.compare_digest(challenge.code_hash,
                               digest("email:" + artisan_id + ":" + email + ":" + body.code)):
        session.commit()
        raise HTTPException(status_code=400, detail="Code is invalid or expired")
    challenge.consumed_at = current
    artisan = session.get(Artisan, artisan_id)
    artisan.email = email
    artisan.email_verified_at = current
    try:
        session.commit()
    except IntegrityError:
        session.rollback()
        raise HTTPException(status_code=409, detail="Email already in use") from None
    return {"email": email, "email_verified": True}


@router.put("/profile/privacy")
def save_privacy(body: PrivacyChoice, artisan_id: str = Depends(get_current_artisan_id),
                 session: Session = Depends(get_session)) -> dict:
    if not body.agreed:
        raise HTTPException(status_code=400, detail="Agreement is required to process quote inputs")
    artisan = session.get(Artisan, artisan_id)
    artisan.media_consent_at = artisan.media_consent_at or now()
    artisan.media_retention_days = None if body.keep_media else 30
    # A switch from indefinite retention gives existing files a full 30 days.
    rows = session.scalars(select(SourceFile).join(Draft, SourceFile.draft_id == Draft.id).where(
        Draft.artisan_id == artisan_id
    )).all()
    deadline = None if body.keep_media else now() + timedelta(days=30)
    for row in rows:
        row.delete_after = deadline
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
