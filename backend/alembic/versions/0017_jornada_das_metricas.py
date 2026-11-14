"""Métricas: identificador de jornada (auditoria do Painel dos Expositores).

- `metric_events.journey_id`: UUID gerado no aparelho ao iniciar a rota,
  que liga a navegação iniciada à chegada confirmada da mesma rota. Os
  eventos existentes ficam sem jornada (fora da taxa de conclusão).

Revision ID: 0017_jornada_das_metricas
Revises: 0016_painel_expositores
Create Date: 2026-11-14
"""

import sqlalchemy as sa
from alembic import op

revision = "0017_jornada_das_metricas"
down_revision = "0016_painel_expositores"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("metric_events") as batch:
        batch.add_column(sa.Column("journey_id", sa.String(36), nullable=True))
    op.create_index("ix_metric_events_journey_id", "metric_events", ["journey_id"])


def downgrade() -> None:
    op.drop_index("ix_metric_events_journey_id", "metric_events")
    with op.batch_alter_table("metric_events") as batch:
        batch.drop_column("journey_id")
