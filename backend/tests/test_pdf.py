from datetime import datetime, timezone
from io import BytesIO

from PIL import Image as PillowImage
from pypdf import PdfReader
from reportlab.pdfbase import pdfmetrics

from draft_api.pdf import FONT, make_pdf, register_font
from draft_api.tables import Artisan, Customer, Quote, QuoteVersion


def document(items=None, materials=None):
    artisan = Artisan(id="artisan-1", business_name="Adé Woodworks", phone="+234 803 000 0000")
    customer = Customer(id="customer-1", artisan_id=artisan.id, name="Ọlá")
    quote = Quote(id="quote-1", artisan_id=artisan.id, customer_id=customer.id, quote_number=7)
    values = items or [{"description": "Kitchen cabinets", "quantity": 2, "unit": "piece",
                        "unit_price": 1_000_000, "amount": None}]
    total = sum(item["amount"] if item["amount"] is not None else item["quantity"] * item["unit_price"]
                for item in values) + 400_000 + 100_000
    version = QuoteVersion(
        id="version-1", quote_id=quote.id, version_number=2, total=total,
        payload={"customer_name": customer.name, "items": values, "workmanship": 400_000,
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
    text = reader.pages[0].extract_text()
    for expected in ("Adé Woodworks", "+234 803 000 0000", "Ọlá", "Q-0007",
                     "Version 2", "Kitchen cabinets", "Workmanship", "Transport",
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
    assert "ITEM" in reader.pages[1].extract_text()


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
