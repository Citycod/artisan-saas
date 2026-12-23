from datetime import timedelta
from io import BytesIO

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from PIL import Image

from draft_api.auth import get_sms_sender
from draft_api.db import get_session
from draft_api.main import app, get_extractor
from draft_api.models import ExtractedDraft
from draft_api.tables import OtpChallenge, now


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
    with TestClient(app) as client:
        yield client, sender, test_session_factory
    app.dependency_overrides.clear()


def sign_in(client, sender, phone):
    assert client.post("/auth/otp", json={"phone": phone}).status_code == 200
    code = sender.sent[-1][1]
    response = client.post("/auth/verify", json={"phone": phone, "code": code})
    assert response.status_code == 200
    return response.json()["token"]


def test_otp_wrong_expired_reused_and_logout(auth_client):
    client, sender, sessions = auth_client
    assert client.get("/quotes").status_code == 401
    client.post("/auth/otp", json={"phone": "08031234567"})
    assert client.post("/auth/verify", json={"phone": "08031234567", "code": "000000"}).status_code == 400
    code = sender.sent[-1][1]
    response = client.post("/auth/verify", json={"phone": "08031234567", "code": code})
    assert response.status_code == 200
    assert client.post("/auth/verify", json={"phone": "08031234567", "code": code}).status_code == 400
    token = response.json()["token"]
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
    for _ in range(5):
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
