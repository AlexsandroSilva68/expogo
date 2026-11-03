"""Um convite pendente por espaço e e-mail (F6.2 / E5).

Índice único parcial `uq_convite_pendente` em `exhibitor_invitations`
(`space_id`, `email`) para os convites nem aceitos nem revogados. É a
última defesa contra duas emissões simultâneas; o mecanismo principal é a
trava do espaço na emissão.

Antes de criar o índice, fecha (revoga) os pendentes duplicados que um
banco existente possa ter, mantendo **só o mais recente** de cada espaço e
e-mail, a mesma regra que a emissão aplica: o convite novo substitui o
anterior. Nenhum convite é apagado. O `downgrade` remove só o índice (as
revogações feitas aqui continuam: desfazê-las recriaria o estado
contraditório).

Revision ID: 0013_convite_pendente_unico
Revises: 0012_canal_do_convite
Create Date: 2026-11-03
"""

import sqlalchemy as sa
from alembic import op

revision = "0013_convite_pendente_unico"
down_revision = "0012_canal_do_convite"
branch_labels = None
depends_on = None

_CONVITE_PENDENTE = "accepted_at IS NULL AND revoked_at IS NULL"


def upgrade() -> None:
    op.execute(
        sa.text(
            "UPDATE exhibitor_invitations SET revoked_at = CURRENT_TIMESTAMP "
            "WHERE accepted_at IS NULL AND revoked_at IS NULL AND id < ("
            "  SELECT max(i2.id) FROM exhibitor_invitations i2"
            "  WHERE i2.space_id = exhibitor_invitations.space_id"
            "    AND i2.email = exhibitor_invitations.email"
            "    AND i2.accepted_at IS NULL AND i2.revoked_at IS NULL)"
        )
    )
    op.create_index(
        "uq_convite_pendente",
        "exhibitor_invitations",
        ["space_id", "email"],
        unique=True,
        sqlite_where=sa.text(_CONVITE_PENDENTE),
        postgresql_where=sa.text(_CONVITE_PENDENTE),
    )


def downgrade() -> None:
    op.drop_index("uq_convite_pendente", table_name="exhibitor_invitations")
