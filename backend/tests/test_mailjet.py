"""HTTPS OTP delivery tests; no real email is sent."""
import base64
import json
from io import BytesIO

import pytest
from fastapi import HTTPException

from draft_api import auth


def test_mailjet_sender_uses_https_and_both_email_bodies(monkeypatch):
    sent = []

    def capture(request, timeout):
        sent.append((request, timeout))
        return BytesIO(b'{"Messages":[{"Status":"success"}]}')

    monkeypatch.setenv("MAILJET_API_KEY", "public-test-key")
    monkeypatch.setenv("MAILJET_SECRET_KEY", "private-test-key")
    monkeypatch.setenv("MAILJET_FROM_EMAIL", "sender@example.com")
    monkeypatch.setattr(auth, "urlopen", capture)

    auth.MailjetEmailSender().send("reader@example.com", "123456")

    request, timeout = sent[0]
    message = json.loads(request.data)["Messages"][0]
    assert request.full_url == "https://api.mailjet.com/v3.1/send"
    assert request.get_header("Authorization") == "Basic " + base64.b64encode(
        b"public-test-key:private-test-key").decode()
    assert timeout == 10
    assert message["From"] == {"Email": "sender@example.com", "Name": "Artisan Quote"}
    assert message["To"] == [{"Email": "reader@example.com"}]
    assert "123456" in message["HTMLPart"] and "123456" in message["TextPart"]
    assert "private-test-key" not in request.data.decode()


def test_mailjet_provider_does_not_fall_back_to_smtp(monkeypatch):
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.setenv("AUTH_SECRET", "a" * 40)
    monkeypatch.setenv("EMAIL_DELIVERY_PROVIDER", "mailjet")
    monkeypatch.setenv("SMTP_USERNAME", "unused@example.com")
    monkeypatch.setenv("SMTP_APP_PASSWORD", "unused-password")
    monkeypatch.delenv("MAILJET_API_KEY", raising=False)
    monkeypatch.delenv("MAILJET_SECRET_KEY", raising=False)
    monkeypatch.delenv("MAILJET_FROM_EMAIL", raising=False)
    monkeypatch.setenv("PHONE_OTP_ENABLED", "false")

    assert auth.auth_methods()["email"] is False
    with pytest.raises(RuntimeError, match="No production OTP delivery sender"):
        auth.validate_delivery_config()

    monkeypatch.setenv("MAILJET_API_KEY", "public-test-key")
    monkeypatch.setenv("MAILJET_SECRET_KEY", "private-test-key")
    monkeypatch.setenv("MAILJET_FROM_EMAIL", "sender@example.com")
    assert auth.auth_methods()["email"] is True
    assert isinstance(auth.get_email_sender(), auth.MailjetEmailSender)
    auth.validate_delivery_config()


def test_mailjet_rejection_does_not_expose_provider_response(monkeypatch):
    monkeypatch.setenv("MAILJET_API_KEY", "public-test-key")
    monkeypatch.setenv("MAILJET_SECRET_KEY", "private-test-key")
    monkeypatch.setenv("MAILJET_FROM_EMAIL", "sender@example.com")
    monkeypatch.setattr(auth, "urlopen", lambda request, timeout: BytesIO(
        b'{"Messages":[{"Status":"error","Errors":[{"ErrorMessage":"private response"}]}]}'))

    with pytest.raises(HTTPException) as failure:
        auth.MailjetEmailSender().send("reader@example.com", "123456")
    assert failure.value.status_code == 503
    assert failure.value.detail == "Email delivery is unavailable"
