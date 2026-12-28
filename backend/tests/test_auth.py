from datetime import timedelta
from io import BytesIO

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from PIL import Image

from draft_api.auth import (BulkSmsNigeriaSender, GmailSmtpSender, get_sms_sender,
                            get_email_sender, validate_delivery_config)
from draft_api.email_templates import verification_email
from draft_api.db import get_session
from draft_api.main import app, get_extractor
from draft_api.models import ExtractedDraft
from draft_api.tables import OtpChallenge, AuthSession, EmailChallenge, EmailLoginChallenge, SmsSpend, now


class FakeSender:
    def __init__(self):
        self.sent = []

    def send(self, phone, code):
        self.sent.append((phone, code))


@pytest.fixture
def auth_client(test_session_factory, monkeypatch):
    monkeypatch.setenv("AUTH_SECRET", "a" * 40)
    sender = FakeSender()
    app.dependency_overrides[get_session] = test_session_factory
    app.dependency_overrides[get_sms_sender] = lambda: sender
    email_sender = FakeSender()
    app.dependency_overrides[get_email_sender] = lambda: email_sender
    with TestClient(app) as client:
        yield client, sender, test_session_factory
    app.dependency_overrides.clear()


def sign_in(client, sender, phone):
    assert client.post("/auth/otp", json={"phone": phone}).status_code == 200
    code = sender.sent[-1][1]
    response = client.post("/auth/verify", json={"phone": phone, "code": code})
    assert response.status_code == 200
    return response.json()["access_token"]


def test_otp_wrong_expired_reused_and_logout(auth_client):
    client, sender, sessions = auth_client
    assert client.get("/quotes").status_code == 401
    client.post("/auth/otp", json={"phone": "08031234567"})
    assert client.post("/auth/verify", json={"phone": "08031234567", "code": "000000"}).status_code == 400
    code = sender.sent[-1][1]
    response = client.post("/auth/verify", json={"phone": "08031234567", "code": code})
    assert response.status_code == 200
    assert client.post("/auth/verify", json={"phone": "08031234567", "code": code}).status_code == 400
    token = response.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    assert client.get("/quotes", headers=headers).status_code == 200
    assert client.post("/auth/logout", headers=headers).status_code == 200
    assert client.get("/quotes", headers=headers).status_code == 401


def test_expired_code(auth_client):
    client, sender, sessions = auth_client
    client.post("/auth/otp", json={"phone": "08031234567"})
    with next(sessions()) as session:
        challenge = session.scalar(select(OtpChallenge))
        challenge.expires_at = now() - timedelta(seconds=1)
        session.commit()
    assert client.post("/auth/verify", json={"phone": "08031234567", "code": sender.sent[-1][1]}).status_code == 400


def test_attempt_and_resend_limits(auth_client):
    client, sender, sessions = auth_client
    phone = "08031234567"
    assert client.post("/auth/otp", json={"phone": phone}).status_code == 200
    assert client.post("/auth/otp", json={"phone": phone}).status_code == 429
    for _ in range(3):
        assert client.post("/auth/verify", json={"phone": phone, "code": "999999"}).status_code == 400
    assert client.post("/auth/verify", json={"phone": phone, "code": sender.sent[-1][1]}).status_code == 400
    with next(sessions()) as session:
        challenge = session.scalar(select(OtpChallenge))
        challenge.created_at = now() - timedelta(minutes=2)
        session.commit()
    for _ in range(4):
        assert client.post("/auth/otp", json={"phone": phone}).status_code == 200
        with next(sessions()) as session:
            challenge = session.scalar(select(OtpChallenge).order_by(OtpChallenge.created_at.desc()))
            challenge.created_at = now() - timedelta(minutes=2)
            session.commit()
    assert client.post("/auth/otp", json={"phone": phone}).status_code == 429


def test_ip_send_limit(auth_client):
    client, sender, _ = auth_client
    for number in range(20):
        assert client.post("/auth/otp", json={"phone": f"0803123{number:04d}"}).status_code == 200
    assert client.post("/auth/otp", json={"phone": "08031239999"}).status_code == 429
    assert len(sender.sent) == 20


