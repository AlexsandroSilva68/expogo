"""Contas externas (F6.1): cadastro, verificação de e-mail, login,
sessões (expiração, revogação individual e global, renovação, portal com
sessão única) e recuperação de senha."""

from __future__ import annotations

from sqlalchemy import func, select

from app import identity
from app.mailer import MailKind
from app.main import create_app
from app.models import AppUser, SessionPurpose, UserSession, UserToken

from .identity_support import (
    API,
    PASSWORD,
    auth,
    expire,
    login,
    register,
    verified_account,
)

# ------------------------------------------------------------------ cadastro


def test_cadastro_valido_cria_conta_pendente_e_envia_verificacao(client, db, mailer):
    response = register(client, "  Comprador@Exemplo.COM ", "Maria Silva")
    assert response.status_code == 202
    assert response.json() == {"status": "accepted"}
    user = db.scalar(select(AppUser))
    assert user.email == "comprador@exemplo.com"  # normalizado
    assert user.name == "Maria Silva"
    assert user.email_verified_at is None
    assert user.password_hash.startswith("$argon2id$")
    assert PASSWORD not in user.password_hash
    message = mailer.last(MailKind.VERIFY_EMAIL, "comprador@exemplo.com")
    # O banco guarda só o hash do token enviado.
    stored = db.scalar(select(UserToken))
    assert stored.token_hash == identity.secret_hash(message.token)
    assert message.token not in stored.token_hash


def test_email_duplicado_nao_cria_conta_e_responde_igual(client, db, mailer):
    primeiro = register(client, "dup@exemplo.com")
    segundo = register(client, "DUP@exemplo.com ", "Outra pessoa", "outra-senha-forte")
    assert (primeiro.status_code, primeiro.json()) == (segundo.status_code, segundo.json())
    assert db.scalar(select(func.count(AppUser.id))) == 1
    # O dono do e-mail é avisado; ninguém recebe um token novo.
    assert mailer.outbox[-1].kind == MailKind.ACCOUNT_EXISTS
    assert mailer.outbox[-1].token is None


def test_senha_invalida_e_email_invalido(client, db):
    curta = register(client, "a@exemplo.com", password="curta")
    assert curta.status_code == 422
    assert curta.json()["error"]["code"] == "invalid_password"
    longa = register(client, "a@exemplo.com", password="x" * 300)
    assert longa.json()["error"]["code"] == "invalid_password"
    sem_arroba = register(client, "sem-arroba")
    assert sem_arroba.json()["error"]["code"] == "invalid_email"
    assert db.scalar(select(func.count(AppUser.id))) == 0


def test_campos_extras_sao_recusados(client, db):
    response = client.post(
        f"{API}/auth/register",
        json={"name": "X", "email": "x@exemplo.com", "password": PASSWORD,
              "is_active": True, "role": "responsavel"},
    )
    assert response.status_code == 422
    assert db.scalar(select(func.count(AppUser.id))) == 0


def test_sem_provedor_de_email_nada_e_simulado(tmp_path):
    """Produção sem provedor: 503, sem criar conta e sem fingir envio."""
    from fastapi.testclient import TestClient

    from app.config import Settings
    from app.models import Base

    from .conftest import TEST_DATABASE_URL

    if not TEST_DATABASE_URL.startswith("sqlite"):
        import pytest

        pytest.skip("usa um banco SQLite próprio")
    settings = Settings(
        database_url=f"sqlite:///{tmp_path / 'semmail.db'}",
        secret_key="x" * 40,
        storage_dir=str(tmp_path / "plantas"),
        cookie_secure=False,
    )
    app = create_app(settings)  # sem mailer: UnconfiguredMailer
    Base.metadata.create_all(app.state.engine)
    with TestClient(app) as c:
        for path, body in [
            ("/auth/register", {"name": "X", "email": "x@exemplo.com", "password": PASSWORD}),
            ("/auth/password/forgot", {"email": "x@exemplo.com"}),
            ("/auth/email/resend", {"email": "x@exemplo.com"}),
        ]:
            response = c.post(f"{API}{path}", json=body)
            assert response.status_code == 503, path
            assert response.json()["error"]["code"] == "email_unavailable"
        with app.state.session_factory() as s:
            assert s.scalar(select(func.count(AppUser.id))) == 0
    app.state.engine.dispose()


