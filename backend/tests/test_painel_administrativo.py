"""Painel Administrativo: edições independentes, edição padrão, catálogo
do aplicativo, restauração, comparação de revisões, trilha, moderação e
indicadores.

Parte do pacote embutido no APK (revisão 1 da ABCasa 2026); a planta fica
fora do git, e sem ela os testes que publicam são pulados.
"""

from __future__ import annotations

import re

import pytest
from sqlalchemy import func, select

from app import edition_admin as eadm
from app import moderation as mod
from app import package_export as pkg
from app import publications as pubs
from app.editions import create_edition
from app.exhibitors import ExhibitorInput, add_exhibitor

from .identity_support import reader
from app.models import (
    AdminAuditEvent,
    Edition,
    EditionRevision,
    EditionStatus,
    ExhibitorSpaceLink,
    Publication,
    PublicationStatus,
    RevisionStatus,
    Stand,
)
from app.publication import PublicationError, create_revision
from app.revision_data import add_stand, set_stand_position

from .conftest import csrf_of
from .exportar_para_app import NO_EXP001, complete_stand, embedded_package, publish

PLANTA = "assets/map/planta_abcasa_2026.png"
precisa_planta = pytest.mark.skipif(
    not (pkg.APP_ROOT / PLANTA).is_file(), reason="planta local ausente (fora do git)")


@pytest.fixture
def storage(app):
    return app.state.plan_storage


@pytest.fixture
def abcasa2026(db, admin, storage):
    edition = create_edition(db, slug="abcasa-2026", name="ABCasa 2026", created_by=admin)
    rev1 = edition.revisions[0]
    pkg.register_package_source(db, storage, rev1, embedded_package(), created_by=admin)
    publish(db, storage, rev1)
    db.commit()
    return edition


def _rev(db, edition, version) -> EditionRevision:
    db.expire_all()
    return db.scalar(select(EditionRevision).where(
        EditionRevision.edition_id == edition.id,
        EditionRevision.package_version == version))


def _post(client, url, page, **data):
    return client.post(url, data={"csrf": csrf_of(client, page), **data},
                       follow_redirects=False)


def _flash(client, url) -> str:
    m = re.search(r'<p class="flash[^"]*"[^>]*>([^<]+)</p>', client.get(url).text)
    return m.group(1) if m else ""


# ============================================== edições independentes


@precisa_planta
def test_preparar_2027_mantem_2026_publicada_e_independente(logged, db, storage, abcasa2026):
    rev1 = _rev(db, abcasa2026, 1)
    complete = complete_stand  # (marca a planta, o alinhamento e a chegada)
    rev2 = create_revision(db, abcasa2026, created_by=None)
    complete(db, storage, rev2, code="EXP001", node_id=NO_EXP001)
    add_exhibitor(db, rev2, ExhibitorInput(name="EMPRESA X", external_code="EXP001",
                                           stand_codes=("A-1",)))
    publish(db, storage, rev2)
    db.commit()
    antes = {s.code: (s.pos_x, s.arrival_node_id) for s in _rev(db, abcasa2026, 2).stands}

    r = _post(logged, f"/admin/edicoes/{abcasa2026.id}/duplicar",
              f"/admin/edicoes/{abcasa2026.id}/duplicar",
              slug="abcasa-2027", name="ABCasa 2027",
              copiar=["plantas", "estandes", "expositores", "grafo"])
    assert r.status_code == 303, r.text
    db.expire_all()
    nova = db.scalar(select(Edition).where(Edition.slug == "abcasa-2027"))
    alvo = nova.revisions[0]
    # Estruturas aproveitadas, sem posições, associações nem chegadas.
    assert [s.code for s in alvo.stands] == ["A-1"]
    assert all(s.pos_x is None and s.arrival_node_id is None for s in alvo.stands)
    assert [e.name for e in alvo.exhibitors] == ["EMPRESA X"]
    assert all(not e.stands for e in alvo.exhibitors)
    assert len(alvo.floor_plans) == 1
    assert db.scalar(select(func.count()).select_from(ExhibitorSpaceLink).where(
        ExhibitorSpaceLink.revision_id == alvo.id)) == 0
    # 2026 intacta e publicada; os dados das duas são linhas diferentes.
    db.expire_all()
    edicao26 = db.get(Edition, abcasa2026.id)
    assert edicao26.status == EditionStatus.PUBLICADA
    assert {s.code: (s.pos_x, s.arrival_node_id)
            for s in _rev(db, abcasa2026, 2).stands} == antes
    assert {s.id for s in alvo.stands}.isdisjoint({s.id for s in _rev(db, abcasa2026, 2).stands})
    assert _rev(db, abcasa2026, 1).status == RevisionStatus.SUBSTITUIDA
    assert rev1.id != alvo.id
    # Trilha registrada.
    assert db.scalar(select(AdminAuditEvent.action).where(
        AdminAuditEvent.edition_id == nova.id)) == "edicao_duplicada"
    # Alterar 2027 não muda 2026.
    s = db.scalar(select(Stand).where(Stand.revision_id == alvo.id))
    set_stand_position(db, alvo, alvo.floor_plans[0], s, x=0.5, y=0.5)
    db.commit()
    assert {st.code: (st.pos_x, st.arrival_node_id)
            for st in _rev(db, abcasa2026, 2).stands} == antes


