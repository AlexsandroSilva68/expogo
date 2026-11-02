"""Proteção do banco dos testes (F6.1): nada destrutivo fora de um banco
comprovadamente descartável."""

from __future__ import annotations

import pytest

from .db_guard import MEMORY_URL, UnsafeTestDatabase, check_settings

PG = "postgresql+psycopg://expogo_test@127.0.0.1:55433/expogo_f61_test"
ENV = {"EXPOGO_TEST_ENV": "1", "EXPOGO_TEST_DB_CONFIRM": "expogo_f61_test"}


def test_sqlite_em_memoria_e_permitido():
    check_settings(MEMORY_URL, {})


def test_postgresql_descartavel_com_todas_as_condicoes():
    check_settings(PG, ENV)


@pytest.mark.parametrize(
    "url, env, motivo",
    [
        ("sqlite:///painel.db", ENV, "outro SQLite"),
        (PG, {**ENV, "EXPOGO_TEST_ENV": ""}, "ambiente de testes não declarado"),
        (PG, {"EXPOGO_TEST_ENV": "1"}, "sem confirmação do nome"),
        (PG, {**ENV, "EXPOGO_TEST_DB_CONFIRM": "outro_test"}, "confirmação de outro banco"),
        (PG.replace("127.0.0.1", "db.exemplo.com"), ENV, "host remoto"),
        (PG.replace("expogo_f61_test", "expogo_admin"),
         {**ENV, "EXPOGO_TEST_DB_CONFIRM": "expogo_admin"}, "banco do painel"),
        (PG.replace("expogo_f61_test", "expogo_dados"),
         {**ENV, "EXPOGO_TEST_DB_CONFIRM": "expogo_dados"}, "nome sem _test"),
        (PG, {**ENV, "EXPOGO_ADMIN_DATABASE_URL": PG}, "mesmo banco do painel"),
    ],
)
def test_recusa(url, env, motivo):
    with pytest.raises(UnsafeTestDatabase):
        check_settings(url, env)
