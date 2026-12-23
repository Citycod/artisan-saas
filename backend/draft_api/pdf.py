"""Render confirmed quote versions as phone-readable PDFs."""

from datetime import datetime
from html import escape
from importlib.resources import files
from io import BytesIO
import os
from pathlib import Path

from PIL import Image as PillowImage
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_RIGHT
from reportlab.lib.pagesizes import A5
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import Image, KeepTogether, LongTable, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

from .calculator import calculate
from .models import ExtractedDraft
from .tables import Artisan, Customer, Quote, QuoteVersion


FOREST = colors.HexColor("#063D23")
LEAF = colors.HexColor("#0B7A3B")
PALE = colors.HexColor("#E8F7EE")
MUTED = colors.HexColor("#4B6355")
LINE = colors.HexColor("#CBE8D7")
FONT = "ArtisanNotoSans"


def register_font() -> None:
    if FONT not in pdfmetrics.getRegisteredFontNames():
        path = files("fontpkg_noto_sans").joinpath("files", "NotoSans[wdth,wght].ttf")
        pdfmetrics.registerFont(TTFont(FONT, str(path)))


def money(value: int) -> str:
    return f"₦{value:,}"


def safe_text(value: str | None) -> str:
    return escape(value or "")


_ONES = ("zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
         "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen",
         "seventeen", "eighteen", "nineteen")
