"""link users to patients and providers"""

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision = "9f30e3ca9ae6"   # Alembic fills this in
down_revision = "999bcfc9fbb8"     # last migration (add_users_table)
branch_labels = None
depends_on = None

def upgrade() -> None:
    op.add_column("users", sa.Column("patient_id", sa.Integer, sa.ForeignKey("patients.id"), nullable=True))
    op.add_column("users", sa.Column("provider_id", sa.Integer, sa.ForeignKey("providers.id"), nullable=True))

def downgrade() -> None:
    op.drop_column("users", "patient_id")
    op.drop_column("users", "provider_id")

