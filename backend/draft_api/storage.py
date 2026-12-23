from sqlalchemy import select, update
from sqlalchemy.orm import Session

from .calculator import calculate
from .models import DraftResponse, ExtractedDraft
from .tables import Artisan, Draft, Quote


DEV_ARTISAN_ID = "00000000-0000-0000-0000-000000000001"


def get_current_artisan_id() -> str:
    """One local artisan until Step 6 replaces this dependency with sign-in."""
    return DEV_ARTISAN_ID


def ensure_artisan(session: Session, artisan_id: str) -> None:
    if session.get(Artisan, artisan_id) is None:
        session.add(Artisan(id=artisan_id))
        session.flush()


def save_draft(session: Session, artisan_id: str, extracted: ExtractedDraft, *,
               kind: str = "initial", quote_id: str | None = None,
               base_version_id: str | None = None, changes: list | None = None) -> tuple[Draft, DraftResponse]:
    result = calculate(extracted)
    row = Draft(
        artisan_id=artisan_id,
        payload=extracted.model_dump(mode="json"),
        total=result.total,
        questions=[q.model_dump() for q in result.questions],
        kind=kind,
        quote_id=quote_id,
        base_version_id=base_version_id,
        changes=changes,
    )
    session.add(row)
    session.flush()
    return row, result


def response_for(row: Draft) -> dict:
    extracted = ExtractedDraft.model_validate(row.payload)
    result = calculate(extracted)
    return {"id": row.id, "kind": row.kind, "status": "draft", "changes": row.changes or [],
            **result.model_dump(mode="json")}


def next_quote_number(session: Session, artisan_id: str) -> int:
    # PostgreSQL serializes concurrent updates to this artisan row.
    return session.execute(
        update(Artisan)
        .where(Artisan.id == artisan_id)
        .values(next_quote_number=Artisan.next_quote_number + 1)
        .returning(Artisan.next_quote_number)
    ).scalar_one()


def owned_quote(session: Session, quote_id: str, artisan_id: str) -> Quote | None:
    return session.scalar(select(Quote).where(Quote.id == quote_id, Quote.artisan_id == artisan_id))
