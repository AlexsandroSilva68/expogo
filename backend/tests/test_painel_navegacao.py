"""Painel Administrativo modernizado: identificação das revisões, menu de
quatro áreas, seletor de edição, abas da edição e dos expositores,
moderação e indicadores. As regras são as mesmas das etapas anteriores;
aqui se confere a organização das telas e que nada ficou inacessível."""

from __future__ import annotations

import re

from sqlalchemy import select

from app.models import EditionRevision

from .conftest import csrf_of
from .test_publication import edicao, storage  # noqa: F401 (fixtures)


def _rev(db, edition, version) -> EditionRevision:
    db.expire_all()
    return db.scalar(select(EditionRevision).where(
        EditionRevision.edition_id == edition.id,
        EditionRevision.package_version == version))


def _criar_revisao_2(logged, edicao):  # noqa: F811
    r = logged.post(f"/admin/edicoes/{edicao.id}/revisoes",
                    data={"csrf": csrf_of(logged)}, follow_redirects=False)
    assert r.status_code == 303


# ===================================================== 1. revisões


def test_revisao_publicada_e_em_preparacao_nao_se_misturam(logged, db, edicao):  # noqa: F811
    pagina = logged.get(f"/admin/edicoes/{edicao.id}").text
    assert "No ar: revisão 1" in pagina and "Em preparação: revisão" not in pagina
    _criar_revisao_2(logged, edicao)
    rev2 = _rev(db, edicao, 2)
    pagina = logged.get(f"/admin/edicoes/{edicao.id}").text
    assert "No ar: revisão 1" in pagina
    assert "Em preparação: revisão 2" in pagina
    # O erro antigo: a situação da edição com o número do rascunho.
    assert not re.search(r"Publicada\s*·\s*revisão 2", pagina)
    # Também nas páginas da revisão em preparação.
    ferramenta = logged.get(f"/admin/edicoes/{edicao.id}/revisoes/{rev2.id}/plantas").text
    assert "No ar: revisão 1" in ferramenta and "Em preparação: revisão 2" in ferramenta


# ================================================ 2-3. menu e seletor


from .test_import import base, criar_edicao  # noqa: E402
from .test_import import edicao as edicao_por_slug  # noqa: E402


def test_sem_edicoes_expositores_e_indicadores_orientam_a_criar(logged):
    for area in ("/admin/expositores", "/admin/indicadores"):
        pagina = logged.get(area).text
        assert "Nenhuma edição cadastrada" in pagina and 'href="/admin/edicoes/nova"' in pagina


def test_seletor_guarda_a_edicao_e_abre_a_mesma_area(logged, db):
    criar_edicao(logged, "abcasa-2026", "ABCasa 2026")
    criar_edicao(logged, "abcasa-2027", "ABCasa 2027")
    e26, e27 = edicao_por_slug(db, "abcasa-2026"), edicao_por_slug(db, "abcasa-2027")
    # As duas aparecem no seletor do topo.
    pagina = logged.get("/admin/edicoes").text
    assert f'<option value="{e26.id}"' in pagina and f'<option value="{e27.id}"' in pagina
    # Trocar de edição em Expositores abre os cadastros da outra edição.
    r = logged.get(f"/admin/edicao-atual?id={e26.id}&secao=expositores", follow_redirects=False)
    assert r.status_code == 303 and r.headers["location"] == "/admin/expositores"
    r = logged.get("/admin/expositores", follow_redirects=False)
    assert r.headers["location"] == f"{base(e26)}/expositores"
    r = logged.get(f"/admin/edicao-atual?id={e27.id}&secao=indicadores", follow_redirects=False)
    assert r.headers["location"] == "/admin/indicadores"
    r = logged.get("/admin/indicadores", follow_redirects=False)
    assert r.headers["location"] == f"/admin/edicoes/{e27.id}/painel"
    # Edições e moderação levam à mesma edição.
    assert logged.get(f"/admin/edicao-atual?id={e26.id}&secao=edicoes",
                      follow_redirects=False).headers["location"] == f"/admin/edicoes/{e26.id}"
    assert logged.get(f"/admin/edicao-atual?id={e26.id}&secao=moderacao",
                      follow_redirects=False).headers["location"] == f"/admin/moderacao?edicao={e26.id}"
    # Edição inexistente: 404, e a escolha anterior continua.
    assert logged.get("/admin/edicao-atual?id=999", follow_redirects=False).status_code == 404
    assert logged.get("/admin/edicao-atual?id=abc", follow_redirects=False).status_code == 404


