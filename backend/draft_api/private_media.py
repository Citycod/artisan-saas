"""Private source storage, ownership, retention and cost controls."""
import os
from datetime import timedelta, timezone
from uuid import uuid4

import boto3
from botocore.config import Config
from fastapi import HTTPException
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .tables import Artisan, Draft, SourceFile, UsageEvent, now


BUCKET = "artisan-private-media"
MIME_SUFFIX = {
    "image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp",
    "audio/ogg": ".ogg", "audio/opus": ".opus", "audio/m4a": ".m4a",
    "audio/mp3": ".mp3", "audio/wav": ".wav", "audio/aac": ".aac",
}


class MediaStore:
    def __init__(self):
        endpoint = os.getenv("AWS_ENDPOINT_URL_S3", "")
        if not endpoint.startswith("https://") or not os.getenv("AWS_ACCESS_KEY_ID") or not os.getenv("AWS_SECRET_ACCESS_KEY"):
            raise HTTPException(status_code=503, detail="Private media storage is unavailable")
        self.bucket = os.getenv("AWS_S3_BUCKET", BUCKET)
        self.client = boto3.client("s3", endpoint_url=endpoint,
                                   region_name=os.getenv("AWS_REGION", "us-east-2"),
                                   config=Config(s3={"addressing_style": "path"}))

    def put(self, key: str, data: bytes, mime_type: str) -> None:
        try:
            self.client.put_object(Bucket=self.bucket, Key=key, Body=data,
                                   ContentType=mime_type)
        except Exception:
            raise HTTPException(status_code=503, detail="Private media storage is unavailable") from None

    def signed_url(self, key: str) -> str:
        try:
            return self.client.generate_presigned_url("get_object",
                Params={"Bucket": self.bucket, "Key": key}, ExpiresIn=300)
        except Exception:
            raise HTTPException(status_code=503, detail="Private media storage is unavailable") from None

    def delete(self, key: str) -> None:
        self.client.delete_object(Bucket=self.bucket, Key=key)


def get_media_store() -> MediaStore:
    return MediaStore()


def get_optional_media_store() -> MediaStore | None:
    if not os.getenv("AWS_ENDPOINT_URL_S3"):
        return None
    return MediaStore()


def require_consent(artisan: Artisan) -> None:
    if (artisan.phone or artisan.email) and artisan.media_consent_at is None:
        raise HTTPException(status_code=403, detail="Agree to data processing before making a quote")


def record_ai_usage(session: Session, artisan: Artisan, upload_bytes: int) -> None:
    """Commit a usage event before an external AI call; failures still incur cost."""
    if not (artisan.phone or artisan.email):  # Legacy fixture artisan cannot be reached with a real token.
        return
    require_consent(artisan)
    # Lock the artisan row, so parallel requests cannot bypass the daily limit.
    session.scalar(select(Artisan).where(Artisan.id == artisan.id).with_for_update())
    day_start = now().replace(hour=0, minute=0, second=0, microsecond=0)
    count, total_bytes = session.execute(select(func.count(), func.coalesce(func.sum(UsageEvent.bytes), 0)).where(
        UsageEvent.artisan_id == artisan.id, UsageEvent.created_at >= day_start,
        UsageEvent.kind == "ai"
    )).one()
    max_calls = int(os.getenv("MAX_AI_CALLS_PER_DAY", "40"))
    max_bytes = int(os.getenv("MAX_UPLOAD_BYTES_PER_DAY", str(150 * 1024 * 1024)))
    if count >= max_calls or total_bytes + upload_bytes > max_bytes:
        raise HTTPException(status_code=429, detail="Daily processing limit reached; try tomorrow")
    session.add(UsageEvent(artisan_id=artisan.id, kind="ai", bytes=upload_bytes,
                           created_at=now()))
    session.commit()


def retain_source(session: Session, artisan: Artisan, draft: Draft,
                  data: bytes | None, mime_type: str | None, store: MediaStore | None) -> None:
    if data is None or mime_type is None or not (artisan.phone or artisan.email):
        return
    if store is None:
        raise HTTPException(status_code=503, detail="Private media storage is unavailable")
    key = f"sources/{artisan.id}/{uuid4().hex}{MIME_SUFFIX[mime_type]}"
    store.put(key, data, mime_type)
    delete_after = (now() + timedelta(days=artisan.media_retention_days)
                    if artisan.media_retention_days is not None else None)
    session.add(SourceFile(draft_id=draft.id, type=mime_type, file_url=key,
                           transcript=None, created_at=now(), delete_after=delete_after))


def owned_source(session: Session, source_id: str, artisan_id: str) -> SourceFile | None:
    return session.scalar(select(SourceFile).join(Draft, SourceFile.draft_id == Draft.id).where(
        SourceFile.id == source_id, Draft.artisan_id == artisan_id
    ))


def source_view(row: SourceFile, store: MediaStore) -> dict:
    return {"id": row.id, "type": row.type,
            "created_at": row.created_at.isoformat(),
            "delete_after": row.delete_after.isoformat() if row.delete_after else None,
            "url": store.signed_url(row.file_url), "url_expires_in": 300}


def source_is_active(row: SourceFile) -> bool:
    return (row.delete_after is None or
            row.delete_after.replace(tzinfo=timezone.utc) > now())
