"""Aceite do convite de acesso principal × suspensão do espaço × login no
Portal do Expositor.

O aceite trava o espaço em modo compartilhado (`FOR SHARE`) antes de
tudo e relê a situação dele. A suspensão trava o mesmo espaço com
`FOR NO KEY UPDATE`: os dois ficam em série. Sem a trava, um aceite
confirmado depois de a suspensão procurar o acesso principal (e antes de
ela confirmar) permitia um login no portal que sobrevivia à suspensão do
último espaço ativo.

Testes determinísticos no PostgreSQL: a primeira transação fica aberta e
o teste confirma (PIDs e `pg_blocking_pids`, tests/pg_sync.py) que a
outra está bloqueada por ela antes de liberá-la. Os testes de falha de commit e de convite inválido rodam também
no SQLite.
"""

from __future__ import annotations

import queue
import threading

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select

from app import exhibitor_access as access
from app.mailer import MailKind
from app.models import (
    AdminUser,
    AppUser,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipStatus,
    SpaceStatus,
)

from .identity_support import (
    API,
    accept,
    auth,
    invite_owner,
    login,
    owner_with_portal,
    portal_login,
    verified_account,
    world,
)
from .pg_sync import esperando_por, pid_de
from .test_panel_transactions import armed  # noqa: F401 (fixture)
from .test_portal_login_race import EMAIL, _login, _suspender, portal_ativas, so_postgres


def _em_ordem(app, primeiro, segundo):
    from .test_web_space_actions_concurrency import _em_ordem as em_ordem

    return em_ordem(app, primeiro, segundo)


def _aceitar(user_id: int, token: str):
    def f(session):
        access.accept_invitation(session, session.get(AppUser, user_id), token)
    return f


def _convidado(client, db, mailer, w, space, email=EMAIL) -> tuple[int, str]:
    """Conta verificada e convite de acesso principal pendente."""
    verified_account(client, mailer, email, "Convidado")
    token = invite_owner(db, mailer, w, space, email)
    return db.scalar(select(AppUser.id).where(AppUser.email == email)), token


def vinculos_ativos(db, space_id: int) -> int:
    db.expire_all()
    return db.scalar(select(func.count(ExhibitorMembership.id)).where(
        ExhibitorMembership.space_id == space_id,
        ExhibitorMembership.status == MembershipStatus.ATIVO))


def convite_consumido(db, token_owner_email: str) -> bool:
    db.expire_all()
    inv = db.scalar(select(ExhibitorInvitation).where(
        ExhibitorInvitation.email == token_owner_email).order_by(ExhibitorInvitation.id.desc()))
    return inv.accepted_at is not None


# ============================================ aceite × suspensão: as duas ordens


@so_postgres
def test_aceite_antes_da_suspensao(app, client, db, mailer):
    """O aceite trava o espaço e fica aberto; a suspensão espera e, depois,
    encontra o acesso principal novo: o portal fica encerrado para ele."""
    w = world(db)
    uid, token = _convidado(client, db, mailer, w, w.space_a)
    esperou, resultado = _em_ordem(app, _aceitar(uid, token), _suspender(w.space_a.id, w.admin.id))
    assert esperou, "a suspensão deveria esperar o aceite (trava do espaço)"
    assert resultado == {"ok": True}
    assert vinculos_ativos(db, w.space_a.id) == 1  # o aceite valeu
    assert db.get(ExhibitorSpace, w.space_a.id).status == SpaceStatus.SUSPENSO
    assert portal_login(client, EMAIL).json()["error"]["code"] == "portal_not_allowed"
    assert portal_ativas(db) == 0


@so_postgres
def test_suspensao_antes_do_aceite(app, client, db, mailer):
    """A suspensão trava o espaço e fica aberta; o aceite espera, relê o
    espaço suspenso e é recusado, sem consumir o convite."""
    w = world(db)
    uid, token = _convidado(client, db, mailer, w, w.space_a)
    esperou, resultado = _em_ordem(app, _suspender(w.space_a.id, w.admin.id), _aceitar(uid, token))
    assert esperou, "o aceite deveria esperar a suspensão (trava do espaço)"
    assert resultado == {"erro": "space_suspended"}
    assert vinculos_ativos(db, w.space_a.id) == 0
    assert not convite_consumido(db, EMAIL)
    # Reabilitado, o mesmo convite (ainda válido) volta a valer (regra da E1).
    access.enable_space(db, db.get(ExhibitorSpace, w.space_a.id), w.admin)
    db.commit()
    assert accept(client, login(client, EMAIL), token).status_code == 200


# ========================================= aceite + login durante a suspensão


