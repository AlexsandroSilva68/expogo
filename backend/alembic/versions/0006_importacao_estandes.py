"""Importações por planilha também de estandes.

A tabela `exhibitor_imports` vira `spreadsheet_imports` e ganha `kind`
(expositores ou estandes). As importações já existentes são de expositores.

Revision ID: 0006_importacao_estandes
Revises: 0005_importacoes
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0006_importacao_estandes"
down_revision = "0005_importacoes"
branch_labels = None
depends_on = None

_KIND = sa.Enum(
    "expositores", "estandes", name="importkind", native_enum=False, length=20
)


def upgrade() -> None:
    op.drop_index("ix_exhibitor_imports_revision_id", "exhibitor_imports")
    op.rename_table("exhibitor_imports", "spreadsheet_imports")
    with op.batch_alter_table("spreadsheet_imports") as batch:
        batch.add_column(
            sa.Column(
                "kind", _KIND, nullable=False, server_default="expositores"
            )
        )
    op.create_index(
        "ix_spreadsheet_imports_revision_id", "spreadsheet_imports", ["revision_id"]
    )


def downgrade() -> None:
    # As importações de estandes não cabem na tabela antiga.
    op.execute("DELETE FROM spreadsheet_imports WHERE kind = 'estandes'")
    op.drop_index("ix_spreadsheet_imports_revision_id", "spreadsheet_imports")
    with op.batch_alter_table("spreadsheet_imports") as batch:
        batch.drop_column("kind")
    op.rename_table("spreadsheet_imports", "exhibitor_imports")
    op.create_index(
        "ix_exhibitor_imports_revision_id", "exhibitor_imports", ["revision_id"]
    )