def test_opcoes_incoerentes_de_copia_sao_recusadas(logged, db, admin):
    origem = create_edition(db, slug="origem", name="Origem", created_by=admin)
    db.commit()
    r = _post(logged, f"/admin/edicoes/{origem.id}/duplicar",
              f"/admin/edicoes/{origem.id}/duplicar", slug="nova", name="Nova",
              copiar=["posicoes", "associacoes"])
    assert r.status_code == 400
    assert "posições exige" in r.text and "associações exige" in r.text
    assert db.scalar(select(Edition).where(Edition.slug == "nova")) is None


# =================================== edição padrão e catálogo do aplicativo


@precisa_planta
def test_duas_edicoes_publicadas_e_troca_da_padrao(logged, client, db, storage, abcasa2026):
    _post(logged, f"/admin/edicoes/{abcasa2026.id}/duplicar",
          f"/admin/edicoes/{abcasa2026.id}/duplicar", slug="abcasa-2027",
          name="ABCasa 2027", copiar=["grafo"])
    db.expire_all()
    e27 = db.scalar(select(Edition).where(Edition.slug == "abcasa-2027"))
    # 2027 ainda sem revisão publicada: não pode ser a padrão.
    r = _post(logged, f"/admin/edicoes/{e27.id}/padrao", f"/admin/edicoes/{e27.id}")
    assert "Só uma edição com revisão publicada" in _flash(logged, r.headers["location"])
    _post(logged, f"/admin/edicoes/{abcasa2026.id}/padrao", f"/admin/edicoes/{abcasa2026.id}")
    catalogo = client.get("/api/v1/edicoes").json()
    assert catalogo["padrao"] == "abcasa-2026"
    assert [e["editionId"] for e in catalogo["edicoes"]] == ["abcasa-2026"]

    publish(db, storage, e27.revisions[0])
    db.commit()
    catalogo = client.get("/api/v1/edicoes").json()
    assert [e["editionId"] for e in catalogo["edicoes"]] == ["abcasa-2026", "abcasa-2027"]
    assert catalogo["padrao"] == "abcasa-2026"  # publicar 2027 não troca a padrão
    item27 = next(e for e in catalogo["edicoes"] if e["editionId"] == "abcasa-2027")
    manifesto = client.get(item27["manifesto"])
    assert manifesto.status_code == 200 and manifesto.json()["editionId"] == "abcasa-2027"
    assert item27["packageHash"] and item27["packageVersion"] == 1

    r = _post(logged, f"/admin/edicoes/{e27.id}/padrao", f"/admin/edicoes/{e27.id}")
    assert "Antes era ABCasa 2026" in _flash(logged, r.headers["location"])
    assert client.get("/api/v1/edicoes").json()["padrao"] == "abcasa-2027"
    db.expire_all()
    assert db.scalar(select(func.count()).select_from(Edition).where(
        Edition.is_default.is_(True))) == 1
    # Reversível: volta para 2026; 2027 continua publicada.
    _post(logged, f"/admin/edicoes/{abcasa2026.id}/padrao", f"/admin/edicoes/{abcasa2026.id}")
    catalogo = client.get("/api/v1/edicoes").json()
    assert catalogo["padrao"] == "abcasa-2026" and len(catalogo["edicoes"]) == 2
    trilha = list(db.scalars(select(AdminAuditEvent.summary).where(
        AdminAuditEvent.action == "edicao_padrao")))
    assert any("antes: ABCasa 2027" in t for t in trilha)


