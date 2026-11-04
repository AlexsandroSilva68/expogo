"""Pacote de origem e pacotes exportados por revisão (ADR-F53-001, Fase 6).

`package_sources`: o pacote certificado de origem de cada revisão (um por
revisão). `package_exports`: os pacotes exportados e certificados. Os bytes
ficam no armazenamento endereçado pelo conteúdo; as tabelas guardam o
inventário. Nenhum dado existente muda.

Revision ID: 0014_pacotes_da_revisao
Revises: 0013_convite_pendente_unico
Create Date: 2026-11-04
"""

import sqlalchemy as sa
from alembic import op

revision = "0014_pacotes_da_revisao"
down_revision = "0013_convite_pendente_unico"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "package_sources",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column(
            "revision_id",
            sa.Integer(),
            sa.ForeignKey("edition_revisions.id"),
            nullable=False,
            unique=True,
        ),
        sa.Column(
            "created_by_id",
            sa.Integer(),
            sa.ForeignKey("admin_users.id"),
            nullable=True,
        ),
        sa.Column("edition_slug", sa.String(64), nullable=False),
        sa.Column("package_version", sa.Integer(), nullable=False),
        sa.Column("package_hash", sa.String(64), nullable=False),
        sa.Column("files", sa.JSON(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_table(
        "package_exports",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column(
            "revision_id",
            sa.Integer(),
            sa.ForeignKey("edition_revisions.id"),
            nullable=False,
        ),
        sa.Column(
            "created_by_id",
            sa.Integer(),
            sa.ForeignKey("admin_users.id"),
            nullable=True,
        ),
        sa.Column("package_version", sa.Integer(), nullable=False),
        sa.Column("package_hash", sa.String(64), nullable=False),
        sa.Column("files", sa.JSON(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index(
        "ix_package_exports_revision_id", "package_exports", ["revision_id"]
    )


def downgrade() -> None:
    op.drop_index("ix_package_exports_revision_id", "package_exports")
    op.drop_table("package_exports")
    op.drop_table("package_sources")