# --------------------------------------------------------------- verificação


def test_verificacao_de_email_uso_unico(client, db, mailer):
    register(client, "v@exemplo.com")
    token = mailer.last(MailKind.VERIFY_EMAIL).token
    assert client.post(f"{API}/auth/email/verify", json={"token": token}).status_code == 200
    db.expire_all()
    assert db.scalar(select(AppUser)).email_verified_at is not None
    again = client.post(f"{API}/auth/email/verify", json={"token": token})
    assert again.status_code == 400
    assert again.json()["error"]["code"] == "invalid_token"


def test_verificacao_expirada_e_token_inventado(client, db, mailer):
    register(client, "v@exemplo.com")
    token = mailer.last(MailKind.VERIFY_EMAIL).token
    expire(db, UserToken)
    assert client.post(f"{API}/auth/email/verify", json={"token": token}).status_code == 400
    assert client.post(f"{API}/auth/email/verify", json={"token": "inventado"}).status_code == 400
    db.expire_all()
    assert db.scalar(select(AppUser)).email_verified_at is None


def test_reenvio_invalida_o_token_anterior_e_nao_enumera(client, db, mailer):
    register(client, "v@exemplo.com")
    antigo = mailer.last(MailKind.VERIFY_EMAIL).token
    existe = client.post(f"{API}/auth/email/resend", json={"email": "v@exemplo.com"})
    nao_existe = client.post(f"{API}/auth/email/resend", json={"email": "ninguem@exemplo.com"})
    assert (existe.status_code, existe.json()) == (nao_existe.status_code, nao_existe.json())
    novo = mailer.last(MailKind.VERIFY_EMAIL).token
    assert novo != antigo
    assert client.post(f"{API}/auth/email/verify", json={"token": antigo}).status_code == 400
    assert client.post(f"{API}/auth/email/verify", json={"token": novo}).status_code == 200


# --------------------------------------------------------------------- login


def test_login_e_logout(client, mailer):
    verified_account(client, mailer, "c@exemplo.com", "Carla")
    response = client.post(f"{API}/auth/login", json={"email": "C@Exemplo.com", "password": PASSWORD})
    assert response.status_code == 200
    body = response.json()
    assert body["token_type"] == "Bearer" and body["purpose"] == "mobile"
    token = body["access_token"]
    me = client.get(f"{API}/me", headers=auth(token))
    assert me.status_code == 200
    assert me.json()["email"] == "c@exemplo.com" and me.json()["email_verified"]
    assert client.post(f"{API}/auth/logout", headers=auth(token)).status_code == 204
    after = client.get(f"{API}/me", headers=auth(token))
    assert after.status_code == 401
    assert after.headers["www-authenticate"] == "Bearer"


def test_login_errado_nao_diz_o_motivo(client, mailer):
    verified_account(client, mailer, "c@exemplo.com")
    senha_errada = client.post(f"{API}/auth/login", json={"email": "c@exemplo.com", "password": "senha-errada-123"})
    sem_conta = client.post(f"{API}/auth/login", json={"email": "x@exemplo.com", "password": PASSWORD})
    assert senha_errada.status_code == sem_conta.status_code == 401
    assert senha_errada.json() == sem_conta.json()


def test_email_nao_verificado_nao_entra(client):
    register(client, "p@exemplo.com")
    response = client.post(f"{API}/auth/login", json={"email": "p@exemplo.com", "password": PASSWORD})
    assert response.status_code == 403
    assert response.json()["error"]["code"] == "email_not_verified"


def test_conta_inativa_nao_entra_e_perde_as_sessoes(client, db, mailer):
    verified_account(client, mailer, "i@exemplo.com")
    token = login(client, "i@exemplo.com")
    user = db.scalar(select(AppUser))
    identity.deactivate_user(db, user)
    db.commit()
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 401
    response = client.post(f"{API}/auth/login", json={"email": "i@exemplo.com", "password": PASSWORD})
    assert response.status_code == 403
    assert response.json()["error"]["code"] == "account_disabled"


