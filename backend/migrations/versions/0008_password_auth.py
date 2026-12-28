"""Password sign-in and single-use email reset links.

Revision ID: 0008_password_auth
Revises: 0007_media_and_limits
"""
from alembic import op
import sqlalchemy as sa

revision = "0008_password_auth"
down_revision = "0007_media_and_limits"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("artisans", sa.Column("password_hash", sa.String(255)))
    op.create_table("password_login_failures",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("email_hash", sa.String(64), nullable=False),
        sa.Column("ip_hash", sa.String(64), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False))
    op.create_index("ix_password_login_failures_email_hash", "password_login_failures", ["email_hash"])
    op.create_index("ix_password_login_failures_ip_hash", "password_login_failures", ["ip_hash"])
    op.create_table("password_resets",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id")),
        sa.Column("email_hash", sa.String(64), nullable=False),
        sa.Column("ip_hash", sa.String(64), nullable=False),
        sa.Column("token_hash", sa.String(64), nullable=False, unique=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("consumed_at", sa.DateTime(timezone=True)))
    op.create_index("ix_password_resets_artisan_id", "password_resets", ["artisan_id"])
    op.create_index("ix_password_resets_email_hash", "password_resets", ["email_hash"])
    op.create_index("ix_password_resets_ip_hash", "password_resets", ["ip_hash"])


def downgrade() -> None:
    op.drop_table("password_resets")
    op.drop_table("password_login_failures")
    op.drop_column("artisans", "password_hash")
