"""Suspensões e revogações simultâneas de espaços diferentes da mesma conta
(acesso principal de vários espaços).

`_revoke_portal_without_active_space` trava a conta **antes** de conferir
se ainda há espaço ativo. Duas operações sobre os últimos espaços ativos
da conta ficam em série nessa trava; a segunda confere depois de a
primeira confirmar e, em `READ COMMITTED`, vê o espaço que ela tirou. Sem
isso, cada uma via o outro espaço ainda ativo e nenhuma encerrava o
portal.

Testes determinísticos no PostgreSQL: a primeira operação fica aberta, e o
teste confirma em `pg_locks` que a segunda está esperando a trava antes de
liberá-la. O que se confere é o estado persistido (sessões de portal,
sessão do app, situação dos espaços), não só a ausência de erro. A falha
de commit roda também no SQLite.
"""

from __future__ import annotations

import pytest
from sqlalchemy import select, text

from app import exhibitor_access as access
from app.models import AdminUser, ExhibitorMembership, ExhibitorSpace, MembershipRole, MembershipStatus, SpaceStatus

from .conftest import csrf_of
from .identity_support import API, accept, auth, invite_owner, login, portal_login, world
from .test_panel_transactions import armed, panel  # noqa: F401 (fixtures)
from .test_portal_login_race import (
    EMAIL,
    _dono_de_dois,
    _login,
    _revogar_acesso,
    _suspender,
    portal_ativas,
    so_postgres,
)
from .test_web_space_actions import post
from .test_web_spaces import url


def _em_ordem(app, primeiro, segundo):
    from .test_web_space_actions_concurrency import _em_ordem as em_ordem

    return em_ordem(app, primeiro, segundo)


OPERACOES = {
    "suspender": _suspender,
    "revogar": _revogar_acesso,
}


def _cenario(client, db, mailer):
    """A conta é o acesso principal de A e B, os seus únicos espaços
    ativos, com uma sessão de portal e uma do app."""
    w = world(db)
    portal = _dono_de_dois(client, db, mailer, w)
    app_token = login(client, EMAIL)
    assert portal_ativas(db) == 1
    return w, portal, app_token


def _sem_portal_com_app(client, db, portal, app_token):
    """Portal encerrado (nenhuma sessão ativa, token antigo recusado,
    login recusado) e a sessão pessoal do app intacta."""
    assert portal_ativas(db) == 0
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 200
    r = portal_login(client, EMAIL)
    assert r.status_code == 403 and r.json()["error"]["code"] == "portal_not_allowed"


# ================================================ isolamento (premissa)


@so_postgres
def test_premissa_isolamento_read_committed(app):
    """A correção depende de `READ COMMITTED`: a consulta feita depois de
    esperar a trava vê o que a outra transação confirmou. Em `REPEATABLE
    READ` ou `SERIALIZABLE` isso não vale; este teste falha se o backend
    passar a usar outro isolamento."""
    with app.state.session_factory() as s:
        assert s.execute(text("SHOW transaction_isolation")).scalar() == "read committed"


# ===================================== os dois últimos espaços ao mesmo tempo


@so_postgres
@pytest.mark.parametrize("op_a,op_b", [
    ("suspender", "suspender"),
    ("revogar", "revogar"),
    ("suspender", "revogar"),
    ("revogar", "suspender"),
])
def test_ultimos_dois_espacos_encerram_o_portal(app, client, db, mailer, op_a, op_b):
    w, portal, app_token = _cenario(client, db, mailer)
    esperou, resultado = _em_ordem(
        app, OPERACOES[op_a](w.space_a.id, w.admin.id),
        OPERACOES[op_b](w.space_b.id, w.admin.id))
    assert esperou, "a segunda operação deveria esperar a trava da conta"
    assert resultado == {"ok": True}  # sem deadlock nem outro erro
    _sem_portal_com_app(client, db, portal, app_token)
    db.expire_all()
    for space, op in ((w.space_a, op_a), (w.space_b, op_b)):
        if op == "suspender":
            assert db.get(ExhibitorSpace, space.id).status == SpaceStatus.SUSPENSO
        else:
            assert db.scalar(select(ExhibitorMembership.status).where(
                ExhibitorMembership.space_id == space.id,
                ExhibitorMembership.role == MembershipRole.RESPONSAVEL)) == MembershipStatus.REVOGADO