def test_cross_artisan_quotes_are_private(auth_client):
    client, sender, _ = auth_client
    token_a = sign_in(client, sender, "08031234567")
    token_b = sign_in(client, sender, "08031234568")
    headers_a = {"Authorization": f"Bearer {token_a}"}
    headers_b = {"Authorization": f"Bearer {token_b}"}
    assert client.patch("/profile", headers=headers_a,
                        json={"business_name": "A", "trade": "Carpenter"}).status_code == 200
    assert client.patch("/profile", headers=headers_b,
                        json={"business_name": "B", "trade": "Tailor"}).status_code == 200
    assert client.put("/profile/privacy", headers=headers_a,
                      json={"agreed": True, "keep_media": False}).status_code == 200
    assert client.put("/profile/privacy", headers=headers_a,
                      json={"agreed": True, "keep_media": False}).status_code == 200
    assert client.put("/profile/privacy", headers=headers_b,
                      json={"agreed": True, "keep_media": True}).status_code == 200
    assert client.get("/profile", headers=headers_a).json()["business_name"] == "A"
    assert client.get("/profile", headers=headers_b).json()["business_name"] == "B"
    class Extractor:
        async def extract(self, **_):
            return ExtractedDraft.model_validate({
                "customer_name": "Customer A", "items": [{"description": "Chair",
                "quantity": 1, "unit": "piece", "unit_price": 1000, "amount": None}],
                "workmanship": None, "transport": None, "stated_total": None,
                "materials_and_finish": [], "unclear": [], "transcript": None,
            })
    app.dependency_overrides[get_extractor] = lambda: Extractor()
    draft = client.post("/drafts", headers=headers_a, data={"text": "one chair"})
    assert draft.status_code == 200
    quote = client.post("/quotes", headers=headers_a,
                        json={"draft_id": draft.json()["id"]})
    assert quote.status_code == 200
    quote_id = quote.json()["id"]
    assert client.get("/quotes", headers=headers_b).json() == []
    assert client.get(f"/quotes/{quote_id}", headers=headers_b).status_code == 404
    assert client.get(f"/quotes/{quote_id}/pdf", headers=headers_b).status_code == 404
    assert client.patch(f"/drafts/{draft.json()['id']}", headers=headers_b,
                        json={"customer_name": "Changed"}).status_code == 404
    assert client.patch(f"/quotes/{quote_id}/status", headers=headers_b,
                        json={"status": "sent"}).status_code == 404
    assert client.post(f"/quotes/{quote_id}/invoice", headers=headers_b).status_code == 404
    assert client.post(f"/quotes/{quote_id}/revisions", headers=headers_b,
                       data={"text": "Change price"}).status_code == 404
    assert client.post(f"/quotes/{quote_id}/reports", headers=headers_b,
                       json={"input_text": "wrong", "correction": "right", "agreed": True}).status_code == 404
    assert client.get(f"/quotes/{quote_id}", headers=headers_a).status_code == 200


def test_logo_is_validated_and_private(auth_client):
    client, sender, _ = auth_client
    token_a = sign_in(client, sender, "08031234567")
    token_b = sign_in(client, sender, "08031234568")
    headers_a = {"Authorization": f"Bearer {token_a}"}
    headers_b = {"Authorization": f"Bearer {token_b}"}
    assert client.post("/profile/logo", headers=headers_a,
                       files={"file": ("bad.png", b"hello", "image/png")}).status_code == 415
    buffer = BytesIO()
    Image.new("RGB", (32, 32), "green").save(buffer, "PNG")
    data = buffer.getvalue()
    assert client.post("/profile/logo", headers=headers_a,
                       files={"file": ("logo.png", data, "image/png")}).status_code == 200
    assert client.get("/profile/logo", headers=headers_a).content == data
    assert client.get("/profile/logo", headers=headers_b).status_code == 404


