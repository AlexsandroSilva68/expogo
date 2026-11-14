"""Cópia do grafo e alinhamento planta ↔ grafo: leitura dos CSVs no formato
do app, ajuste da similaridade, validação da precisão, versionamento,
isolamento e preservação dos dados originais."""

from __future__ import annotations

import csv
import hashlib
import io
import json
import math
import re
from pathlib import Path

import pytest

from app.alignment import Similarity, fit_similarity
from app.graph_copy import GraphFileError, parse_graph

from .conftest import csrf_of
from .test_import import base, criar_edicao, edicao
from .test_plans_stands import enviar_planta, png

BASE_ESPACIAL = Path(__file__).resolve().parents[2] / "assets" / "base_espacial"


# ------------------------------------------------------------- utilitários


def nos_csv(rows) -> bytes:
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\n")
    w.writerow(["id", "tipo", "rotulo", "x", "y", "rua"])
    for r in rows:
        w.writerow([*r, ""])
    return out.getvalue().encode()


def arestas_csv(rows) -> bytes:
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\n")
    w.writerow(["id", "origem", "destino", "peso", "tipo", "via", "sentido"])
    for r in rows:
        w.writerow([*r, "", "bidirecional"])
    return out.getvalue().encode()


#: Grafo pequeno, em coordenadas de imagem: um retângulo 400 × 300 com um
#: nó no meio e um POI.
NOS = [
    ("X|A", "CRUZAMENTO", "Canto A", 100, 100),
    ("X|B", "CRUZAMENTO", "Canto B", 500, 100),
    ("X|C", "CRUZAMENTO", "Canto C", 500, 400),
    ("X|D", "CRUZAMENTO", "Canto D", 100, 400),
    ("X|M", "CRUZAMENTO", "Meio", 300, 250.5),
    ("I|POI1", "POI", "Banheiro", 320, 260),
]
ARESTAS = [
    ("E1", "X|A", "X|B", 400, "CORREDOR"),
    ("E2", "X|B", "X|C", 300, "CORREDOR"),
    ("E3", "X|C", "X|D", 400, "CORREDOR"),
    ("E4", "X|D", "X|A", 300, "CORREDOR"),
    ("E5", "X|M", "I|POI1", 30, "ACESSO_POI"),
]
GEOMETRIA = b"id_aresta,ordem,x,y\nE5,2,315,255\nE5,1,310,252\n"

#: Planta 1000 × 800 em que o grafo aparece com escala 1,5, rotação de 10°
#: no sentido horário e deslocamento (120, 40).
T = Similarity(
    a=1.5 * math.cos(math.radians(10)), b=1.5 * math.sin(math.radians(10)),
    tx=120, ty=40,
)
PW, PH = 1000, 800


def onde(node_id, erro=(0.0, 0.0)):
    """Fração da planta em que o nó aparece pela transformação T."""
    n = next(n for n in NOS if n[0] == node_id)
    x, y = T.apply(n[3], n[4])
    return (x + erro[0]) / PW, (y + erro[1]) / PH


def enviar_grafo(client, e, nos=None, arestas=None, geometria=GEOMETRIA):
    files = {
        "nos": ("nos.csv", nos or nos_csv(NOS), "text/csv"),
        "arestas": ("arestas.csv", arestas or arestas_csv(ARESTAS), "text/csv"),
    }
    if geometria:
        files["geometria"] = ("arestas_geometria.csv", geometria, "text/csv")
    return client.post(
        f"{base(e)}/grafo",
        data={"csrf": csrf_of(client, f"{base(e)}/grafo")},
        files=files,
        follow_redirects=False,
    )


def planta_id(db, name, slug="abcasa-2026"):
    return next(
        p.id for p in edicao(db, slug).revisions[-1].floor_plans if p.name == name
    )


def marcar(client, e, plan_id, node_id, x, y, csrf=None):
    return client.post(
        f"{base(e)}/plantas/{plan_id}/alinhamento/pontos",
        data={"csrf": csrf or csrf_of(client), "node_id": node_id,
              "x": str(x), "y": str(y)},
    )


