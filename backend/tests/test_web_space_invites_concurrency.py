"""F6.2 / E4.3: concorrência dos convites pelo painel (só PostgreSQL).

- **Mesmo formulário, duas requisições simultâneas** (pelo HTTP real,
  dois administradores logados, largada conjunta): só uma gera convite e
  mostra código; a outra é recusada e não revoga o primeiro.
- **Reemissão × aceite do convite pendente**, nas duas ordens, de forma
  determinística (espera conferida em `pg_locks`).

Revogação do acesso principal × login no portal: coberta nas duas ordens
em `test_portal_login_race.py`, com o mesmo `revoke_owner` da rota.
"""

from __future__ import annotations

import re
import threading
from contextlib import ExitStack

import pytest
from sqlalchemy import select

from app import exhibitor_access as access
from app.identity import secret_hash
from app.mailer import ManualDelivery
from app.models import (
    AdminUser,
    AppUser,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipRole,
    MembershipStatus,
)

from .conftest import TEST_DATABASE_URL, csrf_of
from .identity_support import invite_owner, verified_account, world
from .test_web_space_actions_concurrency import _em_ordem, _logado

pytestmark = pytest.mark.skipif(
    TEST_DATABASE_URL.startswith("sqlite"),
    reason="concorrência real só no PostgreSQL descartável",
)

CODIGO = re.compile(r'<code id="invite-code">([^<]+)</code>')


def _convites(db, space_id) -> list[ExhibitorInvitation]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorInvitation).where(
        ExhibitorInvitation.space_id == space_id,
        ExhibitorInvitation.role == MembershipRole.RESPONSAVEL)))


def test_mesmo_formulario_em_duas_requisicoes_simultaneas(app, db, admin):
    w = world(db)
    with ExitStack() as stack:
        clientes = [_logado(stack, app) for _ in range(2)]
        tokens = [csrf_of(c) for c in clientes]
        for rodada in range(6):
            espaco = access.create_space(db, w.edition, f"Duplo {rodada}", w.admin)
            access.enable_space(db, espaco, w.admin)
            db.commit()
            rota = f"/admin/edicoes/{w.edition.id}/acessos/{espaco.public_id}/convite"
            sid = espaco.id
            barreira = threading.Barrier(2)
            respostas: list = [None, None]

            def enviar(i):
                barreira.wait()
                respostas[i] = clientes[i].post(rota, data={
                    "csrf": tokens[i], "email": f"d{rodada}@x.com", "versao": "0",
                    "confirmar": "sim"}, follow_redirects=False)

            threads = [threading.Thread(target=enviar, args=(i,)) for i in range(2)]
            for t in threads:
                t.start()
            for t in threads:
                t.join(30)
            status = sorted(r.status_code for r in respostas)
            assert status == [200, 303], (rodada, status)
            [ok] = [r for r in respostas if r.status_code == 200]
            [recusada] = [r for r in respostas if r.status_code == 303]
            assert "invite-code" not in recusada.text
            code = CODIGO.search(ok.text).group(1)
            # Um único convite, pendente, e é o do código mostrado.
            [inv] = _convites(db, sid)
            assert inv.revoked_at is None and inv.token_hash == secret_hash(code)


def _reemitir(space_id, admin_id, email):
    def f(session):
        access.invite_owner(session, ManualDelivery(), session.get(ExhibitorSpace, space_id),
                            email, session.get(AdminUser, admin_id),
                            expected_last=access.last_owner_invitation_id(session, space_id))
    return f


def _aceitar(user_id, token):
    def f(session):
        access.accept_invitation(session, session.get(AppUser, user_id), token)
    return f


def _cenario(client, db, mailer):
    w = world(db)
    verified_account(client, mailer, "dono@a.com", "Dono")
    token = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    uid = db.scalar(select(AppUser.id).where(AppUser.email == "dono@a.com"))
    return w, uid, token


