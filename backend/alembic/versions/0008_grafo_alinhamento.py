"""Cópia do grafo por revisão e pontos de alinhamento planta ↔ grafo.

Revision ID: 0008_grafo_alinhamento
Revises: 0007_posicao_estandes
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0008_grafo_alinhamento"
down_revision = "0007_posicao_estandes"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "graph_copies",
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
        sa.Column("source_files", sa.JSON(), nullable=False),
        sa.Column("node_count", sa.Integer(), nullable=False),
        sa.Column("edge_count", sa.Integer(), nullable=False),
        sa.Column("nodes", sa.JSON(), nullable=False),
        sa.Column("edges", sa.JSON(), nullable=False),
        sa.Column("geometry", sa.JSON(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_table(
        "alignment_points",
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
            nullable=False,
        ),
        sa.Column("node_id", sa.String(120), nullable=False),
        sa.Column("plan_x", sa.Float(), nullable=False),
        sa.Column("plan_y", sa.Float(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("floor_plan_id", "node_id", name="uq_alignment_node"),
    )
    op.create_index(
        "ix_alignment_points_revision_id", "alignment_points", ["revision_id"]
    )
    op.create_index(
        "ix_alignment_points_floor_plan_id", "alignment_points", ["floor_plan_id"]
    )


def downgrade() -> None:
    op.drop_index("ix_alignment_points_floor_plan_id", "alignment_points")
    op.drop_index("ix_alignment_points_revision_id", "alignment_points")
    op.drop_table("alignment_points")
    op.drop_table("graph_copies")
