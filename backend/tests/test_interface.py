"""Interface do painel: menu lateral, visão geral da edição e pendências com
o endereço da tela que as resolve. As regras são as mesmas das etapas
anteriores; aqui se confere o que a tela mostra."""

from __future__ import annotations

import re

from app import editions as svc

from .conftest import csrf_of
from .test_import import base, criar_edicao, edicao, expositor
from .test_plans_stands import enviar_planta, png
from .test_positions import cadastrar, estande, planta, posicionar


def test_login_sem_menu_lateral(client):
    pagina = client.get("/admin/login").text
    assert 'class="side"' not in pagina
    assert "Entrar no painel" in pagina


def test_lista_de_edicoes_com_menu_e_cartoes(logged, db):
    pagina = logged.get("/admin/edicoes").text
    assert 'class="side"' in pagina
    assert "Nenhuma edição cadastrada" in pagina
    criar_edicao(logged)
    pagina = logged.get("/admin/edicoes").text
    assert 'class="card edition-card"' in pagina
    assert re.search(r'<a href="/admin/edicoes"\s+class="active"', pagina)


def _ativo(pagina):
    return re.search(r'class="active" aria-current="page">\s*<svg><use href="#i-([\w-]+)"/></svg>'
                     r'<span>([^<]+)</span>', pagina).groups()


def _itens(pagina):
    nav = pagina.split('<nav class="nav"', 1)[1].split("</nav>", 1)[0]
    return re.findall(r'</svg><span>([^<]+)</span>', nav)


def _grupos(pagina):
    nav = pagina.split('<nav class="nav"', 1)[1].split("</nav>", 1)[0]
    return re.findall(r'<p class="nav-group">([^<]+)</p>', nav)


def test_menu_em_grupos_com_o_item_ativo(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Azul", png(40, 30, 1))
    cadastrar(logged, e, "A-12", planta(db, "Azul").id)
    azul = planta(db, "Azul").id
    pagina = logged.get(f"{base(e)}/estandes").text
    assert "ABCasa 2026" in pagina and "Em preparação: revisão 1" in pagina
    assert _grupos(pagina) == ["Visão geral", "Feira", "Expositores", "Conteúdo"]
    assert _itens(pagina) == [
        "Dashboard", "Edições", "Dados da feira", "Atualizar dados", "Publicar no app",
        "Histórico", "Cadastros", "Convites e acessos", "Estandes", "Publicações"]
    # Estandes, posições e chegadas acendem Estandes; plantas, grafo e
    # rotas, Atualizar dados; o pacote, Publicar no app; a página da
    # edição, Dados da feira; a lista, Edições; o painel, Dashboard.
    assert _ativo(pagina) == ("grid", "Estandes")
    assert _ativo(logged.get(f"{base(e)}/plantas/{azul}/posicionar").text) == ("grid", "Estandes")
    for path in (f"{base(e)}/plantas", f"{base(e)}/grafo", f"{base(e)}/rotas",
                 f"/admin/edicoes/{e.id}/preparar"):
        assert _ativo(logged.get(path).text) == ("map", "Atualizar dados"), path
    assert _ativo(logged.get(f"{base(e)}/pacote").text) == ("upload", "Publicar no app")
    assert _ativo(logged.get(f"/admin/edicoes/{e.id}").text) == ("settings", "Dados da feira")
    assert _ativo(logged.get(f"/admin/edicoes/{e.id}/historico").text) == ("history", "Histórico")
    assert _ativo(logged.get(f"{base(e)}/expositores").text) == ("store", "Cadastros")
    assert _ativo(logged.get("/admin/edicoes").text) == ("list", "Edições")
    assert _ativo(logged.get(f"/admin/edicoes/{e.id}/painel").text) == ("target", "Dashboard")
    assert _ativo(logged.get("/admin/moderacao").text) == ("flag", "Publicações")
    # Os atalhos do menu abrem a página da feira em trabalho.
    for atalho, destino in (("/admin/atualizar", f"/admin/edicoes/{e.id}/preparar"),
                            ("/admin/publicar", f"{base(e)}/pacote"),
                            ("/admin/historico", f"/admin/edicoes/{e.id}/historico"),
                            ("/admin/convites", f"/admin/edicoes/{e.id}/acessos"),
                            ("/admin/estandes", f"/admin/edicoes/{e.id}/expositores/gerenciar")):
        r = logged.get(atalho, follow_redirects=False)
        assert r.status_code == 303 and r.headers["location"] == destino, atalho


def test_visao_geral_vazia_orienta_o_primeiro_passo(logged, db):
    criar_edicao(logged)
    pagina = logged.get(f"/admin/edicoes/{edicao(db).id}").text
    # Progresso por etapas verificáveis, com a publicação (sem o anel de %).
    assert "0 de 6 etapas concluídas, incluindo a publicação" in pagina
    assert 'class="ring"' not in pagina and "% da edição" not in pagina
    assert "Enviar a planta da feira" in pagina
    assert "O mapa aparece aqui" in pagina
    assert "Preparação" in pagina


def test_visao_geral_com_dados_e_pendencias_com_link(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Azul", png(40, 30, 1))
    azul = planta(db, "Azul").id
    cadastrar(logged, e, "A-12", azul)
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    expositor(logged, e, "SOLTO", code="EXP002")
    pagina = logged.get(f"/admin/edicoes/{e.id}").text
    # Pendências: o mesmo texto de antes, agora com o endereço que resolve.
    assert "1 expositor(es) sem estande vinculado." in pagina
    assert f'href="{base(e)}/expositores">Resolver' in pagina
    assert f'href="{base(e)}/plantas/{azul}/posicionar?mostrar=sem">Resolver' in pagina
    assert f'href="{base(e)}/grafo">Resolver' in pagina
    # Indicadores e miniatura do mapa.
    assert "Expositores com estande" in pagina and "de 2" in pagina
    assert f'href="{base(e)}/plantas/{azul}/imagem"' in pagina
    # A área de publicação aponta para o pacote da revisão (Fase 7).
    assert "ainda não tem pacote exportado e certificado" in pagina
    assert f'href="{base(e)}/pacote">Pacote da revisão 1' in pagina

    posicionar(logged, e, azul, estande(db, "A-12").id, 0.5, 0.5)
    pagina = logged.get(f"/admin/edicoes/{e.id}").text
    assert 'class="mini-dot warn"' in pagina, "destino ainda sem chegada"


def test_publication_blockers_mantem_os_textos(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    cadastrar(logged, e, "A-12")
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    e = edicao(db)
    textos = svc.publication_blockers(e)
    assert textos[-1] == "A revisão 1 ainda não tem pacote exportado e certificado."
    assert [i.text for i in svc.publication_issues(e)] == textos[:-1]
    assert all(i.url for i in svc.publication_issues(e))


def test_editor_aceita_filtro_pelo_endereco(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Azul", png(40, 30, 1))
    r = logged.get(f"{base(e)}/plantas/{planta(db, 'Azul').id}/posicionar?mostrar=chegada")
    assert r.status_code == 200
    assert 'value="chegada"' in r.text


def test_formularios_continuam_com_csrf(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    pagina = logged.get(f"/admin/edicoes/{e.id}").text
    token = csrf_of(logged)
    # Sair, nome e estado: todos os formulários da página levam o token.
    assert pagina.count(f'name="csrf" value="{token}"') >= 3
