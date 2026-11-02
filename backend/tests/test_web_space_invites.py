"""F6.2 / E4.3: convites de acesso principal e revogação do acesso pelo
painel, com entrega manual (E2).

Pelo ciclo HTTP real do painel: gerar, reemitir (com confirmação) e
revogar convites; revogar o acesso principal; o código mostrado **uma
vez**, só depois do commit, com `Cache-Control: no-store`; a proteção
contra envio duplicado (versão dos convites conferida com o espaço
travado); e a ausência do código no banco, no histórico, no cookie, na
mensagem, na URL, nos logs e nas páginas seguintes.
"""

from __future__ import annotations

import base64
import dataclasses
import logging
import re

import pytest
from sqlalchemy import func, select

from app import editions
from app import exhibitor_access as access
from app.identity import secret_hash
from app.models import (
    EditionStatus,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpaceEvent,
    MembershipEvent,
    MembershipRole,
    MembershipStatus,
    SpaceEventKind,
    utcnow,
)

from .conftest import csrf_of
from .identity_support import API, accept, auth, login, owner_with_portal, verified_account, world
from .test_panel_transactions import armed, panel  # noqa: F401 (fixtures)
from .test_portal_login_race import EMAIL, _dono_de_dois, portal_ativas
from .test_web_space_actions import mensagem, post
from .test_web_spaces import url

CODIGO = re.compile(r'<code id="invite-code">([^<]+)</code>')


def versao(c, w, space) -> str:
    pagina = c.get(url(w.edition, space.public_id)).text
    return re.search(r'name="versao" value="(\d+)"', pagina).group(1)


def emitir(c, w, space, email=EMAIL, **data):
    if "versao" not in data:
        data["versao"] = versao(c, w, space)
    return post(c, f"{url(w.edition, space.public_id)}/convite", email=email, **data)


def concessao(c, w, space) -> str:
    """A concessão de acesso principal mostrada no formulário de
    revogação."""
    pagina = c.get(url(w.edition, space.public_id)).text
    return re.search(r'name="concessao" value="([^"]*)"', pagina).group(1)


def revogar_acesso(c, w, space, grant=None, **data):
    if grant is None:
        grant = concessao(c, w, space)
    data.setdefault("confirmar", "sim")
    return post(c, f"{url(w.edition, space.public_id)}/revogar-acesso",
                concessao=grant, **data)


def revogacoes(db, space) -> int:
    return eventos(db, space).count(SpaceEventKind.ACESSO_REVOGADO)


def codigo(r) -> str:
    assert r.status_code == 200, r.status_code
    return CODIGO.search(r.text).group(1)


def convites(db, space) -> list[ExhibitorInvitation]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorInvitation).where(
        ExhibitorInvitation.space_id == space.id,
        ExhibitorInvitation.role == MembershipRole.RESPONSAVEL).order_by(ExhibitorInvitation.id)))


def pendentes(db, space) -> list[ExhibitorInvitation]:
    return [i for i in convites(db, space) if i.accepted_at is None and i.revoked_at is None]


def eventos(db, space) -> list[SpaceEventKind]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorSpaceEvent.kind).where(
        ExhibitorSpaceEvent.space_id == space.id).order_by(ExhibitorSpaceEvent.id)))


def aceitar(client, mailer, code, email=EMAIL):
    if not verificada(client, email):
        verified_account(client, mailer, email, "Convidado")
    return accept(client, login(client, email), code)


_contas: set[str] = set()


def verificada(client, email) -> bool:
    chave = (id(client), email)
    if chave in _contas:
        return True
    _contas.add(chave)
    return False


@pytest.fixture(autouse=True)
def _limpa_contas():
    _contas.clear()
    yield
    _contas.clear()


# ============================================================ emissão


