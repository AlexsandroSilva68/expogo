from __future__ import annotations

import os
import re
from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.admins import create_admin
from app.config import Settings
from app.mailer import MemoryMailer
from app.main import create_app
from app.models import Base

from .db_guard import ensure_disposable

ADMIN_EMAIL = "admin@expogo.test"
ADMIN_PASSWORD = "senha-de-teste-forte"

_CSRF = re.compile(r'name="csrf" value="([^"]+)"')


def csrf_from(html: str) -> str:
    match = _CSRF.search(html)
    assert match, "página sem token CSRF"
    return match.group(1)


#: Banco dos testes: SQLite em memória por padrão; com esta variável, um
#: PostgreSQL **descartável** (o esquema é apagado e recriado a cada teste).
TEST_DATABASE_URL = os.environ.get(
    "EXPOGO_ADMIN_TEST_DATABASE_URL", "sqlite:///:memory:"
)
# Antes de qualquer teste: um banco que não seja comprovadamente descartável
# interrompe a sessão inteira (ver tests/db_guard.py).
ensure_disposable(TEST_DATABASE_URL, os.environ)
#: Tabelas com nomes antigos, que um banco de testes reaproveitado ainda pode
#: ter e que impediriam o `drop_all` (dependem de tabelas atuais).
_OLD_TABLES = ("exhibitor_imports",)


@pytest.fixture
def mailer() -> MemoryMailer:
    """Entrega de e-mails dos testes: guarda as mensagens em memória."""
    return MemoryMailer()


@pytest.fixture
def app(tmp_path, mailer):
    ensure_disposable(TEST_DATABASE_URL, os.environ)
    settings = Settings(
        database_url=TEST_DATABASE_URL,
        secret_key="x" * 40,
        storage_dir=str(tmp_path / "plantas"),
        cookie_secure=False,
    )
    application = create_app(settings, mailer=mailer)
    with application.state.engine.begin() as conn:
        for name in _OLD_TABLES:
            conn.execute(text(f"DROP TABLE IF EXISTS {name}"))
    Base.metadata.drop_all(application.state.engine)
    Base.metadata.create_all(application.state.engine)
    yield application
    application.state.engine.dispose()


@pytest.fixture
def db(app) -> Iterator[Session]:
    session = app.state.session_factory()
    yield session
    session.close()


@pytest.fixture
def admin(db):
    user = create_admin(db, ADMIN_EMAIL, ADMIN_PASSWORD)
    db.commit()
    return user


@pytest.fixture
def client(app) -> Iterator[TestClient]:
    with TestClient(app, base_url="http://testserver") as c:
        yield c


@pytest.fixture
def logged(client, admin) -> TestClient:
    page = client.get("/admin/login")
    response = client.post(
        "/admin/login",
        data={
            "csrf": csrf_from(page.text),
            "email": ADMIN_EMAIL,
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert response.status_code == 303
    return client


def csrf_of(client: TestClient, path: str = "/admin/edicoes") -> str:
    return csrf_from(client.get(path).text)
