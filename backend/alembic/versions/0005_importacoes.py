"""Importações de expositores por planilha.

Revision ID: 0005_importacoes
Revises: 0004_expositores
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0005_importacoes"
down_revision = "0004_expositores"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "exhibitor_imports",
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
        sa.Column("filename", sa.String(255), nullable=False),
        sa.Column("file_format", sa.String(8), nullable=False),
        sa.Column("headers", sa.JSON(), nullable=False),
        sa.Column("rows", sa.JSON(), nullable=False),
        sa.Column(
            "status",
            sa.Enum(
                "pendente",
                "aplicada",
                name="importstatus",
                native_enum=False,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column("summary", sa.JSON(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("applied_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index(
        "ix_exhibitor_imports_revision_id", "exhibitor_imports", ["revision_id"]
    )


def downgrade() -> None:
    op.drop_index("ix_exhibitor_imports_revision_id", "exhibitor_imports")
    op.drop_table("exhibitor_imports")
