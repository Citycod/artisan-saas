from fastapi import Depends, FastAPI, File, Form, HTTPException, Request, Response, UploadFile
from contextlib import asynccontextmanager
from pydantic import ValidationError
from pydantic import BaseModel, ConfigDict, StrictInt
from typing import Literal
import os
import re
from urllib.parse import urlparse
from sqlalchemy import func, select, text as sql_text
from sqlalchemy.orm import Session

from .calculator import calculate
from .auth import router as auth_router, validate_delivery_config
from .password_auth import router as password_router
from .db import get_session
from .extractor import Extractor, GeminiExtractor, ProviderFailure, RevisionExtractor
from .media import MAX_FILE_BYTES, MAX_TEXT_CHARS, UnsupportedMedia, detect_media
from .models import DraftResponse, ExtractedDraft, LineItem
from .pdf import load_logo, make_pdf
from .private_media import (MediaStore, get_media_store, get_optional_media_store,
                            owned_source, record_ai_usage, retain_source, source_is_active, source_view)
from .revision import apply_revision, diff_drafts, revision_context
from .storage import ensure_artisan, get_current_artisan_id, next_quote_number, owned_quote, response_for, save_draft
from .tables import Artisan, Customer, Draft, Invoice, Quote, QuoteVersion, SourceFile, WrongQuoteReport, now


@asynccontextmanager
async def lifespan(app: FastAPI):
    validate_delivery_config()
    yield


app = FastAPI(title="Artisan draft API", version="0.1.0", lifespan=lifespan)
app.include_router(auth_router)
app.include_router(password_router)


@app.get("/health")
def health(session: Session = Depends(get_session)) -> dict:
    session.execute(sql_text("SELECT 1"))
    return {"ok": True}


@app.get("/app-version")
def app_version() -> dict:
    latest = os.getenv("APP_LATEST_VERSION", "")
    minimum = os.getenv("APP_MINIMUM_VERSION", "")
    apk_url = os.getenv("APP_APK_URL", "")
    version_pattern = r"\d+\.\d+\.\d+\+\d+"
    parsed_url = urlparse(apk_url)
    if (not re.fullmatch(version_pattern, latest) or
            not re.fullmatch(version_pattern, minimum) or
            tuple(map(int, latest.replace("+", ".").split("."))) <
            tuple(map(int, minimum.replace("+", ".").split("."))) or
            parsed_url.scheme != "https" or not parsed_url.netloc):
        raise HTTPException(status_code=503, detail="App version is unavailable")
    return {"latest_version": latest, "minimum_version": minimum,
            "apk_url": apk_url}


class DraftPatch(BaseModel):
    model_config = ConfigDict(extra="forbid")

    customer_name: str | None = None
    customer_address: str | None = None
    project_title: str | None = None
    items: list[LineItem] | None = None
    workmanship: StrictInt | None = None
    transport: StrictInt | None = None
    stated_total: StrictInt | None = None
    materials_and_finish: list[str] | None = None
    unclear: list[str] | None = None
    transcript: str | None = None


class ConfirmRequest(BaseModel):
    draft_id: str


class QuoteStatusRequest(BaseModel):
    status: Literal["sent"]


class WrongQuoteReportRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    input_text: str
    correction: str
    agreed: bool


def extraction_error(category: str) -> HTTPException:
    code = {
        "busy": "extraction_busy",
        "configuration": "extraction_configuration",
        "bad_response": "extraction_bad_response",
    }.get(category, "extraction_configuration")
    return HTTPException(status_code=503 if category == "busy" else 502,
                         detail={"code": code})


def get_extractor() -> Extractor | None:
    try:
        return GeminiExtractor()
    except ProviderFailure:
        return None


def get_revision_extractor() -> RevisionExtractor | None:
    return get_extractor()


async def parse_input(text: str | None, file: UploadFile | None) -> tuple[str | None, bytes | None, str | None]:
    if (text is None) == (file is None):
        raise HTTPException(status_code=400, detail="Send text or one file")
    if text is not None:
        if not text.strip():
            raise HTTPException(status_code=400, detail="Text is empty")
        if len(text) > MAX_TEXT_CHARS:
            raise HTTPException(status_code=413, detail="Text is too long")
        return text, None, None
    assert file is not None
    data = await file.read(MAX_FILE_BYTES + 1)
    await file.close()
    if len(data) > MAX_FILE_BYTES:
        raise HTTPException(status_code=413, detail="File is too large")
    try:
        mime_type = detect_media(file.filename, data)
    except UnsupportedMedia:
        raise HTTPException(status_code=415, detail="File type is not supported") from None
    return None, data, mime_type


