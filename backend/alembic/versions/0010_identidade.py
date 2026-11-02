"""Identidade, sessões, espaços dos expositores, vínculos e convites (F6.1).

Só acrescenta tabelas: nenhuma tabela existente é alterada e nenhum dado é
apagado. O `downgrade` remove apenas as tabelas criadas aqui.

Revision ID: 0010_identidade
Revises: 0009_no_de_chegada
Create Date: 2026-11-02
"""

import sqlalchemy as sa
from alembic import op

revision = "0010_identidade"
down_revision = "0009_no_de_chegada"
branch_labels = None
depends_on = None

_PORTAL_ATIVA = "purpose = 'portal' AND revoked_at IS NULL"
_RESPONSAVEL_ATIVO = "role = 'responsavel' AND status = 'ativo'"


def _enum(name: str, *values: str) -> sa.Enum:
    return sa.Enum(*values, name=name, native_enum=False, length=20)


def _when(name: str, nullable: bool = True) -> sa.Column:
    return sa.Column(name, sa.DateTime(timezone=True), nullable=nullable)


def _fk(name: str, target: str, nullable: bool = True) -> sa.Column:
    return sa.Column(name, sa.Integer(), sa.ForeignKey(target), nullable=nullable)


def upgrade() -> None:
    op.create_table(
        "app_users",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("email", sa.String(254), nullable=False, unique=True),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("public_name", sa.String(60), nullable=True),
        sa.Column("password_hash", sa.String(255), nullable=False),
        _when("email_verified_at"),
        sa.Column("is_active", sa.Boolean(), nullable=False),
        sa.Column(
            "auth_generation", sa.Integer(), nullable=False, server_default="0"
        ),
        _when("created_at", False),
        _when("updated_at", False),
        _when("password_changed_at"),
    )

    op.create_table(
        "user_sessions",
        sa.Column("id", sa.Integer(), primary_key=True),
        _fk("user_id", "app_users.id", False),
        sa.Column("purpose", _enum("sessionpurpose", "mobile", "portal"),
                  nullable=False),
        sa.Column("token_hash", sa.String(64), nullable=False, unique=True),
        sa.Column("auth_generation", sa.Integer(), nullable=False),
        _when("created_at", False),
        _when("expires_at", False),
        _when("last_used_at"),
        _when("revoked_at"),
        sa.Column("revoked_reason", sa.String(40), nullable=True),
        _fk("rotated_from_id", "user_sessions.id"),
    )
    op.create_index("ix_user_sessions_user_id", "user_sessions", ["user_id"])
    op.create_index(
        "uq_portal_session_ativa",
        "user_sessions",
        ["user_id"],
        unique=True,
        sqlite_where=sa.text(_PORTAL_ATIVA),
        postgresql_where=sa.text(_PORTAL_ATIVA),
    )

    op.create_table(
        "user_tokens",
        sa.Column("id", sa.Integer(), primary_key=True),
        _fk("user_id", "app_users.id", False),
        sa.Column(
            "purpose",
            _enum("tokenpurpose", "verificar_email", "redefinir_senha"),
            nullable=False,
        ),
        sa.Column("token_hash", sa.String(64), nullable=False, unique=True),
        _when("created_at", False),
        _when("expires_at", False),
        _when("consumed_at"),
        _when("revoked_at"),
    )
    op.create_index("ix_user_tokens_user_id", "user_tokens", ["user_id"])

    op.create_table(
        "exhibitor_spaces",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("public_id", sa.String(32), nullable=False, unique=True),
        _fk("edition_id", "editions.id", False),
        sa.Column("display_name", sa.String(150), nullable=False),
        sa.Column(
            "status",
            _enum("spacestatus", "pendente", "ativo", "suspenso"),
            nullable=False,
        ),
        _fk("created_by_admin_id", "admin_users.id"),
        _fk("enabled_by_admin_id", "admin_users.id"),
        _when("enabled_at"),
        _when("suspended_at"),
        _when("created_at", False),
        _when("updated_at", False),
    )
    op.create_index(
        "ix_exhibitor_spaces_edition_id", "exhibitor_spaces", ["edition_id"]
    )

    op.create_table(
        "exhibitor_space_links",
        sa.Column("id", sa.Integer(), primary_key=True),
        _fk("space_id", "exhibitor_spaces.id", False),
        _fk("revision_id", "edition_revisions.id", False),
        _fk("exhibitor_id", "exhibitors.id", False),
        _fk("created_by_admin_id", "admin_users.id"),
        _fk("copied_from_id", "exhibitor_space_links.id"),
        _when("created_at", False),
        sa.UniqueConstraint("space_id", "revision_id", name="uq_space_link_revision"),
        sa.UniqueConstraint("exhibitor_id", name="uq_space_link_exhibitor"),
    )
    op.create_index(
        "ix_exhibitor_space_links_space_id", "exhibitor_space_links", ["space_id"]
    )
    op.create_index(
        "ix_exhibitor_space_links_revision_id",
        "exhibitor_space_links",
        ["revision_id"],
    )

    op.create_table(
        "exhibitor_invitations",
        sa.Column("id", sa.Integer(), primary_key=True),
        _fk("space_id", "exhibitor_spaces.id", False),
        sa.Column("email", sa.String(254), nullable=False),
        sa.Column(
            "role", _enum("membershiprole", "responsavel", "funcionario"),
            nullable=False,
        ),
        sa.Column("token_hash", sa.String(64), nullable=False, unique=True),
        _when("created_at", False),
        _when("expires_at", False),
        _fk("issued_by_user_id", "app_users.id"),
        _fk("issued_by_admin_id", "admin_users.id"),
        _when("accepted_at"),
        _fk("accepted_by_user_id", "app_users.id"),
        _when("revoked_at"),
    )
    op.create_index(
        "ix_exhibitor_invitations_space_id", "exhibitor_invitations", ["space_id"]
    )
    op.create_index(
        "ix_exhibitor_invitations_email", "exhibitor_invitations", ["email"]
    )
    op.create_table(
        "exhibitor_invitation_permissions",
        sa.Column(
            "invitation_id",
            sa.Integer(),
            sa.ForeignKey("exhibitor_invitations.id"),
            primary_key=True,
        ),
        sa.Column("permission", sa.String(40), primary_key=True),
    )

    op.create_table(
        "exhibitor_memberships",
        sa.Column("id", sa.Integer(), primary_key=True),
        _fk("user_id", "app_users.id", False),
        _fk("space_id", "exhibitor_spaces.id", False),
        sa.Column(
            "role", _enum("membershiprole", "responsavel", "funcionario"),
            nullable=False,
        ),
        sa.Column(
            "status",
            _enum("membershipstatus", "ativo", "suspenso", "revogado"),
            nullable=False,
        ),
        _fk("granted_by_user_id", "app_users.id"),
        _fk("granted_by_admin_id", "admin_users.id"),
        _fk("invitation_id", "exhibitor_invitations.id"),
        _when("created_at", False),
        _when("updated_at", False),
        _when("suspended_at"),
        _when("revoked_at"),
        sa.UniqueConstraint("user_id", "space_id", name="uq_membership_user_space"),
    )
    op.create_index(
        "ix_exhibitor_memberships_user_id", "exhibitor_memberships", ["user_id"]
    )
    op.create_index(
        "ix_exhibitor_memberships_space_id", "exhibitor_memberships", ["space_id"]
    )
    op.create_index(
        "uq_space_responsavel_ativo",
        "exhibitor_memberships",
        ["space_id"],
        unique=True,
        sqlite_where=sa.text(_RESPONSAVEL_ATIVO),
        postgresql_where=sa.text(_RESPONSAVEL_ATIVO),
    )
    op.create_table(
        "exhibitor_membership_permissions",
        sa.Column(
            "membership_id",
            sa.Integer(),
            sa.ForeignKey("exhibitor_memberships.id"),
            primary_key=True,
        ),
        sa.Column("permission", sa.String(40), primary_key=True),
    )

    op.create_table(
        "exhibitor_membership_events",
        sa.Column("id", sa.Integer(), primary_key=True),
        _fk("membership_id", "exhibitor_memberships.id", False),
        sa.Column(
            "kind",
            _enum(
                "membershipeventkind",
                "concedido",
                "permissoes_alteradas",
                "suspenso",
                "reativado",
                "revogado",
            ),
            nullable=False,
        ),
        sa.Column("permissions", sa.String(200), nullable=False),
        _fk("actor_user_id", "app_users.id"),
        _fk("actor_admin_id", "admin_users.id"),
        _fk("invitation_id", "exhibitor_invitations.id"),
        _when("created_at", False),
    )
    op.create_index(
        "ix_exhibitor_membership_events_membership_id",
        "exhibitor_membership_events",
        ["membership_id"],
    )

    op.create_table(
        "account_auth_attempts",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("kind", sa.String(20), nullable=False),
        sa.Column("key", sa.String(254), nullable=False),
        _when("attempted_at", False),
    )
    op.create_index(
        "ix_account_auth_attempts_kind", "account_auth_attempts", ["kind"]
    )
    op.create_index("ix_account_auth_attempts_key", "account_auth_attempts", ["key"])
    op.create_index(
        "ix_account_auth_attempts_attempted_at",
        "account_auth_attempts",
        ["attempted_at"],
    )


def downgrade() -> None:
    op.drop_table("account_auth_attempts")
    op.drop_table("exhibitor_membership_events")
    op.drop_table("exhibitor_membership_permissions")
    op.drop_table("exhibitor_memberships")
    op.drop_table("exhibitor_invitation_permissions")
    op.drop_table("exhibitor_invitations")
    op.drop_table("exhibitor_space_links")
    op.drop_table("exhibitor_spaces")
    op.drop_table("user_tokens")
    op.drop_table("user_sessions")
    op.drop_table("app_users")