@precisa_planta
def test_edicao_arquivada_sai_do_catalogo(client, db, admin, abcasa2026):
    eadm.set_default_edition(db, abcasa2026, admin)
    db.commit()
    assert client.get("/api/v1/edicoes").json()["padrao"] == "abcasa-2026"
    abcasa2026.status = EditionStatus.ARQUIVADA
    abcasa2026.is_default = False
    db.commit()
    assert client.get("/api/v1/edicoes").json() == {"padrao": None, "edicoes": []}


# ====================================================== atualização e restauração


@precisa_planta
def test_atualizar_publicada_comparar_publicar_e_restaurar(logged, client, db, storage, abcasa2026):
    # Revisão 2: expositor ganha estande (mudança relevante).
    r = _post(logged, f"/admin/edicoes/{abcasa2026.id}/revisoes",
              f"/admin/edicoes/{abcasa2026.id}")
    assert r.headers["location"].endswith("/diferencas")
    rev2 = _rev(db, abcasa2026, 2)
    complete_stand(db, storage, rev2, code="EXP001", node_id=NO_EXP001)
    add_exhibitor(db, rev2, ExhibitorInput(name="EMPRESA NOVA", external_code="EXP001",
                                           stand_codes=("A-1",)))
    db.commit()
    page = logged.get(f"/admin/edicoes/{abcasa2026.id}/revisoes/{rev2.id}/diferencas").text
    assert "Estande A-1" in page and "EMPRESA NOVA (EXP001)" in page
    assert "adicionado" in page
    # A publicada não mudou enquanto a 2 era preparada.
    assert _rev(db, abcasa2026, 1).status == RevisionStatus.PUBLICADA
    hash1 = client.get("/api/v1/edicoes/abcasa-2026/publicada").json()["packageHash"]
    publish(db, storage, rev2)
    db.commit()
    hash2 = client.get("/api/v1/edicoes/abcasa-2026/publicada").json()["packageHash"]
    assert hash2 != hash1

    # Restaurar a 1: cria a 3 com os dados da 1; a 2 continua publicada.
    rev1 = _rev(db, abcasa2026, 1)
    r = _post(logged, f"/admin/edicoes/{abcasa2026.id}/revisoes/{rev1.id}/restaurar",
              f"/admin/edicoes/{abcasa2026.id}")
    assert r.status_code == 303 and r.headers["location"].endswith("/diferencas")
    rev3 = _rev(db, abcasa2026, 3)
    assert rev3.status == RevisionStatus.RASCUNHO and rev3.source_revision_id == rev1.id
    assert not rev3.stands and not rev3.exhibitors  # dados da revisão 1
    assert _rev(db, abcasa2026, 2).status == RevisionStatus.PUBLICADA
    assert client.get("/api/v1/edicoes/abcasa-2026/publicada").json()["packageHash"] == hash2
    publish(db, storage, rev3)
    db.commit()
    info = client.get("/api/v1/edicoes/abcasa-2026/publicada").json()
    assert info["packageVersion"] == 3  # versão sempre crescente
    # Os pacotes antigos continuam baixáveis (histórico preservado).
    assert client.get(f"/api/v1/pacotes/{hash1}/{pkg.MANIFEST}").status_code == 200
    assert client.get(f"/api/v1/pacotes/{hash2}/{pkg.MANIFEST}").status_code == 200
    acoes = list(db.scalars(select(AdminAuditEvent.action).where(
        AdminAuditEvent.edition_id == abcasa2026.id).order_by(AdminAuditEvent.id)))
    assert acoes == ["revisao_criada", "revisao_restaurada"]


@precisa_planta
def test_restauracao_so_de_revisao_ja_publicada(db, storage, abcasa2026):
    rev2 = create_revision(db, abcasa2026, created_by=None)
    db.commit()
    with pytest.raises(PublicationError, match="já está em preparação"):
        create_revision(db, abcasa2026, created_by=None, from_revision=_rev(db, abcasa2026, 1))
    db.rollback()
    with pytest.raises(PublicationError, match="revisão publicada"):
        # sem a 2 em preparação, restaurar a própria 2 (nunca publicada)
        rev2.status = RevisionStatus.SUBSTITUIDA
        db.flush()
        create_revision(db, abcasa2026, created_by=None, from_revision=rev2)
    db.rollback()