@app.post("/drafts")
async def create_draft(
    text: str | None = Form(default=None),
    file: UploadFile | None = File(default=None),
    extractor: Extractor | None = Depends(get_extractor),
    session: Session = Depends(get_session),
    artisan_id: str = Depends(get_current_artisan_id),
    media_store: MediaStore | None = Depends(get_optional_media_store),
) -> dict:
    text, data, mime_type = await parse_input(text, file)
    ensure_artisan(session, artisan_id)
    artisan = session.get(Artisan, artisan_id)
    if data is not None and (artisan.phone or artisan.email) and media_store is None:
        raise HTTPException(status_code=503, detail="Private media storage is unavailable")
    record_ai_usage(session, artisan, len(data) if data else 0)
    if extractor is None:
        raise extraction_error("configuration")
    try:
        extracted = ExtractedDraft.model_validate(
            await extractor.extract(text=text, data=data, mime_type=mime_type)
        )
    except ProviderFailure as error:
        raise extraction_error(error.category) from None
    except ValidationError:
        raise extraction_error("bad_response") from None
    row, _ = save_draft(session, artisan_id, extracted)
    retain_source(session, artisan, row, data, mime_type, media_store)
    session.commit()
    return response_for(row)


@app.patch("/drafts/{draft_id}")
async def patch_draft(draft_id: str, request: Request, session: Session = Depends(get_session),
                      artisan_id: str = Depends(get_current_artisan_id),
                      extractor: RevisionExtractor | None = Depends(get_revision_extractor),
                      media_store: MediaStore | None = Depends(get_optional_media_store)) -> dict:
    row = session.scalar(select(Draft).where(Draft.id == draft_id, Draft.artisan_id == artisan_id).with_for_update())
    if row is None:
        raise HTTPException(status_code=404, detail="Draft not found")
    if row.confirmed_at is not None:
        raise HTTPException(status_code=409, detail="Draft is already confirmed")
    current = ExtractedDraft.model_validate(row.payload)
    content_type = request.headers.get("content-type", "").split(";", 1)[0].lower()
    if content_type == "application/json":
        try:
            patch = DraftPatch.model_validate(await request.json())
            data = {**row.payload, **patch.model_dump(mode="json", exclude_unset=True)}
            if data.get("items") is None or data.get("materials_and_finish") is None or data.get("unclear") is None:
                raise ValueError
            extracted = ExtractedDraft.model_validate(data)
        except (ValueError, ValidationError):
            raise HTTPException(status_code=400, detail="Invalid draft correction") from None
        changes = []
    elif content_type in {"multipart/form-data", "application/x-www-form-urlencoded"}:
        form = await request.form()
        if any(name not in {"text", "file", "question_field"} for name in form.keys()):
            raise HTTPException(status_code=400, detail="Send text or one file")
        question_field = form.get("question_field")
        if question_field is not None and (not isinstance(question_field, str) or
                question_field not in {q.field for q in calculate(current).questions}):
            raise HTTPException(status_code=400, detail="Question is no longer open")
        text = form.get("text")
        file = form.get("file")
        if text is not None and not isinstance(text, str):
            raise HTTPException(status_code=400, detail="Send text or one file")
        if file is not None and not hasattr(file, "read"):
            raise HTTPException(status_code=400, detail="Send text or one file")
        text, data, mime_type = await parse_input(text, file)
        artisan = session.get(Artisan, artisan_id)
        if data is not None and (artisan.phone or artisan.email) and media_store is None:
            raise HTTPException(status_code=503, detail="Private media storage is unavailable")
        record_ai_usage(session, artisan, len(data) if data else 0)
        if extractor is None:
            raise extraction_error("configuration")
        try:
            context = revision_context(current)
            if question_field is not None:
                context["answering_question"] = next(q.model_dump() for q in
                    calculate(current).questions if q.field == question_field)
            instruction = await extractor.extract_revision(
                text=text, data=data, mime_type=mime_type, context=context
            )
            extracted, changes = apply_revision(
                current, instruction, clear_stated_total=False,
                answering_question=question_field,
            )
        except ProviderFailure as error:
            raise extraction_error(error.category) from None
        except ValidationError:
            raise extraction_error("bad_response") from None
        unclear_resolved = (question_field is not None and question_field.startswith("unclear.")
                            and len(extracted.unclear) < len(current.unclear))
        if question_field is not None and (extracted == current or
                (not unclear_resolved and question_field in
                 {q.field for q in calculate(extracted).questions})):
            raise HTTPException(status_code=422, detail="Answer did not resolve the question")
    else:
        raise HTTPException(status_code=415, detail="Use JSON or form data")
    result = calculate(extracted)
    if row.kind == "revision":
        base = session.get(QuoteVersion, row.base_version_id)
        if base is None:
            raise HTTPException(status_code=409, detail="Revision base is unavailable")
        changes = diff_drafts(ExtractedDraft.model_validate(base.payload), extracted)
    row.payload = extracted.model_dump(mode="json")
    row.total = result.total
    row.questions = [q.model_dump() for q in result.questions]
    row.changes = changes
    if content_type != "application/json":
        retain_source(session, artisan, row, data, mime_type, media_store)
    session.commit()
    return response_for(row)


