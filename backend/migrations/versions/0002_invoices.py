"""Store invoices tied to immutable quote versions.

Revision ID: 0002_invoices
Revises: 0001_initial
"""
from alembic import op
import sqlalchemy as sa


revision = "0002_invoices"
down_revision = "0001_initial"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "invoices",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("quote_id", sa.String(36), sa.ForeignKey("quotes.id"), nullable=False),
        sa.Column("quote_version_id", sa.String(36), sa.ForeignKey("quote_versions.id"), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("quote_version_id"),
    )
    op.create_index("ix_invoices_quote_id", "invoices", ["quote_id"])


def downgrade() -> None:
    op.drop_index("ix_invoices_quote_id", "invoices")
    op.drop_table("invoices")
