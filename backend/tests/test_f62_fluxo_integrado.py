"""F6.2 / E4.4: o fluxo administrativo completo, de ponta a ponta.

Só pelas rotas HTTP reais (painel do administrador e API das contas), sem
chamar os serviços diretamente nem substituir nada por mocks, conferindo
o estado gravado:

administrador → edição e cadastros → espaço criado e associado →
habilitado → convite gerado (entrega manual) → aceite → login no portal →
espaços permitidos → reemissão e revogação de convite → suspensão e
reabilitação → revogação do acesso principal → sessões encerradas ou
preservadas → histórico administrativo.

Os detalhes de cada regra têm testes próprios (E1 a E4.3); aqui se
confere que as peças funcionam juntas, inclusive nos caminhos de erro, nas
ações repetidas e na edição arquivada.
"""

from __future__ import annotations

import re

from sqlalchemy import select

from app.models import (
    Edition,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    MembershipStatus,
    SpaceEventKind,
    SpaceStatus,
)

from .conftest import csrf_of
from .identity_support import API, accept, auth, expire, login, portal_login, verified_account
from .test_import import criar_edicao, edicao, expositor
from .test_web_space_actions import mensagem, post

DONO = "dono@empresa.com"
CODIGO = re.compile(r'<code id="invite-code">([^<]+)</code>')


def _acessos(e: Edition) -> str:
    return f"/admin/edicoes/{e.id}/acessos"


def _espaco(db, nome) -> ExhibitorSpace:
    db.expire_all()
    return db.scalar(select(ExhibitorSpace).where(ExhibitorSpace.display_name == nome))


def _cadastro_id(db, e, codigo) -> int:
    return next(x.id for x in edicao(db, e.slug).revisions[-1].exhibitors
                if x.external_code == codigo)


def _campo(pagina, nome) -> str:
    return re.search(rf'name="{nome}" value="([^"]*)"', pagina).group(1)


def _convite(c, detalhe, email, confirmar="") -> str:
    pagina = c.get(detalhe).text
    r = post(c, f"{detalhe}/convite", email=email, versao=_campo(pagina, "versao"),
             confirmar=confirmar)
    assert r.status_code == 200, mensagem(c, r)
    assert r.headers["cache-control"] == "no-store"
    return CODIGO.search(r.text).group(1)


def _revogar_acesso(c, detalhe):
    concessao = _campo(c.get(detalhe).text, "concessao")
    return post(c, f"{detalhe}/revogar-acesso", concessao=concessao, confirmar="sim")


def _eventos(db, space) -> list[SpaceEventKind]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorSpaceEvent.kind).where(
        ExhibitorSpaceEvent.space_id == space.id).order_by(ExhibitorSpaceEvent.id)))


def _espacos_do_dono(client, token) -> dict[str, str]:
    r = client.get(f"{API}/me/exhibitors", headers=auth(token))
    assert r.status_code == 200
    return {x["exhibitor_name"]: x["space_status"] for x in r.json()["exhibitors"]}


