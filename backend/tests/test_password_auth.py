from datetime import timedelta
from urllib.parse import parse_qs, urlparse

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select

from draft_api.auth import get_email_sender
from draft_api.db import get_session
from draft_api.main import app
from draft_api.tables import Artisan, PasswordReset, now


class FakeMail:
    def __init__(self):
        self.codes = []
        self.links = []

    def send(self, email, code):
        self.codes.append(code)

    def send_reset(self, email, url):
        self.links.append(url)


@pytest.fixture
def auth(test_session_factory, monkeypatch):
    monkeypatch.setenv("AUTH_SECRET", "a" * 40)
    monkeypatch.setenv("PUBLIC_BASE_URL", "https://app.example.test")
    mail = FakeMail()
    app.dependency_overrides[get_session] = test_session_factory
    app.dependency_overrides[get_email_sender] = lambda: mail
    with TestClient(app) as client:
        yield client, mail, test_session_factory
    app.dependency_overrides.clear()


def _register(client, mail, email="user@example.com"):
    assert client.post("/auth/email/otp", json={"email": email}).status_code == 200
    response = client.post("/auth/email/verify", json={"email": email, "code": mail.codes[-1]})
    assert response.status_code == 200
    return response.json()


def test_email_code_sets_password_once_then_password_login(auth):
    client, mail, sessions = auth
    tokens = _register(client, mail)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    assert client.get("/profile", headers=headers).json()["has_password"] is False
    assert client.post("/auth/password/set", headers=headers,
                       json={"password": "short"}).status_code == 422
    password = "a much longer password 123"
    assert client.post("/auth/password/set", headers=headers,
                       json={"password": password}).status_code == 200
    assert client.get("/profile", headers=headers).json()["has_password"] is True
    with next(sessions()) as session:
        artisan = session.scalar(select(Artisan).where(Artisan.email == "user@example.com"))
        assert password not in artisan.password_hash
        assert artisan.password_hash.startswith("scrypt:")
    assert client.post("/auth/email/otp", json={"email": "user@example.com"}).status_code == 409
    assert client.post("/auth/password/login", json={"email": "user@example.com",
                "password": "wrong"}).status_code == 401
    logged_in = client.post("/auth/password/login", json={"email": "user@example.com",
                            "password": password})
    assert logged_in.status_code == 200
    assert logged_in.json()["refresh_token"] != tokens["refresh_token"]


def test_four_digit_pin_is_required_and_stored_with_keyed_hash(auth):
    client, mail, sessions = auth
    tokens = _register(client, mail, "pin@example.com")
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    for invalid in ("123", "12345", "12a4", "abcd"):
        assert client.post("/auth/pin/set", headers=headers,
                           json={"pin": invalid}).status_code == 422
    saved = client.post("/auth/pin/set", headers=headers, json={"pin": "0123"})
    assert saved.status_code == 200
    assert saved.json()["has_pin"] is True
    assert saved.json()["business_name"] is None
    assert client.get("/profile", headers=headers).json()["has_pin"] is True
    with next(sessions()) as session:
        artisan = session.scalar(select(Artisan).where(Artisan.email == "pin@example.com"))
        assert artisan.password_hash.startswith("scrypt-pin:")
        assert "0123" not in artisan.password_hash
    assert client.post("/auth/pin/login", json={"email": "pin@example.com",
                       "pin": "0123"}).status_code == 200
    assert client.post("/auth/pin/login", json={"email": "pin@example.com",
                       "pin": "123"}).status_code == 422


def test_existing_password_can_be_replaced_with_pin_after_sign_in(auth):
    client, mail, _ = auth
    tokens = _register(client, mail, "legacy@example.com")
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    assert client.post("/auth/password/set", headers=headers,
                       json={"password": "old secure password 123"}).status_code == 200
    login = client.post("/auth/password/login", json={"email": "legacy@example.com",
                        "password": "old secure password 123"})
    assert login.status_code == 200
    headers = {"Authorization": f"Bearer {login.json()['access_token']}"}
    assert client.get("/profile", headers=headers).json()["has_pin"] is False
    assert client.post("/auth/pin/set", headers=headers,
                       json={"pin": "4567"}).status_code == 200
    assert client.post("/auth/password/login", json={"email": "legacy@example.com",
                       "password": "old secure password 123"}).status_code == 401
    assert client.post("/auth/pin/login", json={"email": "legacy@example.com",
                       "pin": "4567"}).status_code == 200


def test_reset_link_is_single_use_and_revokes_sessions(auth):
    client, mail, sessions = auth
    tokens = _register(client, mail)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    assert client.post("/auth/password/set", headers=headers,
                       json={"password": "old password 123456"}).status_code == 200
    assert client.post("/auth/password/forgot", json={"email": "unknown@example.com"}).status_code == 200
    assert mail.links == []
    assert client.post("/auth/password/forgot", json={"email": "user@example.com"}).status_code == 200
    token = parse_qs(urlparse(mail.links[-1]).query)["token"][0]
    assert client.get(f"/auth/password/reset?token={token}").status_code == 200
    response = client.post("/auth/password/reset", data={"token": token,
        "password": "0007", "confirm": "0007"})
    assert response.status_code == 200 and "PIN updated" in response.text
    assert client.get("/profile", headers=headers).status_code == 401
    assert client.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401
    assert client.post("/auth/password/reset", data={"token": token,
        "password": "4567", "confirm": "4567"}).status_code == 400
    assert client.post("/auth/password/login", json={"email": "user@example.com",
        "password": "old password 123456"}).status_code == 401
    assert client.post("/auth/password/login", json={"email": "user@example.com",
        "password": "0007"}).status_code == 200
    with next(sessions()) as session:
        assert session.scalar(select(PasswordReset).where(
            PasswordReset.token_hash.is_not(None), PasswordReset.artisan_id.is_not(None))).consumed_at is not None


def test_pin_login_rate_limit(auth):
    client, mail, _ = auth
    _register(client, mail)
    for _ in range(5):
        assert client.post("/auth/pin/login", json={"email": "user@example.com",
                           "pin": "9999"}).status_code == 401
    assert client.post("/auth/pin/login", json={"email": "user@example.com",
                       "pin": "9999"}).status_code == 429


def test_reset_resend_wait_and_expiry(auth):
    client, mail, sessions = auth
    tokens = _register(client, mail)
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    assert client.post("/auth/password/set", headers=headers,
                       json={"password": "initial password 123"}).status_code == 200
    assert client.post("/auth/password/forgot", json={"email": "user@example.com"}).status_code == 200
    assert client.post("/auth/password/forgot", json={"email": "user@example.com"}).status_code == 429
    token = parse_qs(urlparse(mail.links[-1]).query)["token"][0]
    with next(sessions()) as session:
        row = session.scalar(select(PasswordReset).where(PasswordReset.artisan_id.is_not(None)))
        row.expires_at = now() - timedelta(seconds=1)
        session.commit()
    assert "Link expired" in client.get(f"/auth/password/reset?token={token}").text
    assert client.post("/auth/password/reset", data={"token": token,
        "password": "4567", "confirm": "4567"}).status_code == 400
