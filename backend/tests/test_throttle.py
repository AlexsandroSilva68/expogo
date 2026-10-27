"""Limite de tentativas de login (por e-mail e por IP)."""

from __future__ import annotations

from datetime import timedelta

import pytest

from app import models, throttle

from .conftest import ADMIN_EMAIL, ADMIN_PASSWORD, csrf_from


def tentar(client, email, password):
    page = client.get("/admin/login")
    return client.post(
        "/admin/login",
        data={"csrf": csrf_from(page.text), "email": email, "password": password},
        follow_redirects=False,
    )


@pytest.fixture
def relogio(monkeypatch):
    """Relógio controlado: `relogio["agora"]` avança o tempo do servidor."""
    estado = {"agora": models.utcnow()}
    monkeypatch.setattr(models, "utcnow", lambda: estado["agora"])
    return estado


def test_cinco_falhas_bloqueiam_ate_a_senha_certa(client, admin, relogio):
    for _ in range(throttle.MAX_FAILURES_PER_EMAIL):
        assert tentar(client, ADMIN_EMAIL, "senha-errada-123").status_code == 401
    bloqueado = tentar(client, ADMIN_EMAIL, ADMIN_PASSWORD)
    assert bloqueado.status_code == 429
    assert "Muitas tentativas" in bloqueado.text
    assert client.get("/admin/edicoes", follow_redirects=False).status_code == 303


def test_bloqueio_expira_depois_da_janela(client, admin, relogio):
    for _ in range(throttle.MAX_FAILURES_PER_EMAIL):
        tentar(client, ADMIN_EMAIL, "senha-errada-123")
    assert tentar(client, ADMIN_EMAIL, ADMIN_PASSWORD).status_code == 429
    relogio["agora"] += throttle.WINDOW + timedelta(seconds=1)
    assert tentar(client, ADMIN_EMAIL, ADMIN_PASSWORD).status_code == 303


def test_login_certo_zera_as_falhas(client, admin, relogio):
    for _ in range(throttle.MAX_FAILURES_PER_EMAIL - 1):
        tentar(client, ADMIN_EMAIL, "senha-errada-123")
    assert tentar(client, ADMIN_EMAIL, ADMIN_PASSWORD).status_code == 303
    client.cookies.clear()
    for _ in range(throttle.MAX_FAILURES_PER_EMAIL - 1):
        assert tentar(client, ADMIN_EMAIL, "senha-errada-123").status_code == 401
    assert tentar(client, ADMIN_EMAIL, ADMIN_PASSWORD).status_code == 303


def test_email_inexistente_tambem_bloqueia(client, admin, relogio):
    """O bloqueio não revela se o e-mail existe."""
    for _ in range(throttle.MAX_FAILURES_PER_EMAIL):
        tentar(client, "ninguem@expogo.test", "qualquer-coisa-123")
    resposta = tentar(client, "ninguem@expogo.test", "qualquer-coisa-123")
    assert resposta.status_code == 429


def test_limite_por_ip_com_emails_diferentes(client, admin, relogio):
    for i in range(throttle.MAX_FAILURES_PER_IP):
        tentar(client, f"pessoa{i}@expogo.test", "senha-errada-123")
    assert tentar(client, ADMIN_EMAIL, ADMIN_PASSWORD).status_code == 429


def test_falhas_antigas_sao_descartadas(client, admin, relogio, db):
    for _ in range(3):
        tentar(client, ADMIN_EMAIL, "senha-errada-123")
    relogio["agora"] += throttle.WINDOW + timedelta(minutes=1)
    tentar(client, ADMIN_EMAIL, "senha-errada-123")
    db.expire_all()
    restantes = db.query(models.LoginAttempt).count()
    assert restantes == 1, "só a falha dentro da janela continua guardada"
