"""Phone challenges and revocable sessions.

Revision ID: 0004_auth
Revises: 0003_wrong_quote_reports
"""
from alembic import op
import sqlalchemy as sa

revision = "0004_auth"
down_revision = "0003_wrong_quote_reports"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("artisans", sa.Column("logo_bytes", sa.LargeBinary()))
    op.create_table("otp_challenges",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("phone", sa.String(32), nullable=False),
        sa.Column("ip_hash", sa.String(64), nullable=False),
        sa.Column("code_hash", sa.String(64), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("consumed_at", sa.DateTime(timezone=True)),
    )
    op.create_index("ix_otp_challenges_phone", "otp_challenges", ["phone"])
    op.create_index("ix_otp_challenges_ip_hash", "otp_challenges", ["ip_hash"])
    op.create_table("auth_sessions",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id"), nullable=False),
        sa.Column("token_hash", sa.String(64), unique=True, nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("revoked_at", sa.DateTime(timezone=True)),
    )
    op.create_index("ix_auth_sessions_artisan_id", "auth_sessions", ["artisan_id"])


def downgrade() -> None:
    op.drop_column("artisans", "logo_bytes")
    op.drop_index("ix_auth_sessions_artisan_id", table_name="auth_sessions")
    op.drop_table("auth_sessions")
    op.drop_index("ix_otp_challenges_ip_hash", table_name="otp_challenges")
    op.drop_index("ix_otp_challenges_phone", table_name="otp_challenges")
    op.drop_table("otp_challenges")
