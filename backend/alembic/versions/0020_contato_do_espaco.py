"""E-mail de contato do expositor no espaço de acesso.

- `exhibitor_spaces.contact_email`: o e-mail para onde vai o convite de
  acesso principal, informado pelo administrador (manualmente ou pela
  planilha de contatos). Nulo nos espaços existentes: nenhum e-mail é
  inventado.

Nenhum dado existente é alterado.

Revision ID: 0020_contato_do_espaco
Revises: 0019_acesso_expositores
Create Date: 2026-11-16
"""

import sqlalchemy as sa
from alembic import op

revision = "0020_contato_do_espaco"
down_revision = "0019_acesso_expositores"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("exhibitor_spaces") as batch:
        batch.add_column(sa.Column("contact_email", sa.String(254), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("exhibitor_spaces") as batch:
        batch.drop_column("contact_email")
