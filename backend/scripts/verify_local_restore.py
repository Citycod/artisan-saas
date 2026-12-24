"""Verify migrations, tests and dump/restore in disposable local PostgreSQL databases.

Run from backend/ with Docker compose db started. Only databases and a role with
fresh random names created by this process are removed.
"""
import os
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest
from alembic import command
from alembic.config import Config
from dotenv import dotenv_values
from sqlalchemy import create_engine
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session

from draft_api.tables import Artisan


def main() -> None:
    container = subprocess.run(
        ["docker", "compose", "ps", "-q", "db"], check=True,
        capture_output=True, text=True,
    ).stdout.strip()
    if not container:
        raise RuntimeError("Start the local database with docker compose up -d db")

    suffix = secrets.token_hex(4)
    source = f"aq_verify_{suffix}"
    restored = f"aq_restore_{suffix}"
    role = f"aq_role_{suffix}"
    dump = f"/tmp/aq_verify_{suffix}.dump"
    password = secrets.token_urlsafe(24)
    created_role = created_source = created_restore = False

    def docker(*args: str, input_text: str | None = None) -> str:
        return subprocess.run(
            ["docker", "exec", "-i", container, *args], input=input_text,
            check=True, capture_output=True, text=True,
        ).stdout.strip()

    def sql(statement: str) -> str:
        return docker("psql", "-U", "artisan", "-d", "postgres",
                      "-v", "ON_ERROR_STOP=1", "-At", input_text=statement)

    try:
        sql(f"CREATE ROLE {role} LOGIN PASSWORD '{password}';")
        created_role = True
        sql(f"CREATE DATABASE {source} OWNER {role};")
        created_source = True
        base = make_url(dotenv_values(Path(__file__).parents[1] / ".env")["LOCAL_DATABASE_URL"])
        url = base.set(username=role, password=password, database=source).render_as_string(hide_password=False)
        os.environ["MIGRATION_DATABASE_URL"] = url
        os.environ["TEST_DATABASE_URL"] = url
        command.upgrade(Config("alembic.ini"), "head")
        print("Fresh PostgreSQL migration: 0007_media_and_limits")
        with tempfile.TemporaryDirectory(
            prefix="aq_pytest_", dir=Path(__file__).parents[1]
        ) as test_dir:
            if pytest.main([
                "-q", "--tb=short", "-p", "no:cacheprovider",
                "--basetemp", test_dir,
            ]) != 0:
                raise RuntimeError("PostgreSQL tests failed")

        engine = create_engine(url)
        with Session(engine) as session:
            session.add(Artisan(email="restore-test@example.invalid",
                                business_name="Restore Test", trade="Test"))
            session.commit()
        engine.dispose()

        docker("pg_dump", "-U", "artisan", "-d", source, "-Fc", "-f", dump)
        sql(f"CREATE DATABASE {restored} OWNER {role};")
        created_restore = True
        docker("pg_restore", "-U", "artisan", "-d", restored,
               "--no-owner", "--no-acl", dump)
        query = ("SELECT (SELECT version_num FROM alembic_version), "
                 "(SELECT count(*) FROM pg_tables WHERE schemaname='public'), "
                 "(SELECT count(*) FROM artisans)")
        source_state = docker("psql", "-U", "artisan", "-d", source, "-At", "-c", query)
        restored_state = docker("psql", "-U", "artisan", "-d", restored, "-At", "-c", query)
        print("Source state:", source_state)
        print("Restored state:", restored_state)
        if source_state != restored_state or not source_state.startswith("0007_media_and_limits|"):
            raise RuntimeError("Restored database differs from source")
    finally:
        if created_restore:
            sql(f"DROP DATABASE {restored} WITH (FORCE);")
        if created_source:
            sql(f"DROP DATABASE {source} WITH (FORCE);")
        if created_role:
            sql(f"DROP ROLE {role};")
        subprocess.run(["docker", "exec", container, "rm", "-f", dump],
                       capture_output=True, check=False)


if __name__ == "__main__":
    main()
