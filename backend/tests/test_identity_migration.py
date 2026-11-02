"""Migração 0010 (F6.1): aditiva, com os índices e restrições dos modelos,
sem tocar nos dados do painel, e reversível só no que criou."""

from __future__ import annotations

import pytest
from alembic import command
from sqlalchemy import create_engine, inspect, text
from sqlalchemy.exc import IntegrityError

from .conftest import TEST_DATABASE_URL
from .test_migrations import _config

NOVAS = {
    "app_users",
    "user_sessions",
    "user_tokens",
    "exhibitor_spaces",
    "exhibitor_space_links",
    "exhibitor_memberships",
    "exhibitor_membership_permissions",
    "exhibitor_membership_events",
    "exhibitor_invitations",
    "exhibitor_invitation_permissions",
    "account_auth_attempts",
}


@pytest.fixture
def url(tmp_path):
    if not TEST_DATABASE_URL.startswith("sqlite"):
        pytest.skip("versão SQLite; no PostgreSQL vale test_migrations")
    return f"sqlite:///{tmp_path / 'painel.db'}"


def test_0010_preserva_os_dados_do_painel_e_desfaz_so_o_que_criou(url):
    config = _config(url)
    command.upgrade(config, "0009_no_de_chegada")
    engine = create_engine(url)
    with engine.begin() as conn:
        conn.execute(text(
            "INSERT INTO admin_users (email, password_hash, is_active, created_at) "
            "VALUES ('a@x', 'h', 1, CURRENT_TIMESTAMP)"
        ))
        conn.execute(text(
            "INSERT INTO editions (slug, name, status, created_at, updated_at) "
            "VALUES ('abcasa-2026', 'ABCasa', 'rascunho', CURRENT_TIMESTAMP, "
            "CURRENT_TIMESTAMP)"
        ))
    antes = set(inspect(engine).get_table_names())

    command.upgrade(config, "0010_identidade")
    depois = set(inspect(engine).get_table_names())
    assert depois - antes == NOVAS
    with engine.connect() as conn:
        assert conn.execute(text("SELECT email FROM admin_users")).scalar_one() == "a@x"
        assert conn.execute(text("SELECT slug FROM editions")).scalar_one() == "abcasa-2026"

    command.downgrade(config, "0009_no_de_chegada")
    assert set(inspect(engine).get_table_names()) == antes
    with engine.connect() as conn:
        assert conn.execute(text("SELECT count(*) FROM admin_users")).scalar_one() == 1
    engine.dispose()


def test_0010_cria_os_indices_unicos_parciais(url):
    command.upgrade(_config(url), "head")
    engine = create_engine(url)
    inspector = inspect(engine)
    indices = {i["name"]: i for i in inspector.get_indexes("user_sessions")}
    assert indices["uq_portal_session_ativa"]["unique"]
    indices = {i["name"]: i for i in inspector.get_indexes("exhibitor_memberships")}
    assert indices["uq_space_responsavel_ativo"]["unique"]
    with engine.begin() as conn:
        conn.execute(text(
            "INSERT INTO app_users (email, name, password_hash, is_active, "
            "created_at, updated_at) VALUES ('u@x', 'U', 'h', 1, "
            "CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)"
        ))
        sessao = (
            "INSERT INTO user_sessions (user_id, purpose, token_hash, auth_generation, "
            "created_at, expires_at, revoked_at) VALUES (1, :p, :h, 0, "
            "CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, :r)"
        )
        # Várias sessões do app e sessões de portal revogadas: permitido.
        conn.execute(text(sessao), {"p": "mobile", "h": "1" * 64, "r": None})
        conn.execute(text(sessao), {"p": "mobile", "h": "2" * 64, "r": None})
        conn.execute(text(sessao), {"p": "portal", "h": "3" * 64, "r": "2026-01-01"})
        conn.execute(text(sessao), {"p": "portal", "h": "4" * 64, "r": None})
    with pytest.raises(IntegrityError), engine.begin() as conn:
        conn.execute(text(sessao), {"p": "portal", "h": "5" * 64, "r": None})
    engine.dispose()
