"""Autenticação administrativa: login, sessão, CSRF e logout."""

from __future__ import annotations

import pytest

from app.config import ConfigError, Settings
from app.security import hash_password, verify_password

from .conftest import ADMIN_EMAIL, ADMIN_PASSWORD, csrf_from, csrf_of


def test_senha_guardada_so_como_hash_argon2(admin):
    assert admin.password_hash.startswith("$argon2id$")
    assert ADMIN_PASSWORD not in admin.password_hash
    assert verify_password(admin.password_hash, ADMIN_PASSWORD)
    assert not verify_password(admin.password_hash, "outra-senha-qualquer")
    assert not verify_password(None, ADMIN_PASSWORD)


def test_senha_curta_e_recusada():
    with pytest.raises(ValueError):
        hash_password("curta")


def test_painel_exige_login(client):
    for path in ["/admin/edicoes", "/admin/edicoes/nova", "/admin/edicoes/1"]:
        response = client.get(path, follow_redirects=False)
        assert response.status_code == 303, path
        assert response.headers["location"] == "/admin/login"


def test_login_correto_abre_o_painel(logged):
    page = logged.get("/admin/edicoes")
    assert page.status_code == 200
    assert "Edições da feira" in page.text
    assert ADMIN_EMAIL in page.text


@pytest.mark.parametrize(
    ("email", "password"),
    [
        (ADMIN_EMAIL, "senha-errada-123456"),
        ("ninguem@expogo.test", ADMIN_PASSWORD),
    ],
)
def test_login_errado_tem_mensagem_unica(client, admin, email, password):
    page = client.get("/admin/login")
    response = client.post(
        "/admin/login",
        data={"csrf": csrf_from(page.text), "email": email, "password": password},
    )
    assert response.status_code == 401
    assert "E-mail ou senha incorretos." in response.text
    assert client.get("/admin/edicoes", follow_redirects=False).status_code == 303


def test_administrador_inativo_nao_entra(client, admin, db):
    admin.is_active = False
    db.merge(admin)
    db.commit()
    page = client.get("/admin/login")
    response = client.post(
        "/admin/login",
        data={
            "csrf": csrf_from(page.text),
            "email": ADMIN_EMAIL,
            "password": ADMIN_PASSWORD,
        },
    )
    assert response.status_code == 401


def test_login_sem_csrf_e_recusado(client, admin):
    client.get("/admin/login")
    response = client.post(
        "/admin/login",
        data={"csrf": "forjado", "email": ADMIN_EMAIL, "password": ADMIN_PASSWORD},
    )
    assert response.status_code == 403


def test_sessao_e_renovada_no_login(client, admin):
    page = client.get("/admin/login")
    anonimo = client.cookies.get("expogo_admin")
    client.post(
        "/admin/login",
        data={
            "csrf": csrf_from(page.text),
            "email": ADMIN_EMAIL,
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert client.cookies.get("expogo_admin") != anonimo
    # O token CSRF da sessão anônima não vale mais.
    response = client.post(
        "/admin/edicoes",
        data={"csrf": csrf_from(page.text), "slug": "x-1", "name": "X"},
    )
    assert response.status_code == 403


def test_logout_encerra_a_sessao(logged):
    token = csrf_of(logged)
    response = logged.post(
        "/admin/logout", data={"csrf": token}, follow_redirects=False
    )
    assert response.status_code == 303
    assert logged.get("/admin/edicoes", follow_redirects=False).status_code == 303


def test_logout_exige_csrf(logged):
    response = logged.post("/admin/logout", data={"csrf": "x"})
    assert response.status_code == 403
    assert logged.get("/admin/edicoes").status_code == 200


def test_config_recusa_segredo_fraco_banco_ou_armazenamento_ausente():
    with pytest.raises(ConfigError):
        Settings(database_url="sqlite://", secret_key="curto", storage_dir="p")
    with pytest.raises(ConfigError):
        Settings(database_url="", secret_key="x" * 40, storage_dir="p")
    with pytest.raises(ConfigError):
        Settings(database_url="sqlite://", secret_key="x" * 40)


def test_cookie_de_sessao_seguro_por_padrao():
    settings = Settings(
        database_url="sqlite://", secret_key="x" * 40, storage_dir="p"
    )
    assert settings.cookie_secure is True


def test_sem_documentacao_publica_da_api(client):
    for path in ["/docs", "/redoc", "/openapi.json"]:
        assert client.get(path).status_code == 404


def test_health(client):
    assert client.get("/health").json() == {"status": "ok"}