def quote_view(session: Session, quote: Quote) -> dict:
    customer = session.get(Customer, quote.customer_id)
    versions = session.scalars(select(QuoteVersion).where(QuoteVersion.quote_id == quote.id).order_by(QuoteVersion.version_number)).all()
    current_fields = next((version.payload for version in versions
                           if version.id == quote.current_version_id), {})
    def fields_with_totals(version: QuoteVersion) -> dict:
        fields = version.payload.copy()
        calculated = calculate(ExtractedDraft.model_validate(fields))
        fields["items"] = [item.model_dump(mode="json") for item in calculated.items]
        return fields
    history = []
    previous = None
    for version in versions:
        changes = [] if previous is None else diff_drafts(
            ExtractedDraft.model_validate(previous.payload),
            ExtractedDraft.model_validate(version.payload),
        )
        history.append({"id": version.id, "number": version.version_number,
                        "total": version.total, "created_at": version.created_at.isoformat(),
                        "fields": fields_with_totals(version), "changes": changes})
        previous = version
    return {
        "id": quote.id, "number": quote.quote_number, "status": quote.status,
        "customer_name": current_fields.get("customer_name") or customer.name,
        "customer_address": current_fields.get("customer_address"),
        "project_title": current_fields.get("project_title"),
        "current_version_id": quote.current_version_id,
        "created_at": quote.created_at.isoformat(),
        "versions": history,
    }


@app.post("/quotes")
def confirm_quote(request: ConfirmRequest, session: Session = Depends(get_session),
                  artisan_id: str = Depends(get_current_artisan_id)) -> dict:
    draft = session.scalar(select(Draft).where(Draft.id == request.draft_id, Draft.artisan_id == artisan_id).with_for_update())
    if draft is None or draft.kind != "initial":
        raise HTTPException(status_code=404, detail="Draft not found")
    if draft.confirmed_at is not None:
        if draft.quote_id is None:
            raise HTTPException(status_code=409, detail="Confirmed quote link is unavailable")
        existing = owned_quote(session, draft.quote_id, artisan_id)
        if existing is None:
            raise HTTPException(status_code=409, detail="Confirmed quote is unavailable")
        return quote_view(session, existing)
    result = calculate(ExtractedDraft.model_validate(draft.payload))
    if not result.ready or result.total is None:
        raise HTTPException(status_code=409, detail="Answer draft questions first")
    number = next_quote_number(session, artisan_id)
    customer = Customer(artisan_id=artisan_id, name=result.customer_name,
                        address=result.customer_address)
    session.add(customer)
    session.flush()
    quote = Quote(artisan_id=artisan_id, customer_id=customer.id, quote_number=number)
    session.add(quote)
    session.flush()
    version = QuoteVersion(quote_id=quote.id, version_number=1, payload=draft.payload.copy(), total=result.total)
    session.add(version)
    session.flush()
    quote.current_version_id = version.id
    draft.quote_id = quote.id
    draft.confirmed_at = now()
    session.commit()
    return quote_view(session, quote)


@app.get("/quotes")
def list_quotes(session: Session = Depends(get_session), artisan_id: str = Depends(get_current_artisan_id)) -> list[dict]:
    quotes = session.scalars(select(Quote).where(Quote.artisan_id == artisan_id).order_by(Quote.created_at.desc())).all()
    return [quote_view(session, quote) for quote in quotes]


@app.get("/quotes/{quote_id}")
def get_quote(quote_id: str, session: Session = Depends(get_session),
              artisan_id: str = Depends(get_current_artisan_id)) -> dict:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    return quote_view(session, quote)