@precisa_planta
def test_revisao_publicada_continua_somente_leitura(logged, db, abcasa2026):
    rev1 = _rev(db, abcasa2026, 1)
    r = _post(logged, f"/admin/edicoes/{abcasa2026.id}/revisoes/{rev1.id}/estandes",
              f"/admin/edicoes/{abcasa2026.id}/revisoes/{rev1.id}/estandes",
              code="Z-9", label="")
    db.expire_all()
    assert r.status_code in (303, 400, 409)
    assert not _rev(db, abcasa2026, 1).stands


# ================================================================= moderação


def _publicacao(db, mailer, client, app):
    from .identity_support import owner_with_portal, world
    from .test_painel_expositores import create_pub, enter, publish as pub_publish

    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    c = enter(app, "dono@a.com")
    pid = pub_publish(c, w.space_a, title="Oferta polêmica")
    return w, c, pid


def test_moderacao_retira_bloqueia_e_libera(app, client, db, mailer, logged):
    w, portal, pid = _publicacao(db, mailer, client, app)
    assert [i["id"] for i in client.get("/api/v1/feed/abcasa-2026", headers=reader(client)).json()["items"]] == [pid]
    lista = logged.get(f"/admin/moderacao?edicao={w.edition.id}").text
    assert "Oferta polêmica" in lista and "Empresa A" in lista
    sem = _post(logged, f"/admin/moderacao/{pid}/retirar", f"/admin/moderacao/{pid}",
                justificativa="ok")
    assert "justificativa" in _flash(logged, sem.headers["location"]).lower()
    _post(logged, f"/admin/moderacao/{pid}/retirar", f"/admin/moderacao/{pid}",
          justificativa="Conteúdo enganoso sobre preços.")
    assert client.get("/api/v1/feed/abcasa-2026", headers=reader(client)).json()["items"] == []
    db.expire_all()
    p = db.scalar(select(Publication).where(Publication.public_id == pid))
    assert p.status == PublicationStatus.RETIRADA and p.moderated_at is not None
    # O expositor não devolve ao feed.
    from .test_painel_expositores import base, flash, post as ppost
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    assert "Retirada pela organização" in portal.get(url).text
    r = ppost(portal, f"{url}/publicar", url)
    assert "liberada" in flash(portal, r.headers["location"]).lower()
    db.expire_all()
    assert db.get(Publication, p.id).status == PublicationStatus.RETIRADA
    # Só o administrador libera; continua retirada até o expositor publicar.
    _post(logged, f"/admin/moderacao/{pid}/liberar", f"/admin/moderacao/{pid}",
          justificativa="Empresa corrigiu o texto.")
    db.expire_all()
    assert db.get(Publication, p.id).moderated_at is None
    assert client.get("/api/v1/feed/abcasa-2026", headers=reader(client)).json()["items"] == []
    ppost(portal, f"{url}/publicar", url)
    assert [i["id"] for i in client.get("/api/v1/feed/abcasa-2026", headers=reader(client)).json()["items"]] == [pid]
    detalhe = logged.get(f"/admin/moderacao/{pid}").text
    assert "Conteúdo enganoso" in detalhe and "Empresa corrigiu" in detalhe
    assert db.scalar(select(func.count()).select_from(AdminAuditEvent).where(
        AdminAuditEvent.action.in_(["publicacao_moderada", "publicacao_liberada"]))) == 2


def test_moderacao_exige_administrador(app, client, db, mailer):
    w, portal, pid = _publicacao(db, mailer, client, app)
    assert client.get("/admin/moderacao", follow_redirects=False).status_code == 303
    r = client.post(f"/admin/moderacao/{pid}/retirar", data={"justificativa": "abuso abuso"},
                    follow_redirects=False)
    assert r.status_code in (303, 403)
    db.expire_all()
    assert db.scalar(select(Publication.moderated_at).where(
        Publication.public_id == pid)) is None


# ================================================================ indicadores