def test_rotating_refresh_and_expired_access(auth_client):
    client, sender, sessions = auth_client
    client.post("/auth/otp", json={"phone": "08031234567"})
    tokens = client.post("/auth/verify", json={"phone": "08031234567", "code": sender.sent[-1][1]}).json()
    old_access, old_refresh = tokens["access_token"], tokens["refresh_token"]
    with next(sessions()) as session:
        row = session.scalar(select(AuthSession))
        assert row.token_hash != old_access and row.refresh_token_hash != old_refresh
        row.expires_at = now() - timedelta(seconds=1)
        session.commit()
    assert client.get("/profile", headers={"Authorization": f"Bearer {old_access}"}).status_code == 401
    refreshed = client.post("/auth/refresh", json={"refresh_token": old_refresh})
    assert refreshed.status_code == 200
    new_tokens = refreshed.json()
    assert new_tokens["refresh_token"] != old_refresh
    assert client.post("/auth/refresh", json={"refresh_token": old_refresh}).status_code == 401
    headers = {"Authorization": f"Bearer {new_tokens['access_token']}"}
    assert client.get("/profile", headers=headers).status_code == 200
    assert client.post("/auth/logout", headers=headers).status_code == 200
    assert client.post("/auth/refresh", json={"refresh_token": new_tokens["refresh_token"]}).status_code == 401


def test_daily_sms_cap(auth_client, monkeypatch):
    client, sender, sessions = auth_client
    monkeypatch.setenv("SMS_DAILY_CAP_KOBO", "2000")
    monkeypatch.setenv("SMS_MAX_COST_KOBO", "1000")
    assert client.post("/auth/otp", json={"phone": "08031234567"}).status_code == 200
    assert client.post("/auth/otp", json={"phone": "08031234568"}).status_code == 200
    assert client.post("/auth/otp", json={"phone": "08031234569"}).status_code == 429
    assert len(sender.sent) == 2
    with next(sessions()) as session:
        assert len(session.scalars(select(SmsSpend)).all()) == 2


def test_uncertain_sms_failure_still_reserves_budget(auth_client, monkeypatch):
    client, _, sessions = auth_client
    monkeypatch.setenv("SMS_DAILY_CAP_KOBO", "1000")
    monkeypatch.setenv("SMS_MAX_COST_KOBO", "1000")

    class TimeoutSender:
        def send(self, phone, code):
            raise RuntimeError("provider timeout")

    app.dependency_overrides[get_sms_sender] = TimeoutSender
    with pytest.raises(RuntimeError, match="provider timeout"):
        client.post("/auth/otp", json={"phone": "08031234567"})
    with next(sessions()) as session:
        assert len(session.scalars(select(SmsSpend)).all()) == 1
    assert client.post("/auth/otp", json={"phone": "08031234568"}).status_code == 429


def test_email_verify_optional_private_and_three_attempts(auth_client):
    client, sms, sessions = auth_client
    token_a = sign_in(client, sms, "08031234567")
    token_b = sign_in(client, sms, "08031234568")
    a = {"Authorization": f"Bearer {token_a}"}
    b = {"Authorization": f"Bearer {token_b}"}
    email = "artisan@example.com"
    assert client.get("/profile", headers=a).json()["email"] is None
    assert client.post("/profile/email/otp", headers=a, json={"email": email}).status_code == 200
    assert client.post("/profile/email/otp", headers=a, json={"email": email}).status_code == 429
    assert client.post("/profile/email/verify", headers=b,
                       json={"email": email, "code": "000000"}).status_code == 400
    sender = app.dependency_overrides[get_email_sender]()
    # The fixture's captured sender is inspected through the challenge's hash, never an API response.
    with next(sessions()) as session:
        challenge = session.scalar(select(EmailChallenge))
        assert challenge.code_hash != "000000"
    for _ in range(3):
        assert client.post("/profile/email/verify", headers=a,
                           json={"email": email, "code": "999999"}).status_code == 400
    assert client.post("/profile/email/verify", headers=a,
                       json={"email": email, "code": sender.sent[-1][1]}).status_code == 400


