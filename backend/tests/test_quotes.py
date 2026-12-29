import pytest
from fastapi.testclient import TestClient
from io import BytesIO
from pypdf import PdfReader
from sqlalchemy import func, select

from draft_api.db import get_session
from draft_api.extractor import RevisionInstruction
from draft_api.main import app, get_extractor, get_revision_extractor
from draft_api.models import ExtractedDraft, LineItem
from draft_api.storage import get_current_artisan_id
from draft_api.tables import WrongQuoteReport


BASE = {
    "customer_name": "Mr A",
    "items": [{"description": "Cabinets", "quantity": 2, "unit": "piece", "unit_price": 1_000_000, "amount": None}],
    "workmanship": 500_000,
    "transport": 100_000,
    "stated_total": 2_600_000,
    "materials_and_finish": ["hardwood"],
    "unclear": [],
    "transcript": None,
}


class FakeExtractor:
    def __init__(self):
        self.draft = BASE.copy()
        self.revision = RevisionInstruction(field="workmanship", new_number=400_000, new_text=None, unclear=None)
        self.revision_calls = []

    async def extract(self, **kwargs):
        return ExtractedDraft.model_validate(self.draft)

    async def extract_revision(self, **kwargs):
        self.revision_calls.append(kwargs)
        return self.revision


def test_revision_context_contains_current_fields_and_questions_without_phone(setup):
    client, fake = setup
    fake.draft = {**BASE, "stated_total": 9_000_000, "unclear": ["finish"]}
    draft = make_draft(client)
    response = client.patch(f"/drafts/{draft['id']}", data={"text": "workmanship is 400k"})
    assert response.status_code == 200
    context = fake.revision_calls[-1]["context"]
    assert context["items"][0]["index"] == 0
    assert context["items"][0]["description"] == "Cabinets"
    assert context["workmanship"] == 500_000
    assert context["transport"] == 100_000
    assert context["stated_total"] == 9_000_000
    assert {q["field"] for q in context["open_questions"]} >= {"stated_total", "unclear.0"}
    assert "phone" not in str(context).lower()


def test_successful_answer_clears_resolved_unclear(setup):
    client, fake = setup
    fake.draft = {**BASE, "unclear": ["workmanship amount not clear"]}
    fake.revision = RevisionInstruction(field="workmanship", new_number=400_000,
        new_text=None, unclear=None, resolves_unclear_index=0)
    draft = make_draft(client)
    assert draft["ready"] is False
    response = client.patch(f"/drafts/{draft['id']}", data={"text": "workmanship is 400k"})
    assert response.status_code == 200
    assert response.json()["unclear"] == []
    assert response.json()["ready"] is False  # old stated total still differs


def test_answer_does_not_clear_unrelated_unclear(setup):
    client, fake = setup
    fake.draft = {**BASE, "unclear": ["wood finish"]}
    draft = make_draft(client)
    body = client.patch(f"/drafts/{draft['id']}", data={"text": "workmanship 400k"}).json()
    assert body["unclear"] == ["wood finish"]


def test_answer_clears_only_the_indexed_unclear_entry(setup):
    client, fake = setup
    fake.draft = {**BASE, "unclear": ["wood finish", "workmanship amount"]}
    fake.revision = RevisionInstruction(field="workmanship", new_number=400_000,
        new_text=None, unclear=None, resolves_unclear_index=1)
    draft = make_draft(client)
    body = client.patch(f"/drafts/{draft['id']}", data={"text": "workmanship 400k"}).json()
    assert body["unclear"] == ["wood finish"]


def test_answer_can_accept_calculated_total_without_changing_price(setup):
    client, fake = setup
    fake.draft = {**BASE, "stated_total": 9_000_000}
    draft = make_draft(client)
    fake.revision = RevisionInstruction(field="stated_total", new_number=None,
        new_text=None, unclear=None, use_calculated_total=True)
    response = client.patch(f"/drafts/{draft['id']}", data={"text": "use the calculated total"})
    assert response.status_code == 200
    body = response.json()
    assert body["stated_total"] == 2_600_000
    assert body["ready"] is True
    assert body["items"][0]["unit_price"] == BASE["items"][0]["unit_price"]
    assert body["items"][0]["amount"] is None