def test_gera_convite_e_mostra_o_codigo_uma_vez(logged, client, db, mailer):
    w = world(db)
    detalhe = url(w.edition, w.space_a.public_id)
    pagina = logged.get(detalhe).text
    assert f"{detalhe}/convite" in pagina and ">Gerar convite</button>" in pagina
    r = emitir(logged, w, w.space_a)
    code = codigo(r)
    # Cabeçalhos da página do código.
    assert r.headers["cache-control"] == "no-store"
    assert r.headers["pragma"] == "no-cache"
    assert r.headers["referrer-policy"] == "no-referrer"
    assert "location" not in r.headers
    # Texto: gerado, não enviado; destinatário, validade, uso único.
    assert "Não foi enviado." in r.text and EMAIL in r.text
    assert "Uma única vez" in r.text and "não será mostrado de novo" in r.text
    assert "Link não disponível" in r.text  # sem EXPOGO_INVITE_BASE_URL
    # Banco: só o hash; validade de 7 dias; histórico com o canal manual.
    [inv] = convites(db, w.space_a)
    assert inv.token_hash == secret_hash(code) and inv.email == EMAIL
    assert (inv.expires_at - inv.created_at) == access.INVITATION_TTL
    ultimo = db.scalar(select(ExhibitorSpaceEvent).where(
        ExhibitorSpaceEvent.space_id == w.space_a.id).order_by(ExhibitorSpaceEvent.id.desc()))
    assert (ultimo.kind, ultimo.delivery, ultimo.email) == (
        SpaceEventKind.CONVITE_EMITIDO, "manual", EMAIL)
    # Nenhum e-mail "enviado".
    assert mailer.outbox == []
    # O detalhe depois não mostra o código.
    assert code not in logged.get(detalhe).text
    # O código funciona (uma vez).
    assert aceitar(client, mailer, code).status_code == 200


def test_link_no_formato_da_linha_de_comando(app, logged, db):
    app.state.settings = dataclasses.replace(
        app.state.settings, invite_base_url="https://expogo.example/app/")
    w = world(db)
    r = emitir(logged, w, w.space_a)
    code = codigo(r)
    assert f'<code id="invite-link">https://expogo.example/app/convite#t={code}</code>' in r.text


def test_reemissao_exige_confirmacao_e_invalida_o_anterior(logged, client, db, mailer):
    w = world(db)
    antigo = codigo(emitir(logged, w, w.space_a))
    pagina = logged.get(url(w.edition, w.space_a.public_id)).text
    assert ">Gerar novo código</button>" in pagina
    for confirmar in ("", "nao"):
        r = emitir(logged, w, w.space_a, confirmar=confirmar)
        assert "Confirme a operação" in mensagem(logged, r)
    assert len(convites(db, w.space_a)) == 1
    novo = codigo(emitir(logged, w, w.space_a, email="outro@a.com", confirmar="sim"))
    assert novo != antigo
    assert [i.email for i in pendentes(db, w.space_a)] == ["outro@a.com"]
    assert eventos(db, w.space_a)[-1] == SpaceEventKind.CONVITE_REEMITIDO
    r = aceitar(client, mailer, antigo)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    assert aceitar(client, mailer, novo, "outro@a.com").status_code == 200


def test_mesmo_formulario_duas_vezes_gera_um_so_convite(logged, client, db, mailer):
    """Envio duplicado ou atualização da página: a segunda requisição, com a
    mesma versão, é recusada sem mostrar código e sem revogar o primeiro."""
    w = world(db)
    v = versao(logged, w, w.space_a)
    token = csrf_of(logged)
    primeiro = codigo(post(logged, f"{url(w.edition, w.space_a.public_id)}/convite",
                           csrf=token, email=EMAIL, versao=v))
    r = post(logged, f"{url(w.edition, w.space_a.public_id)}/convite",
             csrf=token, email=EMAIL, versao=v, confirmar="sim")
    assert r.status_code == 303 and "invite-code" not in r.text
    assert "Este formulário já foi usado" in mensagem(logged, r)
    assert len(convites(db, w.space_a)) == 1
    assert aceitar(client, mailer, primeiro).status_code == 200


