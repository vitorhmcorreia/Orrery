"""add repo is fork and is private

Revision ID: 4e8b1c6d2f70
Revises: 9c4f2b7e1d35
Create Date: 2026-12-28 13:24:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "4e8b1c6d2f70"
down_revision: str | Sequence[str] | None = "9c4f2b7e1d35"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # The next check of the account fills in the real values.
    for name in ("is_fork", "is_private"):
        op.add_column(
            "repos", sa.Column(name, sa.Boolean(), server_default=sa.text("false"), nullable=False)
        )


def downgrade() -> None:
    op.drop_column("repos", "is_private")
    op.drop_column("repos", "is_fork")
