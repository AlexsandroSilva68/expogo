"""F6.2 / E4.2: habilitar, reabilitar e suspender espaços pelo painel.

Pelo ciclo HTTP real do painel, com os serviços da E1 (`enable_space`,
`suspend_space`) e o tratamento transacional da E4.1 (`_attempt`):
estados e mensagens, operações repetidas, confirmação no servidor, CSRF,
login, isolamento, edição arquivada, falha de commit (inclusive o
encerramento das sessões de portal, que também é desfeito) e as sessões
do acesso principal com um ou vários espaços.
"""

from __future__ import annotations

import pytest
from sqlalchemy import func, select

from app import editions
from app import exhibitor_access as access
from app.models import (
    EditionStatus,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    SpaceEventKind,
    SpaceStatus,
)

from .conftest import csrf_of
from .identity_support import (
    API, accept, auth, invite_owner, linked_space, login, owner_with_portal, portal_login, world,
)
from .test_panel_transactions import armed, panel  # noqa: F401 (fixtures)
from .test_web_space_actions import mensagem, post
from .test_web_spaces import url


def estado(db, space) -> SpaceStatus:
    db.expire_all()
    return db.get(ExhibitorSpace, space.id).status


def eventos(db, space) -> list[SpaceEventKind]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorSpaceEvent.kind).where(
        ExhibitorSpaceEvent.space_id == space.id).order_by(ExhibitorSpaceEvent.id)))


def habilitar(c, w, space, **data):
    return post(c, f"{url(w.edition, space.public_id)}/habilitar", **data)


def suspender(c, w, space, confirmar="sim", **data):
    return post(c, f"{url(w.edition, space.public_id)}/suspender",
                confirmar=confirmar, **data)


# ============================================================ estados


def test_habilita_espaco_pendente(logged, db):
    w = world(db)
    novo = linked_space(db, w, "Nova", "EXP901")
    detalhe = url(w.edition, novo.public_id)
    pagina = logged.get(detalhe).text
    assert f"{detalhe}/habilitar" in pagina and ">Habilitar</button>" in pagina
    assert f"{detalhe}/suspender" not in pagina
    r = habilitar(logged, w, novo)
    assert r.headers["location"] == detalhe
    assert "Espaço habilitado." in mensagem(logged, r)
    assert estado(db, novo) == SpaceStatus.ATIVO
    assert eventos(db, novo) == [
        SpaceEventKind.CRIADO, SpaceEventKind.ASSOCIADO, SpaceEventKind.HABILITADO]


def test_reabilita_espaco_suspenso(logged, db):
    w = world(db)
    access.suspend_space(db, w.space_a, w.admin)
    db.commit()
    detalhe = url(w.edition, w.space_a.public_id)
    pagina = logged.get(detalhe).text
    assert ">Reabilitar</button>" in pagina and f"{detalhe}/suspender" not in pagina
    r = habilitar(logged, w, w.space_a)
    assert "Espaço reabilitado." in mensagem(logged, r)
    assert estado(db, w.space_a) == SpaceStatus.ATIVO
    assert eventos(db, w.space_a)[-2:] == [SpaceEventKind.SUSPENSO, SpaceEventKind.REABILITADO]


def test_suspende_espaco_ativo(logged, db):
    w = world(db)
    detalhe = url(w.edition, w.space_a.public_id)
    pagina = logged.get(detalhe).text
    assert f"{detalhe}/suspender" in pagina and 'name="confirmar"' in pagina
    assert f"{detalhe}/habilitar" not in pagina
    r = suspender(logged, w, w.space_a)
    assert "Espaço suspenso." in mensagem(logged, r)
    assert estado(db, w.space_a) == SpaceStatus.SUSPENSO
    assert eventos(db, w.space_a)[-1] == SpaceEventKind.SUSPENSO
    assert estado(db, w.space_b) == SpaceStatus.ATIVO  # o outro espaço não muda


def test_operacoes_repetidas_nao_mudam_nada(logged, db):
    w = world(db)
    antes = eventos(db, w.space_a)
    r = habilitar(logged, w, w.space_a)  # já ativo
    assert "O espaço já estava ativo: nada foi alterado." in mensagem(logged, r)
    assert eventos(db, w.space_a) == antes
    suspender(logged, w, w.space_a)
    depois = eventos(db, w.space_a)
    r = suspender(logged, w, w.space_a)  # já suspenso
    assert "O espaço já estava suspenso: nada foi alterado." in mensagem(logged, r)
    assert eventos(db, w.space_a) == depois
    assert estado(db, w.space_a) == SpaceStatus.SUSPENSO


@pytest.mark.parametrize("confirmar", ["", "nao", "SIM"])
def test_suspender_exige_confirmacao(logged, db, confirmar):
    w = world(db)
    antes = eventos(db, w.space_a)
    r = suspender(logged, w, w.space_a, confirmar=confirmar)
    assert "Confirme a operação marcando a caixa de confirmação." in mensagem(logged, r)
    assert estado(db, w.space_a) == SpaceStatus.ATIVO
    assert eventos(db, w.space_a) == antes


# ================================================== acesso e isolamento