def test_formulario_antigo_nao_volta_a_valer_depois_de_revogar(logged, db):
    """A versão é o id do convite mais recente: revogar não a devolve ao
    valor anterior, então o formulário antigo continua recusado."""
    w = world(db)
    v0 = versao(logged, w, w.space_a)
    codigo(emitir(logged, w, w.space_a, versao=v0))
    [inv] = convites(db, w.space_a)
    post(logged, f"{url(w.edition, w.space_a.public_id)}/convites/{inv.id}/revogar", confirmar="sim")
    r = emitir(logged, w, w.space_a, versao=v0)
    assert "Este formulário já foi usado" in mensagem(logged, r)
    assert len(convites(db, w.space_a)) == 1


@pytest.mark.parametrize("email", ["", "sem-arroba", "a@b", "x" * 250 + "@a.com"])
def test_email_invalido(logged, db, email):
    w = world(db)
    r = emitir(logged, w, w.space_a, email=email)
    assert "Informe um e-mail válido." in mensagem(logged, r)
    assert convites(db, w.space_a) == []


def test_espaco_suspenso_ou_com_acesso_principal(logged, client, db, mailer):
    w = world(db)
    v = versao(logged, w, w.space_b)
    access.suspend_space(db, w.space_b, w.admin)
    db.commit()
    corpo = logged.get(url(w.edition, w.space_b.public_id)).text.split("<h1>", 1)[1]
    assert "/convite\"" not in corpo and "reabilite-o para gerar um convite" in corpo
    r = emitir(logged, w, w.space_b, versao=v)
    assert "O expositor está suspenso." in mensagem(logged, r)
    owner_with_portal(client, db, mailer, w, w.space_a, EMAIL)
    corpo = logged.get(url(w.edition, w.space_a.public_id)).text.split("<h1>", 1)[1]
    assert "/convite\"" not in corpo and "/revogar-acesso" in corpo
    r = emitir(logged, w, w.space_a, email="outro@a.com",
               versao=str(access.last_owner_invitation_id(db, w.space_a.id)))
    assert "já tem um acesso principal ativo" in mensagem(logged, r)


# ======================================================== revogar convite


def test_revogar_convite_pendente(logged, client, db, mailer):
    w = world(db)
    code = codigo(emitir(logged, w, w.space_a))
    [inv] = convites(db, w.space_a)
    rota = f"{url(w.edition, w.space_a.public_id)}/convites/{inv.id}/revogar"
    assert rota in logged.get(url(w.edition, w.space_a.public_id)).text
    for confirmar in ("", "nao"):
        assert "Confirme a operação" in mensagem(logged, post(logged, rota, confirmar=confirmar))
    assert len(pendentes(db, w.space_a)) == 1
    assert "Convite revogado" in mensagem(logged, post(logged, rota, confirmar="sim"))
    assert pendentes(db, w.space_a) == []
    assert eventos(db, w.space_a)[-1] == SpaceEventKind.CONVITE_REVOGADO
    assert "já estava revogado" in mensagem(logged, post(logged, rota, confirmar="sim"))
    r = aceitar(client, mailer, code)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"


def test_revogar_convite_de_outro_espaco_ou_de_funcionario(logged, db):
    w = world(db)
    codigo(emitir(logged, w, w.space_b))
    [de_b] = convites(db, w.space_b)
    funcionario = ExhibitorInvitation(
        space_id=w.space_a.id, email="f@a.com", role=MembershipRole.FUNCIONARIO,
        token_hash=secret_hash("x"), expires_at=utcnow() + access.INVITATION_TTL)
    db.add(funcionario)
    db.commit()
    base = url(w.edition, w.space_a.public_id)
    for inv_id in (de_b.id, funcionario.id, 999999):
        r = post(logged, f"{base}/convites/{inv_id}/revogar", confirmar="sim")
        assert r.status_code == 404, inv_id
    assert len(pendentes(db, w.space_b)) == 1
    db.expire_all()
    assert db.get(ExhibitorInvitation, funcionario.id).revoked_at is None


# ================================================ revogar acesso principal


