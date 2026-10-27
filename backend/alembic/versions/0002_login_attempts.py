"""Falhas de login recentes, para o limite de tentativas.

Revision ID: 0002_login_attempts
Revises: 0001_inicial
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0002_login_attempts"
down_revision = "0001_inicial"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "login_attempts",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("email", sa.String(254), nullable=False),
        sa.Column("ip", sa.String(64), nullable=False),
        sa.Column("attempted_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_login_attempts_email", "login_attempts", ["email"])
    op.create_index("ix_login_attempts_ip", "login_attempts", ["ip"])
    op.create_index(
        "ix_login_attempts_attempted_at", "login_attempts", ["attempted_at"]
    )


def downgrade() -> None:
    op.drop_index("ix_login_attempts_attempted_at", "login_attempts")
    op.drop_index("ix_login_attempts_ip", "login_attempts")
    op.drop_index("ix_login_attempts_email", "login_attempts")
    op.drop_table("login_attempts")