def test_indicadores_da_edicao_com_dados_reais(app, client, db, mailer, logged):
    from datetime import timedelta
    import uuid

    from app.models import utcnow

    from .test_painel_expositores import app_session

    w, portal, pid = _publicacao(db, mailer, client, app)
    h = app_session(client, mailer)
    eventos = [{"event_id": str(uuid.uuid4()), "kind": k, "exhibitor_code": "EXP001",
                "occurred_at": (utcnow() - timedelta(minutes=5)).isoformat()}
               for k in ("rota_solicitada", "rota_solicitada", "navegacao_iniciada",
                         "chegada_confirmada")]
    client.post("/api/v1/metricas/abcasa-2026/eventos", headers=h, json={"events": eventos})
    client.post(f"/api/v1/feed/publicacoes/{pid}/curtida", headers=h)
    page = logged.get(f"/admin/edicoes/{w.edition.id}/painel?periodo=7").text
    kpi = dict(re.findall(r'<p class="label">([^<]+)</p><p class="num">(\d+)', page))
    assert kpi["Rotas solicitadas"] == "2"
    assert kpi["Navegações iniciadas"] == "1"
    assert kpi["Chegadas confirmadas"] == "1"
    assert kpi["Curtidas"] == "1"
    assert kpi["Empresas habilitadas"] == "2"
    assert "Sem jornadas identificadas no período." in page  # sem journey_id
    assert "não comprovação de visita física" in page
    # Mais procuradas: pelo nome oficial do cadastro (EXP001), o mesmo do app.
    assert "EMPRESA A" in page


def test_dashboard_por_expositor_e_horarios_de_pico(app, client, db, mailer, logged):
    """Partes novas do Dashboard (2026-11-16) com eventos reais: favoritos e
    visitas na faixa do topo, a linha do expositor na tabela completa e o
    mapa de horários de pico."""
    from datetime import timedelta
    import uuid

    from app.models import utcnow

    from .test_painel_expositores import app_session

    w, portal, pid = _publicacao(db, mailer, client, app)
    h = app_session(client, mailer)
    quando = (utcnow() - timedelta(minutes=5)).isoformat()
    eventos = [{"event_id": str(uuid.uuid4()), "kind": k, "exhibitor_code": "EXP001",
                "occurred_at": quando}
               for k in ("rota_solicitada", "rota_solicitada", "rota_solicitada",
                         "chegada_confirmada", "favorito_adicionado", "visita_marcada")]
    client.post("/api/v1/metricas/abcasa-2026/eventos", headers=h, json={"events": eventos})
    page = logged.get(f"/admin/edicoes/{w.edition.id}/painel?periodo=7").text
    kpi = dict(re.findall(r'<p class="label">([^<]+)</p><p class="num">(\d+)', page))
    assert kpi["Favoritos adicionados"] == "1"
    assert kpi["Visitas marcadas"] == "1"
    # Tabela completa: EMPRESA A com 3 rotas, 1 chegada, 1 favorito, 1 visita.
    tabela = page.split("Todos os expositores com registros", 1)[1].split("</table>", 1)[0]
    linha = re.search(r"<tr><td>EMPRESA A</td>(.*?)</tr>", tabela).group(1)
    numeros = re.findall(r'<td class="num">([^<]+)</td>', linha)
    assert numeros[:3] == ["3", "0", "1"]  # rotas, navegações, chegadas
    assert numeros[4:6] == ["1", "1"]  # favoritos, visitas
    # Horários de pico: pelo menos uma célula com uso.
    assert "Horários de pico" in page and "evento(s)" in page
    assert "Sem registros no período." not in page.split("Horários de pico", 1)[1][:400]


def test_indicadores_sem_dados_mostram_zero(logged, db, admin):
    e = create_edition(db, slug="vazia", name="Vazia", created_by=admin)
    db.commit()
    page = logged.get(f"/admin/edicoes/{e.id}/painel").text
    kpi = dict(re.findall(r'<p class="label">([^<]+)</p><p class="num">(\d+)', page))
    assert kpi["Rotas solicitadas"] == "0" and kpi["Curtidas"] == "0"
    assert "Sem registros no período" in page


# ===================================================== páginas e isolamento


