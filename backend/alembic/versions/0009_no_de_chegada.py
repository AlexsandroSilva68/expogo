"""Nó de chegada dos estandes (referência a um nó da cópia do grafo) e
a marca de revisão, quando o estande muda de lugar depois da escolha.

Revision ID: 0009_no_de_chegada
Revises: 0008_grafo_alinhamento
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0009_no_de_chegada"
down_revision = "0008_grafo_alinhamento"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("stands") as batch:
        batch.add_column(sa.Column("arrival_node_id", sa.String(120), nullable=True))
        batch.add_column(
            sa.Column(
                "arrival_needs_review",
                sa.Boolean(),
                nullable=False,
                server_default=sa.false(),
            )
        )


def downgrade() -> None:
    with op.batch_alter_table("stands") as batch:
        batch.drop_column("arrival_needs_review")
        batch.drop_column("arrival_node_id")
