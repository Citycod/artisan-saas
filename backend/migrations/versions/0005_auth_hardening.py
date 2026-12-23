"""Rotating sessions, optional verified email, bank profile and SMS budget.

Revision ID: 0005_auth_hardening
Revises: 0004_auth
"""
from alembic import op
import sqlalchemy as sa

revision = "0005_auth_hardening"
down_revision = "0004_auth"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for name, kind in (
        ("email", sa.String(254)), ("email_verified_at", sa.DateTime(timezone=True)),
        ("bank_name", sa.String(100)), ("account_name", sa.String(200)),
        ("account_number", sa.String(20)),
    ):
        op.add_column("artisans", sa.Column(name, kind))
    op.create_index("uq_artisans_email", "artisans", ["email"], unique=True)
    op.add_column("auth_sessions", sa.Column("refresh_token_hash", sa.String(64)))
    op.add_column("auth_sessions", sa.Column("refresh_expires_at", sa.DateTime(timezone=True)))
    op.create_index("uq_auth_sessions_refresh_token_hash", "auth_sessions", ["refresh_token_hash"], unique=True)
    op.execute("UPDATE auth_sessions SET revoked_at = CURRENT_TIMESTAMP WHERE refresh_token_hash IS NULL AND revoked_at IS NULL")
    op.create_table("email_challenges",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id"), nullable=False),
        sa.Column("email", sa.String(254), nullable=False),
        sa.Column("ip_hash", sa.String(64), nullable=False),
        sa.Column("code_hash", sa.String(64), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("consumed_at", sa.DateTime(timezone=True)),
    )
    op.create_index("ix_email_challenges_email", "email_challenges", ["email"])
    op.create_index("ix_email_challenges_ip_hash", "email_challenges", ["ip_hash"])
    op.create_index("ix_email_challenges_artisan_id", "email_challenges", ["artisan_id"])
    op.create_table("sms_spend",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("cost_kobo", sa.Integer(), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("sms_spend")
    op.drop_index("ix_email_challenges_artisan_id", table_name="email_challenges")
    op.drop_index("ix_email_challenges_ip_hash", table_name="email_challenges")
    op.drop_index("ix_email_challenges_email", table_name="email_challenges")
    op.drop_table("email_challenges")
    op.drop_index("uq_auth_sessions_refresh_token_hash", table_name="auth_sessions")
    op.drop_column("auth_sessions", "refresh_expires_at")
    op.drop_column("auth_sessions", "refresh_token_hash")
    op.drop_index("uq_artisans_email", table_name="artisans")
    for name in ("account_number", "account_name", "bank_name", "email_verified_at", "email"):
        op.drop_column("artisans", name)
