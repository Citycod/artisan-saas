"""Render immutable quotation and invoice versions as A4 PDFs."""

from datetime import datetime
from html import escape
from importlib.resources import files
from io import BytesIO
from pathlib import Path

from PIL import Image as PillowImage
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_RIGHT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen.canvas import Canvas
from reportlab.platypus import Image, KeepTogether, LongTable, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

from .calculator import calculate
from .models import ExtractedDraft
from .tables import Artisan, Customer, Quote, QuoteVersion

FOREST = colors.HexColor("#063D23")
LEAF = colors.HexColor("#0B7A3B")
PALE = colors.HexColor("#F2F8F4")
MUTED = colors.HexColor("#5B7063")
INK = colors.HexColor("#0E1F16")
LINE = colors.HexColor("#CFDFD4")
FONT = "ArtisanNotoSans"
MARGIN = 15 * mm


def register_font() -> None:
    if FONT not in pdfmetrics.getRegisteredFontNames():
        path = files("fontpkg_noto_sans").joinpath("files", "NotoSans[wdth,wght].ttf")
        pdfmetrics.registerFont(TTFont(FONT, str(path)))


def money(value: int) -> str:
    return f"\u20a6{value:,}"


def safe_text(value: str | None) -> str:
    return escape(value or "").replace("\n", "<br/>")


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
    return "".join(word[0].upper() for word in name.split()[:3])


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


class BoldParagraph(Paragraph):
    """Add a light text stroke to the bundled Unicode font for bold labels."""

    def drawOn(self, canv, x, y, _sW=0):
        canv.saveState()
        canv.setLineWidth(.28)
        canv.setStrokeColor(self.style.textColor)
        canv._code.append("2 Tr")
        try:
            super().drawOn(canv, x, y, _sW)
        finally:
            canv._code.append("0 Tr")
            canv.restoreState()


class NumberedCanvas(Canvas):
    def __init__(self, *args, document_number: str, **kwargs):
        super().__init__(*args, **kwargs)
        self.document_number = document_number
        self.saved_pages = []

    def showPage(self):
        self.saved_pages.append(dict(self.__dict__))
        self._startPage()

    def save(self):
        count = len(self.saved_pages)
        for state in self.saved_pages:
            self.__dict__.update(state)
            self._page_decoration(count)
            super().showPage()
        super().save()

    def _page_decoration(self, count: int) -> None:
        self.saveState()
        self.setFillColor(FOREST)
        self.rect(0, A4[1] - 9 * mm, A4[0], 9 * mm, fill=1, stroke=0)
        self.setStrokeColor(LINE)
        self.line(MARGIN, 19 * mm, A4[0] - MARGIN, 19 * mm)
        self.setFont(FONT, 8)
        self.setFillColor(MUTED)
        self.drawString(MARGIN, 13 * mm, "Thank you for your business.")
        self.drawRightString(A4[0] - MARGIN, 13 * mm,
                             f"{self.document_number}  ·  Page {self._pageNumber} of {count}")
        self.restoreState()


def _flat(table: Table) -> Table:
    table.setStyle(TableStyle([
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LEFTPADDING", (0, 0), (-1, -1), 0),
        ("RIGHTPADDING", (0, 0), (-1, -1), 0),
        ("TOPPADDING", (0, 0), (-1, -1), 0),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 0),
    ]))
    return table


