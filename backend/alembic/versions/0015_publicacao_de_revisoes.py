"""Criação e publicação de revisões (ADR-F53-001, Fase 7).

- `edition_revisions`: índices únicos parciais `uq_revisao_publicada` e
  `uq_revisao_em_preparacao` (no máximo uma revisão publicada e uma em
  rascunho por edição). Os bancos existentes têm só a revisão 1 de cada
  edição, em rascunho: nenhum dado precisa mudar.
- `package_exports.published_at`: marca o pacote publicado da revisão.
- `revision_id_changes`: retiradas e reativações de ids (D3) por revisão.

Revision ID: 0015_publicacao_de_revisoes
Revises: 0014_pacotes_da_revisao
Create Date: 2026-11-04
"""

import sqlalchemy as sa
from alembic import op

revision = "0015_publicacao_de_revisoes"
down_revision = "0014_pacotes_da_revisao"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for name, status in (("uq_revisao_publicada", "publicada"),
                         ("uq_revisao_em_preparacao", "rascunho")):
        where = sa.text(f"status = '{status}'")
        op.create_index(name, "edition_revisions", ["edition_id"], unique=True,
                        sqlite_where=where, postgresql_where=where)
    op.add_column(
        "package_exports",
        sa.Column("published_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_table(
        "revision_id_changes",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("revision_id", sa.Integer(),
                  sa.ForeignKey("edition_revisions.id"), nullable=False),
        sa.Column("place_id", sa.String(32), nullable=False),
        sa.Column("kind", sa.String(20), nullable=False),
        sa.Column("justification", sa.Text(), nullable=True),
        sa.Column("created_by_id", sa.Integer(),
                  sa.ForeignKey("admin_users.id"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("revision_id", "place_id", name="uq_id_change"),
    )
    op.create_index("ix_revision_id_changes_revision_id",
                    "revision_id_changes", ["revision_id"])


def downgrade() -> None:
    op.drop_index("ix_revision_id_changes_revision_id", "revision_id_changes")
    op.drop_table("revision_id_changes")
    with op.batch_alter_table("package_exports") as batch:
        batch.drop_column("published_at")
    op.drop_index("uq_revisao_em_preparacao", "edition_revisions")
    op.drop_index("uq_revisao_publicada", "edition_revisions")
