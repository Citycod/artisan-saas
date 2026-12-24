"""Daily Render cron entrypoint for expired private source files."""
from sqlalchemy import select
from sqlalchemy.orm import Session

from .db import engine
from .private_media import MediaStore
from .tables import SourceFile, now


def purge_expired(session: Session, store: MediaStore, *, batch_size: int = 100) -> int:
    rows = session.scalars(select(SourceFile).where(
        SourceFile.delete_after.is_not(None), SourceFile.delete_after <= now()
    ).order_by(SourceFile.delete_after).limit(batch_size)).all()
    for row in rows:
        if row.file_url:
            store.delete(row.file_url)
        session.delete(row)
    session.commit()
    return len(rows)


def main() -> None:
    store = MediaStore()
    with Session(engine()) as session:
        while purge_expired(session, store):
            pass


if __name__ == "__main__":
    main()