def test_revogar_acesso_principal(logged, client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, EMAIL)
    app_token = login(client, EMAIL)
    grant = concessao(logged, w, w.space_a)
    for confirmar in ("", "nao"):
        r = revogar_acesso(logged, w, w.space_a, grant, confirmar=confirmar)
        assert "Confirme a operação" in mensagem(logged, r)
    assert portal_ativas(db) == 1
    assert "Acesso principal revogado. O portal" in mensagem(logged, revogar_acesso(logged, w, w.space_a, grant))
    db.expire_all()
    vinculo = db.scalar(select(ExhibitorMembership).where(
        ExhibitorMembership.space_id == w.space_a.id))
    # Revogou exatamente a concessão mostrada.
    assert access.owner_grant(vinculo) == grant
    assert vinculo.status == MembershipStatus.REVOGADO and vinculo.role == MembershipRole.RESPONSAVEL
    assert eventos(db, w.space_a)[-1] == SpaceEventKind.ACESSO_REVOGADO
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 200
    # O mesmo formulário de novo: desatualizado, nada muda.
    r = revogar_acesso(logged, w, w.space_a, grant)
    assert "Este formulário está desatualizado" in mensagem(logged, r)
    assert revogacoes(db, w.space_a) == 1
    # Nada reativa a sessão encerrada: suspender e reabilitar, convidar de
    # novo e aceitar; só um login novo entra no portal.
    access.suspend_space(db, w.space_a, w.admin)
    access.enable_space(db, w.space_a, w.admin)
    db.commit()
    code = codigo(emitir(logged, w, w.space_a))
    assert accept(client, app_token, code).status_code == 200
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    from .identity_support import portal_login

    assert portal_login(client, EMAIL).status_code == 200


def test_revogar_acesso_preserva_o_outro_espaco(logged, client, db, mailer):
    w = world(db)
    portal = _dono_de_dois(client, db, mailer, w)
    app_token = login(client, EMAIL)
    assert "Acesso principal revogado. O portal" in mensagem(logged, revogar_acesso(logged, w, w.space_a))
    assert portal_ativas(db) == 1
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 200
    assert client.get(f"{API}/portal/exhibitors/{w.space_b.public_id}/team",
                      headers=auth(portal)).status_code == 200


# ================================================== acesso e isolamento


def rotas(w, inv_id=1):
    base = url(w.edition, w.space_a.public_id)
    return [
        (f"{base}/convite", {"email": EMAIL, "versao": "0"}),
        (f"{base}/convites/{inv_id}/revogar", {"confirmar": "sim"}),
        (f"{base}/revogar-acesso", {"confirmar": "sim"}),
    ]


def test_exige_administrador_logado(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_b, EMAIL)
    for path, data in rotas(w):
        r = client.post(path, data={"csrf": "x", **data}, follow_redirects=False)
        assert (r.status_code, r.headers["location"]) == (303, "/admin/login"), path
    assert convites(db, w.space_a) == []


def test_csrf_ausente_ou_invalido(logged, db):
    w = world(db)
    codigo(emitir(logged, w, w.space_a))
    [inv] = convites(db, w.space_a)
    for path, data in rotas(w, inv.id):
        assert logged.post(path, data=data).status_code == 422, path
        assert logged.post(path, data={"csrf": "invalido", **data}).status_code == 403, path
    assert len(pendentes(db, w.space_a)) == 1


def test_espaco_de_outra_edicao(logged, db):
    w = world(db)
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    db.commit()
    codigo(emitir(logged, w, w.space_a))
    [inv] = convites(db, w.space_a)
    base = url(outra, w.space_a.public_id)
    for path, data in ((f"{base}/convite", {"email": EMAIL, "versao": str(inv.id)}),
                       (f"{base}/convites/{inv.id}/revogar", {"confirmar": "sim"}),
                       (f"{base}/revogar-acesso", {"confirmar": "sim"})):
        assert post(logged, path, **data).status_code == 404, path
    assert len(pendentes(db, w.space_a)) == 1