def test_answer_can_correct_explicit_price_to_resolve_total(setup):
    client, fake = setup
    fake.draft = {**BASE, "items": [{"description": "Cabinets", "quantity": 2,
        "unit": "piece", "unit_price": 1_000_000, "amount": None}], "stated_total": 2_800_000}
    draft = make_draft(client)
    fake.revision = RevisionInstruction(field="items.0.unit_price", new_number=1_100_000,
        new_text=None, unclear=None)
    body = client.patch(f"/drafts/{draft['id']}", data={"text": "unit price is 1.1 million"}).json()
    assert body["items"][0]["unit_price"] == 1_100_000
    assert body["stated_total"] == 2_800_000
    assert body["ready"] is True


def test_patch_revision_recomputes_diff_from_base_and_confirms(setup):
    client, _ = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    revision = client.post(f"/quotes/{quote['id']}/revisions", data={"text": "workmanship 400k"}).json()
    patched = client.patch(f"/drafts/{revision['id']}", json={"transport": 200_000}).json()
    assert patched["changes"] == [
        {"field": "workmanship", "old": 500_000, "new": 400_000},
        {"field": "transport", "old": 100_000, "new": 200_000},
        {"field": "stated_total", "old": 2_600_000, "new": None},
    ]
    confirmed = client.post(f"/quotes/{quote['id']}/revisions/{revision['id']}/confirm")
    assert confirmed.status_code == 200
    assert confirmed.json()["versions"][-1]["total"] == 2_600_000
    assert confirmed.json()["versions"][-1]["changes"] == patched["changes"]


def test_optional_fields_revision_preserves_old_pdf(setup, test_session_factory):
    client, fake = setup
    fake.draft = {**BASE, "customer_address": "4 Maple Road, Kano",
                  "project_title": "Office shelves",
                  "items": [{**BASE["items"][0], "detail": "Oak trim"}]}
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    quote_id = quote["id"]
    old_pdf = client.get(f"/quotes/{quote_id}/pdf")
    assert "Oak trim" in PdfReader(BytesIO(old_pdf.content)).pages[0].extract_text()
    fake.revision = RevisionInstruction(field="items.0.detail", new_number=None,
                                        new_text="Pine trim", unclear=None)
    revised = client.post(f"/quotes/{quote_id}/revisions", data={"text": "change trim to pine"}).json()
    assert {"field": "items.0.detail", "old": "Oak trim", "new": "Pine trim"} in revised["changes"]
    patched = client.patch(f"/drafts/{revised['id']}", json={
        "customer_address": "9 Maple Road, Kano", "project_title": "Reception shelves"}).json()
    assert {change["field"] for change in patched["changes"]} >= {
        "customer_address", "project_title", "items.0.detail"}
    confirmed = client.post(f"/quotes/{quote_id}/revisions/{revised['id']}/confirm")
    assert confirmed.status_code == 200
    body = confirmed.json()
    assert body["customer_address"] == "9 Maple Road, Kano"
    assert body["project_title"] == "Reception shelves"
    old_version_id = body["versions"][0]["id"]
    old_content = client.get(f"/quotes/{quote_id}/versions/{old_version_id}/pdf").content
    new_content = client.get(f"/quotes/{quote_id}/pdf").content
    old_text = PdfReader(BytesIO(old_content)).pages[0].extract_text()
    new_text = PdfReader(BytesIO(new_content)).pages[0].extract_text()
    assert "Oak trim" in old_text and "Pine trim" not in old_text
    assert "Pine trim" in new_text and "9 Maple Road, Kano" in new_text
    with next(test_session_factory()) as session:
        from draft_api.tables import Customer
        customer = session.scalar(select(Customer))
        assert customer.address == "9 Maple Road, Kano"


def test_quote_view_returns_backend_line_totals_for_each_version(setup):
    client, _ = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    assert quote["versions"][0]["fields"]["items"][0]["line_total"] == 2_000_000
    listed = client.get("/quotes").json()
    assert listed[0]["versions"][0]["fields"]["items"][0]["line_total"] == 2_000_000


def test_wrong_quote_report_saves_only_after_explicit_agreement(setup, test_session_factory):
    client, _ = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    url = f"/quotes/{quote['id']}/reports"
    report = {"input_text": "I said oak cabinets", "correction": "Cabinets are oak", "agreed": False}
    assert client.post(url, json=report).status_code == 400
    assert client.post(url, json={**report, "agreed": True, "correction": "  "}).status_code == 400
    with next(test_session_factory()) as session:
        assert session.scalar(select(func.count(WrongQuoteReport.id))) == 0
    saved = client.post(url, json={**report, "agreed": True})
    assert saved.status_code == 200
    with next(test_session_factory()) as session:
        row = session.get(WrongQuoteReport, saved.json()["id"])
        assert row.input_text == report["input_text"]
        assert row.correction == report["correction"]
        assert row.agreed_at is not None


