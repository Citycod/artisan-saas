"""Initial draft and quote tables, defined independently of current ORM models.

Revision ID: 0001_initial
Revises:
"""
from alembic import op
import sqlalchemy as sa


revision = "0001_initial"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table("artisans",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("phone", sa.String(32), unique=True),
        sa.Column("business_name", sa.String(200)),
        sa.Column("trade", sa.String(100)),
        sa.Column("logo_url", sa.String(500)),
        sa.Column("next_quote_number", sa.Integer(), nullable=False),
    )
    op.create_table("customers",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id"), nullable=False),
        sa.Column("name", sa.String(200), nullable=False),
        sa.Column("phone", sa.String(32)),
    )
    op.create_index("ix_customers_artisan_id", "customers", ["artisan_id"])
    op.create_table("quotes",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id"), nullable=False),
        sa.Column("customer_id", sa.String(36), sa.ForeignKey("customers.id"), nullable=False),
        sa.Column("quote_number", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(20), nullable=False),
        sa.Column("current_version_id", sa.String(36)),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("artisan_id", "quote_number"),
    )
    op.create_index("ix_quotes_artisan_id", "quotes", ["artisan_id"])
    op.create_table("quote_versions",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("quote_id", sa.String(36), sa.ForeignKey("quotes.id"), nullable=False),
        sa.Column("version_number", sa.Integer(), nullable=False),
        sa.Column("payload", sa.JSON(), nullable=False),
        sa.Column("total", sa.BigInteger(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("quote_id", "version_number"),
    )
    op.create_index("ix_quote_versions_quote_id", "quote_versions", ["quote_id"])
    op.create_table("drafts",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("artisan_id", sa.String(36), sa.ForeignKey("artisans.id"), nullable=False),
        sa.Column("payload", sa.JSON(), nullable=False),
        sa.Column("total", sa.BigInteger()),
        sa.Column("questions", sa.JSON(), nullable=False),
        sa.Column("kind", sa.String(20), nullable=False),
        sa.Column("quote_id", sa.String(36), sa.ForeignKey("quotes.id")),
        sa.Column("base_version_id", sa.String(36), sa.ForeignKey("quote_versions.id")),
        sa.Column("changes", sa.JSON()),
        sa.Column("confirmed_at", sa.DateTime(timezone=True)),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_drafts_artisan_id", "drafts", ["artisan_id"])
    op.create_table("source_files",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("draft_id", sa.String(36), sa.ForeignKey("drafts.id"), nullable=False),
        sa.Column("type", sa.String(100), nullable=False),
        sa.Column("file_url", sa.String(500)),
        sa.Column("transcript", sa.String()),
    )
    op.create_index("ix_source_files_draft_id", "source_files", ["draft_id"])


def downgrade() -> None:
    op.drop_index("ix_source_files_draft_id", table_name="source_files")
    op.drop_table("source_files")
    op.drop_index("ix_drafts_artisan_id", table_name="drafts")
    op.drop_table("drafts")
    op.drop_index("ix_quote_versions_quote_id", table_name="quote_versions")
    op.drop_table("quote_versions")
    op.drop_index("ix_quotes_artisan_id", table_name="quotes")
    op.drop_table("quotes")
    op.drop_index("ix_customers_artisan_id", table_name="customers")
    op.drop_table("customers")
    op.drop_table("artisans")
