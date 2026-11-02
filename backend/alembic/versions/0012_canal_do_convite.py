"""Canal de entrega do convite no histórico dos espaços (F6.2 / E2).

Só acrescenta a coluna `exhibitor_space_events.delivery` (`manual` ou
`email`), nula nos eventos que não são de convite e nos já existentes. O
`downgrade` remove só essa coluna.

Revision ID: 0012_canal_do_convite
Revises: 0011_historico_espacos
Create Date: 2026-11-02
"""

import sqlalchemy as sa
from alembic import op

revision = "0012_canal_do_convite"
down_revision = "0011_historico_espacos"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("exhibitor_space_events") as batch:
        batch.add_column(
            sa.Column(
                "delivery",
                sa.Enum(
                    "manual", "email", name="deliverychannel",
                    native_enum=False, length=20,
                ),
                nullable=True,
            )
        )


def downgrade() -> None:
    with op.batch_alter_table("exhibitor_space_events") as batch:
        batch.drop_column("delivery")
