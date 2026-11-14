"""Posicionamento visual dos estandes na planta: coordenadas relativas,
validação, troca de planta, importação, duplicação, versionamento,
isolamento e CSRF."""

from __future__ import annotations

import json
import re

import pytest

from app import revision_data as data
from app.models import EditionStatus

from .conftest import csrf_of
from .test_import import base, criar_edicao, csv_bytes, edicao, expositor
from .test_plans_stands import enviar_planta, png
from .test_stand_import import confirmar, enviar, importacao, previa


# ------------------------------------------------------------- utilitários


def revisao(db, slug="abcasa-2026"):
    return edicao(db, slug).revisions[-1]


def planta(db, name, slug="abcasa-2026"):
    return next(p for p in revisao(db, slug).floor_plans if p.name == name)


def estande(db, code, slug="abcasa-2026"):
    return next(s for s in revisao(db, slug).stands if s.code == code)


def cadastrar(client, e, code, plan_id=""):
    client.post(
        f"{base(e)}/estandes",
        data={"csrf": csrf_of(client), "code": code, "label": "",
              "plan_id": str(plan_id)},
    )


def posicionar(client, e, plan_id, stand_id, x, y, csrf=None):
    return client.post(
        f"{base(e)}/plantas/{plan_id}/posicoes",
        data={"csrf": csrf or csrf_of(client), "stand_id": str(stand_id),
              "x": str(x), "y": str(y)},
    )