def test_email_success_bank_profile_and_ownership(auth_client):
    client, sms, _ = auth_client
    a = {"Authorization": f"Bearer {sign_in(client, sms, '08031234567')}"}
    b = {"Authorization": f"Bearer {sign_in(client, sms, '08031234568')}"}
    sender = app.dependency_overrides[get_email_sender]()
    email = "artisan@example.com"
    assert client.post("/profile/email/otp", headers=a, json={"email": email}).status_code == 200
    code = sender.sent[-1][1]
    assert client.post("/profile/email/verify", headers=a,
                       json={"email": email, "code": code}).status_code == 200
    assert client.post("/profile/email/verify", headers=a,
                       json={"email": email, "code": code}).status_code == 400
    assert client.post("/profile/email/otp", headers=b, json={"email": email}).status_code == 409
    profile = {"business_name": "A", "trade": "Carpenter", "bank_name": "Bank",
               "account_name": "A Business", "account_number": "0123456789"}
    assert client.patch("/profile", headers=a, json=profile).status_code == 200
    assert client.get("/profile", headers=a).json()["account_number"] == "0123456789"
    assert client.get("/profile", headers=b).json()["account_number"] is None


def test_email_signup_login_and_single_use(auth_client):
    client, _, sessions = auth_client
    sender = app.dependency_overrides[get_email_sender]()
    email = "new@example.com"
    assert client.post("/auth/email/otp", json={"email": email}).status_code == 200
    assert client.post("/auth/email/otp", json={"email": email}).status_code == 429
    code = sender.sent[-1][1]
    assert client.post("/auth/email/verify", json={"email": email, "code": "000000"}).status_code == 400
    result = client.post("/auth/email/verify", json={"email": email, "code": code})
    assert result.status_code == 200
    assert result.json()["profile_complete"] is False
    assert client.post("/auth/email/verify", json={"email": email, "code": code}).status_code == 400
    headers = {"Authorization": f"Bearer {result.json()['access_token']}"}
    assert client.get("/profile", headers=headers).json()["email_verified"] is True
    assert client.patch("/profile", headers=headers,
                        json={"business_name": "Email Works", "trade": "Tailor"}).status_code == 200
    with next(sessions()) as session:
        challenge = session.scalar(select(EmailLoginChallenge))
        challenge.created_at = now() - timedelta(minutes=2)
        session.commit()
    assert client.post("/auth/email/otp", json={"email": email}).status_code == 200
    code = sender.sent[-1][1]
    result = client.post("/auth/email/verify", json={"email": email, "code": code})
    assert result.status_code == 200 and result.json()["profile_complete"] is True


def test_email_login_three_attempts_and_expiry(auth_client):
    client, _, sessions = auth_client
    sender = app.dependency_overrides[get_email_sender]()
    email = "new@example.com"
    client.post("/auth/email/otp", json={"email": email})
    for _ in range(3):
        assert client.post("/auth/email/verify", json={"email": email, "code": "999999"}).status_code == 400
    assert client.post("/auth/email/verify", json={"email": email,
                       "code": sender.sent[-1][1]}).status_code == 400
    with next(sessions()) as session:
        row = session.scalar(select(EmailLoginChallenge))
        row.created_at = now() - timedelta(minutes=2)
        session.commit()
    assert client.post("/auth/email/otp", json={"email": email}).status_code == 200
    with next(sessions()) as session:
        row = session.scalar(select(EmailLoginChallenge).order_by(EmailLoginChallenge.created_at.desc()))
        row.expires_at = now() - timedelta(seconds=1)
        session.commit()
    assert client.post("/auth/email/verify", json={"email": email,
                       "code": sender.sent[-1][1]}).status_code == 400


def test_verified_email_logs_into_existing_phone_artisan(auth_client):
    client, sms, sessions = auth_client
    phone_token = sign_in(client, sms, "08031234567")
    headers = {"Authorization": f"Bearer {phone_token}"}
    email_sender = app.dependency_overrides[get_email_sender]()
    assert client.patch("/profile", headers=headers,
                        json={"business_name": "Same Shop", "trade": "Carpenter"}).status_code == 200
    email = "owner@example.com"
    assert client.post("/profile/email/otp", headers=headers, json={"email": email}).status_code == 200
    assert client.post("/profile/email/verify", headers=headers,
                       json={"email": email, "code": email_sender.sent[-1][1]}).status_code == 200
    with next(sessions()) as session:
        challenge = session.scalar(select(EmailChallenge))
        challenge.created_at = now() - timedelta(minutes=2)
        session.commit()
    assert client.post("/auth/email/otp", json={"email": email}).status_code == 200
    logged_in = client.post("/auth/email/verify", json={"email": email,
                            "code": email_sender.sent[-1][1]})
    assert logged_in.status_code == 200 and logged_in.json()["profile_complete"] is True
    email_headers = {"Authorization": f"Bearer {logged_in.json()['access_token']}"}
    assert client.get("/profile", headers=email_headers).json()["business_name"] == "Same Shop"


