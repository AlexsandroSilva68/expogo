"""Nó de chegada dos estandes: sugestões pelo alinhamento, escolha explícita,
validação contra o grafo da revisão, pendências de publicação,
versionamento, isolamento e preservação do grafo."""

from __future__ import annotations

import csv
import io
import json
import re

import pytest

from app.alignment import Similarity

from .conftest import csrf_of
from .test_alignment import (
    BASE_ESPACIAL,
    arestas_csv,
    enviar_grafo,
    marcar,
    nos_csv,
)
from .test_import import base, criar_edicao, edicao, expositor
from .test_plans_stands import enviar_planta, png
from .test_positions import cadastrar, estande, planta, posicionar

PW, PH = 1000, 800
#: Grafo → planta: escala 1,5, rotação de 10° (horário) e deslocamento.
T = Similarity(a=1.4772116295, b=0.2604722665, tx=120, ty=40)

NOS = [
    ("X|A", "CRUZAMENTO", "Canto A", 100, 100),
    ("X|B", "CRUZAMENTO", "Canto B", 500, 100),
    ("X|C", "CRUZAMENTO", "Canto C", 500, 400),
    ("X|D", "CRUZAMENTO", "Canto D", 100, 400),
    ("P|P1", "APROXIMACAO", "BONATTO", 200, 150),
    ("P|P2", "APROXIMACAO", "BONATTO lado 2", 220, 150),
    ("P|P3", "APROXIMACAO", "OUTRO EXPOSITOR", 450, 350),
    ("P|P4", "APROXIMACAO", "TERCEIRO", 300, 300),
    ("I|POI1", "POI", "Banheiro", 205, 153),
]
ARESTAS = [
    ("E1", "X|A", "X|B", 400, "CORREDOR"),
    ("E2", "X|B", "X|C", 300, "CORREDOR"),
    ("E3", "X|C", "X|D", 400, "CORREDOR"),
    ("E4", "X|D", "X|A", 300, "CORREDOR"),
    ("E5", "X|A", "P|P1", 150, "ACESSO"),
    ("E6", "X|A", "P|P2", 170, "ACESSO"),
    ("E7", "X|C", "P|P3", 100, "ACESSO"),
    ("E8", "X|D", "P|P4", 300, "ACESSO"),
    ("E9", "X|A", "I|POI1", 158, "ACESSO_POI"),
]


def no(node_id):
    return next(n for n in NOS if n[0] == node_id)


def na_planta(gx, gy):
    """Fração da planta para um ponto do grafo, pela transformação T."""
    x, y = T.apply(gx, gy)
    return x / PW, y / PH


def alinhar(client, e, plan_id):
    for node in ("X|A", "X|B", "X|C", "X|D"):
        marcar(client, e, plan_id, node, *na_planta(*no(node)[3:]))


def opcoes(client, e, plan_id, stand_id, q=""):
    return client.get(f"{base(e)}/plantas/{plan_id}/chegada/opcoes",
                      params={"stand_id": stand_id, "q": q})


def escolher(client, e, plan_id, stand_id, node_id, csrf=None):
    return client.post(f"{base(e)}/plantas/{plan_id}/chegada",
                       data={"csrf": csrf or csrf_of(client),
                             "stand_id": str(stand_id), "node_id": node_id})


def tirar(client, e, plan_id, stand_id):
    return client.post(f"{base(e)}/plantas/{plan_id}/chegada/{stand_id}/remover",
                       data={"csrf": csrf_of(client)})


def pendencias(client, e) -> str:
    return client.get(f"/admin/edicoes/{e.id}").text


def dados_do_editor(html: str) -> dict:
    raw = re.search(r'id="editor-data">(.*?)</script>', html, re.S).group(1)
    return json.loads(raw)


