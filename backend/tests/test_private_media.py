from io import BytesIO
from datetime import timedelta

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import select

from draft_api.auth import get_sms_sender, get_email_sender
from draft_api.db import get_session
from draft_api.main import app, get_extractor
from draft_api.models import ExtractedDraft
from draft_api.private_media import get_media_store, get_optional_media_store
from draft_api.purge_media import purge_expired
from draft_api.tables import SourceFile, now


class Sender:
    def __init__(self):
        self.code = None
    def send(self, _, code):
        self.code = code


class Store:
    def __init__(self):
        self.objects = {}
    def put(self, key, data, mime_type):
        self.objects[key] = (data, mime_type)
    def signed_url(self, key):
        return f"https://private.example/{key}?expires=300"
    def delete(self, key):
        del self.objects[key]


class Extractor:
    async def extract(self, **_):
        return ExtractedDraft.model_validate({
            "customer_name": "Customer", "items": [{"description": "Chair",
                "quantity": 1, "unit": "piece", "unit_price": 1000, "amount": None}],
            "workmanship": None, "transport": None, "stated_total": None,
            "materials_and_finish": [], "unclear": [], "transcript": None,
        })


@pytest.fixture
def setup(test_session_factory, monkeypatch):
    monkeypatch.setenv("AUTH_SECRET", "a" * 40)
    sender, store = Sender(), Store()
    app.dependency_overrides[get_session] = test_session_factory
    app.dependency_overrides[get_sms_sender] = lambda: sender
    app.dependency_overrides[get_email_sender] = lambda: sender
    app.dependency_overrides[get_media_store] = lambda: store
    app.dependency_overrides[get_optional_media_store] = lambda: store
    app.dependency_overrides[get_extractor] = lambda: Extractor()
    with TestClient(app) as client:
        yield client, sender, store
    app.dependency_overrides.clear()


def sign_in(client, sender, phone):
    assert client.post("/auth/otp", json={"phone": phone}).status_code == 200
    token = client.post("/auth/verify", json={"phone": phone, "code": sender.code}).json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    return headers


def png():
    buffer = BytesIO()
    Image.new("RGB", (20, 20), "green").save(buffer, "PNG")
    return buffer.getvalue()


def test_private_source_retention_consent_and_ownership(setup):
    client, sender, store = setup
    a = sign_in(client, sender, "08031234567")
    b = sign_in(client, sender, "08031234568")
    assert client.post("/drafts", headers=a, data={"text": "chair"}).status_code == 403
    client.put("/profile/privacy", headers=a, json={"agreed": True, "keep_media": False})
    client.put("/profile/privacy", headers=b, json={"agreed": True, "keep_media": True})
    response = client.post("/drafts", headers=a,
                           files={"file": ("photo.png", png(), "image/png")})
    assert response.status_code == 200
    draft_id = response.json()["id"]
    quote = client.post("/quotes", headers=a, json={"draft_id": draft_id}).json()
    sources = client.get(f"/quotes/{quote['id']}/sources", headers=a).json()
    assert len(sources) == 1
    assert sources[0]["delete_after"] is not None
    assert sources[0]["url_expires_in"] == 300
    assert len(store.objects) == 1
    source_id = sources[0]["id"]
    assert client.get(f"/quotes/{quote['id']}/sources", headers=b).status_code == 404
    assert client.get(f"/sources/{source_id}", headers=b).status_code == 404
    assert client.delete(f"/sources/{source_id}", headers=b).status_code == 404
    assert client.delete(f"/sources/{source_id}", headers=a).status_code == 204
    assert store.objects == {}


def test_email_only_artisan_needs_consent_and_has_private_media(setup):
    client, sender, store = setup
    email = "owner@example.com"
    assert client.post("/auth/email/otp", json={"email": email}).status_code == 200
    signed_in = client.post("/auth/email/verify", json={"email": email, "code": sender.code})
    headers = {"Authorization": f"Bearer {signed_in.json()['access_token']}"}
    assert client.post("/drafts", headers=headers, data={"text": "chair"}).status_code == 403
    assert client.put("/profile/privacy", headers=headers,
                      json={"agreed": True, "keep_media": False}).status_code == 200
    result = client.post("/drafts", headers=headers,
                         files={"file": ("photo.png", png(), "image/png")})
    assert result.status_code == 200
    assert len(store.objects) == 1


def test_ai_call_limit_counts_failed_or_successful_jobs(setup, monkeypatch):
    client, sender, _ = setup
    headers = sign_in(client, sender, "08031234567")
    client.put("/profile/privacy", headers=headers, json={"agreed": True, "keep_media": True})
    monkeypatch.setenv("MAX_AI_CALLS_PER_DAY", "1")
    assert client.post("/drafts", headers=headers, data={"text": "chair"}).status_code == 200
    assert client.post("/drafts", headers=headers, data={"text": "table"}).status_code == 429


def test_media_retention_choice_can_change(setup):
    client, sender, _ = setup
    headers = sign_in(client, sender, "08031234567")
    client.put("/profile/privacy", headers=headers, json={"agreed": True, "keep_media": False})
    response = client.post("/drafts", headers=headers,
                           files={"file": ("photo.png", png(), "image/png")})
    quote = client.post("/quotes", headers=headers,
                        json={"draft_id": response.json()["id"]}).json()
    source_id = client.get(f"/quotes/{quote['id']}/sources", headers=headers).json()[0]["id"]
    assert client.put("/profile/privacy", headers=headers,
                      json={"agreed": True, "keep_media": True}).json()["keep_media"] is True
    assert client.get(f"/sources/{source_id}", headers=headers).json()["delete_after"] is None


def test_purge_deletes_only_expired_source(setup, test_session_factory):
    client, sender, store = setup
    headers = sign_in(client, sender, "08031234567")
    client.put("/profile/privacy", headers=headers, json={"agreed": True, "keep_media": False})
    for _ in range(2):
        assert client.post("/drafts", headers=headers,
            files={"file": ("photo.png", png(), "image/png")}).status_code == 200
    with next(test_session_factory()) as session:
        rows = session.scalars(select(SourceFile).order_by(SourceFile.id)).all()
        rows[0].delete_after = now() - timedelta(days=1)
        session.commit()
    with next(test_session_factory()) as session:
        assert purge_expired(session, store) == 1
    assert len(store.objects) == 1
