"""A migração Alembic cria exatamente o esquema dos modelos e é reversível."""

from __future__ import annotations

from pathlib import Path

from alembic import command
from alembic.config import Config
from sqlalchemy import create_engine, inspect, text

from app.models import Base

from .conftest import TEST_DATABASE_URL
from .db_guard import MARKER_TABLE

BACKEND = Path(__file__).resolve().parents[1]

#: Tabelas fora do esquema do ExpoGo: o controle do Alembic e a
#: tabela-marcador do PostgreSQL descartável (tests/db_guard.py), que existe
#: de propósito e não pode ser apagada. Qualquer outra tabela a mais falha.
_FORA_DO_ESQUEMA = {"alembic_version", MARKER_TABLE}


def _config(url: str) -> Config:
    config = Config(str(BACKEND / "alembic.ini"))
    config.set_main_option("script_location", str(BACKEND / "alembic"))
    config.set_main_option("sqlalchemy.url", url)
    return config


def test_upgrade_cria_o_esquema_dos_modelos_e_downgrade_desfaz(tmp_path):
    if TEST_DATABASE_URL.startswith("sqlite"):
        url = f"sqlite:///{tmp_path / 'painel.db'}"
    else:
        # PostgreSQL descartável dos testes: parte de um esquema vazio.
        url = TEST_DATABASE_URL
        engine = create_engine(url)
        Base.metadata.drop_all(engine)
        with engine.begin() as conn:
            # Nome antigo da tabela de importações (antes da 0006).
            conn.execute(text("DROP TABLE IF EXISTS exhibitor_imports"))
            conn.execute(text("DROP TABLE IF EXISTS alembic_version"))
        engine.dispose()
    config = _config(url)
    command.upgrade(config, "head")

    engine = create_engine(url)
    inspector = inspect(engine)
    tabelas = set(inspector.get_table_names()) - _FORA_DO_ESQUEMA
    assert tabelas == set(Base.metadata.tables)
    for nome, tabela in Base.metadata.tables.items():
        colunas = {c["name"] for c in inspector.get_columns(nome)}
        assert colunas == {c.name for c in tabela.columns}, nome

    command.downgrade(config, "base")
    restantes = set(inspect(engine).get_table_names())
    assert restantes - _FORA_DO_ESQUEMA == set()
    if not TEST_DATABASE_URL.startswith("sqlite"):
        # O marcador do banco descartável sobrevive à migração.
        assert MARKER_TABLE in restantes
    engine.dispose()


def test_importacoes_existentes_viram_de_expositores(tmp_path):
    if TEST_DATABASE_URL.startswith("sqlite"):
        url = f"sqlite:///{tmp_path / 'painel.db'}"
    else:
        url = TEST_DATABASE_URL
        engine = create_engine(url)
        Base.metadata.drop_all(engine)
        with engine.begin() as conn:
            conn.execute(text("DROP TABLE IF EXISTS exhibitor_imports"))
            conn.execute(text("DROP TABLE IF EXISTS alembic_version"))
        engine.dispose()
    config = _config(url)
    command.upgrade(config, "0005_importacoes")
    engine = create_engine(url)
    with engine.begin() as conn:
        conn.execute(text(
            "INSERT INTO editions (slug, name, status, created_at, updated_at) "
            "VALUES ('abcasa-2026', 'ABCasa', 'rascunho', "
            "CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)"
        ))
        edition_id = conn.execute(text("SELECT id FROM editions")).scalar_one()
        conn.execute(text(
            "INSERT INTO edition_revisions (edition_id, package_version, status, "
            "created_at) VALUES (:e, 1, 'rascunho', CURRENT_TIMESTAMP)"
        ), {"e": edition_id})
        revision_id = conn.execute(text("SELECT id FROM edition_revisions")).scalar_one()
        conn.execute(text(
            "INSERT INTO exhibitor_imports (revision_id, filename, file_format, "
            "headers, rows, status, created_at) VALUES (:r, 'a.csv', 'csv', "
            "'[]', '[]', 'pendente', CURRENT_TIMESTAMP)"
        ), {"r": revision_id})

    command.upgrade(config, "head")
    with engine.connect() as conn:
        kinds = conn.execute(text("SELECT kind FROM spreadsheet_imports")).scalars()
        assert list(kinds) == ["expositores"]

    command.downgrade(config, "0005_importacoes")
    with engine.connect() as conn:
        assert conn.execute(text("SELECT COUNT(*) FROM exhibitor_imports")).scalar() == 1
    command.downgrade(config, "base")
    engine.dispose()
