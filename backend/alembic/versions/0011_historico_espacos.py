"""Histórico administrativo dos espaços dos expositores (F6.2 / E1).

Só acrescenta a tabela `exhibitor_space_events`; nenhuma tabela existente
muda e nenhum dado é apagado. O `downgrade` remove só essa tabela.

Revision ID: 0011_historico_espacos
Revises: 0010_identidade
Create Date: 2026-11-02
"""

import sqlalchemy as sa
from alembic import op

revision = "0011_historico_espacos"
down_revision = "0010_identidade"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "exhibitor_space_events",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column(
            "space_id",
            sa.Integer(),
            sa.ForeignKey("exhibitor_spaces.id"),
            nullable=False,
        ),
        sa.Column(
            "kind",
            sa.Enum(
                "criado",
                "associado",
                "desassociado",
                "habilitado",
                "suspenso",
                "reabilitado",
                "convite_emitido",
                "convite_reemitido",
                "convite_revogado",
                "acesso_revogado",
                name="spaceeventkind",
                native_enum=False,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column(
            "admin_id", sa.Integer(), sa.ForeignKey("admin_users.id"), nullable=False
        ),
        sa.Column(
            "revision_id",
            sa.Integer(),
            sa.ForeignKey("edition_revisions.id"),
            nullable=True,
        ),
        sa.Column("exhibitor_id", sa.Integer(), nullable=True),
        sa.Column("exhibitor_name", sa.String(150), nullable=True),
        sa.Column("exhibitor_code", sa.String(32), nullable=True),
        sa.Column(
            "invitation_id",
            sa.Integer(),
            sa.ForeignKey("exhibitor_invitations.id"),
            nullable=True,
        ),
        sa.Column(
            "membership_id",
            sa.Integer(),
            sa.ForeignKey("exhibitor_memberships.id"),
            nullable=True,
        ),
        sa.Column("email", sa.String(254), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index(
        "ix_exhibitor_space_events_space_id", "exhibitor_space_events", ["space_id"]
    )


def downgrade() -> None:
    op.drop_index("ix_exhibitor_space_events_space_id", "exhibitor_space_events")
    op.drop_table("exhibitor_space_events")
