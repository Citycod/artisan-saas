import os
from pathlib import Path

from alembic import context
from dotenv import load_dotenv
from sqlalchemy import create_engine
from sqlalchemy.pool import NullPool

from draft_api.db import Base
import draft_api.tables  # noqa: F401


config = context.config
target_metadata = Base.metadata
load_dotenv(Path(__file__).resolve().parents[1] / ".env")
url = os.getenv("MIGRATION_DATABASE_URL") or os.getenv("DATABASE_URL")
if not url:
    raise RuntimeError("DATABASE_URL is required")


def run_migrations_offline() -> None:
    context.configure(url=url, target_metadata=target_metadata, literal_binds=True)
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    with create_engine(url, poolclass=NullPool, pool_pre_ping=True).connect() as connection:
        context.configure(connection=connection, target_metadata=target_metadata)
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