def test_confirmed_revision_resets_sent_status_for_new_version(setup):
    client, _ = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    marked = client.patch(f"/quotes/{quote['id']}/status", json={"status": "sent"})
    assert marked.json()["status"] == "sent"
    revision = client.post(f"/quotes/{quote['id']}/revisions",
                           data={"text": "workmanship 400k"}).json()
    confirmed = client.post(f"/quotes/{quote['id']}/revisions/{revision['id']}/confirm")
    assert confirmed.status_code == 200
    assert confirmed.json()["status"] == "ready"


@pytest.mark.parametrize("field", ["workmanship", "transport"])
def test_voice_can_remove_optional_charge(setup, field):
    client, fake = setup
    fake.revision = RevisionInstruction(field=field, new_number=None, new_text=None,
        unclear=None, remove=True)
    draft = make_draft(client)
    response = client.patch(f"/drafts/{draft['id']}",
        files={"file": ("remove.m4a", b"0000ftypM4A voice bytes")})
    assert response.status_code == 200
    assert response.json()[field] is None
    assert response.json()["changes"][0]["old"] == BASE[field]


def test_voice_removal_revision_can_be_confirmed(setup):
    client, fake = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    fake.revision = RevisionInstruction(field="transport", new_number=None,
        new_text=None, unclear=None, remove=True)
    body = client.post(f"/quotes/{quote['id']}/revisions",
        files={"file": ("remove.m4a", b"0000ftypM4A voice bytes")}).json()
    assert body["ready"] is True
    assert body["changes"] == [
        {"field": "transport", "old": 100_000, "new": None},
        {"field": "stated_total", "old": 2_600_000, "new": None},
    ]
    confirmed = client.post(f"/quotes/{quote['id']}/revisions/{body['id']}/confirm")
    assert confirmed.status_code == 200
    assert confirmed.json()["versions"][-1]["total"] == 2_500_000


def test_migration_0001_declares_tables_explicitly():
    from pathlib import Path
    source = (Path(__file__).parents[1] / "migrations/versions/0001_initial.py").read_text()
    assert "create_all" not in source
    assert "drop_all" not in source
    for table in ("artisans", "customers", "drafts", "quotes", "quote_versions", "source_files"):
        assert f'op.create_table("{table}"' in source


@pytest.fixture
def setup(test_session_factory):
    fake = FakeExtractor()
    app.dependency_overrides[get_session] = test_session_factory
    app.dependency_overrides[get_extractor] = lambda: fake
    app.dependency_overrides[get_revision_extractor] = lambda: fake
    app.dependency_overrides[get_current_artisan_id] = lambda: "00000000-0000-0000-0000-000000000001"
    with TestClient(app) as client:
        yield client, fake
    app.dependency_overrides.clear()


def make_draft(client):
    response = client.post("/drafts", data={"text": "sample"})
    assert response.status_code == 200
    return response.json()


def test_confirm_blocked_then_corrected(setup):
    client, fake = setup
    fake.draft = {**BASE, "customer_name": None}
    draft = make_draft(client)
    assert draft["status"] == "draft"
    assert draft["ready"] is False
    assert client.post("/quotes", json={"draft_id": draft["id"]}).status_code == 409
    fixed = client.patch(f"/drafts/{draft['id']}", json={"customer_name": "Mr A"})
    assert fixed.status_code == 200
    assert fixed.json()["ready"] is True
    quote = client.post("/quotes", json={"draft_id": draft["id"]})
    assert quote.status_code == 200
    assert quote.json()["number"] == 1
    assert quote.json()["status"] == "ready"
    assert quote.json()["versions"][0]["total"] == 2_600_000
    repeated = client.post("/quotes", json={"draft_id": draft["id"]})
    assert repeated.status_code == 200
    assert repeated.json()["id"] == quote.json()["id"]
    assert repeated.json()["number"] == 1
    assert client.patch(f"/drafts/{draft['id']}", json={"transport": 2}).status_code == 409