def remover(client, e, plan_id, stand_id):
    return client.post(
        f"{base(e)}/plantas/{plan_id}/posicoes/{stand_id}/remover",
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
    """Plantas "Azul" (2918 × 3040) e "Verde"; A-12 e B-07 na Azul, C-01
    sem planta, D-01 na Verde; BONATTO vinculado ao A-12."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Azul", png(2918, 3040, 1))
    enviar_planta(logged, e, "Verde", png(40, 30, 2))
    azul, verde = planta(db, "Azul").id, planta(db, "Verde").id
    cadastrar(logged, e, "A-12", azul)
    cadastrar(logged, e, "B-07", azul)
    cadastrar(logged, e, "C-01")
    cadastrar(logged, e, "D-01", verde)
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    return edicao(db)


# ------------------------------------------------------------- editor


def test_editor_mostra_estandes_da_planta_e_sem_planta(logged, db, cenario):
    azul = planta(db, "Azul")
    pagina = logged.get(f"{base(cenario)}/plantas/{azul.id}/posicionar")
    assert pagina.status_code == 200
    dados = dados_do_editor(pagina.text)
    assert dados["plan"] == {
        "id": azul.id, "name": "Azul", "width": 2918, "height": 3040,
        "image": f"{base(cenario)}/plantas/{azul.id}/imagem",
    }
    assert dados["editable"] is True
    por_codigo = {s["code"]: s for s in dados["stands"]}
    assert set(por_codigo) == {"A-12", "B-07", "C-01"}, "D-01 é de outra planta"
    assert por_codigo["C-01"]["withoutPlan"] is True
    assert por_codigo["A-12"]["x"] is None and por_codigo["A-12"]["y"] is None
    assert "1 estande(s) estão em outras plantas" in pagina.text
    assert "/admin/static/plan_positions.js" in pagina.text
    assert logged.get("/admin/static/plan_positions.js").status_code == 200


def test_listagens_levam_ao_editor_e_indicam_pendencias(logged, db, cenario):
    azul = planta(db, "Azul")
    plantas = logged.get(f"{base(cenario)}/plantas").text
    assert f"/plantas/{azul.id}/posicionar" in plantas
    assert "0 de 2 posicionado(s)" in plantas
    posicionar(logged, cenario, azul.id, estande(db, "A-12").id, 0.5, 0.5)
    plantas = logged.get(f"{base(cenario)}/plantas").text
    assert "1 de 2 posicionado(s)" in plantas
    estandes = logged.get(f"{base(cenario)}/estandes").text
    assert estandes.count(">Posicionado<") == 1
    assert estandes.count(">Sem posição<") == 2  # B-07 (Azul) e D-01 (Verde)


# ------------------------------------------------------------- gravação


def test_grava_posicao_relativa_a_planta(logged, db, cenario):
    azul = planta(db, "Azul")
    a12 = estande(db, "A-12")
    resposta = posicionar(logged, cenario, azul.id, a12.id, 0.25, 0.75)
    assert resposta.status_code == 200
    assert resposta.json() == {"id": a12.id, "code": "A-12", "label": "",
                               "x": 0.25, "y": 0.75, "withoutPlan": False,
                               "arrivalNodeId": None, "arrivalNeedsReview": False,
                               "navigable": True}
    a12 = estande(db, "A-12")
    assert (a12.pos_x, a12.pos_y) == (0.25, 0.75)
    # O pixel da imagem é derivado das dimensões da planta, não da tela.
    assert round(a12.pos_x * azul.width) == 730
    assert round(a12.pos_y * azul.height) == 2280
    assert [x.name for x in a12.exhibitors] == ["BONATTO"], "vínculos intactos"

    pagina = logged.get(f"{base(cenario)}/plantas/{azul.id}/posicionar")
    dados = {s["code"]: s for s in dados_do_editor(pagina.text)["stands"]}
    assert (dados["A-12"]["x"], dados["A-12"]["y"]) == (0.25, 0.75)


def test_precisao_sub_pixel(logged, db, cenario):
    azul = planta(db, "Azul")
    posicionar(logged, cenario, azul.id, estande(db, "A-12").id,
               "0.123456789", "0.98765432")
    a12 = estande(db, "A-12")
    assert (a12.pos_x, a12.pos_y) == (0.123457, 0.987654)
    # Erro de arredondamento menor que 0,01 px na planta de 2918 × 3040.
    assert abs(a12.pos_x - 0.123456789) * azul.width < 0.01
    assert abs(a12.pos_y - 0.98765432) * azul.height < 0.01


def test_bordas_da_planta_sao_aceitas(logged, db, cenario):
    azul = planta(db, "Azul")
    assert posicionar(logged, cenario, azul.id, estande(db, "A-12").id, 0, 1).status_code == 200
    assert (estande(db, "A-12").pos_x, estande(db, "A-12").pos_y) == (0.0, 1.0)


@pytest.mark.parametrize(
    "x,y",
    [("1.0001", "0.5"), ("0.5", "-0.01"), ("abc", "0.5"), ("nan", "0.5"),
     ("inf", "0.5"), ("", "")],
)
def test_posicao_invalida_e_recusada(logged, db, cenario, x, y):
    azul = planta(db, "Azul")
    resposta = posicionar(logged, cenario, azul.id, estande(db, "A-12").id, x, y)
    assert resposta.status_code == 400
    assert resposta.json()["error"]
    assert estande(db, "A-12").pos_x is None


def test_estande_sem_planta_passa_a_ser_da_planta(logged, db, cenario):
    azul = planta(db, "Azul")
    resposta = posicionar(logged, cenario, azul.id, estande(db, "C-01").id, 0.1, 0.2)
    assert resposta.status_code == 200
    assert resposta.json()["withoutPlan"] is False
    assert estande(db, "C-01").floor_plan_id == azul.id


def test_estande_de_outra_planta_nao_e_movido_pelo_mapa(logged, db, cenario):
    azul, verde = planta(db, "Azul"), planta(db, "Verde")
    resposta = posicionar(logged, cenario, azul.id, estande(db, "D-01").id, 0.1, 0.2)
    assert resposta.status_code == 400
    assert "outra planta (Verde)" in resposta.json()["error"]
    d01 = estande(db, "D-01")
    assert d01.floor_plan_id == verde.id and d01.pos_x is None


def test_mover_e_remover_posicao(logged, db, cenario):
    azul = planta(db, "Azul")
    a12 = estande(db, "A-12")
    posicionar(logged, cenario, azul.id, a12.id, 0.1, 0.1)
    posicionar(logged, cenario, azul.id, a12.id, 0.6, 0.4)
    assert (estande(db, "A-12").pos_x, estande(db, "A-12").pos_y) == (0.6, 0.4)

    resposta = remover(logged, cenario, azul.id, a12.id)
    assert resposta.status_code == 200
    assert resposta.json()["x"] is None
    a12 = estande(db, "A-12")
    assert a12.pos_x is None and a12.pos_y is None
    assert a12.floor_plan_id == azul.id, "continua na planta"
    # Remover pela planta errada é recusado.
    assert remover(logged, cenario, planta(db, "Verde").id, a12.id).status_code == 400


# ------------------------------------------------------------- troca de planta


def test_trocar_a_planta_no_cadastro_descarta_a_posicao(logged, db, cenario):
    azul, verde = planta(db, "Azul"), planta(db, "Verde")
    a12 = estande(db, "A-12")
    posicionar(logged, cenario, azul.id, a12.id, 0.3, 0.3)
    # Salvar sem trocar a planta mantém a posição.
    logged.post(f"{base(cenario)}/estandes/{a12.id}",
                data={"csrf": csrf_of(logged), "code": "A-12", "label": "Nova",
                      "plan_id": str(azul.id)})
    assert estande(db, "A-12").pos_x == 0.3
    pagina = logged.get(f"{base(cenario)}/estandes/{a12.id}").text
    assert "Trocar a planta descarta a posição" in pagina
    logged.post(f"{base(cenario)}/estandes/{a12.id}",
                data={"csrf": csrf_of(logged), "code": "A-12", "label": "Nova",
                      "plan_id": str(verde.id)})
    a12 = estande(db, "A-12")
    assert a12.floor_plan_id == verde.id
    assert a12.pos_x is None and a12.pos_y is None


def test_importacao_avisa_e_descarta_posicao_so_quando_a_planta_muda(
    logged, db, cenario
):
    azul = planta(db, "Azul")
    posicionar(logged, cenario, azul.id, estande(db, "A-12").id, 0.3, 0.3)
    posicionar(logged, cenario, azul.id, estande(db, "B-07").id, 0.7, 0.7)
    enviar(logged, cenario, csv_bytes(
        "Estande;Descrição;Planta",
        "A-12;Nova descrição;Azul",  # mesma planta: posição mantida
        "B-07;;Verde",  # outra planta: posição descartada
    ))
    item = importacao(db)
    pagina = previa(logged, cenario, item)
    assert pagina.text.count("A posição atual na planta será descartada.") == 1
    assert confirmar(logged, cenario, item).status_code == 303
    assert estande(db, "A-12").pos_x == 0.3
    b07 = estande(db, "B-07")
    assert b07.floor_plan_id == planta(db, "Verde").id and b07.pos_x is None


# ------------------------------------------------------------- versionamento


def test_duplicacao_copia_posicoes_sem_ligar_as_edicoes(logged, db, cenario):
    azul = planta(db, "Azul")
    posicionar(logged, cenario, azul.id, estande(db, "A-12").id, 0.42, 0.58)
    logged.post(
        f"/admin/edicoes/{cenario.id}/duplicar",
        data={"csrf": csrf_of(logged), "slug": "abcasa-2027", "name": "ABCasa 2027",
              "copiar": ["plantas", "estandes", "posicoes", "expositores", "associacoes", "grafo"]},
    )
    copia = edicao(db, "abcasa-2027")
    a12_copia = estande(db, "A-12", "abcasa-2027")
    assert (a12_copia.pos_x, a12_copia.pos_y) == (0.42, 0.58)
    assert a12_copia.floor_plan_id == planta(db, "Azul", "abcasa-2027").id

    # Mover na cópia não move na origem.
    posicionar(logged, copia, planta(db, "Azul", "abcasa-2027").id,
               a12_copia.id, 0.9, 0.9)
    assert estande(db, "A-12", "abcasa-2027").pos_x == 0.9
    assert estande(db, "A-12").pos_x == 0.42


def test_somente_revisoes_editaveis(logged, db, cenario):
    azul = planta(db, "Azul")
    a12 = estande(db, "A-12")
    posicionar(logged, cenario, azul.id, a12.id, 0.2, 0.2)
    logged.post(
        f"/admin/edicoes/{cenario.id}/status",
        data={"csrf": csrf_of(logged), "target": "arquivada"},
    )
    resposta = posicionar(logged, cenario, azul.id, a12.id, 0.8, 0.8)
    assert resposta.status_code == 400
    assert "não pode ser alterada" in resposta.json()["error"]
    assert remover(logged, cenario, azul.id, a12.id).status_code == 400
    assert estande(db, "A-12").pos_x == 0.2

    pagina = logged.get(f"{base(cenario)}/plantas/{azul.id}/posicionar")
    assert pagina.status_code == 200, "a consulta continua disponível"
    assert dados_do_editor(pagina.text)["editable"] is False
    assert "Somente leitura" in pagina.text


def test_servico_recusa_revisao_nao_editavel(db, logged, cenario):
    """O serviço também recusa, independentemente da rota."""
    rev = revisao(db)
    azul = planta(db, "Azul")
    a12 = estande(db, "A-12")
    rev.edition.status = EditionStatus.ARQUIVADA
    db.flush()
    with pytest.raises(data.RevisionDataError):
        data.set_stand_position(db, rev, azul, a12, x=0.5, y=0.5)
    db.rollback()


# ------------------------------------------------------------- isolamento


def test_isolamento_entre_edicoes(logged, db, cenario):
    criar_edicao(logged, "outra-2026", "Outra feira")
    outra = edicao(db, "outra-2026")
    enviar_planta(logged, outra, "Azul", png(40, 30, 9))
    cadastrar(logged, outra, "A-12", planta(db, "Azul", "outra-2026").id)
    azul_a, azul_b = planta(db, "Azul"), planta(db, "Azul", "outra-2026")
    a12_a, a12_b = estande(db, "A-12"), estande(db, "A-12", "outra-2026")

    # Planta de B pelo endereço de A, e estande de B na planta de A: 404.
    assert logged.get(f"{base(cenario)}/plantas/{azul_b.id}/posicionar").status_code == 404
    assert posicionar(logged, cenario, azul_b.id, a12_a.id, 0.5, 0.5).status_code == 404
    assert posicionar(logged, cenario, azul_a.id, a12_b.id, 0.5, 0.5).status_code == 404
    assert remover(logged, cenario, azul_a.id, a12_b.id).status_code == 404
    assert estande(db, "A-12").pos_x is None
    assert estande(db, "A-12", "outra-2026").pos_x is None

    # Em B, a posição é de B; A não é tocada.
    assert posicionar(logged, outra, azul_b.id, a12_b.id, 0.5, 0.5).status_code == 200
    assert estande(db, "A-12", "outra-2026").pos_x == 0.5
    assert estande(db, "A-12").pos_x is None


def test_gravacao_exige_csrf(logged, db, cenario):
    azul = planta(db, "Azul")
    a12 = estande(db, "A-12")
    assert posicionar(logged, cenario, azul.id, a12.id, 0.5, 0.5, csrf="x").status_code == 403
    resposta = logged.post(
        f"{base(cenario)}/plantas/{azul.id}/posicoes/{a12.id}/remover",
        data={"csrf": "x"},
    )
    assert resposta.status_code == 403
    assert estande(db, "A-12").pos_x is None


def test_editor_exige_login(client, db):
    resposta = client.get("/admin/edicoes/1/revisoes/1/plantas/1/posicionar",
                          follow_redirects=False)
    assert resposta.status_code in (303, 401)


# ------------------------------------------------------------- publicação


def test_estande_com_expositor_sem_posicao_e_pendencia(logged, db, cenario):
    """Só estandes que precisam ser navegáveis (com expositores) entram."""
    pagina = logged.get(f"/admin/edicoes/{cenario.id}").text
    assert "1 estande(s) com expositores ainda sem posição na planta." in pagina
    azul = planta(db, "Azul")
    posicionar(logged, cenario, azul.id, estande(db, "A-12").id, 0.5, 0.5)
    pagina = logged.get(f"/admin/edicoes/{cenario.id}").text
    assert "sem posição na planta" not in pagina, "B-07, C-01 e D-01 não têm expositores"