def test_exige_administrador_logado(client, db):
    w = world(db)
    access.suspend_space(db, w.space_b, w.admin)
    db.commit()
    for path in (f"{url(w.edition, w.space_b.public_id)}/habilitar",
                 f"{url(w.edition, w.space_a.public_id)}/suspender"):
        r = client.post(path, data={"csrf": "x", "confirmar": "sim"}, follow_redirects=False)
        assert (r.status_code, r.headers["location"]) == (303, "/admin/login")
    assert (estado(db, w.space_a), estado(db, w.space_b)) == (SpaceStatus.ATIVO, SpaceStatus.SUSPENSO)


def test_csrf_ausente_ou_invalido(logged, db):
    w = world(db)
    access.suspend_space(db, w.space_b, w.admin)
    db.commit()
    for path in (f"{url(w.edition, w.space_b.public_id)}/habilitar",
                 f"{url(w.edition, w.space_a.public_id)}/suspender"):
        assert logged.post(path, data={"confirmar": "sim"}).status_code == 422
        assert logged.post(path, data={"csrf": "invalido", "confirmar": "sim"}).status_code == 403
    assert (estado(db, w.space_a), estado(db, w.space_b)) == (SpaceStatus.ATIVO, SpaceStatus.SUSPENSO)


def test_espaco_de_outra_edicao(logged, db):
    w = world(db)
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    db.commit()
    for acao in ("habilitar", "suspender"):
        r = post(logged, f"{url(outra, w.space_a.public_id)}/{acao}", confirmar="sim")
        assert r.status_code == 404
    assert estado(db, w.space_a) == SpaceStatus.ATIVO


def test_edicao_arquivada(logged, db):
    w = world(db)
    access.suspend_space(db, w.space_b, w.admin)
    w.edition.status = EditionStatus.ARQUIVADA
    db.commit()
    for space in (w.space_a, w.space_b):
        corpo = logged.get(url(w.edition, space.public_id)).text.split("<h1>", 1)[1]
        assert "/habilitar" not in corpo and "/suspender" not in corpo
    arquivada = "A edição está arquivada: os expositores dela são só para consulta."
    assert arquivada in mensagem(logged, habilitar(logged, w, w.space_b))
    assert arquivada in mensagem(logged, suspender(logged, w, w.space_a))
    assert (estado(db, w.space_a), estado(db, w.space_b)) == (SpaceStatus.ATIVO, SpaceStatus.SUSPENSO)


# ============================================== commit, rollback e sessões


def test_falha_de_commit_desfaz_a_suspensao_e_o_encerramento_das_sessoes(
        app, client, db, mailer, panel, armed):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    antes = eventos(db, w.space_a)
    token = csrf_of(panel)
    armed.append("XX000")
    r = suspender(panel, w, w.space_a, csrf=token)
    assert r.status_code == 500
    assert estado(db, w.space_a) == SpaceStatus.ATIVO
    assert eventos(db, w.space_a) == antes
    # O encerramento das sessões de portal também foi desfeito.
    assert client.get(f"{API}/portal/exhibitors/{w.space_a.public_id}/team",
                      headers=auth(portal)).status_code == 200


@pytest.mark.parametrize("acao", ["habilitar", "suspender"])
def test_conflito_no_commit_vira_mensagem(app, db, panel, armed, acao):
    w = world(db)
    access.suspend_space(db, w.space_b, w.admin)
    db.commit()
    alvo = w.space_b if acao == "habilitar" else w.space_a
    token = csrf_of(panel)
    armed.append("40P01")
    r = post(panel, f"{url(w.edition, alvo.public_id)}/{acao}", csrf=token, confirmar="sim")
    assert "Nada foi gravado; tente novamente." in mensagem(panel, r)
    assert (estado(db, w.space_a), estado(db, w.space_b)) == (SpaceStatus.ATIVO, SpaceStatus.SUSPENSO)


def test_suspender_o_unico_espaco_encerra_o_portal(client, logged, db, mailer):
    """Regra da E1: o acesso principal sem outro espaço ativo perde as
    sessões de portal; a sessão pessoal do app continua. Reabilitar não
    devolve as sessões encerradas, mas permite um novo login no portal."""
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    app_token = login(client, "dono@a.com")
    suspender(logged, w, w.space_a)
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 200
    r = portal_login(client, "dono@a.com")
    assert r.status_code == 403 and r.json()["error"]["code"] == "portal_not_allowed"
    habilitar(logged, w, w.space_a)
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    assert portal_login(client, "dono@a.com").status_code == 200


def test_suspender_um_de_varios_espacos_preserva_o_portal(client, logged, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@x.com")
    t = login(client, "dono@x.com")
    assert accept(client, t, invite_owner(db, mailer, w, w.space_b, "dono@x.com")).status_code == 200
    suspender(logged, w, w.space_a)
    equipe = f"{API}/portal/exhibitors/{{}}/team"
    assert client.get(equipe.format(w.space_b.public_id), headers=auth(portal)).status_code == 200
    r = client.get(equipe.format(w.space_a.public_id), headers=auth(portal))
    assert r.status_code == 403 and r.json()["error"]["code"] == "space_unavailable"
    # Suspender também o segundo: agora sim o portal é encerrado.
    suspender(logged, w, w.space_b)
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    assert db.scalar(select(func.count(ExhibitorSpace.id)).where(
        ExhibitorSpace.status == SpaceStatus.SUSPENSO)) == 2