def test_a_pagina_aberta_define_a_edicao_em_trabalho_sem_misturar(logged, db):
    """A edição da URL manda: abrir uma página de outra edição a torna a
    edição em trabalho, e os dados mostrados são os dela."""
    criar_edicao(logged, "abcasa-2026", "ABCasa 2026")
    criar_edicao(logged, "abcasa-2027", "ABCasa 2027")
    e26, e27 = edicao_por_slug(db, "abcasa-2026"), edicao_por_slug(db, "abcasa-2027")
    logged.get(f"/admin/edicao-atual?id={e26.id}&secao=edicoes")
    pagina = logged.get(f"/admin/edicoes/{e27.id}").text
    assert re.search(rf'<option value="{e27.id}"\s+selected>ABCasa 2027', pagina)
    assert logged.get("/admin/expositores", follow_redirects=False).headers["location"] \
        == f"{base(e27)}/expositores"
    # Sem login, nada: nem seletor nem entradas.
    from fastapi.testclient import TestClient
    anon = TestClient(logged.app)
    for path in ("/admin/expositores", "/admin/indicadores", f"/admin/edicao-atual?id={e26.id}"):
        r = anon.get(path, follow_redirects=False)
        assert r.status_code == 303 and r.headers["location"] == "/admin/login"


def test_menu_responsivo_e_css_sem_o_do_portal(logged, client):
    pagina = logged.get("/admin/edicoes").text
    assert 'class="menu-toggle" aria-controls="menu" aria-expanded="false"' in pagina
    assert 'href="#conteudo"' in pagina and 'id="conteudo"' in pagina
    assert "/admin/static/admin.css" in pagina and "portal.css" not in pagina
    # O portal continua com os dois arquivos.
    assert "/admin/static/portal.css" in client.get("/portal/entrar").text
    css = client.get("/admin/static/admin.css").text
    for regra in (".timeline", ".toolbar", ".charts", ".chip.st-aceito", "@media (max-width: 860px)"):
        assert regra in css


# ================================================ 4-6. páginas da edição


def test_abas_da_edicao_e_ferramentas_a_dois_cliques(logged, db):
    criar_edicao(logged)
    e = edicao_por_slug(db)
    rev = e.revisions[-1]
    geral = logged.get(f"/admin/edicoes/{e.id}").text
    for aba in ("Visão geral", "Preparar edição", "Histórico"):
        assert f">{aba}</a>" in geral
    assert 'class="on" aria-current="page">Visão geral' in geral
    # Preparar edição: todas as ferramentas técnicas, cada uma com link direto.
    preparar = logged.get(f"/admin/edicoes/{e.id}/preparar").text
    b = base(e)
    for destino in (f"{b}/plantas", f"{b}/grafo", f"{b}/rotas", f"{b}/estandes",
                    f"{b}/expositores", f"{b}/sugestoes-posicoes", f"{b}/pacote",
                    f"{b}/diferencas", f"/admin/edicoes/{e.id}#publicacao"):
        assert f'href="{destino}"' in preparar, destino
    for rotulo in ("Plantas", "Grafo", "Alinhamento", "Rotas", "Estandes", "Expositores",
                   "Posições e chegadas", "Pacote e publicação"):
        assert f">{rotulo}</a>" in preparar, rotulo
    # Histórico: revisões, diferenças, restauração e nova edição.
    historico = logged.get(f"/admin/edicoes/{e.id}/historico").text
    assert f'href="/admin/edicoes/{e.id}/duplicar"' in historico
    assert f'href="/admin/edicoes/{e.id}/revisoes/{rev.id}/diferencas"' in historico
    assert "Em preparação" in historico and "Operações administrativas" in historico


def test_historico_marca_so_a_publicada_como_no_ar(logged, db, edicao):  # noqa: F811
    _criar_revisao_2(logged, edicao)
    historico = logged.get(f"/admin/edicoes/{edicao.id}/historico").text
    linhas = re.findall(r"<tr>\s*<td><b>(\d+)</b></td>\s*<td>(.*?)</td>", historico, re.S)
    estados = {v: ("No ar" if "No ar" in c else "Em preparação" if "Em preparação" in c else c.strip())
               for v, c in linhas}
    assert estados == {"2": "Em preparação", "1": "No ar"}
    # A publicação continua só na página do pacote, com o serviço de sempre.
    preparar = logged.get(f"/admin/edicoes/{edicao.id}/preparar").text
    assert "Revisão 2 em preparação · revisão 1 no ar" in preparar