def test_revision_keeps_old_version_and_other_fields(setup):
    client, _ = setup
    first = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    quote_id = first["id"]
    revision = client.post(f"/quotes/{quote_id}/revisions", data={"text": "make workmanship 400k"})
    assert revision.status_code == 200
    body = revision.json()
    assert body["changes"] == [
        {"field": "workmanship", "old": 500_000, "new": 400_000},
        {"field": "stated_total", "old": 2_600_000, "new": None},
    ]
    assert body["total"] == 2_500_000
    assert body["ready"] is True
    assert client.get(f"/quotes/{quote_id}").json()["versions"][0]["total"] == 2_600_000
    confirmed = client.post(f"/quotes/{quote_id}/revisions/{body['id']}/confirm")
    assert confirmed.status_code == 200
    versions = confirmed.json()["versions"]
    assert [v["number"] for v in versions] == [1, 2]
    assert [v["total"] for v in versions] == [2_600_000, 2_500_000]
    assert versions[0]["fields"]["workmanship"] == 500_000
    assert versions[1]["fields"]["workmanship"] == 400_000
    for field in ("items", "transport", "customer_name", "materials_and_finish"):
        assert versions[0]["fields"][field] == versions[1]["fields"][field]
    assert client.post(f"/quotes/{quote_id}/revisions/{body['id']}/confirm").status_code == 409


def test_unclear_revision_and_numbering(setup):
    client, fake = setup
    first = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    fake.revision = RevisionInstruction(field=None, new_number=None, new_text=None, unclear="price not clear")
    revision = client.post(f"/quotes/{first['id']}/revisions", data={"text": "change price"}).json()
    assert revision["changes"] == []
    assert revision["ready"] is False
    assert client.post(f"/quotes/{first['id']}/revisions/{revision['id']}/confirm").status_code == 409
    second = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    assert second["number"] == 2
    assert len(client.get("/quotes").json()) == 2


def test_voice_revision_uses_same_review_flow(setup):
    client, _ = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    response = client.post(
        f"/quotes/{quote['id']}/revisions",
        files={"file": ("change.opus", b"OggS" + b"0" * 20 + b"OpusHead")},
    )
    assert response.status_code == 200
    assert response.json()["changes"][0]["field"] == "workmanship"


def test_voice_answer_fills_only_missing_draft_price(setup):
    client, fake = setup
    fake.draft = {
        **BASE,
        "items": [{"description": "Cabinets", "quantity": 2, "unit": "piece",
                   "unit_price": None, "amount": None}],
    }
    fake.revision = RevisionInstruction(field="items.0.amount", new_number=2_000_000,
                                        new_text=None, unclear=None)
    draft = make_draft(client)
    assert draft["ready"] is False
    response = client.patch(f"/drafts/{draft['id']}", data={"text": "The cabinets cost two million"})
    assert response.status_code == 200
    answer = response.json()
    assert answer["ready"] is True
    assert answer["total"] == 2_600_000
    assert answer["stated_total"] == 2_600_000
    assert answer["changes"] == [{"field": "items.0.amount", "old": None, "new": 2_000_000}]
    assert answer["items"][0]["description"] == "Cabinets"
    assert answer["workmanship"] == 500_000
    quote = client.post("/quotes", json={"draft_id": draft["id"]})
    assert quote.status_code == 200


def test_answer_adds_missing_item_from_text_or_voice_without_replacing_other_facts(setup):
    client, fake = setup
    fake.draft = {**BASE, "items": [], "stated_total": None}
    fake.revision = RevisionInstruction(
        field="items", new_number=None, new_text=None, unclear=None,
        new_item=LineItem(description="Wardrobe", quantity=2, unit="piece",
                          unit_price=50_000, amount=100_000),
    )
    for send in (lambda draft_id: client.patch(f"/drafts/{draft_id}", data={
                    "text": "Two wardrobes at fifty thousand each", "question_field": "items"}),
                 lambda draft_id: client.patch(f"/drafts/{draft_id}",
                    data={"question_field": "items"},
                    files={"file": ("answer.opus", b"OggS" + b"0" * 20 + b"OpusHead")})):
        created = make_draft(client)
        response = send(created["id"])
        assert response.status_code == 200
        body = response.json()
        assert body["items"][0]["description"] == "Wardrobe"
        assert body["items"][0]["line_total"] == 100_000
        assert body["items"][0]["amount"] is None
        assert body["customer_name"] == "Mr A"
        assert fake.revision_calls[-1]["context"]["answering_question"]["field"] == "items"


