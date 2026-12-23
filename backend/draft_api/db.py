import os
from collections.abc import Iterator
from functools import lru_cache
from pathlib import Path

from dotenv import load_dotenv
from sqlalchemy import create_engine
from sqlalchemy.orm import DeclarativeBase, Session
from sqlalchemy.pool import NullPool


class Base(DeclarativeBase):
    pass


@lru_cache
def engine():
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    url = os.getenv("DATABASE_URL")
    if not url:
        raise RuntimeError("DATABASE_URL is required")
    # Neon already pools connections at the -pooler endpoint.
    options = {"poolclass": NullPool} if "-pooler." in url else {}
    return create_engine(url, pool_pre_ping=True, **options)


def get_session() -> Iterator[Session]:
    with Session(engine()) as session:
        yield session