def test_edicao_arquivada(logged, client, db, mailer):
    w = world(db)
    codigo(emitir(logged, w, w.space_a))
    [inv] = convites(db, w.space_a)
    owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    w.edition.status = EditionStatus.ARQUIVADA
    db.commit()
    for space in (w.space_a, w.space_b):
        corpo = logged.get(url(w.edition, space.public_id)).text.split("<h1>", 1)[1]
        assert 'method="post"' not in corpo
    arquivada = "A edição está arquivada"
    for path, data in rotas(w, inv.id):
        if path.endswith("/convite"):
            data = {**data, "versao": str(inv.id), "confirmar": "sim"}
        assert arquivada in mensagem(logged, post(logged, path, **data)), path
    r = post(logged, f"{url(w.edition, w.space_b.public_id)}/revogar-acesso", confirmar="sim")
    assert arquivada in mensagem(logged, r)
    assert len(pendentes(db, w.space_a)) == 1 and portal_ativas(db, "dono@b.com") == 1


# ===================================================== o código não vaza


def _cookie_decodificado(c) -> str:
    valor = c.cookies.get("expogo_admin") or ""
    parte = valor.split(".")[0]
    return valor + base64.b64decode(parte + "=" * (-len(parte) % 4)).decode("utf-8", "replace")


def test_codigo_nao_vaza(logged, client, db, mailer, caplog):
    caplog.set_level(logging.DEBUG)
    w = world(db)
    r = emitir(logged, w, w.space_a)
    code = codigo(r)
    # Resposta: sem redirecionamento, sem o código em cabeçalhos ou URL.
    assert "location" not in r.headers and code not in str(r.url)
    assert all(code not in v for v in r.headers.values())
    # Cookie de sessão (decodificado) e mensagem: sem o código.
    assert code not in _cookie_decodificado(logged)
    # Banco: nenhum texto de convites, histórico ou eventos de vínculo.
    db.expire_all()
    for model in (ExhibitorInvitation, ExhibitorSpaceEvent, MembershipEvent):
        for row in db.scalars(select(model)):
            for coluna in model.__table__.columns:
                assert code not in str(getattr(row, coluna.key)), (model, coluna.key)
    # Logs da aplicação e páginas seguintes.
    assert code not in caplog.text
    for path in (url(w.edition), url(w.edition, w.space_a.public_id)):
        assert code not in logged.get(path).text
    assert code not in _cookie_decodificado(logged)


# ============================================================ falha de commit


@pytest.mark.parametrize("sqlstate,status", [("XX000", 500), ("40P01", 303)])
def test_falha_de_commit_nao_mostra_codigo(app, db, panel, armed, sqlstate, status):
    w = world(db)
    v = versao(panel, w, w.space_a)
    token = csrf_of(panel)
    armed.append(sqlstate)
    r = post(panel, f"{url(w.edition, w.space_a.public_id)}/convite",
             csrf=token, email=EMAIL, versao=v)
    assert r.status_code == status
    assert "invite-code" not in r.text and "Código do convite" not in r.text
    assert convites(db, w.space_a) == []
    assert db.scalar(select(func.count(ExhibitorSpaceEvent.id)).where(
        ExhibitorSpaceEvent.space_id == w.space_a.id,
        ExhibitorSpaceEvent.kind == SpaceEventKind.CONVITE_EMITIDO)) == 0
    if status == 303:
        assert "Nada foi gravado" in mensagem(panel, r)
    # O mesmo formulário continua utilizável: nada foi confirmado.
    assert codigo(post(panel, f"{url(w.edition, w.space_a.public_id)}/convite",
                       email=EMAIL, versao=v))


# ======================================= revogação por formulário desatualizado


def _portal(client, email):
    from .identity_support import portal_login

    r = portal_login(client, email)
    assert r.status_code == 200, r.text
    return r.json()["access_token"]


