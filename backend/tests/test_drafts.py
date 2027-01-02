import pytest
from fastapi.testclient import TestClient

from draft_api.extractor import ProviderFailure
from draft_api.db import get_session
from draft_api.main import app, get_extractor
from draft_api.models import ExtractedDraft
from draft_api.storage import get_current_artisan_id


def draft(**changes):
    value = {
        "customer_name": "Mr A",
        "items": [{"description": "Cabinet", "quantity": 2, "unit": "piece", "unit_price": 1_000_000, "amount": None}],
        "workmanship": 400_000,
        "transport": 100_000,
        "stated_total": 2_500_000,
        "materials_and_finish": ["hardwood"],
        "unclear": [],
        "transcript": None,
    }
    value.update(changes)
    return ExtractedDraft.model_validate(value)


class FakeExtractor:
    def __init__(self, result=None, fail=False):
        self.result = result or draft()
        self.fail = fail
        self.calls = []

    async def extract(self, **kwargs):
        self.calls.append(kwargs)
        if self.fail:
            raise ProviderFailure(self.fail if isinstance(self.fail, str) else "configuration")
        return self.result


@pytest.fixture
def client(test_session_factory):
    fake = FakeExtractor()
    app.dependency_overrides[get_extractor] = lambda: fake
    app.dependency_overrides[get_session] = test_session_factory
    app.dependency_overrides[get_current_artisan_id] = lambda: "00000000-0000-0000-0000-000000000001"
    with TestClient(app) as test_client:
        yield test_client, fake
    app.dependency_overrides.clear()


def post(client, **data):
    return client.post("/drafts", data=data)


def test_total_and_400k(client):
    http, _ = client
    result = post(http, text="workmanship 400k").json()
    assert result["total"] == 2_500_000
    assert result["ready"] is True
    assert result["questions"] == []
    assert result["workmanship"] == 400_000
    assert result["items"][0]["line_total"] == 2_000_000
    assert result["customer_address"] is None
    assert result["project_title"] is None
    assert result["items"][0]["detail"] is None


def test_optional_document_fields_survive_edit_confirm_and_pdf(client):
    http, fake = client
    fake.result = draft(customer_address="21 Cedar Road, Enugu",
                        project_title="Bookshop shelving",
                        items=[{"description": "Shelving", "detail": "Oak veneer and steel brackets",
                                "quantity": 2, "unit": "set", "unit_price": 1_000_000,
                                "amount": None}])
    created = post(http, text="Two shelving sets for the bookshop").json()
    assert created["customer_address"] == "21 Cedar Road, Enugu"
    assert created["project_title"] == "Bookshop shelving"
    assert created["items"][0]["detail"] == "Oak veneer and steel brackets"
    changed = http.patch(f"/drafts/{created['id']}", json={
        "project_title": "Reading room shelving",
        "items": [{**created["items"][0], "detail": "Oak veneer; matte finish"}],
    })
    # line_total is a response-only computed field, not a stored correction.
    assert changed.status_code == 400
    changed = http.patch(f"/drafts/{created['id']}", json={
        "project_title": "Reading room shelving",
        "items": [{key: value for key, value in created["items"][0].items()
                   if key != "line_total"} | {"detail": "Oak veneer; matte finish"}],
    })
    assert changed.status_code == 200
    quote = http.post("/quotes", json={"draft_id": created["id"]})
    assert quote.status_code == 200
    fields = quote.json()["versions"][0]["fields"]
    assert fields["customer_address"] == "21 Cedar Road, Enugu"
    assert fields["project_title"] == "Reading room shelving"
    assert fields["items"][0]["detail"] == "Oak veneer; matte finish"
    pdf = http.get(f"/quotes/{quote.json()['id']}/pdf")
    assert pdf.status_code == 200
    from io import BytesIO
    from pypdf import PdfReader
    text = PdfReader(BytesIO(pdf.content)).pages[0].extract_text()
    for phrase in ("21 Cedar Road, Enugu", "Reading room shelving", "Oak veneer; matte finish"):
        assert phrase in text


def test_line_total_is_response_only_and_tracks_patch(client):
    http, _ = client
    created = post(http, text="two cabinets").json()
    assert created["items"][0]["line_total"] == 2_000_000
    patched = http.patch(f"/drafts/{created['id']}", json={"items": [
        {"description": "Cabinet", "quantity": 2, "unit": "piece",
         "unit_price": 1_100_000, "amount": None}
    ], "stated_total": 2_700_000}).json()
    assert patched["items"][0]["line_total"] == 2_200_000
    assert patched["total"] == 2_700_000