@so_postgres
def test_aceite_e_login_durante_a_suspensao_nao_deixam_sessao(app, client, db, mailer):
    """A janela original, com as três operações.

    A suspensão fica aberta (já passou da busca pelo acesso principal, que
    não existia). Outra thread tenta aceitar o convite e, em seguida,
    entrar no portal. Sem a trava do espaço no aceite, as duas
    terminariam antes da suspensão e a sessão sobreviveria a ela. Com a
    trava, o aceite espera, vê o espaço suspenso e é recusado, e o login
    também. Nenhuma sessão de portal, nenhum vínculo."""
    w = world(db)
    uid, token = _convidado(client, db, mailer, w, w.space_a)
    resultado: dict = {}
    terminou = threading.Event()
    pids: queue.Queue[int] = queue.Queue()

    def aceite_e_login():
        for nome, passo in (("aceite", _aceitar(uid, token)), ("login", _login())):
            s = app.state.session_factory()
            try:
                if nome == "aceite":
                    pids.put(pid_de(s))
                passo(s)
                s.commit()
                resultado[nome] = "ok"
            except access.AccessError as e:
                s.rollback()
                resultado[nome] = e.code
            finally:
                s.close()
        terminou.set()

    s1 = app.state.session_factory()
    try:
        p1 = pid_de(s1)
        _suspender(w.space_a.id, w.admin.id)(s1)
        t = threading.Thread(target=aceite_e_login)
        t.start()
        # Ou o aceite fica bloqueado pela suspensão (conferido pelos PIDs),
        # ou (sem a correção) termina antes de a suspensão confirmar.
        p2 = pids.get(timeout=10)
        esperou = (
            esperando_por(app, p2, p1, viva=lambda: not terminou.is_set(), prazo=5.0)
            and not terminou.is_set()
        )
        s1.commit()
    finally:
        s1.close()
    t.join(30)
    assert not t.is_alive()
    assert resultado == {"aceite": "space_suspended", "login": "portal_not_allowed"}, resultado
    assert esperou
    assert portal_ativas(db) == 0
    assert vinculos_ativos(db, w.space_a.id) == 0


# ======================================================= outro espaço ativo


@so_postgres
def test_com_outro_espaco_ativo_o_portal_continua(app, client, db, mailer):
    """Dono de B (ativo) aceitando A: nas duas ordens com a suspensão de A,
    a sessão de portal (por B) continua valendo e só B é acessível."""
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_b, EMAIL)
    uid = db.scalar(select(AppUser.id).where(AppUser.email == EMAIL))
    token = invite_owner(db, mailer, w, w.space_a, EMAIL)
    esperou, resultado = _em_ordem(app, _aceitar(uid, token), _suspender(w.space_a.id, w.admin.id))
    assert esperou and resultado == {"ok": True}
    assert portal_ativas(db) == 1
    equipe = f"{API}/portal/exhibitors/{{}}/team"
    assert client.get(equipe.format(w.space_b.public_id), headers=auth(portal)).status_code == 200
    r = client.get(equipe.format(w.space_a.public_id), headers=auth(portal))
    assert r.json()["error"]["code"] == "space_unavailable"


@so_postgres
def test_com_outro_espaco_ativo_suspensao_antes_do_aceite(app, client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_b, EMAIL)
    uid = db.scalar(select(AppUser.id).where(AppUser.email == EMAIL))
    token = invite_owner(db, mailer, w, w.space_a, EMAIL)
    esperou, resultado = _em_ordem(app, _suspender(w.space_a.id, w.admin.id), _aceitar(uid, token))
    assert esperou and resultado == {"erro": "space_suspended"}
    assert vinculos_ativos(db, w.space_a.id) == 0
    assert portal_ativas(db) == 1
    assert client.get(f"{API}/portal/exhibitors/{w.space_b.public_id}/team",
                      headers=auth(portal)).status_code == 200


# ====================================================== convite revogado/expirado


@so_postgres
def test_reemissao_aberta_e_aceite_do_convite_antigo(app, client, db, mailer):
    """O administrador reemite o convite (trava o espaço e revoga o
    anterior) e fica aberto; o aceite do código antigo espera e, depois, é
    recusado: o convite revogado não é consumido."""
    w = world(db)
    uid, antigo = _convidado(client, db, mailer, w, w.space_a)

    def reemitir(session):
        access.invite_owner(session, mailer, session.get(ExhibitorSpace, w.space_a.id),
                            EMAIL, session.get(AdminUser, w.admin.id))

    esperou, resultado = _em_ordem(app, reemitir, _aceitar(uid, antigo))
    assert esperou and resultado == {"erro": "invalid_invitation"}
    assert vinculos_ativos(db, w.space_a.id) == 0
    novo = mailer.last(MailKind.INVITATION, EMAIL).token
    assert novo != antigo
    assert accept(client, login(client, EMAIL), novo).status_code == 200


def test_convite_revogado_ou_expirado_nao_vale(client, db, mailer):
    w = world(db)
    uid, token = _convidado(client, db, mailer, w, w.space_a)
    invitation = db.scalar(select(ExhibitorInvitation).where(ExhibitorInvitation.email == EMAIL))
    access.revoke_owner_invitation(db, w.space_a, invitation.id, w.admin)
    db.commit()
    app_token = login(client, EMAIL)
    r = accept(client, app_token, token)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    token2 = invite_owner(db, mailer, w, w.space_a, EMAIL)
    from .identity_support import expire

    expire(db, ExhibitorInvitation, email=EMAIL, revoked_at=None)
    r = accept(client, app_token, token2)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    assert vinculos_ativos(db, w.space_a.id) == 0
    assert token not in r.text and token2 not in r.text


# ============================================================ falha de commit


@pytest.fixture
def api_client(app, armed):
    with TestClient(app, raise_server_exceptions=False) as c:
        yield c


@pytest.mark.parametrize("sqlstate,status", [("XX000", 500), ("40P01", 409)])
def test_falha_de_commit_no_aceite(app, client, db, mailer, api_client, armed, sqlstate, status):
    w = world(db)
    uid, token = _convidado(client, db, mailer, w, w.space_a)
    app_token = login(client, EMAIL)
    armed.append(sqlstate)
    r = api_client.post(f"{API}/invitations/accept", json={"token": token},
                        headers=auth(app_token))
    assert r.status_code == status
    assert token not in r.text
    # Nada confirmado: sem vínculo, convite ainda pendente e utilizável.
    assert vinculos_ativos(db, w.space_a.id) == 0
    assert not convite_consumido(db, EMAIL)
    assert accept(client, app_token, token).status_code == 200