def test_production_cannot_use_fake_sender(monkeypatch):
    monkeypatch.setenv("APP_ENV", "production")
    for name in ("BULKSMS_NIGERIA_API_TOKEN", "BULKSMS_NIGERIA_SENDER_ID",
                 "SMTP_USERNAME", "SMTP_APP_PASSWORD", "MAILJET_API_KEY",
                 "MAILJET_SECRET_KEY", "MAILJET_FROM_EMAIL"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AUTH_SECRET", "a" * 40)
    with pytest.raises(RuntimeError, match="No production OTP"):
        validate_delivery_config()
    with pytest.raises(RuntimeError, match="No production OTP"):
        with TestClient(app):
            pass


def test_production_starts_with_email_only(monkeypatch):
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.setenv("AUTH_SECRET", "a" * 40)
    monkeypatch.setenv("SMTP_USERNAME", "test@example.com")
    monkeypatch.setenv("SMTP_APP_PASSWORD", "test-app-password")
    monkeypatch.delenv("BULKSMS_NIGERIA_API_TOKEN", raising=False)
    monkeypatch.delenv("BULKSMS_NIGERIA_SENDER_ID", raising=False)
    validate_delivery_config()
    with TestClient(app) as client:
        assert client.get("/auth/methods").json() == {"email": True, "phone": False}


def test_bulk_sms_and_gmail_smtp_payloads(monkeypatch):
    import json
    import draft_api.auth as auth

    sent = []

    class Reply:
        def __init__(self, data):
            self.data = data

        def __enter__(self):
            return self

        def __exit__(self, *_):
            pass

        def read(self, *_):
            return json.dumps(self.data).encode()

    def capture(request, timeout):
        sent.append(request)
        if request.full_url.endswith("/sms"):
            return Reply({"status": "success", "data": {"message_id": "sample"}})
        return Reply({"id": "sample"})

    monkeypatch.setenv("BULKSMS_NIGERIA_API_TOKEN", "test-token")
    monkeypatch.setenv("BULKSMS_NIGERIA_SENDER_ID", "ArtisanQt")
    monkeypatch.setenv("SMTP_USERNAME", "verify@example.com")
    monkeypatch.setenv("SMTP_APP_PASSWORD", "test-app-password")
    monkeypatch.setattr(auth, "urlopen", capture)
    class SmtpCapture:
        def __init__(self, host, port, context, timeout):
            assert host == "smtp.gmail.com" and port == 465
            self.message = None
        def __enter__(self):
            return self
        def __exit__(self, *_):
            pass
        def login(self, username, password):
            assert username == "verify@example.com" and password == "test-app-password"
        def send_message(self, message):
            sent.append(message)
    monkeypatch.setattr(auth.smtplib, "SMTP_SSL", SmtpCapture)
    BulkSmsNigeriaSender().send("2348031234567", "123456")
    GmailSmtpSender().send("user@example.com", "654321")
    sms = json.loads(sent[0].data)
    mail = sent[1]
    assert sent[0].full_url == "https://www.bulksmsnigeria.com/api/v2/sms"
    assert sms["gateway"] == "otp" and "api_token" not in sms
    assert sent[0].get_header("Authorization") == "Bearer test-token"
    assert sms["to"] == "2348031234567" and "123456" in sms["body"]
    assert mail["To"] == "user@example.com"
    assert "654321" in mail.get_body(preferencelist=("html",)).get_content()
    assert "654321" in mail.get_body(preferencelist=("plain",)).get_content()


def test_email_template_escapes_inserted_code():
    html, text = verification_email("<123456>")
    assert "&lt;123456&gt;" in html
    assert "<123456>" not in html
    assert "<123456>" in text
