"""Publicações salvas pelas contas do app.

- `publication_saves`: (publicação, conta) e o momento. Só a própria conta
  vê; nada é contado em indicadores.

Revision ID: 0022_publicacoes_salvas
Revises: 0021_reacoes
Create Date: 2026-11-16
"""

import sqlalchemy as sa
from alembic import op

revision = "0022_publicacoes_salvas"
down_revision = "0021_reacoes"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "publication_saves",
        sa.Column("publication_id", sa.Integer(), sa.ForeignKey("publications.id"),
                  primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("app_users.id"),
                  primary_key=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_publication_saves_created_at", "publication_saves", ["created_at"])


def downgrade() -> None:
    op.drop_index("ix_publication_saves_created_at", table_name="publication_saves")
    op.drop_table("publication_saves")