def remover(client, e, plan_id, point_id):
    return client.post(
        f"{base(e)}/plantas/{plan_id}/alinhamento/pontos/{point_id}/remover",
        data={"csrf": csrf_of(client)},
    )


def dados_do_editor(html: str) -> dict:
    match = re.search(
        r'<script type="application/json" id="editor-data">(.*?)</script>',
        html, re.S,
    )
    assert match, "página sem os dados do editor"
    return json.loads(match.group(1))


@pytest.fixture
def cenario(logged, db):
    """Revisão com a planta "Pavilhão" (1000 × 800) e a cópia do grafo."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Pavilhão", png(PW, PH, 1))
    assert enviar_grafo(logged, e).status_code == 303
    return edicao(db)


# ------------------------------------------------------------- ajuste


def test_ajuste_recupera_escala_rotacao_e_deslocamento():
    pares = [((x, y), T.apply(x, y)) for _, _, _, x, y in NOS]
    t = fit_similarity(pares)
    assert t.scale == pytest.approx(1.5, abs=1e-9)
    assert t.rotation_deg == pytest.approx(10, abs=1e-9)
    assert (t.tx, t.ty) == (pytest.approx(120, abs=1e-9), pytest.approx(40, abs=1e-9))


def test_ajuste_com_poucos_pontos():
    assert fit_similarity([]) == Similarity()
    um = fit_similarity([((10, 20), (15, 18))])
    assert (um.scale, um.rotation_deg, um.tx, um.ty) == (1, 0, 5, -2)
    dois = fit_similarity([((0, 0), (10, 10)), ((10, 0), (10, 30))])
    assert dois.scale == pytest.approx(2)
    assert dois.rotation_deg == pytest.approx(90)  # horário, em +y para baixo
    assert dois.apply(10, 0) == (pytest.approx(10), pytest.approx(30))


def test_ajuste_de_nos_no_mesmo_lugar_e_recusado():
    from app.revision_data import RevisionDataError

    with pytest.raises(RevisionDataError):
        fit_similarity([((5, 5), (1, 1)), ((5, 5), (9, 9))])


# ------------------------------------------------------------- leitura


def test_le_os_csvs_reais_do_app_sem_alterar_nada():
    arquivos = {
        n: (BASE_ESPACIAL / n).read_bytes()
        for n in ("nos.csv", "arestas.csv", "arestas_geometria.csv")
    }
    antes = {n: hashlib.sha256(b).hexdigest() for n, b in arquivos.items()}
    g = parse_graph(
        arquivos["nos.csv"], arquivos["arestas.csv"], arquivos["arestas_geometria.csv"]
    )
    assert len(g.nodes) == 1100
    assert len(g.edges) == 2112
    assert len(g.geometry) == 29
    assert sum(len(p) for p in g.geometry.values()) == 30
    assert {n: i["sha256"] for n, i in g.source_files.items()} == antes
    # Coordenadas e pesos preservados exatamente como no CSV.
    originais = list(csv.DictReader(io.StringIO(arquivos["nos.csv"].decode("utf-8"))))
    assert [(n[0], n[3], n[4]) for n in g.nodes] == [
        (r["id"], float(r["x"]), float(r["y"])) for r in originais
    ]
    pesos = list(csv.DictReader(io.StringIO(arquivos["arestas.csv"].decode("utf-8"))))
    assert [(e[0], e[1], e[2], e[3]) for e in g.edges] == [
        (r["id"], r["origem"], r["destino"], float(r["peso"])) for r in pesos
    ]
    # Os arquivos do app não mudaram.
    assert {
        n: hashlib.sha256((BASE_ESPACIAL / n).read_bytes()).hexdigest()
        for n in arquivos
    } == antes


def test_problemas_dos_arquivos_sao_reunidos():
    nos = nos_csv([
        ("X|A", "CRUZAMENTO", "A", 1, 1),
        ("X|A", "CRUZAMENTO", "A de novo", 2, 2),
        ("X|B", "ESTRANHO", "B", 3, 3),
        ("X|C", "POI", "C", "abc", 3),
    ])
    arestas = arestas_csv([("E1", "X|A", "X|Z", 5, "CORREDOR"),
                           ("E1", "X|A", "X|B", -1, "CORREDOR")])
    geometria = b"id_aresta,ordem,x,y\nE9,1,0,0\n"
    with pytest.raises(GraphFileError) as erro:
        parse_graph(nos, arestas, geometria)
    texto = " ".join(erro.value.errors)
    assert "id X|A repetido" in texto
    assert "tipo 'ESTRANHO' desconhecido" in texto
    assert "coordenadas inválidas" in texto
    assert "destino 'X|Z' não existe" in texto
    assert "id E1 repetido" in texto
    assert "peso inválido" in texto
    assert "aresta 'E9' não existe" in texto


def test_arquivos_mal_formados():
    with pytest.raises(GraphFileError, match="faltam as colunas x, y"):
        parse_graph(b"id,tipo,rotulo\nX|A,POI,A\n", arestas_csv([]))
    with pytest.raises(GraphFileError, match="UTF-8"):
        parse_graph("id,tipo,rotulo,x,y\nX|Á,POI,Á,1,1\n".encode("cp1252"),
                    arestas_csv([]))
    with pytest.raises(GraphFileError, match="arestas.csv: arquivo vazio"):
        parse_graph(nos_csv(NOS), b"")


# ------------------------------------------------------------- cópia no painel


def test_envio_da_copia_e_resumo(logged, db, cenario):
    pagina = logged.get(f"{base(cenario)}/grafo").text
    assert "6 (5 CRUZAMENTO, 0 APROXIMACAO, 1 POI, 0 POI_WC, 0 CONTROLE)" in pagina
    assert "5 · 1 com traçado intermediário" in pagina
    assert hashlib.sha256(nos_csv(NOS)).hexdigest() in pagina
    assert "Sem pontos" in pagina


def test_envio_com_erro_nao_grava(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    resposta = enviar_grafo(
        logged, e, arestas=arestas_csv([("E1", "X|A", "X|NADA", 1, "CORREDOR")])
    )
    assert resposta.status_code == 400
    assert "não existe em nos.csv" in resposta.text
    assert "ainda não tem cópia do grafo" in resposta.text


def test_editor_mostra_o_grafo_com_as_coordenadas_originais(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    dados = dados_do_editor(
        logged.get(f"{base(cenario)}/plantas/{plano}/alinhamento").text
    )
    assert dados["plan"]["width"] == PW and dados["plan"]["height"] == PH
    assert [n[0] for n in dados["nodes"]] == [n[0] for n in NOS]
    assert dados["nodes"][4][3:] == [300, 250.5]
    assert dados["edges"][4] == [4, 5, [[310, 252], [315, 255]]], "traçado em ordem"
    assert dados["state"]["status"] == "sem_pontos"
    assert dados["state"]["transform"]["scale"] == 1
    assert "/admin/static/plan_alignment.js" in logged.get(
        f"{base(cenario)}/plantas/{plano}/alinhamento").text


def test_editor_sem_copia_do_grafo(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Pavilhão", png(40, 30, 1))
    pagina = logged.get(f"{base(e)}/plantas/{planta_id(db, 'Pavilhão')}/alinhamento")
    assert pagina.status_code == 200
    assert "ainda não tem cópia do grafo" in pagina.text
    assert "editor-data" not in pagina.text


# ------------------------------------------------------------- alinhamento


def test_alinhamento_valido_recupera_a_transformacao(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    r = marcar(logged, cenario, plano, "X|A", *onde("X|A"))
    assert r.json()["status"] == "provisorio"
    r = marcar(logged, cenario, plano, "X|C", *onde("X|C"))
    estado = r.json()
    assert estado["status"] == "provisorio"
    assert "pelo menos 3" in estado["messages"][0]
    estado = marcar(logged, cenario, plano, "X|D", *onde("X|D")).json()
    assert estado["status"] == "valido", estado["messages"]
    t = estado["transform"]
    # Precisão limitada pelas 6 casas da fração (< 0,001 px aqui).
    assert t["scale"] == pytest.approx(1.5, abs=1e-5)
    assert t["rotationDeg"] == pytest.approx(10, abs=1e-3)
    assert (t["tx"], t["ty"]) == (pytest.approx(120, abs=1e-2), pytest.approx(40, abs=1e-2))
    assert estado["maxCheckPx"] < 0.01
    assert estado["tolerancePx"] == pytest.approx(0.0025 * math.hypot(PW, PH))
    pagina = logged.get(f"{base(cenario)}/grafo").text
    assert "Válido" in pagina


def test_ponto_mal_marcado_torna_o_alinhamento_impreciso(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    for node in ("X|A", "X|B", "X|C"):
        marcar(logged, cenario, plano, node, *onde(node))
    # X|D marcado 25 px fora do lugar.
    estado = marcar(logged, cenario, plano, "X|D", *onde("X|D", (25, 0))).json()
    assert estado["status"] == "impreciso"
    assert "X|D" in estado["messages"][0]
    pior = max(estado["points"], key=lambda p: p["checkErrorPx"])
    assert pior["nodeId"] == "X|D"
    assert pior["checkErrorPx"] == pytest.approx(25, abs=0.05)
    # Corrigir o mesmo nó move o ponto (não cria outro) e volta a validar.
    estado = marcar(logged, cenario, plano, "X|D", *onde("X|D")).json()
    assert len(estado["points"]) == 4
    assert estado["status"] == "valido"


def test_pontos_concentrados_nao_validam(logged, db, cenario):
    """Pontos exatos, mas todos perto um do outro: não garantem o resto da
    planta. Pontos em cantos opostos resolvem."""
    perto = ("X|N", "CRUZAMENTO", "Perto do meio", 330, 240)
    assert enviar_grafo(logged, cenario, nos=nos_csv([*NOS, perto])).status_code == 303
    NOS.append(perto)
    try:
        plano = planta_id(db, "Pavilhão")
        for node in ("X|M", "I|POI1", "X|N"):
            estado = marcar(logged, cenario, plano, node, *onde(node)).json()
        assert estado["maxCheckPx"] < 0.01, "pontos exatos"
        assert estado["spreadRatio"] < 0.3
        assert estado["status"] == "concentrado"
        assert "concentrados" in estado["messages"][0]
        marcar(logged, cenario, plano, "X|A", *onde("X|A"))
        estado = marcar(logged, cenario, plano, "X|C", *onde("X|C")).json()
        assert estado["spreadRatio"] >= 0.3
        assert estado["status"] == "valido"
    finally:
        NOS.remove(perto)


def test_remover_ponto(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    estado = marcar(logged, cenario, plano, "X|A", *onde("X|A")).json()
    ponto = estado["points"][0]["id"]
    estado = remover(logged, cenario, plano, ponto).json()
    assert estado["points"] == [] and estado["status"] == "sem_pontos"
    assert remover(logged, cenario, plano, ponto).status_code == 400


@pytest.mark.parametrize(
    "node,x,y,mensagem",
    [("X|NADA", 0.5, 0.5, "não existe no grafo"),
     ("X|A", 1.5, 0.5, "dentro da planta"),
     ("X|A", "abc", 0.5, "Posição inválida")],
)
def test_pontos_invalidos(logged, db, cenario, node, x, y, mensagem):
    plano = planta_id(db, "Pavilhão")
    r = marcar(logged, cenario, plano, node, x, y)
    assert r.status_code == 400
    assert mensagem in r.json()["error"]


def test_nos_no_mesmo_lugar_nao_deixam_ponto_gravado(logged, db):
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Pavilhão", png(PW, PH, 1))
    enviar_grafo(logged, e, nos=nos_csv([
        ("X|A", "CRUZAMENTO", "A", 10, 10), ("X|B", "CRUZAMENTO", "B", 10, 10),
    ]), arestas=arestas_csv([("E1", "X|A", "X|B", 0, "CORREDOR")]), geometria=None)
    plano = planta_id(db, "Pavilhão")
    marcar(logged, e, plano, "X|A", 0.1, 0.1)
    r = marcar(logged, e, plano, "X|B", 0.5, 0.5)
    assert r.status_code == 400
    assert "mesmo lugar" in r.json()["error"]
    pagina = logged.get(f"{base(e)}/plantas/{plano}/alinhamento").text
    assert [p["nodeId"] for p in dados_do_editor(pagina)["state"]["points"]] == ["X|A"]


def test_alinhamento_nao_altera_a_copia_do_grafo(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    for node in ("X|A", "X|B", "X|C"):
        marcar(logged, cenario, plano, node, *onde(node))
    dados = dados_do_editor(
        logged.get(f"{base(cenario)}/plantas/{plano}/alinhamento").text
    )
    assert [tuple(n) for n in dados["nodes"]] == [
        (i, t, r, x, y) for i, t, r, x, y in NOS
    ]


def test_grafo_real_da_abcasa_sobre_a_planta_de_mesmas_dimensoes(logged, db):
    """Com a planta no mesmo sistema de pixels dos CSVs (2918 × 3040), os
    pontos marcados nos próprios nós dão a identidade."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "ABCasa", png(2918, 3040, 7))
    files = {
        "nos": ("nos.csv", (BASE_ESPACIAL / "nos.csv").read_bytes(), "text/csv"),
        "arestas": ("arestas.csv", (BASE_ESPACIAL / "arestas.csv").read_bytes(),
                    "text/csv"),
        "geometria": ("arestas_geometria.csv",
                      (BASE_ESPACIAL / "arestas_geometria.csv").read_bytes(),
                      "text/csv"),
    }
    r = logged.post(f"{base(e)}/grafo",
                    data={"csrf": csrf_of(logged, f"{base(e)}/grafo")},
                    files=files, follow_redirects=False)
    assert r.status_code == 303
    plano = planta_id(db, "ABCasa")
    nos = {r["id"]: r for r in csv.DictReader(
        io.StringIO((BASE_ESPACIAL / "nos.csv").read_text(encoding="utf-8")))}
    for node in ("C|CTR001", "C|CTR002", "P|PA0001"):
        x, y = float(nos[node]["x"]), float(nos[node]["y"])
        estado = marcar(logged, e, plano, node, x / 2918, y / 3040).json()
    t = estado["transform"]
    assert t["scale"] == pytest.approx(1, abs=1e-5)
    assert t["rotationDeg"] == pytest.approx(0, abs=1e-3)
    assert abs(t["tx"]) < 0.05 and abs(t["ty"]) < 0.05
    assert estado["status"] == "valido", estado["messages"]