@precisa_planta
def test_paginas_novas_abrem_e_respeitam_a_edicao(logged, db, abcasa2026, admin):
    outra = create_edition(db, slug="outra", name="Outra", created_by=admin)
    db.commit()
    rev1 = _rev(db, abcasa2026, 1)
    for url in (f"/admin/edicoes/{abcasa2026.id}", f"/admin/edicoes/{abcasa2026.id}/historico",
                f"/admin/edicoes/{abcasa2026.id}/painel", "/admin/moderacao",
                f"/admin/edicoes/{abcasa2026.id}/revisoes/{rev1.id}/diferencas",
                f"/admin/edicoes/{abcasa2026.id}/duplicar"):
        assert logged.get(url).status_code == 200, url
    # Revisão de outra edição: 404.
    assert logged.get(f"/admin/edicoes/{outra.id}/revisoes/{rev1.id}/diferencas"
                      ).status_code == 404
    r = logged.post(f"/admin/edicoes/{outra.id}/revisoes/{rev1.id}/restaurar",
                    data={"csrf": csrf_of(logged)}, follow_redirects=False)
    assert r.status_code == 404


# ===================================================== importação assistida


def _importacao(logged, db, linhas):
    from .test_import import base as ibase, csv_bytes, edicao, enviar, importacao

    e = edicao(db)
    enviar(logged, e, csv_bytes("codigo;nome;categoria;estandes", *linhas))
    return e, importacao(db), ibase(e)


def test_importacao_sugere_correspondencia_e_so_aplica_com_aceite(logged, db):
    from .test_import import MAPA, criar_edicao, edicao, estandes, expositor, por_codigo

    criar_edicao(logged)
    e = edicao(db)
    estandes(logged, e, "A-01")
    expositor(logged, e, "DANI DECORAÇÕES", code="EXP010")
    e, item, b = _importacao(logged, db, [";Dani Decoracoes ME;Decoração;A-01",
                                          ";Empresa Totalmente Nova;;"])
    previa = logged.get(f"{b}/expositores/importacoes/{item.id}", params=MAPA).text
    assert "É <b>DANI DECORAÇÕES</b> (EXP010)" in previa and "confiança 100%" in previa
    assert 'name="aceitar_2"' in previa and 'name="aceitar_3"' not in previa
    assert 'name="aceitar_2" value="1" checked' not in previa  # nunca pré-marcada
    # Aceita a sugestão da linha 2: atualiza o cadastro existente em vez de criar.
    r = logged.post(f"{b}/expositores/importacoes/{item.id}/confirmar",
                    data={"csrf": csrf_of(logged), **MAPA, "aceitar_2": "1"},
                    follow_redirects=False)
    assert r.status_code == 303, r.text
    cadastro = por_codigo(db)
    assert cadastro["EXP010"].name == "Dani Decoracoes ME"
    assert [s.code for s in cadastro["EXP010"].stands] == ["A-01"]
    assert "Empresa Totalmente Nova" in cadastro
    assert len(cadastro) == 2


def test_importacao_sem_aceite_cria_cadastro_novo(logged, db):
    from .test_import import MAPA, criar_edicao, edicao, expositor, por_codigo

    criar_edicao(logged)
    expositor(logged, edicao(db), "DANI DECORAÇÕES", code="EXP010")
    e, item, b = _importacao(logged, db, [";Dani Decoracoes ME;;"])
    r = logged.post(f"{b}/expositores/importacoes/{item.id}/confirmar",
                    data={"csrf": csrf_of(logged), **MAPA}, follow_redirects=False)
    assert r.status_code == 303
    assert len(por_codigo(db)) == 2  # nada aplicado sem o aceite


def test_importacao_sugere_codigo_da_edicao_anterior_e_aponta_estande_parecido(logged, db, admin):
    from app.exhibitor_import import Mapping, build_plan

    origem = create_edition(db, slug="abcasa-2026", name="ABCasa 2026", created_by=admin)
    add_exhibitor(db, origem.revisions[0], ExhibitorInput(name="BONATTO MÓVEIS",
                                                          external_code="EXP001"))
    nova = eadm.duplicate_selective(db, origem, slug="abcasa-2027", name="ABCasa 2027",
                                    options=eadm.CopyOptions(expositores=False),
                                    created_by=admin)
    rev = nova.revisions[0]
    add_stand(db, rev, code="A-01", label=None, plan_id=None)
    db.commit()
    mapping = Mapping(external_code=0, name=1, category=None, stand_codes=2)
    rows = [["", "Bonatto Moveis Ltda", "A01"]]
    plan = build_plan(db, rev, rows, mapping)
    row = plan.rows[0]
    assert row.suggestion.kind == "codigo_anterior" and row.suggestion.code == "EXP001"
    assert "Você quis dizer: A01 → A-01?" in " ".join(row.errors)
    plan = build_plan(db, rev, [["", "Bonatto Moveis Ltda", "A-01"]], mapping, accepted={2})
    assert plan.rows[0].code == "EXP001" and plan.rows[0].action == "novo"