@pytest.fixture
def cenario(logged, db):
    """Planta "Azul" (1000 × 800) com a cópia do grafo; A-12 (com BONATTO)
    posicionado junto de P|P1; B-07 sem expositores; alinhamento ainda sem
    pontos."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Azul", png(PW, PH, 1))
    azul = planta(db, "Azul").id
    cadastrar(logged, e, "A-12", azul)
    cadastrar(logged, e, "B-07", azul)
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    assert enviar_grafo(logged, e, nos=nos_csv(NOS), arestas=arestas_csv(ARESTAS),
                        geometria=None).status_code == 303
    posicionar(logged, e, azul, estande(db, "A-12").id, *na_planta(203, 152))
    posicionar(logged, e, azul, estande(db, "B-07").id, *na_planta(440, 340))
    return edicao(db)


# ------------------------------------------------------------- sugestões


def test_sugestoes_pelo_alinhamento_sao_so_de_aproximacao(logged, db, cenario):
    azul = planta(db, "Azul").id
    alinhar(logged, cenario, azul)
    r = opcoes(logged, cenario, azul, estande(db, "A-12").id)
    assert r.status_code == 200
    dados = r.json()
    assert dados["alignmentValid"] is True and dados["positioned"] is True
    ids = [o["nodeId"] for o in dados["options"]]
    assert ids == ["P|P1", "P|P2", "P|P4", "P|P3"], "por distância, só APROXIMACAO"
    # Distância em pixels da planta: 3 unidades do grafo × escala 1,5.
    assert dados["options"][0]["distancePx"] == pytest.approx(
        1.5 * (3**2 + 2**2) ** 0.5, abs=0.01)
    assert dados["current"] is None
    assert estande(db, "A-12").arrival_node_id is None, "sugestão não grava"


def test_sugestoes_seguem_o_alinhamento(logged, db, cenario):
    """Sem pontos, o grafo é tomado como está no CSV: as sugestões são
    outras. Com o alinhamento, passam a ser as certas."""
    azul = planta(db, "Azul").id
    sem = opcoes(logged, cenario, azul, estande(db, "A-12").id).json()
    assert sem["alignmentValid"] is False
    assert sem["alignmentLabel"] == "Sem pontos"
    alinhar(logged, cenario, azul)
    com = opcoes(logged, cenario, azul, estande(db, "A-12").id).json()
    assert com["options"][0]["nodeId"] == "P|P1"
    assert com["options"][0]["distancePx"] < sem["options"][0]["distancePx"]


def test_busca_por_id_ou_rotulo(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    assert [o["nodeId"] for o in opcoes(logged, cenario, azul, a12, "outro").json()["options"]] == ["P|P3"]
    assert [o["nodeId"] for o in opcoes(logged, cenario, azul, a12, "p|p2").json()["options"]] == ["P|P2"]
    # A busca também não oferece nós que não são de aproximação.
    assert opcoes(logged, cenario, azul, a12, "banheiro").json()["options"] == []


def test_estande_sem_posicao_so_tem_busca(logged, db, cenario):
    azul = planta(db, "Azul").id
    cadastrar(logged, cenario, "C-01", azul)
    c01 = estande(db, "C-01").id
    dados = opcoes(logged, cenario, azul, c01).json()
    assert dados["positioned"] is False and dados["options"] == []
    busca = opcoes(logged, cenario, azul, c01, "terceiro").json()["options"]
    assert busca[0]["nodeId"] == "P|P4" and busca[0]["distancePx"] is None


# ------------------------------------------------------------- escolha


def test_escolha_explicita_e_remocao(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    r = escolher(logged, cenario, azul, a12, "P|P2")
    assert r.status_code == 200
    assert r.json()["arrivalNodeId"] == "P|P2"
    assert estande(db, "A-12").arrival_node_id == "P|P2"
    atual = opcoes(logged, cenario, azul, a12).json()["current"]
    assert atual["nodeId"] == "P|P2" and atual["label"] == "BONATTO lado 2"
    r = tirar(logged, cenario, azul, a12)
    assert r.status_code == 200 and r.json()["arrivalNodeId"] is None
    assert estande(db, "A-12").arrival_node_id is None


@pytest.mark.parametrize(
    "node_id,mensagem",
    [("P|NADA", "não existe no grafo"), ("X|A", "precisa ser de aproximação"),
     ("I|POI1", "precisa ser de aproximação"), ("", "não existe no grafo")],
)
def test_no_invalido_e_recusado(logged, db, cenario, node_id, mensagem):
    azul = planta(db, "Azul").id
    r = escolher(logged, cenario, azul, estande(db, "A-12").id, node_id)
    assert r.status_code == 400
    assert mensagem in r.json()["error"]
    assert estande(db, "A-12").arrival_node_id is None


def test_no_ja_usado_aparece_nas_sugestoes(logged, db, cenario):
    azul = planta(db, "Azul").id
    alinhar(logged, cenario, azul)
    escolher(logged, cenario, azul, estande(db, "B-07").id, "P|P1")
    opcoes_a12 = opcoes(logged, cenario, azul, estande(db, "A-12").id).json()["options"]
    assert opcoes_a12[0]["nodeId"] == "P|P1"
    assert opcoes_a12[0]["usedBy"] == ["B-07"]


def test_associacao_nao_altera_a_copia_do_grafo(logged, db, cenario):
    azul = planta(db, "Azul").id
    alinhar(logged, cenario, azul)
    escolher(logged, cenario, azul, estande(db, "A-12").id, "P|P1")
    pagina = logged.get(f"{base(cenario)}/plantas/{azul}/alinhamento").text
    assert [tuple(n) for n in dados_do_editor(pagina)["nodes"]] == NOS


def test_editor_indica_destinos_sem_chegada(logged, db, cenario):
    azul = planta(db, "Azul").id
    dados = dados_do_editor(logged.get(f"{base(cenario)}/plantas/{azul}/posicionar").text)
    assert dados["hasGraph"] is True
    por_codigo = {s["code"]: s for s in dados["stands"]}
    assert por_codigo["A-12"]["navigable"] is True
    assert por_codigo["B-07"]["navigable"] is False
    assert por_codigo["A-12"]["arrivalNodeId"] is None
    assert 'value="chegada"' in logged.get(f"{base(cenario)}/plantas/{azul}/posicionar").text


# ------------------------------------------------------------- publicação


def test_pendencias_de_publicacao(logged, db, cenario):
    azul = planta(db, "Azul").id
    texto = pendencias(logged, cenario)
    assert "A planta Azul não tem alinhamento válido com o grafo (sem pontos)." in texto
    assert "1 estande(s) com expositores sem nó de chegada." in texto

    alinhar(logged, cenario, azul)
    texto = pendencias(logged, cenario)
    assert "alinhamento válido" not in texto
    assert "1 estande(s) com expositores sem nó de chegada." in texto

    escolher(logged, cenario, azul, estande(db, "A-12").id, "P|P1")
    texto = pendencias(logged, cenario)
    assert "nó de chegada" not in texto, "B-07 não tem expositores: não é exigido"


def test_sem_copia_do_grafo_e_pendencia(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    cadastrar(logged, e, "A-12")
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    assert "A revisão não tem cópia do grafo" in pendencias(logged, e)


def test_sem_destinos_nao_ha_pendencia_de_navegacao(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    cadastrar(logged, e, "A-12")
    texto = pendencias(logged, e)
    assert "A revisão não tem cópia do grafo" not in texto
    assert "sem nó de chegada." not in texto


def test_substituir_copia_nao_desfaz_no_de_chegada(logged, db, cenario):
    azul = planta(db, "Azul").id
    escolher(logged, cenario, azul, estande(db, "A-12").id, "P|P2")
    sem_p2 = [n for n in NOS if n[0] != "P|P2"]
    r = enviar_grafo(logged, cenario, nos=nos_csv(sem_p2),
                     arestas=arestas_csv([a for a in ARESTAS if "P|P2" not in a]),
                     geometria=None)
    assert r.status_code == 400
    assert "A-12 (P|P2)" in r.text
    # P|P2 trocado de tipo também não serve mais como chegada.
    virou_cruzamento = [(i, "CRUZAMENTO" if i == "P|P2" else t, r_, x, y)
                        for i, t, r_, x, y in NOS]
    r = enviar_grafo(logged, cenario, nos=nos_csv(virou_cruzamento),
                     arestas=arestas_csv(ARESTAS), geometria=None)
    assert r.status_code == 400
    assert estande(db, "A-12").arrival_node_id == "P|P2"
    # Os mesmos nós: aceita.
    assert enviar_grafo(logged, cenario, nos=nos_csv(NOS), arestas=arestas_csv(ARESTAS),
                        geometria=None).status_code == 303


# ------------------------------------------------------------- versionamento


def test_somente_revisoes_editaveis(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    escolher(logged, cenario, azul, a12, "P|P1")
    logged.post(f"/admin/edicoes/{cenario.id}/status",
                data={"csrf": csrf_of(logged), "target": "arquivada"})
    r = escolher(logged, cenario, azul, a12, "P|P2")
    assert r.status_code == 400 and "não pode ser alterada" in r.json()["error"]
    assert tirar(logged, cenario, azul, a12).status_code == 400
    assert estande(db, "A-12").arrival_node_id == "P|P1"
    assert opcoes(logged, cenario, azul, a12).status_code == 200, "consulta continua"


def test_duplicacao_copia_o_no_de_chegada(logged, db, cenario):
    azul = planta(db, "Azul").id
    escolher(logged, cenario, azul, estande(db, "A-12").id, "P|P1")
    logged.post(f"/admin/edicoes/{cenario.id}/duplicar",
                data={"csrf": csrf_of(logged), "slug": "abcasa-2027", "name": "ABCasa 2027",
              "copiar": ["plantas", "estandes", "posicoes", "expositores", "associacoes", "grafo"]})
    copia = edicao(db, "abcasa-2027")
    a12_copia = estande(db, "A-12", "abcasa-2027")
    assert a12_copia.arrival_node_id == "P|P1"
    escolher(logged, copia, planta(db, "Azul", "abcasa-2027").id, a12_copia.id, "P|P2")
    assert estande(db, "A-12").arrival_node_id == "P|P1", "origem intacta"


# ------------------------------------------------------------- isolamento


def test_isolamento_entre_edicoes(logged, db, cenario):
    criar_edicao(logged, "outra-2026", "Outra feira")
    outra = edicao(db, "outra-2026")
    enviar_planta(logged, outra, "Azul", png(40, 30, 5))
    cadastrar(logged, outra, "A-12", planta(db, "Azul", "outra-2026").id)
    azul_a, azul_b = planta(db, "Azul").id, planta(db, "Azul", "outra-2026").id
    a12_a, a12_b = estande(db, "A-12").id, estande(db, "A-12", "outra-2026").id
    assert opcoes(logged, cenario, azul_b, a12_a).status_code == 404
    assert opcoes(logged, cenario, azul_a, a12_b).status_code == 404
    assert escolher(logged, cenario, azul_a, a12_b, "P|P1").status_code == 404
    # B não tem cópia do grafo: os nós de A não valem lá.
    r = escolher(logged, outra, azul_b, a12_b, "P|P1")
    assert r.status_code == 400 and "não tem cópia do grafo" in r.json()["error"]
    assert estande(db, "A-12", "outra-2026").arrival_node_id is None


def test_gravacao_exige_csrf(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    assert escolher(logged, cenario, azul, a12, "P|P1", csrf="x").status_code == 403
    r = logged.post(f"{base(cenario)}/plantas/{azul}/chegada/{a12}/remover",
                    data={"csrf": "x"})
    assert r.status_code == 403
    assert estande(db, "A-12").arrival_node_id is None


# ------------------------------------------------------------- dados reais


def test_grafo_real_da_abcasa_sugere_o_ponto_do_expositor(logged, db):
    """Grafo real, planta de 2918 × 3040 e alinhamento pelos próprios nós:
    um estande posicionado sobre o ponto de aproximação PA0001 recebe esse
    ponto como primeira sugestão."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "ABCasa", png(2918, 3040, 7))
    files = {
        "nos": ("nos.csv", (BASE_ESPACIAL / "nos.csv").read_bytes(), "text/csv"),
        "arestas": ("arestas.csv", (BASE_ESPACIAL / "arestas.csv").read_bytes(), "text/csv"),
    }
    assert logged.post(f"{base(e)}/grafo", data={"csrf": csrf_of(logged, f"{base(e)}/grafo")},
                       files=files, follow_redirects=False).status_code == 303
    plano = planta(db, "ABCasa").id
    nos = {r["id"]: r for r in csv.DictReader(
        io.StringIO((BASE_ESPACIAL / "nos.csv").read_text(encoding="utf-8")))}
    for node in ("C|CTR001", "C|CTR002", "P|PA0790"):
        marcar(logged, e, plano, node,
               float(nos[node]["x"]) / 2918, float(nos[node]["y"]) / 3040)
    cadastrar(logged, e, "EST-1", plano)
    alvo = nos["P|PA0001"]
    posicionar(logged, e, plano, estande(db, "EST-1").id,
               (float(alvo["x"]) + 2) / 2918, (float(alvo["y"]) + 2) / 3040)
    dados = opcoes(logged, e, plano, estande(db, "EST-1").id).json()
    assert dados["alignmentValid"] is True
    assert dados["options"][0]["nodeId"] == "P|PA0001"
    assert dados["options"][0]["distancePx"] == pytest.approx(2 * 2**0.5, abs=0.05)
    assert all(o["nodeId"].startswith("P|") for o in dados["options"])
    assert estande(db, "EST-1").arrival_node_id is None, "nada é associado sozinho"