@so_postgres
def test_terceiro_espaco_ativo_preserva_o_portal(app, client, db, mailer):
    """Com um terceiro espaço ativo, suspender A e B ao mesmo tempo não
    encerra o portal, que continua valendo só para o terceiro."""
    w, portal, app_token = _cenario(client, db, mailer)
    terceiro = access.create_space(db, w.edition, "Empresa C", w.admin)
    access.enable_space(db, terceiro, w.admin)
    db.commit()
    assert accept(client, app_token, invite_owner(db, mailer, w, terceiro, EMAIL)).status_code == 200
    esperou, resultado = _em_ordem(app, _suspender(w.space_a.id, w.admin.id),
                                   _suspender(w.space_b.id, w.admin.id))
    assert esperou and resultado == {"ok": True}
    assert portal_ativas(db) == 1
    equipe = f"{API}/portal/exhibitors/{{}}/team"
    assert client.get(equipe.format(terceiro.public_id), headers=auth(portal)).status_code == 200
    for space in (w.space_a, w.space_b):
        r = client.get(equipe.format(space.public_id), headers=auth(portal))
        assert r.json()["error"]["code"] == "space_unavailable"
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 200


@so_postgres
def test_reabilitar_nao_devolve_a_sessao_encerrada(app, client, db, mailer):
    w, portal, app_token = _cenario(client, db, mailer)
    _em_ordem(app, _suspender(w.space_a.id, w.admin.id), _suspender(w.space_b.id, w.admin.id))
    for space in (w.space_a, w.space_b):
        access.enable_space(db, db.get(ExhibitorSpace, space.id), w.admin)
    db.commit()
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    novo = portal_login(client, EMAIL)
    assert novo.status_code == 200
    assert portal_ativas(db) == 1


@so_postgres
def test_varias_rodadas_sem_deadlock(app, client, db, mailer):
    """As duas operações largam juntas (sem ordem forçada), várias vezes:
    nenhuma falha de banco e, em toda rodada, o portal termina encerrado."""
    from .test_identity_concurrency import race

    w, portal, app_token = _cenario(client, db, mailer)
    ids = (w.space_a.id, w.space_b.id)
    for rodada in range(8):
        for sid in ids:
            access.enable_space(db, db.get(ExhibitorSpace, sid), w.admin)
        db.commit()
        assert portal_login(client, EMAIL).status_code == 200
        assert portal_ativas(db) == 1

        def work(session, i):
            access.suspend_space(session, session.get(ExhibitorSpace, ids[i]),
                                 session.get(AdminUser, w.admin.id))

        ok, errors = race(app, work, 2)
        assert (ok, errors) == (2, []), (rodada, errors)
        assert portal_ativas(db) == 0, rodada
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 200


# =========================================== login junto das duas suspensões


@so_postgres
def test_login_durante_a_suspensao_do_penultimo_espaco(app, client, db, mailer):
    """A suspensão de A (B ainda ativo) segura a trava da conta; o login
    espera, entra (B ativo) e, quando B também é suspenso, a sessão criada
    é encerrada."""
    w, portal, app_token = _cenario(client, db, mailer)
    esperou, resultado = _em_ordem(app, _suspender(w.space_a.id, w.admin.id), _login())
    assert esperou and resultado == {"ok": True}
    assert portal_ativas(db) == 1
    esperou, resultado = _em_ordem(app, _login(), _suspender(w.space_b.id, w.admin.id))
    assert esperou and resultado == {"ok": True}
    _sem_portal_com_app(client, db, portal, app_token)


# ============================================================ falha de commit


def test_falha_de_commit_na_ultima_suspensao_preserva_tudo(app, client, db, mailer, panel, armed):
    """A primeira suspensão confirma (B ainda ativo: o portal fica). A
    segunda falha no commit: a suspensão de B e o encerramento do portal são
    desfeitos juntos."""
    w, portal, app_token = _cenario(client, db, mailer)
    access.suspend_space(db, db.get(ExhibitorSpace, w.space_a.id), w.admin)
    db.commit()
    assert portal_ativas(db) == 1
    token = csrf_of(panel)
    armed.append("XX000")
    r = post(panel, f"{url(w.edition, w.space_b.public_id)}/suspender", csrf=token, confirmar="sim")
    assert r.status_code == 500
    db.expire_all()
    assert db.get(ExhibitorSpace, w.space_b.id).status == SpaceStatus.ATIVO
    assert portal_ativas(db) == 1
    assert client.get(f"{API}/portal/exhibitors/{w.space_b.public_id}/team",
                      headers=auth(portal)).status_code == 200
