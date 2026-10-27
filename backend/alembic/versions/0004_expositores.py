"""Expositores por revisão e vínculo com estandes.

Revision ID: 0004_expositores
Revises: 0003_plantas_estandes
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0004_expositores"
down_revision = "0003_plantas_estandes"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "exhibitors",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column(
            "revision_id",
            sa.Integer(),
            sa.ForeignKey("edition_revisions.id"),
            nullable=False,
        ),
        sa.Column("name", sa.String(150), nullable=False),
        sa.Column("category", sa.String(80), nullable=True),
        sa.Column("external_code", sa.String(32), nullable=True),
        sa.Column(
            "source",
            sa.Enum(
                "manual",
                "planilha",
                name="exhibitorsource",
                native_enum=False,
                length=20,
            ),
            nullable=False,
        ),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint(
            "revision_id", "external_code", name="uq_exhibitor_external_code"
        ),
    )
    op.create_index("ix_exhibitors_revision_id", "exhibitors", ["revision_id"])
    op.create_table(
        "exhibitor_stands",
        sa.Column(
            "exhibitor_id",
            sa.Integer(),
            sa.ForeignKey("exhibitors.id"),
            primary_key=True,
        ),
        sa.Column(
            "stand_id",
            sa.Integer(),
            sa.ForeignKey("stands.id"),
            primary_key=True,
        ),
    )


def downgrade() -> None:
    op.drop_table("exhibitor_stands")
    op.drop_index("ix_exhibitors_revision_id", "exhibitors")
    op.drop_table("exhibitors")