def test_fluxo_administrativo_completo(logged, db, mailer):
    c = logged  # o mesmo cliente: cookie do painel e token da API
    # 1-2. Edição e cadastros (painel).
    criar_edicao(c)
    e = edicao(db)
    expositor(c, e, "BONATTO", code="EXP001")
    expositor(c, e, "CASA FINA", code="EXP002")
    lista = _acessos(e)

    # 2-3. Espaço criado já associado; outro criado e associado depois.
    r = post(c, lista, display_name="Bonatto", exhibitor_id=str(_cadastro_id(db, e, "EXP001")))
    assert "associado ao cadastro BONATTO" in mensagem(c, r)
    bonatto = _espaco(db, "Bonatto")
    d1 = f"{lista}/{bonatto.public_id}"
    post(c, lista, display_name="Casa Fina")
    casa = _espaco(db, "Casa Fina")
    d2 = f"{lista}/{casa.public_id}"
    r = post(c, f"{d2}/associar", exhibitor_id=str(_cadastro_id(db, e, "EXP002")))
    assert "Cadastro associado: CASA FINA." in mensagem(c, r)
    assert "Prontos para convidar" in c.get(lista).text

    # 4. Habilitação (e repetição sem efeito).
    for d in (d1, d2):
        assert "Espaço habilitado." in mensagem(c, post(c, f"{d}/habilitar"))
    assert "já estava ativo" in mensagem(c, post(c, f"{d1}/habilitar"))

    # 5-7. Convite gerado, entregue à mão e aceito pela conta verificada.
    codigo = _convite(c, d1, DONO)
    assert codigo not in c.get(d1).text  # não reaparece
    verified_account(c, mailer, DONO, "Dona da empresa")
    app_token = login(c, DONO)
    assert accept(c, app_token, codigo).status_code == 200
    r = accept(c, app_token, codigo)  # uso único
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"

    # 8-9. Portal e espaços permitidos.
    r = portal_login(c, DONO)
    assert r.status_code == 200
    portal = r.json()["access_token"]
    assert _espacos_do_dono(c, app_token) == {"Bonatto": "ativo"}
    equipe = f"{API}/portal/exhibitors/{{}}/team"
    assert c.get(equipe.format(bonatto.public_id), headers=auth(portal)).status_code == 200
    # Espaço sem vínculo: 404 (a autorização não revela que ele existe).
    assert c.get(equipe.format(casa.public_id), headers=auth(portal)).status_code == 404

    # 10. Convites do segundo espaço: emitir, reemitir, revogar; por fim,
    # um válido que a mesma conta aceita.
    antigo = _convite(c, d2, "outra@empresa.com")
    novo = _convite(c, d2, "outra@empresa.com", confirmar="sim")
    pendente = db.scalar(select(ExhibitorInvitation).where(
        ExhibitorInvitation.space_id == casa.id,
        ExhibitorInvitation.revoked_at.is_(None)))
    r = post(c, f"{d2}/convites/{pendente.id}/revogar", confirmar="sim")
    assert "Convite revogado" in mensagem(c, r)
    verified_account(c, mailer, "outra@empresa.com", "Outra")
    outra = login(c, "outra@empresa.com")
    for code in (antigo, novo):
        assert accept(c, outra, code).json()["error"]["code"] == "invalid_invitation"
    assert accept(c, app_token, _convite(c, d2, DONO)).status_code == 200
    assert _espacos_do_dono(c, app_token) == {"Bonatto": "ativo", "Casa Fina": "ativo"}

    # 11. Suspensão e reabilitação: o portal fica pelo outro espaço.
    assert "Espaço suspenso." in mensagem(c, post(c, f"{d1}/suspender", confirmar="sim"))
    assert c.get(equipe.format(bonatto.public_id), headers=auth(portal)).json()["error"]["code"] \
        == "space_unavailable"
    assert c.get(equipe.format(casa.public_id), headers=auth(portal)).status_code == 200
    assert "já estava suspenso" in mensagem(c, post(c, f"{d1}/suspender", confirmar="sim"))
    assert "Espaço reabilitado." in mensagem(c, post(c, f"{d1}/habilitar"))
    assert c.get(equipe.format(bonatto.public_id), headers=auth(portal)).status_code == 200

    # 12-14. Revogação do acesso principal: primeiro em um espaço (o portal
    # continua pelo outro), depois no último (o portal é encerrado; o app,
    # não).
    assert "Acesso principal revogado. O portal" in mensagem(c, _revogar_acesso(c, d1))
    assert c.get(equipe.format(casa.public_id), headers=auth(portal)).status_code == 200
    assert _espacos_do_dono(c, app_token) == {"Casa Fina": "ativo"}
    assert "Acesso principal revogado. O portal" in mensagem(c, _revogar_acesso(c, d2))
    assert c.get(f"{API}/me", headers=auth(portal)).status_code == 401
    assert c.get(f"{API}/me", headers=auth(app_token)).status_code == 200
    assert portal_login(c, DONO).json()["error"]["code"] == "portal_not_allowed"
    # Reabilitar não devolve nada.
    post(c, f"{d1}/suspender", confirmar="sim")
    post(c, f"{d1}/habilitar")
    assert c.get(f"{API}/me", headers=auth(portal)).status_code == 401

    # 15. Histórico administrativo, na ordem, e o que a página mostra.
    assert _eventos(db, bonatto) == [
        SpaceEventKind.CRIADO, SpaceEventKind.ASSOCIADO, SpaceEventKind.HABILITADO,
        SpaceEventKind.CONVITE_EMITIDO, SpaceEventKind.SUSPENSO,
        SpaceEventKind.REABILITADO, SpaceEventKind.ACESSO_REVOGADO,
        SpaceEventKind.SUSPENSO, SpaceEventKind.REABILITADO,
    ]
    assert _eventos(db, casa) == [
        SpaceEventKind.CRIADO, SpaceEventKind.ASSOCIADO, SpaceEventKind.HABILITADO,
        SpaceEventKind.CONVITE_EMITIDO, SpaceEventKind.CONVITE_REEMITIDO,
        SpaceEventKind.CONVITE_REVOGADO, SpaceEventKind.CONVITE_EMITIDO,
        SpaceEventKind.ACESSO_REVOGADO,
    ]
    pagina = c.get(d1).text
    for rotulo in ("Espaço criado", "Cadastro associado", "Habilitado",
                   "Convite de acesso principal emitido", "Suspenso", "Reabilitado",
                   "Acesso principal revogado", "entrega manual"):
        assert rotulo in pagina
    assert all(code not in pagina for code in (codigo, antigo, novo))
    assert db.scalar(select(ExhibitorMembership.status).where(
        ExhibitorMembership.space_id == bonatto.id)) == MembershipStatus.REVOGADO


