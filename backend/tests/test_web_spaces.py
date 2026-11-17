"""F6.2 / E3: telas de consulta do acesso dos expositores no painel.

Pelo ciclo HTTP real do painel (login de administrador, menu, templates):
autenticação, isolamento entre edições, busca e filtro, contadores,
situação dos convites, equipe só para consulta, histórico com autor e
canal, ausência de tokens, `Cache-Control: no-store`, edição arquivada e o
custo em consultas (sem N+1).
"""

from __future__ import annotations

import re
from contextlib import contextmanager

from sqlalchemy import event, select

from app import editions
from app import exhibitor_access as access
from app import space_overview as overview
from app.identity import secret_hash
from app.mailer import MailKind, ManualDelivery
from app.models import (
    AppUser,
    EditionStatus,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    MembershipRole,
    utcnow,
)

from .identity_support import (
    API,
    auth,
    owner_with_portal,
    staff,
    world,
)


def url(edition, public_id: str | None = None) -> str:
    base = f"/admin/edicoes/{edition.id}/acessos"
    return f"{base}/{public_id}" if public_id else base


@contextmanager
def counting(engine):
    """Conta as consultas SQL feitas no bloco."""
    box = {"n": 0}

    def before(*args, **kwargs):
        box["n"] += 1

    event.listen(engine, "before_cursor_execute", before)
    try:
        yield box
    finally:
        event.remove(engine, "before_cursor_execute", before)


# ================================================== autenticação e isolamento


def test_exige_administrador_logado(client, db):
    w = world(db)
    for path in (url(w.edition), url(w.edition, w.space_a.public_id)):
        r = client.get(path, follow_redirects=False)
        assert r.status_code == 303 and r.headers["location"] == "/admin/login"


def test_isolamento_entre_edicoes(logged, db):
    w = world(db)
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    db.commit()
    assert logged.get(url(outra, w.space_a.public_id)).status_code == 404
    assert logged.get(url(w.edition, "nao-existe")).status_code == 404
    assert logged.get(f"/admin/edicoes/999999/acessos").status_code == 404
    # A lista de outra edição não mostra os espaços desta.
    pagina = logged.get(url(outra)).text
    assert "Empresa A" not in pagina and "Nenhum expositor com espaço" in pagina


def test_detalhe_nao_aceita_post(logged, db):
    """As ações têm rotas próprias (E4.1 a E4.3); a página de detalhe só
    é consultada."""
    w = world(db)
    assert logged.post(url(w.edition, w.space_a.public_id), data={}).status_code == 405


# ============================================================ lista