# ------------------------------------------------------------- versionamento


def test_somente_revisoes_editaveis(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    marcar(logged, cenario, plano, "X|A", *onde("X|A"))
    logged.post(f"/admin/edicoes/{cenario.id}/status",
                data={"csrf": csrf_of(logged), "target": "arquivada"})
    r = marcar(logged, cenario, plano, "X|B", *onde("X|B"))
    assert r.status_code == 400 and "não pode ser alterada" in r.json()["error"]
    assert enviar_grafo(logged, cenario).status_code == 400
    pagina = logged.get(f"{base(cenario)}/plantas/{plano}/alinhamento")
    assert pagina.status_code == 200
    dados = dados_do_editor(pagina.text)
    assert dados["editable"] is False
    assert len(dados["state"]["points"]) == 1


def test_substituir_copia_nao_apaga_pontos_por_omissao(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    marcar(logged, cenario, plano, "I|POI1", *onde("I|POI1"))
    sem_poi = [n for n in NOS if n[0] != "I|POI1"]
    r = enviar_grafo(logged, cenario, nos=nos_csv(sem_poi),
                     arestas=arestas_csv(ARESTAS[:4]), geometria=None)
    assert r.status_code == 400
    assert "I|POI1" in r.text
    # Com os mesmos nós, a substituição é aceita e o ponto continua.
    assert enviar_grafo(logged, cenario).status_code == 303
    pagina = logged.get(f"{base(cenario)}/plantas/{plano}/alinhamento").text
    assert len(dados_do_editor(pagina)["state"]["points"]) == 1


def test_duplicacao_copia_grafo_e_pontos_sem_ligar_as_edicoes(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    for node in ("X|A", "X|B", "X|C"):
        marcar(logged, cenario, plano, node, *onde(node))
    logged.post(f"/admin/edicoes/{cenario.id}/duplicar",
                data={"csrf": csrf_of(logged), "slug": "abcasa-2027",
                      "name": "ABCasa 2027",
              "copiar": ["plantas", "estandes", "posicoes", "expositores", "associacoes", "grafo"]})
    copia = edicao(db, "abcasa-2027")
    plano_copia = planta_id(db, "Pavilhão", "abcasa-2027")
    assert plano_copia != plano
    dados = dados_do_editor(
        logged.get(f"{base(copia)}/plantas/{plano_copia}/alinhamento").text)
    assert dados["state"]["status"] == "valido"
    assert len(dados["nodes"]) == len(NOS)
    # Mexer na cópia não mexe na origem.
    marcar(logged, copia, plano_copia, "X|A", 0.9, 0.9)
    origem = dados_do_editor(
        logged.get(f"{base(cenario)}/plantas/{plano}/alinhamento").text)
    assert origem["state"]["status"] == "valido"


def test_remover_planta_remove_os_pontos_dela(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    marcar(logged, cenario, plano, "X|A", *onde("X|A"))
    r = logged.post(f"{base(cenario)}/plantas/{plano}/remover",
                    data={"csrf": csrf_of(logged)})
    assert r.status_code in (200, 303)
    assert "Pavilhão" not in [p.name for p in edicao(db).revisions[-1].floor_plans]
    from app.models import AlignmentPoint

    assert db.query(AlignmentPoint).count() == 0


# ------------------------------------------------------------- isolamento


def test_isolamento_entre_edicoes(logged, db, cenario):
    criar_edicao(logged, "outra-2026", "Outra feira")
    outra = edicao(db, "outra-2026")
    enviar_planta(logged, outra, "Pavilhão", png(PW, PH, 3))
    plano_a = planta_id(db, "Pavilhão")
    plano_b = planta_id(db, "Pavilhão", "outra-2026")
    ponto = marcar(logged, cenario, plano_a, "X|A", *onde("X|A")).json()["points"][0]["id"]

    assert logged.get(f"{base(cenario)}/plantas/{plano_b}/alinhamento").status_code == 404
    assert marcar(logged, cenario, plano_b, "X|A", 0.5, 0.5).status_code == 404
    # O ponto de A não é encontrado pela planta de B.
    assert remover(logged, outra, plano_b, ponto).status_code == 400
    # B não tem cópia do grafo: os nós de A não valem lá.
    r = marcar(logged, outra, plano_b, "X|A", 0.5, 0.5)
    assert r.status_code == 400 and "não tem cópia do grafo" in r.json()["error"]
    estado_a = dados_do_editor(
        logged.get(f"{base(cenario)}/plantas/{plano_a}/alinhamento").text)["state"]
    assert len(estado_a["points"]) == 1


def test_gravacao_exige_csrf(logged, db, cenario):
    plano = planta_id(db, "Pavilhão")
    assert marcar(logged, cenario, plano, "X|A", 0.5, 0.5, csrf="x").status_code == 403
    r = logged.post(f"{base(cenario)}/grafo", data={"csrf": "x"},
                    files={"nos": ("nos.csv", nos_csv(NOS), "text/csv"),
                           "arestas": ("arestas.csv", arestas_csv(ARESTAS), "text/csv")})
    assert r.status_code == 403