# ------------------------------------------------------------- revisão


def confirmar(client, e, plan_id, stand_id):
    return client.post(f"{base(e)}/plantas/{plan_id}/chegada/{stand_id}/confirmar",
                       data={"csrf": csrf_of(client)})


def test_mover_o_estande_preserva_o_no_e_pede_revisao(logged, db, cenario):
    azul = planta(db, "Azul").id
    alinhar(logged, cenario, azul)
    a12 = estande(db, "A-12").id
    escolher(logged, cenario, azul, a12, "P|P1")
    assert estande(db, "A-12").arrival_needs_review is False
    assert "a revisar" not in pendencias(logged, cenario)

    r = posicionar(logged, cenario, azul, a12, *na_planta(210, 160))
    assert r.json()["arrivalNodeId"] == "P|P1", "o nó é mantido"
    assert r.json()["arrivalNeedsReview"] is True
    texto = pendencias(logged, cenario)
    assert ("1 estande(s) com nó de chegada a revisar: o estande mudou de "
            "lugar depois da escolha.") in texto

    # Manter o nó atual encerra a revisão.
    r = confirmar(logged, cenario, azul, a12)
    assert r.status_code == 200
    assert r.json()["arrivalNeedsReview"] is False
    assert estande(db, "A-12").arrival_node_id == "P|P1"
    assert "a revisar" not in pendencias(logged, cenario)


