import os

import pytest
from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from draft_api.db import Base
import draft_api.tables  # noqa: F401


@pytest.fixture(autouse=True)
def local_delivery_config(monkeypatch):
    monkeypatch.setenv("APP_ENV", "development")


@pytest.fixture
def test_session_factory():
    """Use a rollback-isolated real PostgreSQL connection when requested."""
    url = os.getenv("TEST_DATABASE_URL")
    if url:
        database = create_engine(url)
        connection = database.connect()
        transaction = connection.begin()

        def session_factory():
            with Session(bind=connection, join_transaction_mode="create_savepoint") as session:
                yield session
    else:
        database = create_engine("sqlite://", connect_args={"check_same_thread": False},
                                 poolclass=StaticPool)
        Base.metadata.create_all(database)
        connection = None
        transaction = None

        def session_factory():
            with Session(database) as session:
                yield session

    yield session_factory
    if transaction is not None:
        transaction.rollback()
        connection.close()
    database.dispose()