def test_conta_inativa_com_sessao_ainda_nao_revogada_e_barrada(client, db, mailer):
    """Mesmo sem revogar as sessões, a conta inativa é conferida a cada
    requisição."""
    verified_account(client, mailer, "i@exemplo.com")
    token = login(client, "i@exemplo.com")
    user = db.scalar(select(AppUser))
    user.is_active = False
    db.commit()
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 401


def test_limite_de_tentativas_de_login(client, mailer):
    verified_account(client, mailer, "t@exemplo.com")
    for _ in range(5):
        r = client.post(f"{API}/auth/login", json={"email": "t@exemplo.com", "password": "errada-errada"})
        assert r.status_code == 401
    # Bloqueado: nem a senha certa é conferida.
    r = client.post(f"{API}/auth/login", json={"email": "t@exemplo.com", "password": PASSWORD})
    assert r.status_code == 429


# ------------------------------------------------------------------- sessões


def test_token_invalido_e_cabecalho_malformado(client):
    for header in [{}, {"Authorization": "Bearer"}, {"Authorization": "Basic abc"},
                   auth("token-inventado")]:
        assert client.get(f"{API}/me", headers=header).status_code == 401


def test_sessao_expirada(client, db, mailer):
    verified_account(client, mailer, "e@exemplo.com")
    token = login(client, "e@exemplo.com")
    expire(db, UserSession)
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 401


def test_validade_das_sessoes(db, client, mailer):
    verified_account(client, mailer, "e@exemplo.com")
    user = db.scalar(select(AppUser))
    auth = identity.Authentication(user, user.auth_generation)
    _, mobile = identity.create_session(db, auth, SessionPurpose.MOBILE)
    _, portal = identity.create_session(db, auth, SessionPurpose.PORTAL)
    assert (mobile.expires_at - mobile.created_at).days == 30
    assert (portal.expires_at - portal.created_at).total_seconds() == 8 * 3600
    # Só o hash fica no banco.
    assert len(mobile.token_hash) == 64


def test_revogacao_individual_so_da_propria_conta(client, mailer):
    verified_account(client, mailer, "a@exemplo.com")
    verified_account(client, mailer, "b@exemplo.com")
    a1, a2 = login(client, "a@exemplo.com"), login(client, "a@exemplo.com")
    b1 = login(client, "b@exemplo.com")
    sessoes = client.get(f"{API}/auth/sessions", headers=auth(a1)).json()["sessions"]
    assert len(sessoes) == 2
    outra = next(s for s in sessoes if not s["current"])
    # A conta B não revoga sessões da A (404, como se não existisse).
    assert client.delete(f"{API}/auth/sessions/{outra['session_id']}", headers=auth(b1)).status_code == 404
    assert client.get(f"{API}/me", headers=auth(a2)).status_code == 200
    assert client.delete(f"{API}/auth/sessions/{outra['session_id']}", headers=auth(a1)).status_code == 204
    assert client.get(f"{API}/me", headers=auth(a2)).status_code == 401
    assert client.get(f"{API}/me", headers=auth(a1)).status_code == 200


def test_revogacao_global(client, mailer):
    verified_account(client, mailer, "g@exemplo.com")
    verified_account(client, mailer, "h@exemplo.com")
    tokens = [login(client, "g@exemplo.com") for _ in range(3)]
    outro = login(client, "h@exemplo.com")
    assert client.post(f"{API}/auth/sessions/revoke-all", headers=auth(tokens[0])).status_code == 204
    for token in tokens:
        assert client.get(f"{API}/me", headers=auth(token)).status_code == 401
    # Outras contas não são afetadas.
    assert client.get(f"{API}/me", headers=auth(outro)).status_code == 200


def test_renovacao_troca_o_token(client, mailer):
    verified_account(client, mailer, "r@exemplo.com")
    antigo = login(client, "r@exemplo.com")
    response = client.post(f"{API}/auth/session/refresh", headers=auth(antigo))
    assert response.status_code == 200
    novo = response.json()["access_token"]
    assert novo != antigo
    assert client.get(f"{API}/me", headers=auth(antigo)).status_code == 401
    assert client.get(f"{API}/me", headers=auth(novo)).status_code == 200
    # Renovar de novo com o token antigo não funciona.
    assert client.post(f"{API}/auth/session/refresh", headers=auth(antigo)).status_code == 401


