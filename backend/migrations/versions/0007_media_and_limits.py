"""Private source retention and AI cost limits.

Revision ID: 0007_media_and_limits
Revises: 0006_email_signin
"""
from alembic import op
import sqlalchemy as sa

revision = "0007_media_and_limits"
down_revision = "0006_email_signin"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("artisans", sa.Column("media_retention_days", sa.Integer(), server_default="30"))
    op.add_column("artisans", sa.Column("media_consent_at", sa.DateTime(timezone=True)))
    op.add_column("source_files", sa.Column("created_at", sa.DateTime(timezone=True),
                                           server_default=sa.func.now(), nullable=False))
    op.add_column("source_files", sa.Column("delete_after", sa.DateTime(timezone=True)))
    op.create_table("usage_events",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id"), nullable=False),
        sa.Column("kind", sa.String(20), nullable=False),
        sa.Column("bytes", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_usage_events_artisan_id", "usage_events", ["artisan_id"])


def downgrade() -> None:
    op.drop_index("ix_usage_events_artisan_id", table_name="usage_events")
    op.drop_table("usage_events")
    op.drop_column("source_files", "delete_after")
    op.drop_column("source_files", "created_at")
    op.drop_column("artisans", "media_consent_at")
    op.drop_column("artisans", "media_retention_days")
