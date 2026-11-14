"""Painel dos Expositores: publicações, interações e métricas.

- `publications`, `publication_images`, `publication_events`: conteúdo do
  expositor para o feed, com histórico.
- `publication_likes`, `publication_comments`: interações de compradores
  autenticados (sessão do app).
- `metric_events`: eventos de navegação e interação enviados pelo app, com
  `event_id` único para deduplicar reenvios.

Só cria tabelas novas: nenhum dado existente muda.

Revision ID: 0016_painel_expositores
Revises: 0015_publicacao_de_revisoes
Create Date: 2026-11-14
"""

import sqlalchemy as sa
from alembic import op

revision = "0016_painel_expositores"
down_revision = "0015_publicacao_de_revisoes"
branch_labels = None
depends_on = None


def _enum(name: str, *values: str) -> sa.Enum:
    return sa.Enum(*values, name=name, native_enum=False, length=20)


def _ts(name: str, nullable: bool = False, **kw) -> sa.Column:
    return sa.Column(name, sa.DateTime(timezone=True), nullable=nullable, **kw)


def upgrade() -> None:
    op.create_table(
        "publications",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("public_id", sa.String(32), nullable=False, unique=True),
        sa.Column("space_id", sa.Integer(), sa.ForeignKey("exhibitor_spaces.id"),
                  nullable=False),
        sa.Column("edition_id", sa.Integer(), sa.ForeignKey("editions.id"),
                  nullable=False),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("body", sa.Text(), nullable=False),
        sa.Column("status", _enum("publicationstatus", "rascunho", "publicada",
                                  "retirada"), nullable=False),
        sa.Column("author_membership_id", sa.Integer(),
                  sa.ForeignKey("exhibitor_memberships.id"), nullable=False),
        _ts("created_at"),
        _ts("updated_at"),
        _ts("published_at", nullable=True),
        _ts("withdrawn_at", nullable=True),
        _ts("deleted_at", nullable=True),
    )
    op.create_index("ix_publications_space_id", "publications", ["space_id"])
    op.create_index("ix_publications_edition_id", "publications", ["edition_id"])
    op.create_index("ix_publications_published_at", "publications", ["published_at"])

    op.create_table(
        "publication_images",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("publication_id", sa.Integer(), sa.ForeignKey("publications.id"),
                  nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("sha256", sa.String(64), nullable=False),
        sa.Column("content_type", sa.String(20), nullable=False),
        sa.Column("byte_size", sa.Integer(), nullable=False),
        sa.Column("width", sa.Integer(), nullable=False),
        sa.Column("height", sa.Integer(), nullable=False),
        _ts("created_at"),
    )
    op.create_index("ix_publication_images_publication_id", "publication_images",
                    ["publication_id"])

    op.create_table(
        "publication_events",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("publication_id", sa.Integer(), sa.ForeignKey("publications.id"),
                  nullable=False),
        sa.Column("kind", _enum("publicationeventkind", "criada", "editada",
                                "publicada", "retirada", "excluida"), nullable=False),
        sa.Column("actor_user_id", sa.Integer(), sa.ForeignKey("app_users.id"),
                  nullable=False),
        _ts("created_at"),
    )
    op.create_index("ix_publication_events_publication_id", "publication_events",
                    ["publication_id"])

    op.create_table(
        "publication_likes",
        sa.Column("publication_id", sa.Integer(), sa.ForeignKey("publications.id"),
                  primary_key=True),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("app_users.id"),
                  primary_key=True),
        _ts("created_at"),
    )
    op.create_index("ix_publication_likes_created_at", "publication_likes",
                    ["created_at"])

    op.create_table(
        "publication_comments",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("publication_id", sa.Integer(), sa.ForeignKey("publications.id"),
                  nullable=False),
        sa.Column("user_id", sa.Integer(), sa.ForeignKey("app_users.id"),
                  nullable=False),
        sa.Column("body", sa.Text(), nullable=False),
        _ts("created_at"),
        _ts("deleted_at", nullable=True),
    )
    op.create_index("ix_publication_comments_publication_id",
                    "publication_comments", ["publication_id"])
    op.create_index("ix_publication_comments_created_at", "publication_comments",
                    ["created_at"])

    op.create_table(
        "metric_events",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("event_id", sa.String(36), nullable=False, unique=True),
        sa.Column("kind", _enum("metrickind", "rota_solicitada", "navegacao_iniciada",
                                "chegada_confirmada", "visita_marcada",
                                "visita_desmarcada", "favorito_adicionado",
                                "favorito_removido"), nullable=False),
        sa.Column("edition_id", sa.Integer(), sa.ForeignKey("editions.id"),
                  nullable=False),
        sa.Column("space_id", sa.Integer(), sa.ForeignKey("exhibitor_spaces.id"),
                  nullable=False),
        sa.Column("exhibitor_code", sa.String(32), nullable=False),
        sa.Column("publication_id", sa.Integer(), sa.ForeignKey("publications.id"),
                  nullable=True),
        _ts("occurred_at"),
        _ts("received_at"),
    )
    op.create_index("ix_metric_events_space_kind_time", "metric_events",
                    ["space_id", "kind", "occurred_at"])
    op.create_index("ix_metric_events_publication_id", "metric_events",
                    ["publication_id"])


def downgrade() -> None:
    op.drop_index("ix_metric_events_publication_id", "metric_events")
    op.drop_index("ix_metric_events_space_kind_time", "metric_events")
    op.drop_table("metric_events")
    op.drop_index("ix_publication_comments_created_at", "publication_comments")
    op.drop_index("ix_publication_comments_publication_id", "publication_comments")
    op.drop_table("publication_comments")
    op.drop_index("ix_publication_likes_created_at", "publication_likes")
    op.drop_table("publication_likes")
    op.drop_index("ix_publication_events_publication_id", "publication_events")
    op.drop_table("publication_events")
    op.drop_index("ix_publication_images_publication_id", "publication_images")
    op.drop_table("publication_images")
    op.drop_index("ix_publications_published_at", "publications")
    op.drop_index("ix_publications_edition_id", "publications")
    op.drop_index("ix_publications_space_id", "publications")
    op.drop_table("publications")
