"""Store consented wrong-quote reports.

Revision ID: 0003_wrong_quote_reports
Revises: 0002_invoices
"""
from alembic import op
import sqlalchemy as sa


revision = "0003_wrong_quote_reports"
down_revision = "0002_invoices"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table("wrong_quote_reports",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("quote_id", sa.String(36), sa.ForeignKey("quotes.id"), nullable=False),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id"), nullable=False),
        sa.Column("input_text", sa.String(5000), nullable=False),
        sa.Column("correction", sa.String(5000), nullable=False),
        sa.Column("agreed_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_wrong_quote_reports_quote_id", "wrong_quote_reports", ["quote_id"])
    op.create_index("ix_wrong_quote_reports_artisan_id", "wrong_quote_reports", ["artisan_id"])


def downgrade() -> None:
    op.drop_index("ix_wrong_quote_reports_artisan_id", table_name="wrong_quote_reports")
    op.drop_index("ix_wrong_quote_reports_quote_id", table_name="wrong_quote_reports")
    op.drop_table("wrong_quote_reports")
