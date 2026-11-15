"""Fluxo de convites e acessos dos expositores.

- `editions.fair_starts_on` / `fair_ends_on`: datas da feira, nulas nas
  edições existentes (nunca inventadas), com `ck_edicao_datas_feira`.
- `exhibitor_spaces.access_ends_at`: fim da validade do acesso (instante
  UTC exclusivo); nulo nos espaços existentes (sem expiração até o
  administrador definir).
- `exhibitor_invitations.delivery`: canal do convite (`email`/`manual`);
  nulo nos antigos, tratados como manuais.
- `exhibitor_space_events.access_ends_at`: o prazo registrado no evento
  `validade_definida`.

Nenhum dado existente é alterado.

Revision ID: 0019_acesso_expositores
Revises: 0018_painel_administrativo
Create Date: 2026-11-15
"""

import sqlalchemy as sa
from alembic import op

revision = "0019_acesso_expositores"
down_revision = "0018_painel_administrativo"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("editions") as batch:
        batch.add_column(sa.Column("fair_starts_on", sa.Date(), nullable=True))
        batch.add_column(sa.Column("fair_ends_on", sa.Date(), nullable=True))
        batch.create_check_constraint(
            "ck_edicao_datas_feira",
            "fair_starts_on IS NULL OR fair_ends_on IS NULL "
            "OR fair_ends_on >= fair_starts_on",
        )
    with op.batch_alter_table("exhibitor_spaces") as batch:
        batch.add_column(sa.Column("access_ends_at", sa.DateTime(timezone=True),
                                   nullable=True))
    with op.batch_alter_table("exhibitor_invitations") as batch:
        batch.add_column(sa.Column("delivery", sa.String(20), nullable=True))
    with op.batch_alter_table("exhibitor_space_events") as batch:
        batch.add_column(sa.Column("access_ends_at", sa.DateTime(timezone=True),
                                   nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("exhibitor_space_events") as batch:
        batch.drop_column("access_ends_at")
    with op.batch_alter_table("exhibitor_invitations") as batch:
        batch.drop_column("delivery")
    with op.batch_alter_table("exhibitor_spaces") as batch:
        batch.drop_column("access_ends_at")
    with op.batch_alter_table("editions") as batch:
        batch.drop_constraint("ck_edicao_datas_feira", type_="check")
        batch.drop_column("fair_ends_on")
        batch.drop_column("fair_starts_on")
