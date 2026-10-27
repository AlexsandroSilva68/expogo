"""Posição dos estandes na planta.

Coordenadas relativas à imagem da planta (0 a 1), nulas enquanto o estande
não é posicionado.

Revision ID: 0007_posicao_estandes
Revises: 0006_importacao_estandes
Create Date: 2026-10-27
"""

import sqlalchemy as sa
from alembic import op

revision = "0007_posicao_estandes"
down_revision = "0006_importacao_estandes"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("stands") as batch:
        batch.add_column(sa.Column("pos_x", sa.Float(), nullable=True))
        batch.add_column(sa.Column("pos_y", sa.Float(), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("stands") as batch:
        batch.drop_column("pos_y")
        batch.drop_column("pos_x")