def test_aceite_antes_da_reemissao(app, client, db, mailer):
    """O aceite trava o espaço (FOR SHARE) e fica aberto; a reemissão espera
    e, depois, encontra o acesso principal ativo: recusada."""
    w, uid, token = _cenario(client, db, mailer)
    esperou, resultado = _em_ordem(app, _aceitar(uid, token),
                                   _reemitir(w.space_a.id, w.admin.id, "outro@a.com"))
    assert esperou and resultado == {"erro": "owner_exists"}
    convites = _convites(db, w.space_a.id)
    assert len(convites) == 1 and convites[0].accepted_at is not None
    assert db.scalar(select(ExhibitorMembership.status).where(
        ExhibitorMembership.space_id == w.space_a.id,
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL)) == MembershipStatus.ATIVO


def test_reemissao_antes_do_aceite(app, client, db, mailer):
    """A reemissão trava o espaço e fica aberta; o aceite do código antigo
    espera e, depois, encontra o convite revogado: recusado."""
    w, uid, token = _cenario(client, db, mailer)
    esperou, resultado = _em_ordem(app, _reemitir(w.space_a.id, w.admin.id, "dono@a.com"),
                                   _aceitar(uid, token))
    assert esperou and resultado == {"erro": "invalid_invitation"}
    convites = _convites(db, w.space_a.id)
    assert [c.revoked_at is None for c in sorted(convites, key=lambda c: c.id)] == [False, True]
    assert db.scalar(select(ExhibitorMembership.id).where(
        ExhibitorMembership.space_id == w.space_a.id)) is None


# ============================== revogação do acesso principal (concessão)


def _dono(client, db, mailer, w, space, email):
    """Acesso principal ativo de [space] (convite e aceite) com portal."""
    from .identity_support import accept, login, portal_login

    verified_account(client, mailer, email, "Dono")
    assert accept(client, login(client, email), invite_owner(db, mailer, w, space, email)).status_code == 200
    r = portal_login(client, email)
    assert r.status_code == 200
    return r.json()["access_token"]


def _concessao(db, space_id) -> str:
    db.expire_all()
    owner = access.active_owner(db, db.get(ExhibitorSpace, space_id))
    return access.owner_grant(owner)


def _revogar(space_id, admin_id, grant):
    def f(session):
        access.revoke_owner(session, session.get(ExhibitorSpace, space_id),
                            session.get(AdminUser, admin_id), expected_grant=grant)
    return f


def _revogacoes(db, space_id) -> int:
    from app.models import ExhibitorSpaceEvent, SpaceEventKind

    db.expire_all()
    return len(list(db.scalars(select(ExhibitorSpaceEvent.id).where(
        ExhibitorSpaceEvent.space_id == space_id,
        ExhibitorSpaceEvent.kind == SpaceEventKind.ACESSO_REVOGADO))))


def test_mesma_revogacao_em_duas_requisicoes_simultaneas(app, client, db, mailer, admin):
    from .identity_support import API, auth

    w = world(db)
    with ExitStack() as stack:
        clientes = [_logado(stack, app) for _ in range(2)]
        tokens = [csrf_of(c) for c in clientes]
        for rodada in range(3):
            espaco = access.create_space(db, w.edition, f"Rev {rodada}", w.admin)
            access.enable_space(db, espaco, w.admin)
            db.commit()
            portal = _dono(client, db, mailer, w, espaco, f"r{rodada}@x.com")
            grant = _concessao(db, espaco.id)
            rota = f"/admin/edicoes/{w.edition.id}/acessos/{espaco.public_id}/revogar-acesso"
            barreira = threading.Barrier(2)
            respostas: list = [None, None]

            def enviar(i):
                barreira.wait()
                respostas[i] = clientes[i].post(rota, data={
                    "csrf": tokens[i], "concessao": grant, "confirmar": "sim"},
                    follow_redirects=False)

            threads = [threading.Thread(target=enviar, args=(i,)) for i in range(2)]
            for t in threads:
                t.start()
            for t in threads:
                t.join(30)
            textos = sorted(
                "revogado" if "Acesso principal revogado. O portal" in clientes[i].get(
                    respostas[i].headers["location"]).text else "desatualizado"
                for i in range(2))
            assert textos == ["desatualizado", "revogado"], (rodada, textos)
            assert _revogacoes(db, espaco.id) == 1
            assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401


