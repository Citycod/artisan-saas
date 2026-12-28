"""Store the optional customer address; project and item details remain versioned in payload JSON.

Revision ID: 0009_customer_address
Revises: 0008_password_auth
"""
from alembic import op
import sqlalchemy as sa

revision = "0009_customer_address"
down_revision = "0008_password_auth"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("customers", sa.Column("address", sa.String(500)))


def downgrade() -> None:
    op.drop_column("customers", "address")
