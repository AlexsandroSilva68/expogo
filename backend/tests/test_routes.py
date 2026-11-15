"""Validação das rotas antes da publicação: roteador com as regras do app,
conectividade, alcance a partir das entradas, nós de chegada, lista de
problemas, ferramenta de teste de rota, isolamento e versionamento."""

from __future__ import annotations

import csv
import hashlib
import io
import json
import re

import pytest

from app.graph_copy import GraphFileError, parse_graph
from app.models import GraphCopy
from app.routing import Graph, RouteFound, RouteNotFound, find_route, shortest_weights

from .conftest import csrf_of
from .test_alignment import BASE_ESPACIAL
from .test_import import base, criar_edicao, edicao, expositor
from .test_plans_stands import enviar_planta, png
from .test_positions import cadastrar, estande, planta, posicionar


# ------------------------------------------------------------- utilitários


def nos_csv(rows) -> bytes:
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\n")
    w.writerow(["id", "tipo", "rotulo", "x", "y"])
    w.writerows(rows)
    return out.getvalue().encode()


def arestas_csv(rows, columns=("id", "origem", "destino", "peso", "tipo", "via", "sentido")) -> bytes:
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\n")
    w.writerow(columns)
    w.writerows(r[: len(columns)] for r in rows)
    return out.getvalue().encode()


def grafo(nos, arestas) -> Graph:
    g = parse_graph(nos_csv(nos), arestas_csv(arestas))
    return Graph(g.nodes, g.edges)


def real() -> tuple[Graph, list[dict]]:
    g = parse_graph(*[(BASE_ESPACIAL / n).read_bytes()
                      for n in ("nos.csv", "arestas.csv", "arestas_geometria.csv")])
    refs = list(csv.DictReader(io.StringIO(
        (BASE_ESPACIAL / "referencias_ponto.csv").read_text(encoding="utf-8"))))
    return Graph(g.nodes, g.edges), refs


def pontos_do_expositor(refs, exp) -> set[str]:
    return {r["id_no"] for r in refs if r["id_expositor"] == exp}


#: Grafo pequeno com entradas, POI, ponto de aproximação e uma ilha.
#:
#:   C|E1 --- X|A --(Rua 1)-- X|B --(Rua 1)-- X|C
#:             |                |
#:          (Av 1)           (Av 2)
#:             |                |
#:            X|D --(Rua 2)-- X|E ---- P|P1
#:                              \---- I|WC1
#:   ilha: X|ILHA1 -- X|ILHA2      solto: X|SOLTO
NOS = [
    ("C|E1", "CONTROLE", "Entrada Norte", 0, 0),
    ("X|A", "CRUZAMENTO", "A", 100, 0),
    ("X|B", "CRUZAMENTO", "B", 300, 0),
    ("X|C", "CRUZAMENTO", "C", 500, 0),
    ("X|D", "CRUZAMENTO", "D", 100, 200),
    ("X|E", "CRUZAMENTO", "E", 300, 200),
    ("P|P1", "APROXIMACAO", "BONATTO", 320, 220),
    ("I|WC1", "POI_WC", "Banheiro", 280, 220),
    ("X|ILHA1", "CRUZAMENTO", "Ilha 1", 900, 900),
    ("X|ILHA2", "CRUZAMENTO", "Ilha 2", 950, 900),
    ("X|SOLTO", "CRUZAMENTO", "Solto", 1000, 1000),
]
ARESTAS = [
    ("E1", "C|E1", "X|A", 100, "PORTAO", "", "bidirecional"),
    ("E2", "X|A", "X|B", 200, "CORREDOR", "Rua 1", "bidirecional"),
    ("E3", "X|B", "X|C", 200, "CORREDOR", "Rua 1", "bidirecional"),
    ("E4", "X|A", "X|D", 200, "CORREDOR", "Av 1", "bidirecional"),
    ("E5", "X|D", "X|E", 200, "CORREDOR", "Rua 2", "bidirecional"),
    ("E6", "X|B", "X|E", 200, "CORREDOR", "Av 2", "bidirecional"),
    ("E7", "X|E", "P|P1", 40, "ACESSO", "Av 2", "bidirecional"),
    ("E8", "X|E", "I|WC1", 40, "ACESSO_WC", "Av 2", "bidirecional"),
    ("E9", "X|ILHA1", "X|ILHA2", 50, "CORREDOR", "Rua 9", "bidirecional"),
]


