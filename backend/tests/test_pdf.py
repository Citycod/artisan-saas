from datetime import datetime, timezone
from io import BytesIO

from PIL import Image as PillowImage
from pypdf import PdfReader
import pytest
from reportlab.lib.pagesizes import A4
from reportlab.pdfbase import pdfmetrics

from draft_api.pdf import FONT, make_pdf, register_font, amount_in_words
from draft_api.tables import Artisan, Customer, Quote, QuoteVersion


def document(items=None, materials=None, customer_address=None, project_title=None):
    artisan = Artisan(id="artisan-1", business_name="Adé Woodworks", phone="+234 803 000 0000")
    customer = Customer(id="customer-1", artisan_id=artisan.id, name="Ọlá")
    quote = Quote(id="quote-1", artisan_id=artisan.id, customer_id=customer.id, quote_number=7)
    values = items or [{"description": "Kitchen cabinets", "quantity": 2, "unit": "piece",
                        "unit_price": 1_000_000, "amount": None}]
    total = sum(item["amount"] if item["amount"] is not None else item["quantity"] * item["unit_price"]
                for item in values) + 400_000 + 100_000
    version = QuoteVersion(
        id="version-1", quote_id=quote.id, version_number=2, total=total,
        payload={"customer_name": customer.name, "customer_address": customer_address,
                 "project_title": project_title, "items": values, "workmanship": 400_000,
                 "transport": 100_000, "stated_total": None,
                 "materials_and_finish": materials or ["Hardwood finish"], "unclear": [], "transcript": None},
    )
    return artisan, customer, quote, version


def render(**changes):
    artisan, customer, quote, version = document(**changes)
    content = make_pdf(artisan=artisan, customer=customer, quote=quote, version=version,
                       kind="quotation", issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
    return PdfReader(BytesIO(content)), content


def test_quote_pdf_has_stored_total_and_details_without_logo():
    reader, content = render()
    assert content.startswith(b"%PDF-")
    assert len(reader.pages) == 1
    assert tuple(float(x) for x in reader.pages[0].mediabox[2:]) == pytest.approx(A4, abs=.001)
    text = reader.pages[0].extract_text()
    for expected in ("Adé Woodworks", "+234 803 000 0000", "Ọlá", "Q-0007",
                     "Version", "Kitchen cabinets", "Workmanship", "Transport",
                     "₦2,500,000", "Hardwood finish"):
        assert expected in text


def test_long_item_list_continues_on_more_pages():
    items = [{"description": f"Cabinet {i}", "quantity": 1, "unit": "piece",
              "unit_price": 10_000, "amount": None} for i in range(70)]
    reader, _ = render(items=items)
    assert len(reader.pages) > 1
    all_text = "\n".join(page.extract_text() for page in reader.pages)
    assert "Cabinet 0" in all_text
    assert "Cabinet 69" in all_text
    assert "₦1,200,000" in all_text
    assert "DESCRIPTION" in reader.pages[1].extract_text()
    assert "Page 2 of" in reader.pages[1].extract_text()


def test_yoruba_and_naira_glyphs_are_in_embedded_font():
    register_font()
    font = pdfmetrics.getFont(FONT)
    for character in "₦ẹọṣ́̀":
        assert font.face.charToGlyph.get(ord(character))
    reader, _ = render(materials=["Ẹ̀kọ́ pẹ̀lú ọ̀ṣọ́ — Ìparí iṣẹ́"])
    text = reader.pages[0].extract_text()
    assert "Ẹ̀kọ́" in text
    assert "ọ̀ṣọ́" in text
    descriptors = []
    for pdf_font in reader.pages[0]["/Resources"]["/Font"].values():
        descriptor = pdf_font.get_object().get("/FontDescriptor")
        if descriptor:
            descriptors.append(descriptor.get_object())
    assert any("/FontFile2" in desc for desc in descriptors)


def test_optional_logo_is_embedded_when_supplied():
    artisan, customer, quote, version = document()
    buffer = BytesIO()
    PillowImage.new("RGB", (80, 80), "green").save(buffer, format="PNG")
    content = make_pdf(artisan=artisan, customer=customer, quote=quote, version=version,
                       kind="quotation", issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc),
                       logo_bytes=buffer.getvalue())
    page = PdfReader(BytesIO(content)).pages[0]
    images = page["/Resources"].get("/XObject", {})
    assert any(obj.get_object().get("/Subtype") == "/Image" for obj in images.values())


