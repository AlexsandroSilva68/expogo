"""Proteção do banco dos testes (F6.1).

A fixture `app` apaga e recria todas as tabelas, e os testes de migração
fazem `downgrade` até a base. Isso nunca pode atingir o banco do painel.

- **Padrão:** SQLite em memória (nada a proteger).
- **PostgreSQL:** só com **todas** as condições abaixo; a falha de qualquer
  uma interrompe a sessão de testes antes de tocar no banco:

  1. ambiente de testes declarado: ``EXPOGO_TEST_ENV=1``;
  2. driver PostgreSQL, em ``localhost``/``127.0.0.1``/``::1``;
  3. nome do banco terminado em ``_test`` **e** repetido em
     ``EXPOGO_TEST_DB_CONFIRM`` (confirmação explícita);
  4. diferente do banco do painel: nem ``expogo_admin``, nem o mesmo
     host/porta/banco de ``EXPOGO_ADMIN_DATABASE_URL``;
  5. o banco tem a tabela-marcador ``expogo_disposable_test_marker`` com o
     próprio nome. Ela só é criada pelo container descartável
     (``docker-compose.test.yml``, ``tests/pg_test_marker.sql``); o banco
     real nunca a tem, e ela não faz parte dos modelos (``drop_all`` e o
     ``downgrade`` não a removem).

Outro SQLite que não o em memória também é recusado.
"""

from __future__ import annotations

from collections.abc import Mapping

from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url

MEMORY_URL = "sqlite:///:memory:"
MARKER_TABLE = "expogo_disposable_test_marker"
_LOOPBACK = {"localhost", "127.0.0.1", "::1"}
_PROTECTED_NAMES = {"expogo_admin"}


class UnsafeTestDatabase(RuntimeError):
    pass


def _target(url: str) -> tuple[str, int, str]:
    parsed = make_url(url)
    return (parsed.host or "", parsed.port or 5432, parsed.database or "")


def check_settings(url: str, env: Mapping[str, str]) -> None:
    """Condições 1 a 4 (sem conexão)."""
    if url == MEMORY_URL:
        return
    parsed = make_url(url)
    if parsed.get_backend_name() != "postgresql":
        raise UnsafeTestDatabase(
            "banco de testes: só SQLite em memória ou PostgreSQL descartável"
        )
    if env.get("EXPOGO_TEST_ENV") != "1":
        raise UnsafeTestDatabase("defina EXPOGO_TEST_ENV=1 para usar PostgreSQL")
    if (parsed.host or "") not in _LOOPBACK:
        raise UnsafeTestDatabase("o PostgreSQL de testes precisa ser local")
    name = parsed.database or ""
    if not name.endswith("_test") or name in _PROTECTED_NAMES:
        raise UnsafeTestDatabase(f"banco {name!r} não é um banco de testes")
    if env.get("EXPOGO_TEST_DB_CONFIRM") != name:
        raise UnsafeTestDatabase(
            f"confirme o banco descartável: EXPOGO_TEST_DB_CONFIRM={name}"
        )
    admin_url = env.get("EXPOGO_ADMIN_DATABASE_URL")
    if admin_url and _target(admin_url) == _target(url):
        raise UnsafeTestDatabase("o banco de testes é o banco do painel")


def check_marker(url: str) -> None:
    """Condição 5: a tabela-marcador, com o nome do próprio banco."""
    if url == MEMORY_URL:
        return
    engine = create_engine(url)
    try:
        with engine.connect() as conn:
            exists = conn.execute(
                text("SELECT to_regclass(:t) IS NOT NULL"), {"t": MARKER_TABLE}
            ).scalar_one()
            if not exists:
                raise UnsafeTestDatabase(
                    f"sem a tabela {MARKER_TABLE}: não é o banco descartável"
                )
            marked = conn.execute(
                text(
                    f"SELECT count(*) FROM {MARKER_TABLE} "
                    "WHERE database_name = current_database()"
                )
            ).scalar_one()
            if marked != 1:
                raise UnsafeTestDatabase("marcador de outro banco")
    finally:
        engine.dispose()


def ensure_disposable(url: str, env: Mapping[str, str]) -> None:
    check_settings(url, env)
    check_marker(url)
