"""merge heads 3f2a1c7d8e9b+9f30e3ca9ae6

Revision ID: 4a8538ba137b
Revises: 3f2a1c7d8e9b, 9f30e3ca9ae6
Create Date: 2026-06-06 16:57:31.160694

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '4a8538ba137b'
down_revision: Union[str, Sequence[str], None] = ('3f2a1c7d8e9b', '9f30e3ca9ae6')
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    pass


def downgrade() -> None:
    """Downgrade schema."""
    pass
