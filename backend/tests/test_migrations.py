"""A migração Alembic cria exatamente o esquema dos modelos e é reversível."""

from __future__ import annotations

from pathlib import Path

from alembic import command
from alembic.config import Config
from sqlalchemy import create_engine, inspect, text

from app.models import Base

from .conftest import TEST_DATABASE_URL

BACKEND = Path(__file__).resolve().parents[1]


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
            conn.execute(text("DROP TABLE IF EXISTS alembic_version"))
        engine.dispose()
    config = _config(url)
    command.upgrade(config, "head")

    engine = create_engine(url)
    inspector = inspect(engine)
    tabelas = set(inspector.get_table_names()) - {"alembic_version"}
    assert tabelas == set(Base.metadata.tables)
    for nome, tabela in Base.metadata.tables.items():
        colunas = {c["name"] for c in inspector.get_columns(nome)}
        assert colunas == {c.name for c in tabela.columns}, nome

    command.downgrade(config, "base")
    restantes = set(inspect(engine).get_table_names()) - {"alembic_version"}
    assert restantes == set()
    engine.dispose()
