"""F5.4 (correção de desempenho): os vínculos expositor ↔ estande usados nas
pendências de publicação, no menu lateral e na visão geral são carregados
em consultas agrupadas (`editions.load_stand_links`), e não um cadastro e
um estande por vez.

Os resultados têm de ser os mesmos de antes: cada comparação calcula a
mesma coisa com e sem a carga agrupada (sem ela, é o comportamento
anterior, com carga preguiçosa objeto a objeto).
"""

from __future__ import annotations

import re
from dataclasses import replace

import pytest

from app import editions as svc
from app import navigation, overview
from app.models import Edition, EditionStatus, Exhibitor, Stand

from .conftest import csrf_of
from .test_import import base, criar_edicao, edicao, expositor
from .test_plans_stands import enviar_planta, png
from .test_positions import cadastrar, planta, posicionar, estande
from .test_web_spaces import counting


@pytest.fixture
def sem_carga_agrupada(monkeypatch):
    """Volta ao comportamento anterior: vínculos carregados um a um."""
    def desligar():
        # O menu não carrega mais vínculos (é leve); as listas de
        # expositores e estandes usam `svc.load_stand_links`.
        for module in (svc, overview):
            monkeypatch.setattr(module, "load_stand_links", lambda revision: None)
    return desligar


def cenario(logged, db) -> Edition:
    """Edição com casos variados: estande posicionado ou não, com um, dois ou
    nenhum expositor; expositor com um, dois ou nenhum estande."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Azul", png(40, 30, 1))
    azul = planta(db, "Azul").id
    for code in ("A-12", "B-01", "C-03"):
        cadastrar(logged, e, code, azul)
    cadastrar(logged, e, "D-07")  # sem planta
    posicionar(logged, e, azul, estande(db, "A-12").id, 0.5, 0.5)
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    expositor(logged, e, "DUO", code="EXP002", stands="A-12, B-01")
    expositor(logged, e, "SEM PLANTA", code="EXP003", stands="D-07")
    expositor(logged, e, "SOLTO", code="EXP004")
    expositor(logged, e, "AVULSO", code="EXP005")
    return edicao(db)


def em_massa(app, revision_id: int, total: int, start: int = 0) -> None:
    """[total] cadastros e [total] estandes; metade com vínculo."""
    with app.state.session_factory() as s:
        for i in range(start, start + total):
            e = Exhibitor(revision_id=revision_id, name=f"M{i:04}",
                          external_code=f"M{i:04}")
            st = Stand(revision_id=revision_id, code=f"M-{i:04}")
            if i % 2 == 0:
                e.stands = [st]
            s.add_all([e, st])
        s.commit()


def calcular(app, edition_id: int):
    """Pendências, visão geral e menu em sessões novas (sem cache). Objetos
    do banco viram o id: entre sessões, eles só se comparam por identidade."""
    with app.state.session_factory() as s:
        e = s.get(Edition, edition_id)
        issues = svc.publication_issues(e)
    with app.state.session_factory() as s:
        visao = overview.edition_overview(s, s.get(Edition, edition_id))
        if visao.map is not None:
            visao = replace(visao, map=replace(visao.map, plan=visao.map.plan.id))
    with app.state.session_factory() as s:
        e = s.get(Edition, edition_id)
        menu = navigation.build_sidebar(f"/admin/edicoes/{e.id}", e, navigation.choices(s))
        menu = (menu.section, [i.label for i in menu.items], menu.edition)
    return issues, visao, menu


def sem_csrf(html: str) -> str:
    return re.sub(r'name="csrf" value="[^"]*"', 'name="csrf"', html)


def test_resultados_iguais_com_e_sem_carga_agrupada(logged, db, app, sem_carga_agrupada):
    e = cenario(logged, db)
    em_massa(app, e.revisions[-1].id, 30)
    paginas = (f"/admin/edicoes/{e.id}", f"{base(e)}/expositores",
               f"{base(e)}/estandes", f"/admin/edicoes/{e.id}/acessos")

    def html():
        respostas = [logged.get(p) for p in paginas]
        assert all(r.status_code == 200 for r in respostas)
        return [sem_csrf(r.text) for r in respostas]

    depois = calcular(app, e.id)
    html_depois = html()

    sem_carga_agrupada()
    antes = calcular(app, e.id)
    html_antes = html()

    assert depois == antes
    assert html_depois == html_antes
    textos = [i.text for i in depois[0]]
    assert "17 expositor(es) sem estande vinculado." in textos
    assert any("estande(s) com expositores ainda sem posição" in t for t in textos)


def test_alteracao_ainda_nao_gravada_e_respeitada(logged, db, app, sem_carga_agrupada):
    e = cenario(logged, db)

    def contar_sem_estande(edition_id):
        with app.state.session_factory() as s:
            ed = s.get(Edition, edition_id)
            rev = ed.revisions[-1]
            solto = next(x for x in rev.exhibitors if x.name == "SOLTO")
            solto.stands = [next(x for x in rev.stands if x.code == "C-03")]
            texto = svc.publication_issues(ed)[0].text
            s.rollback()
            return texto

    depois = contar_sem_estande(e.id)
    sem_carga_agrupada()
    assert depois == contar_sem_estande(e.id) == "1 expositor(es) sem estande vinculado."


def test_consultas_nao_crescem_com_os_cadastros(logged, db, app):
    e = cenario(logged, db)
    paginas = (f"/admin/edicoes/{e.id}", f"{base(e)}/expositores",
               f"{base(e)}/estandes", f"/admin/edicoes/{e.id}/acessos")

    def medir():
        with app.state.session_factory() as s, counting(app.state.engine) as n:
            svc.publication_issues(s.get(Edition, e.id))
        custos = [n["n"]]
        for p in paginas:
            with counting(app.state.engine) as n:
                assert logged.get(p).status_code == 200
            custos.append(n["n"])
        return custos

    poucos = medir()
    em_massa(app, e.revisions[-1].id, 120)
    muitos = medir()
    print(f"\nconsultas com 5 e com 125 cadastros (pendências, visão geral, "
          f"expositores, estandes, acessos): {poucos} -> {muitos}")
    assert muitos == poucos


def test_publicacao_continua_bloqueada(logged, db, app):
    e = cenario(logged, db)
    with app.state.session_factory() as s:
        textos = svc.publication_blockers(s.get(Edition, e.id))
    assert textos[-1] == "A revisão 1 ainda não tem pacote exportado e certificado."
    for alvo in ("em_teste", "publicada"):
        logged.post(f"/admin/edicoes/{e.id}/status",
                    data={"csrf": csrf_of(logged), "target": alvo})
    assert edicao(db).status == EditionStatus.EM_TESTE