def test_duas_linhas_nao_podem_aceitar_o_mesmo_cadastro(db, admin):
    from app.exhibitor_import import Mapping, build_plan

    e = create_edition(db, slug="x", name="X", created_by=admin)
    add_exhibitor(db, e.revisions[0], ExhibitorInput(name="ACME"))
    db.commit()
    mapping = Mapping(external_code=0, name=1, category=None, stand_codes=None)
    plan = build_plan(db, e.revisions[0], [["", "Acme Ltda"], ["", "ACME ME"]], mapping,
                      accepted={2, 3})
    assert plan.errors and "também foi associada" in " ".join(plan.errors[0].errors)


# ======================================================== sugestões de posição


@precisa_planta
def test_sugestoes_de_posicao_so_com_mesma_planta_e_mesmo_codigo(logged, db, storage, abcasa2026):
    rev2 = create_revision(db, abcasa2026, created_by=None)
    complete_stand(db, storage, rev2, code="EXP001", node_id=NO_EXP001)
    add_exhibitor(db, rev2, ExhibitorInput(name="X", external_code="EXP001",
                                           stand_codes=("A-1",)))
    publish(db, storage, rev2)
    db.commit()
    _post(logged, f"/admin/edicoes/{abcasa2026.id}/duplicar",
          f"/admin/edicoes/{abcasa2026.id}/duplicar", slug="abcasa-2027",
          name="ABCasa 2027", copiar=["plantas", "estandes", "grafo"])
    db.expire_all()
    nova = db.scalar(select(Edition).where(Edition.slug == "abcasa-2027"))
    alvo = nova.revisions[0]
    add_stand(db, alvo, code="Z-99", label=None, plan_id=None)  # sem evidência
    db.commit()
    url = f"/admin/edicoes/{nova.id}/revisoes/{alvo.id}/sugestoes-posicoes"
    page = logged.get(url).text
    assert "<b>A-1</b>" in page and "Z-99" not in page
    stand = db.scalar(select(Stand).where(Stand.revision_id == alvo.id, Stand.code == "A-1"))
    original = db.scalar(select(Stand).where(Stand.revision_id == _rev(db, abcasa2026, 2).id))
    r = logged.post(url, data={"csrf": csrf_of(logged, url), "estandes": [str(stand.id)]},
                    follow_redirects=False)
    assert "1 posição(ões) aplicada(s)" in _flash(logged, r.headers["location"])
    db.expire_all()
    stand = db.get(Stand, stand.id)
    assert (stand.pos_x, stand.pos_y) == (original.pos_x, original.pos_y)
    assert stand.arrival_node_id is None  # a chegada não é copiada
    assert logged.get(url).text.count("mesmo código e mesma planta") == 0


@precisa_planta
@pytest.mark.skipif(__import__("tests.conftest", fromlist=["x"]).TEST_DATABASE_URL.startswith("sqlite"),
                    reason="concorrência real só no PostgreSQL descartável")
def test_trocas_simultaneas_da_edicao_padrao_deixam_uma_so(app, db, admin, storage, abcasa2026):
    from .test_identity_concurrency import race

    nova = eadm.duplicate_selective(db, abcasa2026, slug="abcasa-2027", name="ABCasa 2027",
                                    options=eadm.CopyOptions(grafo=True, plantas=False,
                                                             estandes=False, expositores=False),
                                    created_by=admin)
    publish(db, storage, nova.revisions[0])
    db.commit()
    ids = [abcasa2026.id, nova.id]
    for rodada in range(10):
        def work(session, i):
            eadm.set_default_edition(session, session.get(Edition, ids[i % 2]),
                                     session.merge(admin))

        race(app, work, 4)
        db.expire_all()
        assert db.scalar(select(func.count()).select_from(Edition).where(
            Edition.is_default.is_(True))) == 1, rodada
