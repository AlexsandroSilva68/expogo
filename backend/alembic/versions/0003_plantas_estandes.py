"""Plantas e estandes por revisão.

Revision ID: 0003_plantas_estandes
Revises: 0002_login_attempts
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0003_plantas_estandes"
down_revision = "0002_login_attempts"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "floor_plans",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column(
            "revision_id",
            sa.Integer(),
            sa.ForeignKey("edition_revisions.id"),
            nullable=False,
        ),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("file_sha256", sa.String(64), nullable=False),
        sa.Column("content_type", sa.String(32), nullable=False),
        sa.Column("byte_size", sa.Integer(), nullable=False),
        sa.Column("width", sa.Integer(), nullable=False),
        sa.Column("height", sa.Integer(), nullable=False),
        sa.Column("original_filename", sa.String(255), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("revision_id", "name", name="uq_floor_plan_name"),
    )
    op.create_index("ix_floor_plans_revision_id", "floor_plans", ["revision_id"])
    op.create_table(
        "stands",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column(
            "revision_id",
            sa.Integer(),
            sa.ForeignKey("edition_revisions.id"),
            nullable=False,
        ),
        sa.Column(
            "floor_plan_id",
            sa.Integer(),
            sa.ForeignKey("floor_plans.id"),
            nullable=True,
        ),
        sa.Column("code", sa.String(32), nullable=False),
        sa.Column("label", sa.String(120), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("revision_id", "code", name="uq_stand_code"),
    )
    op.create_index("ix_stands_revision_id", "stands", ["revision_id"])


def downgrade() -> None:
    op.drop_index("ix_stands_revision_id", "stands")
    op.drop_table("stands")
    op.drop_index("ix_floor_plans_revision_id", "floor_plans")
    op.drop_table("floor_plans")