def enviar_grafo(client, e, nos=NOS, arestas=ARESTAS, columns=None):
    edges = arestas_csv(arestas, columns) if columns else arestas_csv(arestas)
    return client.post(
        f"{base(e)}/grafo",
        data={"csrf": csrf_of(client, f"{base(e)}/grafo")},
        files={"nos": ("nos.csv", nos_csv(nos), "text/csv"),
               "arestas": ("arestas.csv", edges, "text/csv")},
        follow_redirects=False,
    )


def pagina_rotas(client, e, **params):
    return client.get(f"{base(e)}/rotas", params=params)


def calcular(client, e, plan_id, origem, destino):
    return client.get(f"{base(e)}/rotas/calcular",
                      params={"planta": plan_id, "origem": origem, "destino": destino})


def dados(html: str) -> dict:
    raw = re.search(r'id="editor-data">(.*?)</script>', html, re.S).group(1)
    return json.loads(raw)


@pytest.fixture
def cenario(logged, db):
    """Planta "Azul", a cópia do grafo pequeno e o estande A-12 (com
    BONATTO) posicionado junto de P|P1, com esse nó de chegada."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Azul", png(1100, 1100, 1))
    azul = planta(db, "Azul").id
    cadastrar(logged, e, "A-12", azul)
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    assert enviar_grafo(logged, e).status_code == 303
    posicionar(logged, e, azul, estande(db, "A-12").id, 322 / 1100, 222 / 1100)
    logged.post(f"{base(e)}/plantas/{azul}/chegada",
                data={"csrf": csrf_of(logged), "stand_id": str(estande(db, "A-12").id),
                      "node_id": "P|P1"})
    return edicao(db)


# ------------------------------------------------------------- roteador


@pytest.mark.parametrize(
    "origem,expositor_,custo,chegada,caminho",
    [
        ("P|PA0593", "EXP150", 764.0, "P|PA0344",
         ["P|PA0593", "X|Rua 7|Avenida L", "X|Rua 7|Avenida M", "X|Rua 7|Avenida N",
          "X|Rua 7|Avenida O", "X|Rua 7|Avenida P", "P|PA0344"]),
        ("P|PA0075", "EXP147", 791.3, "P|PA0336", None),
        ("P|PA0667", "EXP252", 485.3, "P|PA0610", None),
        ("P|PA0023", "EXP320", 523.7, "P|PA0769", None),
    ],
)
def test_oraculos_do_app_na_base_real(origem, expositor_, custo, chegada, caminho):
    """Os mesmos casos que os testes do app conferem
    (`ala_leste_real_base_test.dart`, `anexo_oeste_real_base_test.dart`)."""
    g, refs = real()
    r = find_route(g, origem, pontos_do_expositor(refs, expositor_))
    assert isinstance(r, RouteFound)
    assert r.total_weight == pytest.approx(custo, abs=1e-9)
    assert r.destination_id == chegada
    if caminho:
        assert [n.id for n in r.nodes] == caminho


def test_oraculo_do_empate_decidido_por_mudancas_de_via():
    """Rua 15 × Q → Rua 14 × R: duas rotas de custo 272; vence a de 1
    mudança de via (E0021, E2130, E2131), como no app."""
    g, _ = real()
    r = find_route(g, "X|Rua 15|Avenida Q", {"X|Rua 14|Avenida R"})
    assert [e.id for e in r.edges] == ["E0021", "E2130", "E2131"]
    assert (r.total_weight, r.via_changes) == (272.0, 1)


def test_poi_e_controle_nao_sao_passagem():
    # Atalho por um POI: A -1- POI -1- B é mais curto que A -10- B.
    g = grafo(
        [("X|A", "CRUZAMENTO", "A", 0, 0), ("X|B", "CRUZAMENTO", "B", 10, 0),
         ("I|P", "POI", "POI", 5, 1), ("C|G", "CONTROLE", "Portão", 5, -1)],
        [("E1", "X|A", "I|P", 1, "ACESSO_POI", "Rua 1", "bidirecional"),
         ("E2", "I|P", "X|B", 1, "ACESSO_POI", "Rua 1", "bidirecional"),
         ("E3", "X|A", "C|G", 1, "PORTAO", "", "bidirecional"),
         ("E4", "C|G", "X|B", 1, "PORTAO", "", "bidirecional"),
         ("E5", "X|A", "X|B", 10, "CORREDOR", "Rua 1", "bidirecional")],
    )
    r = find_route(g, "X|A", {"X|B"})
    assert [e.id for e in r.edges] == ["E5"] and r.total_weight == 10
    # A origem restrita pode sair dela; o destino restrito é alcançado.
    assert find_route(g, "I|P", {"X|B"}).total_weight == 1
    assert find_route(g, "X|A", {"I|P"}).total_weight == 1
    assert shortest_weights(g, "X|A")["X|B"] == 10


def test_sentido_das_arestas_e_respeitado():
    g = grafo(
        [("X|A", "CRUZAMENTO", "A", 0, 0), ("X|B", "CRUZAMENTO", "B", 10, 0)],
        [("E1", "X|A", "X|B", 10, "CORREDOR", "Rua 1", "a_b")],
    )
    assert isinstance(find_route(g, "X|A", {"X|B"}), RouteFound)
    r = find_route(g, "X|B", {"X|A"})
    assert isinstance(r, RouteNotFound)
    assert "alcançável" in r.reason


def test_tolerancia_de_2_por_cento_e_mudancas_de_via():
    # Direto por duas vias (custo 100, 1 mudança) ou contornando pela mesma
    # via (custo 101, 0 mudanças): 101 <= 100 × 1,02, vence o de 0 mudanças.
    nos = [("X|A", "CRUZAMENTO", "A", 0, 0), ("X|M", "CRUZAMENTO", "M", 50, 0),
           ("X|B", "CRUZAMENTO", "B", 100, 0), ("X|N", "CRUZAMENTO", "N", 50, 1)]
    arestas = [("E1", "X|A", "X|M", 50, "CORREDOR", "Rua 1", "bidirecional"),
               ("E2", "X|M", "X|B", 50, "CORREDOR", "Rua 2", "bidirecional"),
               ("E3", "X|A", "X|N", 50, "CORREDOR", "Rua 1", "bidirecional"),
               ("E4", "X|N", "X|B", 51, "CORREDOR", "Rua 1", "bidirecional")]
    r = find_route(grafo(nos, arestas), "X|A", {"X|B"})
    assert (r.total_weight, r.via_changes, r.dmin) == (101, 0, 100)
    assert r.vias == ["Rua 1"]
    # Fora da tolerância (103 > 102): fica a mais curta, com 1 mudança.
    arestas[3] = ("E4", "X|N", "X|B", 53, "CORREDOR", "Rua 1", "bidirecional")
    r = find_route(grafo(nos, arestas), "X|A", {"X|B"})
    assert (r.total_weight, r.via_changes) == (100, 1)
    assert r.vias == ["Rua 1", "Rua 2"]


def test_conector_sem_via_nao_conta_mudanca():
    nos = [("X|A", "CRUZAMENTO", "A", 0, 0), ("X|B", "CRUZAMENTO", "B", 1, 0),
           ("X|C", "CRUZAMENTO", "C", 2, 0)]
    arestas = [("E1", "X|A", "X|B", 1, "CORREDOR", "Rua 1", "bidirecional"),
               ("E2", "X|B", "X|C", 1, "PORTAO", "", "bidirecional")]
    r = find_route(grafo(nos, arestas), "X|A", {"X|C"})
    assert r.via_changes == 0 and r.vias == ["Rua 1"]


def test_sem_rota_explicito():
    g = grafo(NOS, ARESTAS)
    assert find_route(g, "X|NADA", {"X|A"}).reason == "origem não existe no grafo"
    assert isinstance(find_route(g, "C|E1", {"X|ILHA1"}), RouteNotFound)
    r = find_route(g, "X|A", {"X|A"})
    assert r.total_weight == 0 and len(r.nodes) == 1


def test_copia_guarda_via_e_sentido():
    g = parse_graph(nos_csv(NOS), arestas_csv(ARESTAS))
    assert g.edges[0] == ["E1", "C|E1", "X|A", 100.0, "PORTAO", None, "bidirecional"]
    assert g.edges[1][5] == "Rua 1"
    assert g.source_files["arestas.csv"]["route_columns"] is True
    sem = parse_graph(nos_csv(NOS), arestas_csv(ARESTAS, ("id", "origem", "destino", "peso", "tipo")))
    assert sem.source_files["arestas.csv"]["route_columns"] is False
    with pytest.raises(GraphFileError, match="sentido 'contramao' desconhecido"):
        parse_graph(nos_csv(NOS), arestas_csv(
            [("E1", "C|E1", "X|A", 1, "PORTAO", "", "contramao")]))


# ------------------------------------------------------------- validação


def test_base_real_da_abcasa_sem_problemas_de_rota(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    files = {n: (f"{n}.csv", (BASE_ESPACIAL / f).read_bytes(), "text/csv")
             for n, f in (("nos", "nos.csv"), ("arestas", "arestas.csv"),
                          ("geometria", "arestas_geometria.csv"))}
    logged.post(f"{base(e)}/grafo", data={"csrf": csrf_of(logged, f"{base(e)}/grafo")},
                files=files)
    pagina = pagina_rotas(logged, e).text
    assert "0 impede(m) a publicação" in pagina
    assert "1100 nós · 2112 arestas · 1 parte(s) conexa(s) · 0 nó(s) isolado(s)" in pagina
    assert "Controle de acesso Norte" in pagina
    assert "Nenhum problema de rota" in pagina


def test_problemas_de_conectividade_e_alcance(logged, db, cenario):
    pagina = pagina_rotas(logged, cenario).text
    assert "1 nó(s) isolado(s), sem nenhuma aresta: X|SOLTO." in pagina
    assert "O grafo tem 3 partes desconectadas" in pagina
    assert "X|ILHA1, X|ILHA2, X|SOLTO" in pagina
    # Nada disso atinge um destino: só avisos.
    assert "0 impede(m) a publicação" in pagina
    assert "2 aviso(s)" in pagina


def test_destinos_inalcancaveis_impedem_a_publicacao(logged, db, cenario):
    # O banheiro e o ponto do estande passam a ficar só na ilha.
    nos = [*NOS]
    arestas = [a for a in ARESTAS if a[0] not in ("E7", "E8")] + [
        ("E7", "X|ILHA1", "P|P1", 40, "ACESSO", "Rua 9", "bidirecional"),
        ("E8", "X|ILHA2", "I|WC1", 40, "ACESSO_WC", "Rua 9", "bidirecional"),
    ]
    assert enviar_grafo(logged, cenario, nos, arestas).status_code == 303
    pagina = pagina_rotas(logged, cenario).text
    assert "2 impede(m) a publicação" in pagina
    assert "1 POI(s) inalcançável(is) a partir de alguma entrada: I|WC1." in pagina
    assert "1 estande(s) com expositores inalcançável(is) a partir de alguma entrada: A-12 (P|P1)." in pagina
    edicao_html = logged.get(f"/admin/edicoes/{cenario.id}").text
    assert "1 estande(s) com expositores inalcançável(is)" in edicao_html
    # O alerta em "Rotas" fica na página Preparar edição (o menu não
    # calcula mais rotas a cada página).
    preparar = logged.get(f"/admin/edicoes/{cenario.id}/preparar").text
    assert re.search(r'<li class="alert">.*?>Rotas<', preparar, re.S)


def test_poi_isolado_impede_a_publicacao(logged, db, cenario):
    nos = [*NOS, ("I|POI9", "POI", "Café", 700, 700)]
    assert enviar_grafo(logged, cenario, nos, ARESTAS).status_code == 303
    pagina = pagina_rotas(logged, cenario).text
    assert "2 nó(s) isolado(s), sem nenhuma aresta: I|POI9, X|SOLTO." in pagina
    assert "1 POI(s) inalcançável(is) a partir de alguma entrada: I|POI9." in pagina
    assert "2 impede(m) a publicação" in pagina


def test_sem_entradas_e_aviso(logged, db, cenario):
    nos = [n for n in NOS if n[0] != "C|E1"]
    arestas = [a for a in ARESTAS if a[0] != "E1"]
    assert enviar_grafo(logged, cenario, nos, arestas).status_code == 303
    pagina = pagina_rotas(logged, cenario).text
    assert "não tem nós CONTROLE (entradas)" in pagina
    assert "0 impede(m) a publicação" in pagina


def test_copia_sem_via_e_sentido_impede_a_publicacao(logged, db, cenario):
    assert enviar_grafo(logged, cenario,
                        columns=("id", "origem", "destino", "peso", "tipo")).status_code == 303
    pagina = pagina_rotas(logged, cenario).text
    assert "não tem a via e o sentido das arestas" in pagina
    # Cópia antiga (5 campos por aresta) também.
    enviar_grafo(logged, cenario)
    copia = db.query(GraphCopy).one()
    copia.edges = [e[:5] for e in copia.edges]
    db.commit()
    assert "não tem a via e o sentido das arestas" in pagina_rotas(logged, cenario).text
    assert "não tem a via e o sentido das arestas" in logged.get(
        f"/admin/edicoes/{cenario.id}").text


def test_no_de_chegada_distante_e_peso_zero_sao_avisos(logged, db, cenario):
    azul = planta(db, "Azul").id
    posicionar(logged, cenario, azul, estande(db, "A-12").id, 0.9, 0.9)
    arestas = [*ARESTAS, ("E10", "X|C", "X|E", 0, "CORREDOR", "Av 3", "bidirecional")]
    assert enviar_grafo(logged, cenario, NOS, arestas).status_code == 303
    pagina = pagina_rotas(logged, cenario).text
    assert "1 nó(s) de chegada distante(s) do estande na planta" in pagina
    assert "A-12 (" in pagina
    assert "1 aresta(s) com peso zero: E10." in pagina


# ------------------------------------------------------------- ferramenta


def test_pagina_traz_dados_para_o_desenho(logged, db, cenario):
    r = pagina_rotas(logged, cenario)
    assert r.status_code == 200
    d = dados(r.text)
    assert d["plan"]["width"] == 1100
    assert len(d["nodes"]) == len(NOS) and len(d["edges"]) == len(ARESTAS)
    assert d["stands"] == [{"id": estande(db, "A-12").id, "code": "A-12",
                            "exhibitors": ["BONATTO"], "nodeId": "P|P1"}]
    assert "/admin/static/routes.js" in r.text


def test_calcular_rota_ate_um_estande(logged, db, cenario):
    azul = planta(db, "Azul").id
    r = calcular(logged, cenario, azul, "C|E1", f"estande:{estande(db, 'A-12').id}")
    assert r.status_code == 200
    j = r.json()
    assert j["found"] is True
    assert [n["id"] for n in j["nodes"]] == ["C|E1", "X|A", "X|B", "X|E", "P|P1"]
    assert j["totalWeight"] == 540 and j["viaChanges"] == 1
    assert j["vias"] == ["Rua 1", "Av 2"]
    assert j["destination"]["stand"] == "Estande A-12"
    # Traçado em fração da planta (sem alinhamento, coordenadas do CSV).
    assert j["points"][0] == [0, 0]
    assert j["points"][-1] == pytest.approx([320 / 1100, 220 / 1100])


def test_calcular_sem_rota_e_erros(logged, db, cenario):
    azul = planta(db, "Azul").id
    j = calcular(logged, cenario, azul, "C|E1", "X|ILHA1").json()
    assert j["found"] is False and "alcançável" in j["reason"]
    assert calcular(logged, cenario, azul, "X|NADA", "X|A").status_code == 400
    assert calcular(logged, cenario, azul, "C|E1", "X|NADA").status_code == 400
    assert calcular(logged, cenario, azul, "C|E1", "estande:abc").status_code == 400
    cadastrar(logged, cenario, "B-07", azul)
    r = calcular(logged, cenario, azul, "C|E1", f"estande:{estande(db, 'B-07').id}")
    assert r.status_code == 400 and "não tem nó de chegada" in r.json()["error"]


def test_calculo_nao_altera_nada(logged, db, cenario):
    copia = db.query(GraphCopy).one()
    antes = hashlib.sha256(json.dumps([copia.nodes, copia.edges]).encode()).hexdigest()
    azul = planta(db, "Azul").id
    for destino in ("X|C", "I|WC1", f"estande:{estande(db, 'A-12').id}"):
        calcular(logged, cenario, azul, "C|E1", destino)
    pagina_rotas(logged, cenario)
    db.expire_all()
    copia = db.query(GraphCopy).one()
    assert hashlib.sha256(json.dumps([copia.nodes, copia.edges]).encode()).hexdigest() == antes


def test_revisao_somente_leitura_continua_consultavel(logged, db, cenario):
    logged.post(f"/admin/edicoes/{cenario.id}/status",
                data={"csrf": csrf_of(logged), "target": "arquivada"})
    azul = planta(db, "Azul").id
    assert pagina_rotas(logged, cenario).status_code == 200
    assert calcular(logged, cenario, azul, "C|E1", "X|C").json()["found"] is True
    # Alterar a cópia do grafo continua só para revisões editáveis.
    assert enviar_grafo(logged, cenario).status_code == 400


def test_sem_copia_do_grafo(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    pagina = pagina_rotas(logged, e).text
    assert "Sem cópia do grafo" in pagina and "editor-data" not in pagina


def test_isolamento_entre_edicoes(logged, db, cenario):
    criar_edicao(logged, "outra-2026", "Outra feira")
    outra = edicao(db, "outra-2026")
    enviar_planta(logged, outra, "Azul", png(40, 30, 5))
    azul_a, azul_b = planta(db, "Azul").id, planta(db, "Azul", "outra-2026").id
    # Planta e estande de A pelo endereço de B: 404.
    assert pagina_rotas(logged, outra, planta=azul_a).status_code == 404
    assert calcular(logged, outra, azul_a, "C|E1", "X|C").status_code == 404
    r = calcular(logged, outra, azul_b, "C|E1", f"estande:{estande(db, 'A-12').id}")
    assert r.status_code == 404
    # B não tem cópia do grafo: os nós de A não valem lá.
    assert "Sem cópia do grafo" in pagina_rotas(logged, outra).text