def test_lista_contadores_e_estados(logged, client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    access.invite_owner(db, mailer, w.space_b, "b@b.com", w.admin)
    livre = Exhibitor(revision_id=w.edition.revisions[0].id, name="LIVRE")
    db.add(livre)
    db.commit()
    r = logged.get(url(w.edition))
    assert r.status_code == 200
    assert r.headers["cache-control"] == "no-store"
    pagina = r.text
    dados = overview.access_overview(db, w.edition)
    assert (dados.counts.total, dados.counts.active, dados.counts.without_owner,
            dados.counts.pending_invitations, dados.counts.unlinked_exhibitors) == (2, 2, 1, 1, 1)
    assert "dono@a.com" in pagina and "b@b.com" in pagina
    # A com responsável (convite aceito); B com convite enviado, sem responsável.
    assert "Aceito" in pagina and "Enviado" in pagina
    assert "EXP001" in pagina and "EXP002" in pagina
    assert pagina.count('class="badge sp-ativo"') == 2


def test_busca_e_filtro(logged, client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    access.suspend_space(db, w.space_b, w.admin)
    db.commit()

    def nomes(**params):
        pagina = logged.get(url(w.edition), params=params).text
        return sorted(set(re.findall(r">(Empresa [AB])</a>", pagina)))

    assert nomes(situacao="suspenso") == ["Empresa B"]
    assert nomes(situacao="ativo") == ["Empresa A"]
    assert nomes(q="EXP002") == ["Empresa B"]
    assert nomes(q="DONO@A") == ["Empresa A"]
    assert nomes(q="empresa") == ["Empresa A", "Empresa B"]
    assert nomes(situacao="invalida") == ["Empresa A", "Empresa B"]  # ignorado
    pagina = logged.get(url(w.edition), params={"q": "zzz"}).text
    assert "Nenhum expositor encontrado para o filtro" in pagina
    # Os contadores são da edição inteira, mesmo com filtro.
    assert "0 de 2 espaço(s)" in pagina


def test_convite_expirado_na_lista_e_contador(logged, db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_b, "b@b.com", w.admin)
    db.execute(ExhibitorInvitation.__table__.update().values(expires_at=utcnow()))
    db.commit()
    pagina = logged.get(url(w.edition)).text
    assert 'class="badge inv-expirado"' in pagina
    assert overview.access_overview(db, w.edition).counts.pending_invitations == 0


# =========================================================== detalhe


def test_detalhe_convites_equipe_e_historico(logged, client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    staff(client, mailer, portal, w.space_a, "f@a.com", ["publicacoes.publicar"])
    client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                json={"email": "pendente@a.com", "permissions": []}, headers=auth(portal))
    # Espaço B: um convite revogado, um expirado (o último pendente).
    access.invite_owner(db, mailer, w.space_b, "b1@b.com", w.admin)
    db.commit()
    primeiro = db.scalar(select(ExhibitorInvitation.id).where(
        ExhibitorInvitation.email == "b1@b.com"))
    access.revoke_owner_invitation(db, w.space_b, primeiro, w.admin)
    access.invite_owner(db, ManualDelivery(), w.space_b, "b2@b.com", w.admin)
    db.execute(ExhibitorInvitation.__table__.update()
               .where(ExhibitorInvitation.email == "b2@b.com").values(expires_at=utcnow()))
    db.commit()

    a = logged.get(url(w.edition, w.space_a.public_id))
    assert a.status_code == 200 and a.headers["cache-control"] == "no-store"
    assert 'class="badge inv-aceito"' in a.text  # convite principal aceito
    assert "f@a.com" in a.text and "Funcionário" in a.text and "Publicar" in a.text
    assert "pendente@a.com" in a.text and 'class="badge inv-pendente"' in a.text
    assert "admin-f61@expogo.test" in a.text  # autoria no histórico
    assert "Cadastro associado" in a.text and "EXP001" in a.text

    b = logged.get(url(w.edition, w.space_b.public_id)).text
    assert 'class="badge inv-revogado"' in b and 'class="badge inv-expirado"' in b
    assert "(e-mail)" in b and "(entrega manual)" in b  # canal no histórico
    assert "Convite de acesso principal revogado" in b


def test_nenhum_token_ou_hash_no_html(logged, client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                json={"email": "p@a.com", "permissions": []}, headers=auth(portal))
    access.invite_owner(db, mailer, w.space_b, "b@b.com", w.admin)
    db.commit()
    paginas = [logged.get(url(w.edition)).text]
    paginas += [logged.get(url(w.edition, s.public_id)).text for s in (w.space_a, w.space_b)]
    tokens = [m.token for m in mailer.outbox if m.token]
    assert tokens
    hashes = list(db.scalars(select(ExhibitorInvitation.token_hash)))
    for pagina in paginas:
        for segredo in tokens + hashes + [secret_hash(t) for t in tokens]:
            assert segredo not in pagina


def test_edicao_arquivada_continua_visivel_so_leitura(logged, db):
    w = world(db)
    w.edition.status = EditionStatus.ARQUIVADA
    db.commit()
    for path in (url(w.edition), url(w.edition, w.space_a.public_id)):
        r = logged.get(path)
        assert r.status_code == 200 and "Somente leitura: esta edição está arquivada" in r.text


# ============================================================ menu


def test_menu_leva_aos_expositores_e_contagem_continua_barata(logged, db):
    """No menu em grupos, os acessos acendem "Convites e acessos" (grupo
    Expositores); a contagem agregada dos acessos continua numa consulta
    só."""
    w = world(db)
    pagina = logged.get(url(w.edition)).text
    assert re.search(r'<a href="/admin/convites"\s+class="active"', pagina)
    assert overview.menu_counts(db, w.edition) == (2, 2)  # 2 ativos sem responsável
    with counting(db.get_bind()) as c:
        overview.menu_counts(db, w.edition)
    assert c["n"] == 1


# ===================================================== custo e equivalência


def _populate(db, w, n: int, start: int = 0) -> None:
    """[n] espaços novos na edição, cada um com cadastro associado, acesso
    principal ativo e um convite pendente (dados montados direto no banco:
    só a leitura importa aqui)."""
    rev = w.edition.revisions[0]
    for i in range(start, start + n):
        cadastro = Exhibitor(revision_id=rev.id, name=f"CADASTRO {i}", external_code=f"C{i:03}")
        db.add(cadastro)
        db.flush()
        space = access.create_space(db, w.edition, f"Espaço {i:03}", w.admin)
        access.link_exhibitor(db, space, cadastro, w.admin)
        user = AppUser(email=f"dono{i}@x.com", name="D", password_hash="h",
                       email_verified_at=utcnow())
        db.add(user)
        db.flush()
        db.add(ExhibitorMembership(user_id=user.id, space_id=space.id,
                                   role=MembershipRole.RESPONSAVEL))
        db.add(ExhibitorInvitation(space_id=space.id, email=f"conv{i}@x.com",
                                   role=MembershipRole.RESPONSAVEL,
                                   token_hash=secret_hash(f"t{i}"),
                                   expires_at=utcnow() + access.INVITATION_TTL))
    db.commit()


def test_lista_tem_custo_constante_em_consultas(app, db, logged):
    """A lista dos acessos não faz nada espaço a espaço.

    - Serviço: o mesmo número de consultas para 3 e para 52 espaços.
    - Página: o menu lateral da F5.4 (pendências de publicação) consulta
      cadastro a cadastro; isso é preexistente e cresce igual na visão
      geral da edição, que não tem nada da E3. Por isso o que se compara é
      o custo **próprio** da página de acessos: a diferença para a visão
      geral da edição, que precisa ser a mesma com 3 e com 52 espaços.
    """
    w = world(db)
    _populate(db, w, 1)
    engine = app.state.engine

    def medir():
        db.expire_all()
        with counting(engine) as servico:
            dados = overview.access_overview(db, w.edition)
        with counting(engine) as acessos:
            assert logged.get(url(w.edition)).status_code == 200
        with counting(engine) as visao_geral:
            assert logged.get(f"/admin/edicoes/{w.edition.id}").status_code == 200
        return dados.counts.total, servico["n"], acessos["n"] - visao_geral["n"]

    poucos = medir()
    _populate(db, w, 49, start=1)
    muitos = medir()
    assert (poucos[0], muitos[0]) == (3, 52)
    assert muitos[1] == poucos[1], (poucos, muitos)  # serviço
    assert muitos[2] == poucos[2], (poucos, muitos)  # custo próprio da página
    print(f"consultas: serviço={muitos[1]} (3 e 52 espaços), "
          f"página de acessos menos visão geral={muitos[2]}")


def test_lista_agrupada_igual_ao_resumo_por_espaco(client, db, mailer):
    """A versão agrupada devolve exatamente o mesmo que o resumo feito
    espaço a espaço (a semântica da E1)."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    access.invite_owner(db, mailer, w.space_b, "b@b.com", w.admin)
    access.suspend_space(db, w.space_b, w.admin)
    _populate(db, w, 5)
    db.expire_all()
    agrupada = overview.list_spaces(db, w.edition)
    from app.models import ExhibitorSpace

    um_a_um = [
        overview._summary(db, w.edition, db.scalar(select(ExhibitorSpace).where(
            ExhibitorSpace.public_id == s.public_id)))
        for s in agrupada
    ]
    assert agrupada == um_a_um


def test_menu_mostra_a_situacao_da_edicao_nas_paginas_de_acesso(logged, db):
    """As páginas de acesso não podem esconder a situação da edição no menu
    (E4.4: os rótulos da situação do espaço sobrescreviam os da edição, e o
    menu mostrava "revisão 1 ·" sem a situação)."""
    w = world(db)
    for path in (url(w.edition), url(w.edition, w.space_a.public_id)):
        pagina = logged.get(path).text
        # Barra superior: a situação da edição e a revisão em preparação.
        assert 'class="chip st-rascunho">Rascunho</span>' in pagina, path
        assert "Em preparação: revisão 1" in pagina, path
        assert 'class="badge sp-ativo">Ativo</span>' in pagina, path


def test_mensagem_de_erro_distinta_da_de_sucesso(logged, db):
    """E5: o erro das ações de acesso aparece com o estilo de erro (e
    `role="alert"`); o sucesso, com o estilo normal. A marca de erro não
    passa para a mensagem seguinte."""
    from .test_web_space_actions import post

    w = world(db)
    detalhe = url(w.edition, w.space_a.public_id)
    r = post(logged, f"{detalhe}/suspender", confirmar="")
    pagina = logged.get(r.headers["location"]).text
    assert '<p class="flash flash-error" role="alert">Confirme a operação' in pagina
    r = post(logged, f"{detalhe}/suspender", confirmar="sim")
    pagina = logged.get(r.headers["location"]).text
    assert '<p class="flash" role="status">Espaço suspenso.' in pagina
    assert "flash-error" not in pagina
