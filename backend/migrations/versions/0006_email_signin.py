"""Email sign-in challenges without requiring an existing artisan.

Revision ID: 0006_email_signin
Revises: 0005_auth_hardening
"""
from alembic import op
import sqlalchemy as sa

revision = "0006_email_signin"
down_revision = "0005_auth_hardening"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table("email_login_challenges",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("email", sa.String(254), nullable=False),
        sa.Column("ip_hash", sa.String(64), nullable=False),
        sa.Column("code_hash", sa.String(64), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("consumed_at", sa.DateTime(timezone=True)),
    )
    op.create_index("ix_email_login_challenges_email", "email_login_challenges", ["email"])
    op.create_index("ix_email_login_challenges_ip_hash", "email_login_challenges", ["ip_hash"])


def downgrade() -> None:
    op.drop_index("ix_email_login_challenges_ip_hash", table_name="email_login_challenges")
    op.drop_index("ix_email_login_challenges_email", table_name="email_login_challenges")
    op.drop_table("email_login_challenges")