def test_mismatched_line_and_total(client):
    http, fake = client
    fake.result = draft(items=[{"description": "Cabinet", "quantity": 2, "unit": None,
                                "unit_price": 1_000_000, "amount": 1_900_000}])
    result = post(http, text="a quote").json()
    assert result["total"] is None
    assert result["items"][0]["amount"] == 1_900_000
    assert any(q["field"] == "items.0" for q in result["questions"])
    fake.result = draft(stated_total=2_600_000)
    result = post(http, text="a quote").json()
    assert result["total"] == 2_500_000
    assert result["stated_total"] == 2_600_000
    assert any(q["field"] == "stated_total" for q in result["questions"])


@pytest.mark.parametrize("changed,expected", [
    ({"customer_name": None}, "customer_name"),
    ({"items": []}, "items"),
    ({"items": [{"description": "Cabinet", "quantity": None, "unit": None,
                 "unit_price": None, "amount": None}]}, "items.0.amount"),
    ({"transport": 0}, "transport"),
    ({"unclear": ["wood type"]}, "unclear.0"),
])
def test_questions(client, changed, expected):
    http, fake = client
    fake.result = draft(**changed)
    result = post(http, text="a quote").json()
    assert result["ready"] is False
    assert expected in [q["field"] for q in result["questions"]]


def test_lump_sum_is_ready_with_nonblocking_suggestion(client):
    http, fake = client
    fake.result = draft(items=[{"description": "Kitchen", "quantity": None, "unit": None,
                                "unit_price": None, "amount": 5_000_000}],
                        stated_total=5_500_000)
    result = post(http, text="Kitchen work five million").json()
    assert result["ready"] is True
    assert result["questions"] == []
    assert result["suggestions"] == [{"field": "items", "message":
        "Fit you break this lump sum down into items and prices?"}]
    assert http.post("/quotes", json={"draft_id": result["id"]}).status_code == 200


def test_empty_extraction(client):
    http, fake = client
    fake.result = draft(customer_name=None, items=[], workmanship=None, transport=None, stated_total=None)
    result = post(http, text="hello").json()
    assert result["total"] is None
    assert result["ready"] is False


def test_input_errors(client):
    http, fake = client
    assert http.post("/drafts").status_code == 400
    assert http.post("/drafts", data={"text": "x"}, files={"file": ("x.png", b"x")}).status_code == 400
    assert post(http, text=" ").status_code == 400
    assert post(http, text="x" * 5001).status_code == 413
    assert http.post("/drafts", files={"file": ("x.png", b"not a png")}).status_code == 415
    assert http.post("/drafts", files={"file": ("x.png", b"\x89PNG\r\n\x1a\n" + b"x" * (15 * 1024 * 1024))}).status_code == 413
    assert fake.calls == []


def test_file_content_and_provider_error(client):
    http, fake = client
    response = http.post("/drafts", files={"file": ("voice.opus", b"OggS" + b"0" * 20 + b"OpusHead")})
    assert response.status_code == 200
    assert fake.calls[-1]["mime_type"] == "audio/opus"
    fake.fail = True
    assert post(http, text="a quote").status_code == 502


@pytest.mark.parametrize("category,status,code", [
    ("busy", 503, "extraction_busy"),
    ("configuration", 502, "extraction_configuration"),
    ("bad_response", 502, "extraction_bad_response"),
])
def test_provider_error_codes(client, category, status, code):
    http, fake = client
    fake.fail = category
    response = post(http, text="fictional job")
    assert response.status_code == status
    assert response.json() == {"detail": {"code": code}}


def test_invalid_extractor_output(client):
    http, fake = client
    fake.result = {"customer_name": "Mr A"}
    assert post(http, text="a quote").status_code == 502


@pytest.mark.parametrize("filename,data,mime", [
    ("price.jpg", b"\xff\xd8\xffabc", "image/jpeg"),
    ("price.png", b"\x89PNG\r\n\x1a\nabc", "image/png"),
    ("price.webp", b"RIFF0000WEBPabc", "image/webp"),
    ("voice.ogg", b"OggS" + b"0" * 20 + b"vorbis", "audio/ogg"),
    ("voice.opus", b"OggS" + b"0" * 20 + b"OpusHead", "audio/opus"),
    ("voice.m4a", b"0000ftypM4A abc", "audio/m4a"),
    ("voice.mp3", b"ID3abc", "audio/mp3"),
    ("voice.wav", b"RIFF0000WAVEabc", "audio/wav"),
    ("voice.aac", b"\xff\xf1abc", "audio/aac"),
])
def test_supported_media(client, filename, data, mime):
    http, fake = client
    response = http.post("/drafts", files={"file": (filename, data)})
    assert response.status_code == 200
    assert fake.calls[-1]["mime_type"] == mime
