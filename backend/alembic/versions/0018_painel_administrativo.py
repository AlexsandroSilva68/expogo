"""Painel Administrativo: edição padrão, auditoria e moderação.

- `editions.is_default` com índice único parcial `uq_edicao_padrao`
  (no máximo uma edição padrão). Se só existir uma edição publicada, ela
  vira a padrão; com mais de uma, nenhuma (o administrador escolhe).
- `admin_audit_events`: trilha das operações administrativas.
- `publications.moderated_at` e `moderation_reason`, e o histórico
  `publication_moderations`.

Revision ID: 0018_painel_administrativo
Revises: 0017_jornada_das_metricas
Create Date: 2026-11-14
"""

import sqlalchemy as sa
from alembic import op

revision = "0018_painel_administrativo"
down_revision = "0017_jornada_das_metricas"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("editions") as batch:
        batch.add_column(sa.Column("is_default", sa.Boolean(), nullable=False,
                                   server_default=sa.false()))
    where = sa.text("is_default")
    op.create_index("uq_edicao_padrao", "editions", ["is_default"], unique=True,
                    sqlite_where=where, postgresql_where=where)
    bind = op.get_bind()
    published = bind.execute(sa.text(
        "SELECT id FROM editions WHERE status = 'publicada'")).fetchall()
    if len(published) == 1:
        bind.execute(sa.text("UPDATE editions SET is_default = :t WHERE id = :id"),
                     {"t": True, "id": published[0][0]})

    with op.batch_alter_table("publications") as batch:
        batch.add_column(sa.Column("moderated_at", sa.DateTime(timezone=True),
                                   nullable=True))
        batch.add_column(sa.Column("moderation_reason", sa.Text(), nullable=True))
    op.create_table(
        "publication_moderations",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("publication_id", sa.Integer(), sa.ForeignKey("publications.id"),
                  nullable=False),
        sa.Column("action", sa.String(20), nullable=False),
        sa.Column("reason", sa.Text(), nullable=False),
        sa.Column("admin_id", sa.Integer(), sa.ForeignKey("admin_users.id"),
                  nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_publication_moderations_publication_id",
                    "publication_moderations", ["publication_id"])
    op.create_table(
        "admin_audit_events",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("admin_id", sa.Integer(), sa.ForeignKey("admin_users.id"),
                  nullable=True),
        sa.Column("edition_id", sa.Integer(), sa.ForeignKey("editions.id"),
                  nullable=True),
        sa.Column("revision_id", sa.Integer(), sa.ForeignKey("edition_revisions.id"),
                  nullable=True),
        sa.Column("action", sa.String(40), nullable=False),
        sa.Column("summary", sa.Text(), nullable=False),
        sa.Column("details", sa.JSON(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_admin_audit_events_edition_id", "admin_audit_events",
                    ["edition_id"])
    op.create_index("ix_admin_audit_events_created_at", "admin_audit_events",
                    ["created_at"])


def downgrade() -> None:
    op.drop_index("ix_admin_audit_events_created_at", "admin_audit_events")
    op.drop_index("ix_admin_audit_events_edition_id", "admin_audit_events")
    op.drop_table("admin_audit_events")
    op.drop_index("ix_publication_moderations_publication_id", "publication_moderations")
    op.drop_table("publication_moderations")
    with op.batch_alter_table("publications") as batch:
        batch.drop_column("moderation_reason")
        batch.drop_column("moderated_at")
    op.drop_index("uq_edicao_padrao", "editions")
    with op.batch_alter_table("editions") as batch:
        batch.drop_column("is_default")
