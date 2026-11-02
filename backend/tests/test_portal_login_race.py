"""Login no Portal do Expositor × suspensão do espaço e revogação do acesso
principal (correção da janela de concorrência de `portal_login`).

A conferência "é o acesso principal ativo de um espaço ativo" é feita
dentro de `identity.create_session`, **com a conta travada**
(`api_exhibitors.open_portal_session`). A suspensão e a revogação travam a
mesma conta antes de confirmar e encerram as sessões de portal de quem
ficou sem espaço ativo.

Testes determinísticos no PostgreSQL (só lá há disputa real): a primeira
transação fica aberta, e o teste confirma em `pg_locks` que a segunda está
esperando a trava antes de deixar a primeira confirmar. Os testes de
falha de commit rodam também no SQLite.
"""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select

from app import api_exhibitors, identity
from app import exhibitor_access as access
from app.models import AdminUser, AppUser, ExhibitorSpace, SessionPurpose, UserSession

from .conftest import TEST_DATABASE_URL
from .identity_support import (
    API,
    PASSWORD,
    accept,
    auth,
    invite_owner,
    login,
    owner_with_portal,
    portal_login,
    world,
)
from .test_panel_transactions import armed  # noqa: F401 (fixture)

so_postgres = pytest.mark.skipif(
    TEST_DATABASE_URL.startswith("sqlite"),
    reason="concorrência real só no PostgreSQL descartável",
)

EMAIL = "dono@a.com"


def portal_ativas(db, email: str = EMAIL) -> int:
    db.expire_all()
    return db.scalar(
        select(func.count(UserSession.id))
        .join(AppUser, AppUser.id == UserSession.user_id)
        .where(AppUser.email == email, UserSession.purpose == SessionPurpose.PORTAL,
               UserSession.revoked_at.is_(None))
    )


def _login(email: str = EMAIL):
    """O login do portal sem HTTP: autenticação e `open_portal_session`
    (o mesmo código da rota), na sessão do teste."""
    def f(session):
        auth_ = identity.authenticate(session, email, PASSWORD, "127.0.0.1")
        api_exhibitors.open_portal_session(session, auth_)
    return f


def _suspender(space_id: int, admin_id: int):
    def f(session):
        access.suspend_space(session, session.get(ExhibitorSpace, space_id),
                             session.get(AdminUser, admin_id))
    return f


def _revogar_acesso(space_id: int, admin_id: int):
    def f(session):
        access.revoke_owner(session, session.get(ExhibitorSpace, space_id),
                            session.get(AdminUser, admin_id))
    return f


def _em_ordem(app, primeiro, segundo):
    from .test_web_space_actions_concurrency import _em_ordem as em_ordem

    return em_ordem(app, primeiro, segundo)


def _dono_de_dois(client, db, mailer, w) -> str:
    portal = owner_with_portal(client, db, mailer, w, w.space_a, EMAIL)
    t = login(client, EMAIL)
    assert accept(client, t, invite_owner(db, mailer, w, w.space_b, EMAIL)).status_code == 200
    return portal


# ============================================ um único espaço: as duas ordens


@so_postgres
def test_login_antes_da_suspensao_a_suspensao_encerra_a_sessao(app, client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, EMAIL)
    esperou, resultado = _em_ordem(app, _login(), _suspender(w.space_a.id, w.admin.id))
    assert esperou, "a suspensão deveria esperar o login (trava da conta)"
    assert resultado == {"ok": True}
    # A sessão criada pelo login (e a anterior) estão encerradas.
    assert portal_ativas(db) == 0
    assert portal_login(client, EMAIL).json()["error"]["code"] == "portal_not_allowed"