@app.patch("/quotes/{quote_id}/status")
def mark_quote_sent(quote_id: str, request: QuoteStatusRequest,
                    session: Session = Depends(get_session),
                    artisan_id: str = Depends(get_current_artisan_id)) -> dict:
    quote = session.scalar(select(Quote).where(Quote.id == quote_id, Quote.artisan_id == artisan_id).with_for_update())
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    quote.status = request.status
    session.commit()
    return quote_view(session, quote)


@app.post("/quotes/{quote_id}/reports")
def report_wrong_quote(quote_id: str, request: WrongQuoteReportRequest,
                       session: Session = Depends(get_session),
                       artisan_id: str = Depends(get_current_artisan_id)) -> dict:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    original, correction = request.input_text.strip(), request.correction.strip()
    if not request.agreed or not original or not correction or len(original) > 5000 or len(correction) > 5000:
        raise HTTPException(status_code=400, detail="Input, correction and agreement are required")
    report = WrongQuoteReport(quote_id=quote.id, artisan_id=artisan_id,
                              input_text=original, correction=correction, agreed_at=now())
    session.add(report)
    session.commit()
    return {"id": report.id}


def pdf_response(session: Session, quote: Quote, version: QuoteVersion, *,
                 kind: str, issued_at) -> Response:
    artisan = session.get(Artisan, quote.artisan_id)
    customer = session.get(Customer, quote.customer_id)
    try:
        content = make_pdf(
            artisan=artisan, customer=customer, quote=quote, version=version,
            kind=kind, issued_at=issued_at, logo_bytes=artisan.logo_bytes or load_logo(artisan.logo_url),
        )
    except ValueError:
        raise HTTPException(status_code=409, detail="Quote version cannot be printed") from None
    filename = f"{kind}-Q{quote.quote_number:04d}-V{version.version_number}.pdf"
    return Response(
        content=content, media_type="application/pdf",
        headers={"Content-Disposition": f'attachment; filename="{filename}"', "Cache-Control": "private, no-store"},
    )


@app.get("/quotes/{quote_id}/pdf")
def current_quote_pdf(quote_id: str, session: Session = Depends(get_session),
                      artisan_id: str = Depends(get_current_artisan_id)) -> Response:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    version = session.get(QuoteVersion, quote.current_version_id)
    return pdf_response(session, quote, version, kind="quotation", issued_at=version.created_at)


@app.get("/quotes/{quote_id}/versions/{version_id}/pdf")
def version_quote_pdf(quote_id: str, version_id: str, session: Session = Depends(get_session),
                      artisan_id: str = Depends(get_current_artisan_id)) -> Response:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    version = session.scalar(select(QuoteVersion).where(QuoteVersion.id == version_id,
                                                        QuoteVersion.quote_id == quote.id))
    if version is None:
        raise HTTPException(status_code=404, detail="Version not found")
    return pdf_response(session, quote, version, kind="quotation", issued_at=version.created_at)


@app.post("/quotes/{quote_id}/invoice")
def create_invoice(quote_id: str, session: Session = Depends(get_session),
                   artisan_id: str = Depends(get_current_artisan_id)) -> dict:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    version = session.get(QuoteVersion, quote.current_version_id)
    invoice = session.scalar(select(Invoice).where(Invoice.quote_version_id == version.id))
    if invoice is None:
        invoice = Invoice(quote_id=quote.id, quote_version_id=version.id)
        session.add(invoice)
        session.commit()
    return {"id": invoice.id, "quote_id": quote.id, "version_id": version.id,
            "number": f"INV-{quote.quote_number:04d}-V{version.version_number}",
            "pdf_url": f"/quotes/{quote.id}/invoices/{invoice.id}/pdf"}


@app.get("/quotes/{quote_id}/invoices/{invoice_id}/pdf")
def invoice_pdf(quote_id: str, invoice_id: str, session: Session = Depends(get_session),
                artisan_id: str = Depends(get_current_artisan_id)) -> Response:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    invoice = session.scalar(select(Invoice).where(Invoice.id == invoice_id, Invoice.quote_id == quote.id))
    if invoice is None:
        raise HTTPException(status_code=404, detail="Invoice not found")
    version = session.get(QuoteVersion, invoice.quote_version_id)
    return pdf_response(session, quote, version, kind="invoice", issued_at=invoice.created_at)