def test_revogacao_desatualizada_concorrente_com_aceite(app, client, db, mailer):
    """João foi revogado e o convite de Maria está pendente. O aceite de
    Maria trava o espaço e fica aberto; a revogação pelo formulário antigo
    (de João) espera e, depois, é recusada: Maria continua."""
    from .identity_support import login

    w = world(db)
    _dono(client, db, mailer, w, w.space_a, "joao@a.com")
    form_antigo = _concessao(db, w.space_a.id)
    access.revoke_owner(db, w.space_a, w.admin)
    db.commit()
    verified_account(client, mailer, "maria@a.com", "Maria")
    token = invite_owner(db, mailer, w, w.space_a, "maria@a.com")
    uid = db.scalar(select(AppUser.id).where(AppUser.email == "maria@a.com"))
    antes = _revogacoes(db, w.space_a.id)
    esperou, resultado = _em_ordem(app, _aceitar(uid, token),
                                   _revogar(w.space_a.id, w.admin.id, form_antigo))
    assert esperou and resultado == {"erro": "stale_form"}
    assert _revogacoes(db, w.space_a.id) == antes
    db.expire_all()
    dono = access.active_owner(db, db.get(ExhibitorSpace, w.space_a.id))
    assert dono is not None and dono.user.email == "maria@a.com"
    assert login(client, "maria@a.com")


@pytest.mark.parametrize("login_primeiro", [True, False])
def test_revogacao_com_concessao_concorrente_com_login(app, client, db, mailer, login_primeiro):
    from .test_portal_login_race import _login, portal_ativas

    w = world(db)
    _dono(client, db, mailer, w, w.space_a, "dono@a.com")
    revogar = _revogar(w.space_a.id, w.admin.id, _concessao(db, w.space_a.id))
    if login_primeiro:
        esperou, resultado = _em_ordem(app, _login(), revogar)
        assert esperou and resultado == {"ok": True}
    else:
        esperou, resultado = _em_ordem(app, revogar, _login())
        assert esperou and resultado == {"erro": "portal_not_allowed"}
    assert portal_ativas(db) == 0
    assert _revogacoes(db, w.space_a.id) == 1


# ================================= duas reemissões com a mesma versão


def test_duas_reemissoes_simultaneas_com_a_mesma_versao(app, db, admin, mailer):
    w = world(db)
    with ExitStack() as stack:
        clientes = [_logado(stack, app) for _ in range(2)]
        tokens = [csrf_of(c) for c in clientes]
        for rodada in range(4):
            espaco = access.create_space(db, w.edition, f"Reem {rodada}", w.admin)
            access.enable_space(db, espaco, w.admin)
            db.commit()
            access.invite_owner(db, mailer, espaco, f"orig{rodada}@x.com", w.admin)
            db.commit()
            versao = str(access.last_owner_invitation_id(db, espaco.id))
            rota = f"/admin/edicoes/{w.edition.id}/acessos/{espaco.public_id}/convite"
            barreira = threading.Barrier(2)
            respostas: list = [None, None]

            def enviar(i):
                barreira.wait()
                respostas[i] = clientes[i].post(rota, data={
                    "csrf": tokens[i], "email": f"novo{rodada}-{i}@x.com",
                    "versao": versao, "confirmar": "sim"}, follow_redirects=False)

            threads = [threading.Thread(target=enviar, args=(i,)) for i in range(2)]
            for t in threads:
                t.start()
            for t in threads:
                t.join(30)
            assert sorted(r.status_code for r in respostas) == [200, 303], rodada
            [ok] = [r for r in respostas if r.status_code == 200]
            code = CODIGO.search(ok.text).group(1)
            convites = sorted(_convites(db, espaco.id), key=lambda c: c.id)
            # O original e um único novo; só o novo pendente, e é o do código.
            assert len(convites) == 2 and convites[0].revoked_at is not None
            assert convites[1].revoked_at is None
            assert convites[1].token_hash == secret_hash(code)