def test_caminhos_de_erro_e_edicao_arquivada(logged, client, db, mailer):
    c = logged
    criar_edicao(c)
    e = edicao(db)
    expositor(c, e, "BONATTO", code="EXP001")
    lista = _acessos(e)
    # Associado ao cadastro (exigido para habilitar e convidar).
    post(c, lista, display_name="Bonatto", exhibitor_id=str(_cadastro_id(db, e, "EXP001")))
    d1 = f"{lista}/{_espaco(db, 'Bonatto').public_id}"
    post(c, f"{d1}/habilitar")

    # Convite expirado não é aceito; um novo, sim.
    codigo = _convite(c, d1, DONO)
    expire(db, ExhibitorInvitation, email=DONO)
    verified_account(c, mailer, DONO, "Dona")
    app_token = login(c, DONO)
    assert accept(c, app_token, codigo).json()["error"]["code"] == "invalid_invitation"
    # A conta errada não aceita o convite de outro e-mail.
    verified_account(c, mailer, "intrusa@x.com", "Intrusa")
    novo = _convite(c, d1, DONO, confirmar="sim")
    r = accept(c, login(c, "intrusa@x.com"), novo)
    assert r.json()["error"]["code"] == "invitation_for_other_account"
    assert accept(c, app_token, novo).status_code == 200

    # Estados inválidos: convite com acesso principal ativo; espaço
    # suspenso; formulário repetido.
    pagina = c.get(d1).text
    assert f"{d1}/convite\"" not in pagina
    r = post(c, f"{d1}/convite", email="x@x.com", versao=str(10**6), confirmar="sim")
    assert "Nenhum convite foi gerado" in mensagem(c, r)

    # Edição arquivada (pela rota do painel): só leitura, sem formulários,
    # e toda ação recusada sem mudar nada.
    post(c, f"/admin/edicoes/{e.id}/status", target="arquivada")
    db.expire_all()
    assert edicao(db).status.value == "arquivada"
    for pagina in (c.get(lista).text, c.get(d1).text):
        corpo = pagina.split("<h1>", 1)[1]
        assert "Somente leitura: esta edição está arquivada" in corpo
        assert 'method="post"' not in corpo
    concessao = db.scalar(select(ExhibitorMembership).where(
        ExhibitorMembership.status == MembershipStatus.ATIVO))
    from app.exhibitor_access import owner_grant

    for path, data in ((lista, {"display_name": "Nova"}),
                       (f"{d1}/suspender", {"confirmar": "sim"}),
                       (f"{d1}/revogar-acesso", {"confirmar": "sim",
                                                 "concessao": owner_grant(concessao)})):
        assert "A edição está arquivada" in mensagem(c, post(c, path, **data)), path
    db.expire_all()
    assert _espaco(db, "Nova") is None
    assert db.scalar(select(ExhibitorMembership.status).where(
        ExhibitorMembership.id == concessao.id)) == MembershipStatus.ATIVO
    assert c.get(f"{API}/me/exhibitors", headers=auth(app_token)).status_code == 200

    # Sem login e sem CSRF válido: nada passa.
    c.post("/admin/logout", data={"csrf": csrf_of(c)})
    r = c.post(f"{d1}/suspender", data={"csrf": "x", "confirmar": "sim"},
               follow_redirects=False)
    assert r.headers["location"] == "/admin/login"
    db.expire_all()
    assert _espaco(db, "Bonatto").status == SpaceStatus.ATIVO