@app.post("/quotes/{quote_id}/revisions")
async def create_revision(quote_id: str, text: str | None = Form(default=None),
                          file: UploadFile | None = File(default=None),
                          extractor: RevisionExtractor | None = Depends(get_revision_extractor),
                          session: Session = Depends(get_session),
                          artisan_id: str = Depends(get_current_artisan_id),
                          media_store: MediaStore | None = Depends(get_optional_media_store)) -> dict:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    text, data, mime_type = await parse_input(text, file)
    artisan = session.get(Artisan, artisan_id)
    if data is not None and (artisan.phone or artisan.email) and media_store is None:
        raise HTTPException(status_code=503, detail="Private media storage is unavailable")
    record_ai_usage(session, artisan, len(data) if data else 0)
    if extractor is None:
        raise extraction_error("configuration")
    try:
        base = session.get(QuoteVersion, quote.current_version_id)
        base_draft = ExtractedDraft.model_validate(base.payload)
        instruction = await extractor.extract_revision(
            text=text, data=data, mime_type=mime_type, context=revision_context(base_draft)
        )
    except ProviderFailure as error:
        raise extraction_error(error.category) from None
    revised, _ = apply_revision(base_draft, instruction)
    changes = diff_drafts(base_draft, revised)
    row, _ = save_draft(session, artisan_id, revised, kind="revision", quote_id=quote.id,
                        base_version_id=base.id, changes=changes)
    retain_source(session, artisan, row, data, mime_type, media_store)
    session.commit()
    return response_for(row)


@app.get("/quotes/{quote_id}/sources")
def quote_sources(quote_id: str, session: Session = Depends(get_session),
                  artisan_id: str = Depends(get_current_artisan_id),
                  media_store: MediaStore = Depends(get_media_store)) -> list[dict]:
    quote = owned_quote(session, quote_id, artisan_id)
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    rows = session.scalars(select(SourceFile).join(Draft, SourceFile.draft_id == Draft.id).where(
        Draft.quote_id == quote_id
    ).order_by(SourceFile.created_at.desc())).all()
    return [source_view(row, media_store) for row in rows if source_is_active(row)]


@app.get("/sources/{source_id}")
def get_source(source_id: str, session: Session = Depends(get_session),
               artisan_id: str = Depends(get_current_artisan_id),
               media_store: MediaStore = Depends(get_media_store)) -> dict:
    row = owned_source(session, source_id, artisan_id)
    if row is None or not source_is_active(row):
        raise HTTPException(status_code=404, detail="Source not found")
    return source_view(row, media_store)


@app.delete("/sources/{source_id}", status_code=204)
def delete_source(source_id: str, session: Session = Depends(get_session),
                  artisan_id: str = Depends(get_current_artisan_id),
                  media_store: MediaStore = Depends(get_media_store)) -> None:
    row = owned_source(session, source_id, artisan_id)
    if row is None:
        raise HTTPException(status_code=404, detail="Source not found")
    media_store.delete(row.file_url)
    session.delete(row)
    session.commit()


@app.post("/quotes/{quote_id}/revisions/{draft_id}/confirm")
def confirm_revision(quote_id: str, draft_id: str, session: Session = Depends(get_session),
                     artisan_id: str = Depends(get_current_artisan_id)) -> dict:
    quote = session.scalar(select(Quote).where(Quote.id == quote_id, Quote.artisan_id == artisan_id).with_for_update())
    if quote is None:
        raise HTTPException(status_code=404, detail="Quote not found")
    draft = session.scalar(select(Draft).where(Draft.id == draft_id, Draft.artisan_id == artisan_id,
                                               Draft.quote_id == quote_id, Draft.kind == "revision").with_for_update())
    if draft is None:
        raise HTTPException(status_code=404, detail="Draft not found")
    if draft.confirmed_at is not None or draft.base_version_id != quote.current_version_id:
        raise HTTPException(status_code=409, detail="Revision is no longer current")
    result = calculate(ExtractedDraft.model_validate(draft.payload))
    if not result.ready or result.total is None or not draft.changes:
        raise HTTPException(status_code=409, detail="Answer revision questions first")
    number = session.scalar(select(func.max(QuoteVersion.version_number)).where(QuoteVersion.quote_id == quote.id)) + 1
    version = QuoteVersion(quote_id=quote.id, version_number=number, payload=draft.payload.copy(), total=result.total)
    session.add(version)
    session.flush()
    quote.current_version_id = version.id
    quote.status = "ready"
    customer = session.get(Customer, quote.customer_id)
    customer.name = result.customer_name
    customer.address = result.customer_address
    draft.confirmed_at = now()
    session.commit()
    return quote_view(session, quote)