# ---------------------------------------------------- recuperação de senha


def test_recuperacao_troca_a_senha_e_revoga_as_sessoes(client, db, mailer):
    verified_account(client, mailer, "rec@exemplo.com")
    sessoes = [login(client, "rec@exemplo.com") for _ in range(2)]
    assert client.post(f"{API}/auth/password/forgot", json={"email": "rec@exemplo.com"}).status_code == 202
    message = mailer.last(MailKind.RESET_PASSWORD, "rec@exemplo.com")
    assert PASSWORD not in str(message)  # nenhuma senha vai por e-mail
    nova = "uma-senha-nova-forte"
    response = client.post(f"{API}/auth/password/reset", json={"token": message.token, "new_password": nova})
    assert response.status_code == 204
    for token in sessoes:
        assert client.get(f"{API}/me", headers=auth(token)).status_code == 401
    assert client.post(f"{API}/auth/login", json={"email": "rec@exemplo.com", "password": PASSWORD}).status_code == 401
    login(client, "rec@exemplo.com", nova)
    # Uso único.
    again = client.post(f"{API}/auth/password/reset", json={"token": message.token, "new_password": "mais-uma-senha-forte"})
    assert again.status_code == 400


def test_recuperacao_nao_enumera_e_limita_pedidos(client, mailer):
    verified_account(client, mailer, "rec@exemplo.com")
    antes = len(mailer.outbox)
    existe = client.post(f"{API}/auth/password/forgot", json={"email": "rec@exemplo.com"})
    nao_existe = client.post(f"{API}/auth/password/forgot", json={"email": "ninguem@exemplo.com"})
    assert (existe.status_code, existe.json()) == (nao_existe.status_code, nao_existe.json())
    assert len(mailer.outbox) == antes + 1  # só a conta real recebe
    for _ in range(2):
        client.post(f"{API}/auth/password/forgot", json={"email": "rec@exemplo.com"})
    assert client.post(f"{API}/auth/password/forgot", json={"email": "rec@exemplo.com"}).status_code == 429


def test_recuperacao_expirada_e_senha_curta_nao_gasta_o_link(client, db, mailer):
    verified_account(client, mailer, "rec@exemplo.com")
    client.post(f"{API}/auth/password/forgot", json={"email": "rec@exemplo.com"})
    token = mailer.last(MailKind.RESET_PASSWORD).token
    curta = client.post(f"{API}/auth/password/reset", json={"token": token, "new_password": "curta"})
    assert curta.status_code == 422
    expire(db, UserToken, token_hash=identity.secret_hash(token))
    expirado = client.post(f"{API}/auth/password/reset", json={"token": token, "new_password": "senha-nova-bem-forte"})
    assert expirado.status_code == 400


def test_novo_pedido_invalida_o_link_anterior(client, mailer):
    verified_account(client, mailer, "rec@exemplo.com")
    client.post(f"{API}/auth/password/forgot", json={"email": "rec@exemplo.com"})
    primeiro = mailer.last(MailKind.RESET_PASSWORD).token
    client.post(f"{API}/auth/password/forgot", json={"email": "rec@exemplo.com"})
    r = client.post(f"{API}/auth/password/reset", json={"token": primeiro, "new_password": "senha-nova-bem-forte"})
    assert r.status_code == 400


def test_painel_continua_isolado_das_contas_externas(logged):
    """O cookie do painel não autentica a API, e a credencial do
    administrador não abre sessão de conta externa."""
    from .conftest import ADMIN_EMAIL, ADMIN_PASSWORD

    assert logged.get(f"{API}/me").status_code == 401
    r = logged.post(f"{API}/auth/login", json={"email": ADMIN_EMAIL, "password": ADMIN_PASSWORD})
    assert r.status_code == 401
    # O painel segue funcionando com a sessão dele.
    assert logged.get("/admin/edicoes", follow_redirects=False).status_code == 200