def test_pdf_refuses_inconsistent_stored_total():
    artisan, customer, quote, version = document()
    version.total += 1
    try:
        make_pdf(artisan=artisan, customer=customer, quote=quote, version=version,
                 kind="quotation", issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
    except ValueError as exc:
        assert "inconsistent" in str(exc)
    else:
        raise AssertionError("PDF accepted an inconsistent total")


def test_amount_in_words_is_computed_for_large_values():
    assert amount_in_words(0) == "Zero naira only"
    assert amount_in_words(2_500_000) == "Two million five hundred thousand naira only"
    assert amount_in_words(1_234_567_890_123) == (
        "One trillion two hundred thirty-four billion five hundred sixty-seven million "
        "eight hundred ninety thousand one hundred twenty-three naira only"
    )


def test_invoice_ignores_development_identity_after_sign_in(monkeypatch):
    monkeypatch.setenv("DEV_BUSINESS_NAME", "Bright Oaks Works")
    monkeypatch.setenv("DEV_BUSINESS_PHONE", "+234 800 111 2222")
    artisan, customer, quote, version = document()
    artisan.business_name = None
    artisan.phone = None
    content = make_pdf(artisan=artisan, customer=customer, quote=quote, version=version,
                       kind="invoice", issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
    text = PdfReader(BytesIO(content)).pages[0].extract_text()
    assert "Bright Oaks Works" not in text
    assert "+234 800 111 2222" not in text
    assert "Artisan" in text
    assert "Two million five hundred thousand naira only" in text
    assert "Business name not set" not in text
    assert "Subtotal" in text
    assert "BILL TO" in text
    assert "Quote ref." in text


def test_invoice_hides_empty_optional_blocks(monkeypatch):
    monkeypatch.delenv("DEV_BUSINESS_NAME", raising=False)
    monkeypatch.delenv("DEV_BUSINESS_PHONE", raising=False)
    artisan, customer, quote, version = document()
    artisan.phone = None
    version.payload["workmanship"] = None
    version.payload["transport"] = None
    version.payload["materials_and_finish"] = []
    version.total = 2_000_000
    content = make_pdf(artisan=artisan, customer=customer, quote=quote, version=version,
                       kind="invoice", issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
    text = PdfReader(BytesIO(content)).pages[0].extract_text()
    for heading in ("Workmanship", "Transport", "MATERIALS AND FINISH"):
        assert heading not in text


def test_invoice_long_names_and_many_items_paginate():
    items = [{"description": "Custom cabinet " + "long finish " * 8 + str(i),
              "quantity": 1, "unit": "piece", "unit_price": 10_000, "amount": None}
             for i in range(70)]
    artisan, customer, quote, version = document(items=items)
    artisan.business_name = "Very Long Furniture and Restoration Workshop Name " * 3
    customer.name = "Customer with a Very Long Name " * 4
    version.payload["customer_name"] = customer.name
    content = make_pdf(artisan=artisan, customer=customer, quote=quote, version=version,
                       kind="invoice", issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
    reader = PdfReader(BytesIO(content))
    assert len(reader.pages) > 1
    combined = "\n".join(page.extract_text() for page in reader.pages)
    assert "Custom cabinet" in combined
    assert "Customer with a Very Long Name" in combined
    assert "One million two hundred thousand naira only" in combined


def test_a4_quote_and_invoice_show_only_saved_optional_details():
    values = [{"description": "Reading desks", "detail": "Pine tops with blue edges",
               "quantity": 3, "unit": "piece", "unit_price": 100_000, "amount": None}]
    artisan, customer, quote, version = document(
        items=values, materials=[], customer_address="8 Palm Street, Abuja",
        project_title="Library refit")
    artisan.bank_name = "Community Bank"
    artisan.account_name = "Ade Workshop"
    artisan.account_number = "1234567890"
    for kind in ("quotation", "invoice"):
        content = make_pdf(artisan=artisan, customer=customer, quote=quote,
                           version=version, kind=kind,
                           issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
        reader = PdfReader(BytesIO(content))
        assert len(reader.pages) == 1
        assert tuple(float(x) for x in reader.pages[0].mediabox[2:]) == pytest.approx(A4, abs=.001)
        text = reader.pages[0].extract_text()
        for expected in ("BILL TO", "8 Palm Street, Abuja", "PROJECT", "Library refit",
                         "Pine tops with blue edges", "PAYMENT DETAILS", "Community Bank",
                         "Page 1 of 1"):
            assert expected in text
        assert "Bayo Woodworks" not in text
    version.payload["customer_address"] = None
    version.payload["project_title"] = None
    version.payload["items"][0]["detail"] = None
    artisan.bank_name = artisan.account_name = artisan.account_number = None
    content = make_pdf(artisan=artisan, customer=customer, quote=quote,
                       version=version, kind="quotation",
                       issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
    text = PdfReader(BytesIO(content)).pages[0].extract_text()
    for absent in ("8 Palm Street", "PROJECT", "Library refit", "Pine tops", "PAYMENT DETAILS"):
        assert absent not in text


def test_long_optional_text_wraps_and_invoice_paginates():
    long_items = [{"description": f"Cabinet section {n} " + "wide panel " * 5,
                   "detail": "Site-measured hardwood finish and safety fit. " * 5,
                   "quantity": 1, "unit": "piece", "unit_price": 10_000, "amount": None}
                  for n in range(45)]
    artisan, customer, quote, version = document(
        items=long_items, materials=[],
        customer_address="Upper floor, " + "Cedar Avenue, " * 15,
        project_title="Workshop expansion " * 8)
    content = make_pdf(artisan=artisan, customer=customer, quote=quote,
                       version=version, kind="invoice",
                       issued_at=datetime(2026, 12, 22, tzinfo=timezone.utc))
    reader = PdfReader(BytesIO(content))
    assert len(reader.pages) > 1
    combined = "\n".join(page.extract_text() for page in reader.pages)
    assert "Cabinet section 0" in combined and "Cabinet section 44" in combined
    assert "Upper floor" in combined and "Workshop expansion" in combined
    assert "Page 1 of" in reader.pages[0].extract_text()