def test_unrecognized_answer_does_not_add_unclear_or_repeat_same_question(setup):
    client, fake = setup
    fake.draft = {**BASE, "items": [], "stated_total": None}
    fake.revision = RevisionInstruction(field=None, new_number=None,
                                        new_text=None, unclear="not enough information")
    created = make_draft(client)
    response = client.patch(f"/drafts/{created['id']}", data={
        "text": "I sell furniture", "question_field": "items"})
    assert response.status_code == 422
    saved = client.patch(f"/drafts/{created['id']}", json={}).json()
    assert saved["items"] == []
    assert saved["unclear"] == []


def test_answering_unclear_item_adds_it_and_moves_to_next_note(setup):
    client, fake = setup
    fake.draft = {**BASE, "items": [], "stated_total": None,
                  "unclear": ["website work", "hosting cost"]}
    fake.revision = RevisionInstruction(
        field="items", new_number=None, new_text=None, unclear=None,
        new_item=LineItem(description="Website", quantity=1, unit=None,
                          unit_price=None, amount=200_000),
    )
    draft = make_draft(client)
    response = client.patch(f"/drafts/{draft['id']}", data={
        "text": "Website work costs 200000 naira", "question_field": "unclear.0"})
    assert response.status_code == 200
    result = response.json()
    assert result["items"][0]["line_total"] == 200_000
    assert result["unclear"] == ["hosting cost"]
    assert [question["field"] for question in result["questions"]] == ["unclear.0"]


def test_file_answer_and_unclear_answer(setup):
    client, fake = setup
    draft = make_draft(client)
    fake.revision = RevisionInstruction(field=None, new_number=None, new_text=None,
                                        unclear="new amount not clear")
    response = client.patch(
        f"/drafts/{draft['id']}",
        files={"file": ("answer.opus", b"OggS" + b"0" * 20 + b"OpusHead")},
    )
    assert response.status_code == 200
    assert response.json()["ready"] is False
    assert response.json()["changes"] == []


def test_sent_status_records_share_sheet_opened(setup):
    client, _ = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    route = f"/quotes/{quote['id']}/status"
    assert client.patch(route, json={"status": "draft"}).status_code == 422
    sent = client.patch(route, json={"status": "sent"})
    assert sent.status_code == 200
    assert sent.json()["status"] == "sent"
    assert client.get(f"/quotes/{quote['id']}").json()["status"] == "sent"


def test_cross_artisan_cannot_read_or_change_quote(setup):
    client, _ = setup
    draft = make_draft(client)
    quote = client.post("/quotes", json={"draft_id": draft["id"]}).json()
    app.dependency_overrides[get_current_artisan_id] = lambda: "00000000-0000-0000-0000-000000000002"
    try:
        assert client.get("/quotes").json() == []
        assert client.get(f"/quotes/{quote['id']}").status_code == 404
        assert client.patch(f"/drafts/{draft['id']}", json={"transport": 1}).status_code == 404
        assert client.post(f"/quotes/{quote['id']}/revisions", data={"text": "change price"}).status_code == 404
        assert client.get(f"/quotes/{quote['id']}/pdf").status_code == 404
    finally:
        app.dependency_overrides.pop(get_current_artisan_id, None)


def test_invoice_is_fixed_to_confirmed_version(setup):
    client, fake = setup
    quote = client.post("/quotes", json={"draft_id": make_draft(client)["id"]}).json()
    quote_pdf = client.get(f"/quotes/{quote['id']}/pdf")
    assert quote_pdf.status_code == 200
    assert quote_pdf.headers["content-type"] == "application/pdf"
    invoice = client.post(f"/quotes/{quote['id']}/invoice")
    assert invoice.status_code == 200
    details = invoice.json()
    assert details["number"] == "INV-0001-V1"
    assert client.post(f"/quotes/{quote['id']}/invoice").json()["id"] == details["id"]
    pdf = client.get(details["pdf_url"])
    assert pdf.status_code == 200
    text = "\n".join(page.extract_text() for page in PdfReader(BytesIO(pdf.content)).pages)
    assert "INVOICE" in text
    assert "₦2,600,000" in text
    assert "payment link" not in text.lower()
    fake.revision = RevisionInstruction(field="workmanship", new_number=400_000, new_text=None, unclear=None)
    revision = client.post(f"/quotes/{quote['id']}/revisions", data={"text": "make workmanship 400k"}).json()
    assert client.post(f"/quotes/{quote['id']}/revisions/{revision['id']}/confirm").status_code == 200
    old_invoice_text = "\n".join(page.extract_text() for page in PdfReader(BytesIO(client.get(details["pdf_url"]).content)).pages)
    assert "₦2,600,000" in old_invoice_text
    assert "₦2,500,000" not in old_invoice_text