def test_formulario_antigo_nao_revoga_quem_substituiu(logged, client, db, mailer):
    """A abre a revogação de João; B revoga João e Maria assume (convite e
    aceite). O formulário de A é recusado: Maria continua, com as sessões,
    e não há histórico de revogação novo."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "joao@a.com")
    form_de_a = concessao(logged, w, w.space_a)
    assert "Acesso principal revogado. O portal" in mensagem(logged, revogar_acesso(logged, w, w.space_a))
    code = codigo(emitir(logged, w, w.space_a, email="maria@a.com"))
    verified_account(client, mailer, "maria@a.com", "Maria")
    assert accept(client, login(client, "maria@a.com"), code).status_code == 200
    portal_maria = _portal(client, "maria@a.com")
    app_maria = login(client, "maria@a.com")
    antes = revogacoes(db, w.space_a)
    r = revogar_acesso(logged, w, w.space_a, form_de_a)
    assert "Este formulário está desatualizado" in mensagem(logged, r)
    db.expire_all()
    maria = db.scalar(select(ExhibitorMembership).join(ExhibitorMembership.user).where(
        ExhibitorMembership.space_id == w.space_a.id,
        ExhibitorMembership.status == MembershipStatus.ATIVO))
    assert maria is not None and maria.user.email == "maria@a.com"
    assert revogacoes(db, w.space_a) == antes
    assert client.get(f"{API}/me", headers=auth(portal_maria)).status_code == 200
    assert client.get(f"{API}/me", headers=auth(app_maria)).status_code == 200


def test_formulario_antigo_nao_revoga_nova_concessao_da_mesma_conta(logged, client, db, mailer):
    """João é revogado e recebe nova concessão (mesma conta, mesma linha de
    vínculo, outro convite). O formulário da concessão antiga é recusado."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "joao@a.com")
    antigo = concessao(logged, w, w.space_a)
    revogar_acesso(logged, w, w.space_a, antigo)
    code = codigo(emitir(logged, w, w.space_a, email="joao@a.com"))
    assert accept(client, login(client, "joao@a.com"), code).status_code == 200
    novo = concessao(logged, w, w.space_a)
    assert novo != antigo and novo.split(":")[0] == antigo.split(":")[0]  # mesma linha
    portal = _portal(client, "joao@a.com")
    antes = revogacoes(db, w.space_a)
    r = revogar_acesso(logged, w, w.space_a, antigo)
    assert "Este formulário está desatualizado" in mensagem(logged, r)
    assert revogacoes(db, w.space_a) == antes
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 200
    # O formulário da concessão atual, sim.
    assert "Acesso principal revogado. O portal" in mensagem(logged, revogar_acesso(logged, w, w.space_a, novo))
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401


def test_mesma_revogacao_duas_vezes_so_a_primeira_vale(logged, client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "joao@a.com")
    grant = concessao(logged, w, w.space_a)
    assert "Acesso principal revogado. O portal" in mensagem(logged, revogar_acesso(logged, w, w.space_a, grant))
    assert "desatualizado" in mensagem(logged, revogar_acesso(logged, w, w.space_a, grant))
    assert revogacoes(db, w.space_a) == 1


@pytest.mark.parametrize("valor", ["", "abc", "1:999999"])
def test_concessao_ausente_ou_forjada(logged, client, db, mailer, valor):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "joao@a.com")
    r = revogar_acesso(logged, w, w.space_a, valor)
    assert "desatualizado" in mensagem(logged, r)
    assert revogacoes(db, w.space_a) == 0
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 200


@pytest.mark.parametrize("sqlstate,status", [("XX000", 500), ("40P01", 303)])
def test_falha_de_commit_na_revogacao(app, client, db, mailer, panel, armed, sqlstate, status):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "joao@a.com")
    grant = concessao(panel, w, w.space_a)
    token = csrf_of(panel)
    armed.append(sqlstate)
    r = revogar_acesso(panel, w, w.space_a, grant, csrf=token)
    assert r.status_code == status
    db.expire_all()
    assert db.scalar(select(ExhibitorMembership.status).where(
        ExhibitorMembership.space_id == w.space_a.id)) == MembershipStatus.ATIVO
    assert revogacoes(db, w.space_a) == 0
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 200
