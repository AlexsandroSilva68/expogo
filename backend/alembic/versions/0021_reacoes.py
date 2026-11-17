"""Reações nas publicações do feed.

- `publication_likes.kind`: o tipo da reação (`curtir`, `amei`,
  `quero_ver`, `parabens`, `uau`). As curtidas existentes ficam como
  `curtir` (valor padrão do servidor). Continua uma reação por conta e
  publicação (a chave primária não muda).

Revision ID: 0021_reacoes
Revises: 0020_contato_do_espaco
Create Date: 2026-11-16
"""

import sqlalchemy as sa
from alembic import op

revision = "0021_reacoes"
down_revision = "0020_contato_do_espaco"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("publication_likes") as batch:
        batch.add_column(sa.Column("kind", sa.String(20), nullable=False,
                                   server_default="curtir"))


def downgrade() -> None:
    with op.batch_alter_table("publication_likes") as batch:
        batch.drop_column("kind")