def make_pdf(*, artisan: Artisan, customer: Customer, quote: Quote, version: QuoteVersion,
             kind: str, issued_at: datetime, logo_bytes: bytes | None = None) -> bytes:
    if kind not in {"quotation", "invoice"}:
        raise ValueError("Invalid document type")
    extracted = ExtractedDraft.model_validate(version.payload)
    checked = calculate(extracted)
    if not checked.ready or checked.total != version.total:
        raise ValueError("Stored quote version is inconsistent")
    register_font()

    body = ParagraphStyle("body", fontName=FONT, fontSize=10.5, leading=15, textColor=INK)
    muted = ParagraphStyle("muted", parent=body, textColor=MUTED, fontSize=9.5, leading=14)
    label = ParagraphStyle("label", parent=body, textColor=MUTED, fontSize=8.5, leading=12)
    name = ParagraphStyle("name", parent=body, fontSize=16, leading=20, textColor=FOREST)
    section = ParagraphStyle("section", parent=body, fontSize=14, leading=18)
    title = ParagraphStyle("title", parent=body, fontSize=25, leading=30, textColor=LEAF, alignment=TA_RIGHT)
    right = ParagraphStyle("right", parent=body, alignment=TA_RIGHT)
    white = ParagraphStyle("white", parent=body, textColor=colors.white, fontSize=9.5, leading=13)
    white_right = ParagraphStyle("white_right", parent=white, alignment=TA_RIGHT)
    total_style = ParagraphStyle("total", parent=white_right, fontSize=19, leading=23)
    centered = ParagraphStyle("centered", parent=muted, alignment=TA_CENTER)

    buffer = BytesIO()
    width = A4[0] - 2 * MARGIN
    doc = SimpleDocTemplate(buffer, pagesize=A4, leftMargin=MARGIN, rightMargin=MARGIN,
                            topMargin=19 * mm, bottomMargin=25 * mm,
                            title=f"{kind.title()} Q-{quote.quote_number:04d} V{version.version_number}",
                            author=artisan.business_name or "Artisan")
    story = []
    business = artisan.business_name or "Artisan"
    business_info = [BoldParagraph(safe_text(business), name)]
    if artisan.trade:
        business_info.append(Paragraph(safe_text(artisan.trade), muted))
    if artisan.phone:
        business_info.append(Paragraph(safe_text(artisan.phone), muted))
    if logo_bytes:
        mark = Image(BytesIO(logo_bytes), width=20 * mm, height=20 * mm, kind="proportional")
    else:
        mark = Table([[BoldParagraph(safe_text(business_initials(business)),
                                     ParagraphStyle("initials", parent=body, fontSize=17, leading=20,
                                                    textColor=colors.white, alignment=TA_CENTER))]],
                     colWidths=[20 * mm], rowHeights=[20 * mm])
        mark.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), FOREST),
                                  ("VALIGN", (0, 0), (-1, -1), "MIDDLE")]))
    left_header = _flat(Table([[mark, business_info]], colWidths=[24 * mm, width * .56 - 24 * mm]))
    number = f"Q-{quote.quote_number:04d}" if kind == "quotation" else f"INV-{quote.quote_number:04d}-V{version.version_number}"
    meta_rows = [
        [Paragraph("Quote no." if kind == "quotation" else "Invoice no.", muted), BoldParagraph(safe_text(number), right)],
        [Paragraph("Date", muted), BoldParagraph(f"{issued_at:%d %b %Y}", right)],
        [Paragraph("Currency" if kind == "quotation" else "Quote ref.", muted),
         BoldParagraph("NGN" if kind == "quotation" else f"Q-{quote.quote_number:04d}", right)],
    ]
    if version.version_number > 1:
        meta_rows.append([Paragraph("Version", muted), BoldParagraph(str(version.version_number), right)])
    meta = _flat(Table(meta_rows, colWidths=[width * .18, width * .26], hAlign="RIGHT"))
    header = _flat(Table([[left_header, [BoldParagraph(kind.upper(), title), Spacer(1, 2 * mm), meta]]],
                         colWidths=[width * .56, width * .44]))
    rule = Table([[""]], colWidths=[width], rowHeights=[.6])
    rule.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), FOREST)]))
    story.extend([header, Spacer(1, 13 * mm), rule, Spacer(1, 9 * mm)])

    bill = [BoldParagraph("BILL TO", label), Spacer(1, 2 * mm),
            BoldParagraph(safe_text(extracted.customer_name or customer.name), section)]
    if extracted.customer_address and extracted.customer_address.strip():
        bill.append(Paragraph(safe_text(extracted.customer_address), muted))
    project = []
    if extracted.project_title and extracted.project_title.strip():
        project = [BoldParagraph("PROJECT", label), Spacer(1, 2 * mm),
                   BoldParagraph(safe_text(extracted.project_title), section)]
    story.extend([_flat(Table([[bill, project]], colWidths=[width * .57, width * .43])),
                  Spacer(1, 9 * mm)])

    cols = [width * .055, width * .425, width * .105, width * .19, width * .225]
    rows = [[BoldParagraph("#", white), BoldParagraph("DESCRIPTION", white),
             BoldParagraph("QTY", white), BoldParagraph("UNIT PRICE", white_right),
             BoldParagraph("AMOUNT", white_right)]]
    subtotal = 0
    for index, item in enumerate(checked.items, start=1):
        assert item.line_total is not None
        subtotal += item.line_total
        description = [BoldParagraph(safe_text(item.description), body)]
        if item.detail and item.detail.strip():
            description.append(Paragraph(safe_text(item.detail), muted))
        quantity = f"{item.quantity:g}" if item.quantity is not None else "—"
        if item.unit:
            quantity += f" {item.unit}"
        rows.append([Paragraph(str(index), muted), description,
                     Paragraph(safe_text(quantity), body),
                     Paragraph(money(item.unit_price) if item.unit_price is not None else "—", right),
                     BoldParagraph(money(item.line_total), right)])
    items = LongTable(rows, colWidths=cols, repeatRows=1, hAlign="LEFT")
    items.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), FOREST),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, PALE]),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LINEBELOW", (0, 1), (-1, -1), .4, LINE),
        ("LEFTPADDING", (0, 0), (0, -1), 8),
        ("LEFTPADDING", (1, 0), (1, -1), 5),
        ("LEFTPADDING", (2, 0), (-1, -1), 5),
        ("RIGHTPADDING", (0, 0), (-1, -1), 8),
        ("TOPPADDING", (0, 0), (-1, 0), 9),
        ("BOTTOMPADDING", (0, 0), (-1, 0), 9),
        ("TOPPADDING", (0, 1), (-1, -1), 8),
        ("BOTTOMPADDING", (0, 1), (-1, -1), 8),
    ]))
    story.extend([items, Spacer(1, 6 * mm)])

    summary_rows = [[Paragraph("Subtotal", muted), BoldParagraph(money(subtotal), right)]]
    if extracted.workmanship is not None:
        summary_rows.append([Paragraph("Workmanship", muted), BoldParagraph(money(extracted.workmanship), right)])
    if extracted.transport is not None:
        summary_rows.append([Paragraph("Transport", muted), BoldParagraph(money(extracted.transport), right)])
    summary_width = width * .50
    summary = Table(summary_rows, colWidths=[summary_width * .56, summary_width * .44], hAlign="RIGHT")
    summary.setStyle(TableStyle([
        ("TOPPADDING", (0, 0), (-1, -1), 5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
        ("LEFTPADDING", (0, 0), (-1, -1), 0),
        ("RIGHTPADDING", (0, 0), (-1, -1), 8),
    ]))
    total_bar = Table([[BoldParagraph("TOTAL", white), BoldParagraph(money(version.total), total_style)]],
                      colWidths=[summary_width * .40, summary_width * .60], hAlign="RIGHT")
    total_bar.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), FOREST),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("LEFTPADDING", (0, 0), (-1, -1), 10),
        ("RIGHTPADDING", (0, 0), (-1, -1), 10),
        ("TOPPADDING", (0, 0), (-1, -1), 8),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
    ]))
    story.append(KeepTogether([summary, Spacer(1, 4 * mm), total_bar,
                               Spacer(1, 9 * mm), BoldParagraph("AMOUNT IN WORDS", label),
                               Spacer(1, 2 * mm), BoldParagraph(safe_text(amount_in_words(version.total)), body)]))
    if any(detail.strip() for detail in extracted.materials_and_finish):
        story.extend([Spacer(1, 8 * mm), rule, Spacer(1, 5 * mm), BoldParagraph("MATERIALS AND FINISH", label)])
        for detail in extracted.materials_and_finish:
            if detail.strip():
                story.append(Paragraph(safe_text(detail), body))
    story.extend([Spacer(1, 8 * mm), rule, Spacer(1, 7 * mm)])

    payment = []
    if artisan.bank_name and artisan.account_name and artisan.account_number:
        payment.append(BoldParagraph("PAYMENT DETAILS", label))
        payment.append(_flat(Table([
            [Paragraph("Bank", muted), BoldParagraph(safe_text(artisan.bank_name), body)],
            [Paragraph("Account name", muted), BoldParagraph(safe_text(artisan.account_name), body)],
            [Paragraph("Account no.", muted), BoldParagraph(safe_text(artisan.account_number), body)],
        ], colWidths=[width * .18, width * .33])))
    signature = Table([[Spacer(1, 10 * mm)], [Paragraph("Authorised signature", centered)]],
                      colWidths=[width * .34], hAlign="RIGHT")
    signature.setStyle(TableStyle([
        ("LINEBELOW", (0, 0), (-1, 0), .8, INK),
        ("LEFTPADDING", (0, 0), (-1, -1), 0),
        ("RIGHTPADDING", (0, 0), (-1, -1), 0),
        ("TOPPADDING", (0, 0), (-1, -1), 0),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
    ]))
    story.append(_flat(Table([[payment, signature]], colWidths=[width * .62, width * .38])))
    doc.build(story, canvasmaker=lambda *args, **kwargs:
              NumberedCanvas(*args, document_number=number, **kwargs))
    return buffer.getvalue()