@so_postgres
def test_suspensao_antes_do_login_o_login_e_recusado(app, client, db, mailer):
    """A ordem da janela original: sem a correção, o login conferia o espaço
    ainda ativo antes da trava e criava a sessão depois da suspensão."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, EMAIL)
    esperou, resultado = _em_ordem(app, _suspender(w.space_a.id, w.admin.id), _login())
    assert esperou, "o login deveria esperar a suspensão (trava da conta)"
    assert resultado == {"erro": "portal_not_allowed"}
    # Nenhuma sessão de portal: a anterior continua encerrada, nada novo.
    assert portal_ativas(db) == 0


@so_postgres
def test_login_e_revogacao_do_acesso_principal_nas_duas_ordens(app, client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, EMAIL)
    esperou, resultado = _em_ordem(app, _login(), _revogar_acesso(w.space_a.id, w.admin.id))
    assert esperou and resultado == {"ok": True}
    assert portal_ativas(db) == 0

    # De novo acesso principal (novo convite) e a ordem inversa.
    t = login(client, EMAIL)
    assert accept(client, t, invite_owner(db, mailer, w, w.space_a, EMAIL)).status_code == 200
    assert portal_login(client, EMAIL).status_code == 200
    esperou, resultado = _em_ordem(app, _revogar_acesso(w.space_a.id, w.admin.id), _login())
    assert esperou and resultado == {"erro": "portal_not_allowed"}
    assert portal_ativas(db) == 0


# ================================================ vários espaços: acesso mantido


@so_postgres
def test_varios_espacos_suspensao_aberta_nao_bloqueia_nem_derruba_o_login(
        app, client, db, mailer):
    """Com outro espaço ativo, a suspensão não encerra o portal (nem trava a
    conta): o login, antes ou depois dela, continua valendo para o outro
    espaço."""
    w = world(db)
    _dono_de_dois(client, db, mailer, w)
    for primeiro_e_o_login in (True, False):
        s1 = app.state.session_factory()
        s2 = app.state.session_factory()
        try:
            if primeiro_e_o_login:
                _login()(s1)
                _suspender(w.space_a.id, w.admin.id)(s2)  # não espera
                s2.commit()
                s1.commit()
            else:
                _suspender(w.space_a.id, w.admin.id)(s1)
                _login()(s2)  # não espera: o espaço B continua ativo
                s2.commit()
                s1.commit()
        finally:
            s1.close()
            s2.close()
        assert portal_ativas(db) == 1
        access.enable_space(db, db.get(ExhibitorSpace, w.space_a.id), w.admin)
        db.commit()
    token = portal_login(client, EMAIL).json()["access_token"]
    access.suspend_space(db, db.get(ExhibitorSpace, w.space_a.id), w.admin)
    db.commit()
    equipe = f"{API}/portal/exhibitors/{{}}/team"
    assert client.get(equipe.format(w.space_b.public_id), headers=auth(token)).status_code == 200
    r = client.get(equipe.format(w.space_a.public_id), headers=auth(token))
    assert r.json()["error"]["code"] == "space_unavailable"


@so_postgres
def test_varios_espacos_suspender_o_ultimo_ativo_em_ordem(app, client, db, mailer):
    """Com o espaço B já suspenso, suspender A tira o último espaço ativo:
    volta a valer a coordenação pela trava da conta, nas duas ordens."""
    w = world(db)
    _dono_de_dois(client, db, mailer, w)
    access.suspend_space(db, db.get(ExhibitorSpace, w.space_b.id), w.admin)
    db.commit()
    esperou, resultado = _em_ordem(app, _login(), _suspender(w.space_a.id, w.admin.id))
    assert esperou and resultado == {"ok": True}
    assert portal_ativas(db) == 0
    access.enable_space(db, db.get(ExhibitorSpace, w.space_a.id), w.admin)
    db.commit()
    esperou, resultado = _em_ordem(app, _suspender(w.space_a.id, w.admin.id), _login())
    assert esperou and resultado == {"erro": "portal_not_allowed"}
    assert portal_ativas(db) == 0


# ================================================== falha de commit (SQLite e PG)


@pytest.fixture
def api_client(app, armed):
    """Cliente que devolve as respostas de erro (500) em vez de levantar."""
    with TestClient(app, raise_server_exceptions=False) as c:
        yield c


@pytest.mark.parametrize("sqlstate,status", [("XX000", 500), ("40P01", 409)])
def test_falha_de_commit_no_login_nao_cria_sessao(
        app, client, db, mailer, api_client, armed, sqlstate, status):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, EMAIL)
    antes = db.scalar(select(func.count(UserSession.id)))
    ativa_antes = portal_ativas(db)
    armed.append(sqlstate)
    r = api_client.post(f"{API}/portal/auth/login",
                        json={"email": EMAIL, "password": PASSWORD})
    assert r.status_code == status
    if status == 409:
        assert r.json()["error"]["code"] == "concurrent_change"
    db.expire_all()
    assert db.scalar(select(func.count(UserSession.id))) == antes
    # A sessão anterior não foi revogada (a revogação também foi desfeita).
    assert portal_ativas(db) == ativa_antes == 1


def test_login_do_app_nao_muda(client, db, mailer):
    """O login do app dos compradores não passa pela conferência do portal:
    uma conta sem nenhum espaço entra no app, e não no portal."""
    from .identity_support import verified_account

    verified_account(client, mailer, "comprador@x.com")
    assert client.get(f"{API}/me", headers=auth(login(client, "comprador@x.com"))).status_code == 200
    r = portal_login(client, "comprador@x.com")
    assert r.status_code == 403 and r.json()["error"]["code"] == "portal_not_allowed"