def test_escolher_outro_no_tambem_encerra_a_revisao(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    escolher(logged, cenario, azul, a12, "P|P1")
    posicionar(logged, cenario, azul, a12, *na_planta(210, 160))
    assert estande(db, "A-12").arrival_needs_review is True
    escolher(logged, cenario, azul, a12, "P|P2")
    a = estande(db, "A-12")
    assert (a.arrival_node_id, a.arrival_needs_review) == ("P|P2", False)


def test_mesma_posicao_ou_sem_no_nao_pede_revisao(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12")
    escolher(logged, cenario, azul, a12.id, "P|P1")
    posicionar(logged, cenario, azul, a12.id, a12.pos_x, a12.pos_y)
    assert estande(db, "A-12").arrival_needs_review is False, "não mudou de lugar"
    b07 = estande(db, "B-07").id
    posicionar(logged, cenario, azul, b07, 0.9, 0.9)
    assert estande(db, "B-07").arrival_needs_review is False, "sem nó de chegada"


def test_tirar_posicao_ou_trocar_planta_pede_revisao(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    escolher(logged, cenario, azul, a12, "P|P1")
    logged.post(f"{base(cenario)}/plantas/{azul}/posicoes/{a12}/remover",
                data={"csrf": csrf_of(logged)})
    a = estande(db, "A-12")
    assert (a.arrival_node_id, a.arrival_needs_review) == ("P|P1", True)

    confirmar(logged, cenario, azul, a12)
    posicionar(logged, cenario, azul, a12, 0.3, 0.3)
    confirmar(logged, cenario, azul, a12)
    enviar_planta(logged, cenario, "Verde", png(40, 30, 9))
    logged.post(f"{base(cenario)}/estandes/{a12}",
                data={"csrf": csrf_of(logged), "code": "A-12", "label": "",
                      "plan_id": str(planta(db, "Verde").id)})
    a = estande(db, "A-12")
    assert (a.arrival_node_id, a.arrival_needs_review) == ("P|P1", True)


def test_remover_o_no_encerra_a_revisao_e_confirmar_sem_no_e_recusado(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    r = confirmar(logged, cenario, azul, a12)
    assert r.status_code == 400 and "não tem nó de chegada" in r.json()["error"]
    escolher(logged, cenario, azul, a12, "P|P1")
    posicionar(logged, cenario, azul, a12, 0.31, 0.31)
    tirar(logged, cenario, azul, a12)
    a = estande(db, "A-12")
    assert (a.arrival_node_id, a.arrival_needs_review) == (None, False)


def test_duplicacao_copia_a_marca_de_revisao(logged, db, cenario):
    azul = planta(db, "Azul").id
    a12 = estande(db, "A-12").id
    escolher(logged, cenario, azul, a12, "P|P1")
    posicionar(logged, cenario, azul, a12, 0.31, 0.31)
    logged.post(f"/admin/edicoes/{cenario.id}/duplicar",
                data={"csrf": csrf_of(logged), "slug": "abcasa-2027", "name": "ABCasa 2027",
              "copiar": ["plantas", "estandes", "posicoes", "expositores", "associacoes", "grafo"]})
    assert estande(db, "A-12", "abcasa-2027").arrival_needs_review is True