_TENS = ("", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety")
_SCALES = ("", "thousand", "million", "billion", "trillion", "quadrillion", "quintillion")


def _under_thousand(value: int) -> str:
    parts = []
    if value >= 100:
        parts.append(f"{_ONES[value // 100]} hundred")
        value %= 100
    if value >= 20:
        tens, ones = divmod(value, 10)
        parts.append(_TENS[tens] + (f"-{_ONES[ones]}" if ones else ""))
    elif value:
        parts.append(_ONES[value])
    return " ".join(parts)


def amount_in_words(value: int) -> str:
    """Spell a stored, whole-naira amount without asking the AI to calculate it."""
    if value < 0 or value >= 10**21:
        raise ValueError("Amount is outside supported whole-naira range")
    if value == 0:
        return "Zero naira only"
    groups = []
    scale = 0
    while value:
        value, chunk = divmod(value, 1000)
        if chunk:
            groups.append(" ".join(part for part in (_under_thousand(chunk), _SCALES[scale]) if part))
        scale += 1
    return " ".join(reversed(groups)).capitalize() + " naira only"


def business_initials(name: str) -> str:
    words = [word for word in name.split() if word]
    return "".join(word[0].upper() for word in words[:3])


def load_logo(logo_url: str | None) -> bytes | None:
    """Accept only a local PNG/JPEG under backend/assets/logos for now."""
    if not logo_url:
        return None
    root = (Path(__file__).resolve().parents[1] / "assets" / "logos").resolve()
    path = (Path(__file__).resolve().parents[1] / logo_url).resolve()
    if not path.is_relative_to(root) or path.suffix.lower() not in {".png", ".jpg", ".jpeg"}:
        return None
    try:
        if path.stat().st_size > 2 * 1024 * 1024:
            return None
        data = path.read_bytes()
        with PillowImage.open(BytesIO(data)) as image:
            image.verify()
        return data
    except (OSError, ValueError):
        return None


def make_pdf(*, artisan: Artisan, customer: Customer, quote: Quote, version: QuoteVersion,
             kind: str, issued_at: datetime, logo_bytes: bytes | None = None) -> bytes:
    if kind not in {"quotation", "invoice"}:
        raise ValueError("Invalid document type")
    extracted = ExtractedDraft.model_validate(version.payload)
    checked = calculate(extracted)
    if not checked.ready or checked.total != version.total:
        raise ValueError("Stored quote version is inconsistent")
    register_font()

    normal = ParagraphStyle("normal", fontName=FONT, fontSize=9.5, leading=14, textColor=FOREST)
    small = ParagraphStyle("small", parent=normal, fontSize=8, leading=11, textColor=MUTED)
    label = ParagraphStyle("label", parent=normal, fontSize=8, leading=11, textColor=MUTED)
    right = ParagraphStyle("right", parent=normal, alignment=TA_RIGHT)
    right_small = ParagraphStyle("right_small", parent=small, alignment=TA_RIGHT)
    heading = ParagraphStyle("heading", parent=normal, fontSize=13, leading=17, textColor=FOREST)
    title = ParagraphStyle("title", parent=right, fontSize=17, leading=22, textColor=LEAF)
    white = ParagraphStyle("white", parent=small, textColor=colors.white)
    white_right = ParagraphStyle("white_right", parent=white, alignment=TA_RIGHT)
    total_style = ParagraphStyle("total", parent=white_right, fontSize=15, leading=20)

    buffer = BytesIO()
    doc = SimpleDocTemplate(
        buffer, pagesize=A5, leftMargin=13 * mm, rightMargin=13 * mm,
        topMargin=15 * mm, bottomMargin=17 * mm,
        title=f"{kind.title()} Q-{quote.quote_number:04d} V{version.version_number}",
        author=artisan.business_name or os.getenv("DEV_BUSINESS_NAME", "").strip() or "Artisan",
    )
    width = A5[0] - 26 * mm
    story = []

    business = artisan.business_name or os.getenv("DEV_BUSINESS_NAME", "").strip()
    business_phone = artisan.phone or os.getenv("DEV_BUSINESS_PHONE", "").strip()
    business_block = []
    if business:
        business_block.append(Paragraph(safe_text(business), heading))
    if artisan.trade:
        business_block.append(Paragraph(safe_text(artisan.trade), small))
    if business_phone:
        business_block.append(Paragraph(safe_text(business_phone), small))
    if logo_bytes:
        logo = Image(BytesIO(logo_bytes), width=18 * mm, height=18 * mm, kind="proportional")
        header = Table([[logo, business_block]], colWidths=[22 * mm, width * .55 - 22 * mm])
    elif business:
        initials = Paragraph(business_initials(business), ParagraphStyle(
            "initials", parent=normal, fontSize=12, leading=16,
            textColor=colors.white, alignment=TA_CENTER))
        mark = Table([[initials]], colWidths=[18 * mm], rowHeights=[18 * mm])
        mark.setStyle(TableStyle([
            ("BACKGROUND", (0, 0), (-1, -1), FOREST),
            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ]))
        header = Table([[mark, business_block]], colWidths=[22 * mm, width * .55 - 22 * mm])
    else:
        header = Table([[business_block]], colWidths=[width * .55])
    header.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "TOP"), ("LEFTPADDING", (0, 0), (-1, -1), 0),
                                ("RIGHTPADDING", (0, 0), (-1, -1), 0), ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    number = f"Q-{quote.quote_number:04d}"
    if kind == "invoice":
        number = f"INV-{quote.quote_number:04d}-V{version.version_number}"
    meta = [
        Paragraph(kind.upper(), title),
        Paragraph(f"No. {safe_text(number)}", right_small),
        Paragraph(f"Date {issued_at:%d %b %Y}", right_small),
        Paragraph(f"Version {version.version_number}", right_small),
    ]
    if kind == "invoice":
        meta.append(Paragraph(f"Quote ref. Q-{quote.quote_number:04d}", right_small))
    page_header = Table([[header if business_block or logo_bytes else "", meta]],
                        colWidths=[width * .55, width * .45])
    page_header.setStyle(TableStyle([
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LEFTPADDING", (0, 0), (-1, -1), 0),
        ("RIGHTPADDING", (0, 0), (-1, -1), 0),
    ]))
    rule = Table([[""]], colWidths=[width], rowHeights=[.5 * mm])
    rule.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), FOREST)]))
    story.extend([
        page_header, Spacer(1, 3 * mm), rule,
        Spacer(1, 5 * mm),
        Paragraph("BILL TO" if kind == "invoice" else "QUOTATION FOR", label),
        Paragraph(safe_text(customer.name), heading),
        Spacer(1, 6 * mm),
    ])

    col_widths = [width * .06, width * .44, width * .10, width * .18, width * .22]
    rows = [[Paragraph("#", white), Paragraph("Description", white),
             Paragraph("Qty", white), Paragraph("Unit price", white_right),
             Paragraph("Amount", white_right)]]
    subtotal = 0
    for index, item in enumerate(checked.items, start=1):
        amount = item.line_total
        assert amount is not None
        subtotal += amount
        quantity = f"{item.quantity:g}" if item.quantity is not None else "—"
        if item.unit:
            quantity += f" {item.unit}"
        rows.append([
            Paragraph(str(index), small),
            Paragraph(safe_text(item.description), normal),
            Paragraph(safe_text(quantity), small),
            Paragraph(money(item.unit_price) if item.unit_price is not None else "—", right_small),
            Paragraph(money(amount), right),
        ])
    table = LongTable(rows, colWidths=col_widths, repeatRows=1, hAlign="LEFT")
    table.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), FOREST),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, PALE]),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LINEBELOW", (0, 1), (-1, -1), 0.3, LINE),
        ("LEFTPADDING", (0, 0), (-1, -1), 4),
        ("RIGHTPADDING", (0, 0), (-1, -1), 4),
        ("TOPPADDING", (0, 0), (-1, -1), 7),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 7),
    ]))
    story.extend([table, Spacer(1, 5 * mm)])

    summary = [[Paragraph("Items subtotal", normal), Paragraph(money(subtotal), right)]]
    if extracted.workmanship is not None:
        summary.append([Paragraph("Workmanship", normal), Paragraph(money(extracted.workmanship), right)])
    if extracted.transport is not None:
        summary.append([Paragraph("Transport", normal), Paragraph(money(extracted.transport), right)])
    totals = Table(summary, colWidths=[width * .72, width * .28])
    totals.setStyle(TableStyle([
        ("TOPPADDING", (0, 0), (-1, -1), 6),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 6),
        ("LEFTPADDING", (0, 0), (-1, -1), 0),
        ("RIGHTPADDING", (0, 0), (-1, -1), 0),
    ]))
    total_bar = Table([[Paragraph("TOTAL", white), Paragraph(money(version.total), total_style)]],
                      colWidths=[width * .5, width * .5])
    total_bar.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), FOREST),
        ("TOPPADDING", (0, 0), (-1, -1), 8),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
    ]))
    words_style = ParagraphStyle("words", parent=small, fontSize=8.5, leading=12, textColor=FOREST)
    words_box = Table([[
        [Paragraph("AMOUNT IN WORDS", label),
         Paragraph(safe_text(amount_in_words(version.total)), words_style)]
    ]], colWidths=[width])
    words_box.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), PALE),
        ("LEFTPADDING", (0, 0), (-1, -1), 8),
        ("RIGHTPADDING", (0, 0), (-1, -1), 8),
        ("TOPPADDING", (0, 0), (-1, -1), 8),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
    ]))
    story.extend([
        KeepTogether([totals, Spacer(1, 1 * mm), total_bar,
                      Spacer(1, 4 * mm), words_box]),
        Spacer(1, 5 * mm),
    ])

    if extracted.materials_and_finish:
        story.append(Paragraph("MATERIALS AND FINISH", label))
        for detail in extracted.materials_and_finish:
            story.append(Paragraph(safe_text(detail), normal))

    def footer(canvas, document):
        canvas.saveState()
        canvas.setStrokeColor(LINE)
        canvas.line(13 * mm, 13 * mm, A5[0] - 13 * mm, 13 * mm)
        canvas.setFont(FONT, 7)
        canvas.setFillColor(MUTED)
        canvas.drawString(13 * mm, 9 * mm, "Thank you for your business.")
        canvas.drawRightString(A5[0] - 13 * mm, 9 * mm, f"{number} · Page {document.page}")
        canvas.restoreState()

    doc.build(story, onFirstPage=footer, onLaterPages=footer)
    return buffer.getvalue()
