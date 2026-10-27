"""Importação de estandes por CSV/XLSX: mapeamento, prévia, atualização pela
identificação oficial, vínculos com expositores, confirmação tudo-ou-nada,
relatório de erros, isolamento e versionamento."""

from __future__ import annotations

import pytest
from sqlalchemy import select

from app import stand_import as imp
from app.models import ImportKind, ImportStatus, SpreadsheetImport, Stand
from app.revision_data import RevisionDataError
from app.stand_import import Mapping, suggest_mapping

from .conftest import csrf_of
from .test_import import (
    base,
    criar_edicao,
    csv_bytes,
    edicao,
    expositor,
    xlsx_bytes,
)
from .test_plans_stands import enviar_planta, png

CABECALHO = "Estande;Descrição;Planta"
MAPA = {"col_code": "0", "col_label": "1", "col_floor_plan": "2"}


# ------------------------------------------------------------- utilitários


def enviar(client, e, conteudo: bytes, filename="estandes.csv"):
    return client.post(
        f"{base(e)}/estandes/importar",
        data={"csrf": csrf_of(client, f"{base(e)}/estandes/importar")},
        files={"arquivo": (filename, conteudo, "text/csv")},
        follow_redirects=False,
    )


def importacao(db) -> SpreadsheetImport:
    db.expire_all()
    return db.scalars(
        select(SpreadsheetImport).order_by(SpreadsheetImport.id.desc())
    ).first()


def previa(client, e, item, mapa=MAPA):
    return client.get(f"{base(e)}/estandes/importacoes/{item.id}", params=mapa)


def confirmar(client, e, item, mapa=MAPA):
    return client.post(
        f"{base(e)}/estandes/importacoes/{item.id}/confirmar",
        data={"csrf": csrf_of(client), **mapa},
        follow_redirects=False,
    )


def por_codigo(db, slug="abcasa-2026") -> dict[str, Stand]:
    return {s.code: s for s in edicao(db, slug).revisions[-1].stands}


def planta_id(db, name, slug="abcasa-2026") -> int:
    return next(
        p.id for p in edicao(db, slug).revisions[-1].floor_plans if p.name == name
    )


@pytest.fixture
def cenario(logged, db):
    """Revisão com as plantas "Pavilhão Azul" e "Pavilhão Verde", os estandes
    A-12 (na Azul, com o expositor BONATTO) e C-01 (sem planta)."""
    criar_edicao(logged)
    e = edicao(db)
    enviar_planta(logged, e, "Pavilhão Azul", png(40, 30, 1))
    enviar_planta(logged, e, "Pavilhão Verde", png(40, 30, 2))
    azul = planta_id(db, "Pavilhão Azul")
    logged.post(
        f"{base(e)}/estandes",
        data={"csrf": csrf_of(logged), "code": "A-12", "label": "Esquina",
              "plan_id": str(azul)},
    )
    logged.post(
        f"{base(e)}/estandes",
        data={"csrf": csrf_of(logged), "code": "C-01", "label": "", "plan_id": ""},
    )
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12")
    return edicao(db)


# ------------------------------------------------------------- mapeamento


def test_sugestao_de_colunas():
    assert suggest_mapping(["Nº do estande", "Descrição", "Pavilhão"]) == Mapping(
        code=None, label=1, floor_plan=2
    )
    assert suggest_mapping(["Estande", "Descrição", "Planta"]) == Mapping(0, 1, 2)
    assert suggest_mapping(["Identificação", "Observação", "x"]) == Mapping(0, 1, None)


def test_mapeamento_invalido(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "B-07;;"))
    item = importacao(db)
    assert item.kind == ImportKind.ESTANDES
    sem_codigo = {**MAPA, "col_code": ""}
    assert "identificação oficial" in previa(logged, cenario, item, sem_codigo).text
    repetida = {**MAPA, "col_label": "0"}
    assert "dois campos" in previa(logged, cenario, item, repetida).text
    assert confirmar(logged, cenario, item, sem_codigo).status_code == 400
    assert "B-07" not in por_codigo(db)


# ------------------------------------------------------------- fluxo


def test_previa_classifica_e_confirmacao_grava(logged, db, cenario):
    resposta = enviar(logged, cenario, csv_bytes(
        CABECALHO,
        "b-07;Ao lado do café;pavilhao verde",  # novo; planta sem acento/caixa
        "A-12;Esquina com a Rua 7;Pavilhão Verde",  # atualização (muda planta)
        "C-01;;",  # sem alteração
    ))
    assert resposta.status_code == 303
    item = importacao(db)

    pagina = previa(logged, cenario, item)
    assert pagina.status_code == 200
    assert "1 novo(s)" in pagina.text
    assert "1 atualização(ões)" in pagina.text
    assert "1 sem alteração" in pagina.text
    assert "0 estande(s) desta revisão não estão na planilha" in pagina.text
    assert "B-07" not in por_codigo(db), "a prévia não grava"

    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 303
    assert resposta.headers["location"].endswith("/estandes")
    s = por_codigo(db)
    verde = planta_id(db, "Pavilhão Verde")
    assert s["B-07"].label == "Ao lado do café"
    assert s["B-07"].floor_plan_id == verde
    assert s["A-12"].label == "Esquina com a Rua 7"
    assert s["A-12"].floor_plan_id == verde
    assert s["C-01"].floor_plan_id is None
    item = importacao(db)
    assert item.status == ImportStatus.APLICADA
    assert item.summary == {"novos": 1, "atualizados": 1, "sem_alteracao": 1,
                            "mantidos": 0}


def test_atualizacao_preserva_vinculos_com_expositores(logged, db, cenario):
    id_antes = por_codigo(db)["A-12"].id
    enviar(logged, cenario, csv_bytes(CABECALHO, "A-12;Nova descrição;"))
    item = importacao(db)
    pagina = previa(logged, cenario, item)
    # A prévia mostra os expositores vinculados ao estande atualizado.
    assert "<td>1</td>" in pagina.text
    assert confirmar(logged, cenario, item).status_code == 303
    a12 = por_codigo(db)["A-12"]
    assert a12.id == id_antes, "mesmo registro"
    assert a12.label == "Nova descrição"
    assert a12.floor_plan_id == planta_id(db, "Pavilhão Azul")
    assert [x.name for x in a12.exhibitors] == ["BONATTO"]


# ------------------------------------------------------------- planta


def test_celula_vazia_de_planta_mantem_a_planta_atual(logged, db, cenario):
    """Célula vazia, só com espaços, ou linha sem mudança de descrição: a
    planta atual nunca é removida por omissão."""
    enviar(logged, cenario, csv_bytes(CABECALHO, "A-12;Esquina;   "))
    item = importacao(db)
    pagina = previa(logged, cenario, item)
    assert "1 sem alteração" in pagina.text
    assert "Remover da planta" not in pagina.text
    assert confirmar(logged, cenario, item).status_code == 400  # nada a importar
    assert por_codigo(db)["A-12"].floor_plan_id == planta_id(db, "Pavilhão Azul")


def test_celula_vazia_em_estande_novo_fica_sem_planta(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "S-01;Novo;"))
    item = importacao(db)
    assert confirmar(logged, cenario, item).status_code == 303
    assert por_codigo(db)["S-01"].floor_plan_id is None


def test_remocao_da_planta_e_explicita(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(
        CABECALHO,
        "A-12;Esquina;sem planta",  # sem diferenciar maiúsculas
        "C-01;;SEM PLANTA",  # já sem planta: nada muda
    ))
    item = importacao(db)
    pagina = previa(logged, cenario, item)
    assert "1 atualização(ões)" in pagina.text
    assert "1 sem alteração" in pagina.text
    assert pagina.text.count("Remover da planta") == 1
    assert confirmar(logged, cenario, item).status_code == 303
    a12 = por_codigo(db)["A-12"]
    assert a12.floor_plan_id is None
    assert [x.name for x in a12.exhibitors] == ["BONATTO"], "vínculos mantidos"


def test_remocao_explicita_ambigua_com_planta_de_mesmo_nome(logged, db, cenario):
    enviar_planta(logged, cenario, "Sem Planta", png(40, 30, 4))
    enviar(logged, cenario, csv_bytes(CABECALHO, "A-12;Esquina;SEM PLANTA"))
    item = importacao(db)
    assert "renomeie-a" in previa(logged, cenario, item).text
    assert confirmar(logged, cenario, item).status_code == 400
    assert por_codigo(db)["A-12"].floor_plan_id == planta_id(db, "Pavilhão Azul")


def test_estandes_fora_da_planilha_sao_mantidos(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "D-01;;"))
    item = importacao(db)
    assert "2 estande(s) desta revisão não estão na planilha" in previa(
        logged, cenario, item
    ).text
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 303
    assert set(por_codigo(db)) == {"A-12", "C-01", "D-01"}
    pagina = logged.get(resposta.headers["location"])
    assert "2 estande(s) fora da planilha foram mantidos" in pagina.text


def test_colunas_nao_mapeadas_mantem_valores(logged, db, cenario):
    enviar(logged, cenario, csv_bytes("Estande;Descrição", "A-12;Outra"))
    item = importacao(db)
    mapa = {"col_code": "0", "col_label": "1", "col_floor_plan": ""}
    assert confirmar(logged, cenario, item, mapa).status_code == 303
    a12 = por_codigo(db)["A-12"]
    assert a12.label == "Outra"
    assert a12.floor_plan_id == planta_id(db, "Pavilhão Azul"), "planta mantida"


def test_xlsx_ponta_a_ponta(logged, db, cenario):
    conteudo = xlsx_bytes([
        ["Estande", "Descrição", "Planta"],
        ["E-05", "Entrada", "Pavilhão Azul"],
        [None, None, None],
        [12, None, None],  # número vira "12"
    ])
    enviar(logged, cenario, conteudo, "estandes.xlsx")
    item = importacao(db)
    assert item.file_format == "xlsx"
    assert confirmar(logged, cenario, item).status_code == 303
    s = por_codigo(db)
    assert s["E-05"].floor_plan_id == planta_id(db, "Pavilhão Azul")
    assert "12" in s


def test_nada_a_importar(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "C-01;;"))
    item = importacao(db)
    assert "Nada a importar" in previa(logged, cenario, item).text
    assert confirmar(logged, cenario, item).status_code == 400


# ------------------------------------------------------------- erros


def test_erros_bloqueiam_tudo_e_geram_relatorio(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(
        CABECALHO,
        "F-01;Válido;Pavilhão Azul",
        "G-02;;",
        "g-02;;",  # duplicado (mesma identificação normalizada)
        "H-03;;Pavilhão Inexistente",
        ";Sem identificação;",
        "*X*;;",  # identificação inválida
        "J-04;" + "x" * 121 + ";",  # descrição longa demais
        "K-05;=CMD();",
    ))
    item = importacao(db)
    pagina = previa(logged, cenario, item)
    assert "6 com erro" in pagina.text
    assert "Baixar relatório de erros" in pagina.text

    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "nada foi gravado" in resposta.text
    assert set(por_codigo(db)) == {"A-12", "C-01"}, "nem a linha válida entrou"
    assert importacao(db).status == ImportStatus.PENDENTE

    relatorio = logged.get(
        f"{base(cenario)}/estandes/importacoes/{item.id}/erros.csv", params=MAPA
    )
    assert relatorio.status_code == 200
    texto = relatorio.content.decode("utf-8-sig")
    linhas = texto.strip().splitlines()
    assert linhas[0] == "linha;estande;descricao;planta;erro"
    assert any(l.startswith("3;G-02;") and "mais de uma vez" in l for l in linhas)
    assert any(l.startswith("4;G-02;") for l in linhas)
    assert any(l.startswith("5;H-03;") and "não existe nesta revisão" in l
               for l in linhas)
    assert any(l.startswith("6;;") and "ausente" in l for l in linhas)
    assert any(l.startswith("7;*X*;") for l in linhas)
    assert any(l.startswith("8;J-04;") and "120 caracteres" in l for l in linhas)
    # "=CMD()" é uma descrição válida, mas a linha não tem erro e não entra
    # no relatório; as que entram têm as células neutralizadas.
    assert not any(c.startswith("=") for l in linhas[1:] for c in l.split(";"))


def test_relatorio_neutraliza_formulas():
    plan = imp.ImportPlan(
        rows=[imp.RowPlan(line=2, action="erro", code="A-1", label="=HYPERLINK()",
                          plan_name="+X", errors=["@erro"])],
        untouched=0,
    )
    linhas = imp.error_report_csv(plan).strip().splitlines()
    assert linhas[1] == "2;A-1;'=HYPERLINK();'+X;'@erro"


def test_planta_de_outra_edicao_nao_e_aceita(logged, db, cenario):
    criar_edicao(logged, "outra-2026", "Outra feira")
    outra = edicao(db, "outra-2026")
    enviar_planta(logged, outra, "Pavilhão Exclusivo", png(40, 30, 3))
    enviar(logged, cenario, csv_bytes(CABECALHO, "L-01;;Pavilhão Exclusivo"))
    item = importacao(db)
    assert "não existe nesta revisão" in previa(logged, cenario, item).text
    assert confirmar(logged, cenario, item).status_code == 400


def test_falha_no_meio_da_gravacao_nao_deixa_alteracao_parcial(
    logged, db, cenario, monkeypatch
):
    enviar(logged, cenario, csv_bytes(
        CABECALHO,
        "M-01;Novo antes da falha;",
        "A-12;Alterado;",
        "M-02;Novo depois;",
    ))
    item = importacao(db)
    original = imp.update_stand

    def falha(*args, **kwargs):
        original(*args, **kwargs)
        raise RevisionDataError("falha simulada")

    monkeypatch.setattr(imp, "update_stand", falha)
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "Nenhuma alteração foi gravada" in resposta.text
    s = por_codigo(db)
    assert set(s) == {"A-12", "C-01"}, "o M-01 (antes da falha) foi desfeito"
    assert s["A-12"].label == "Esquina"
    assert [x.name for x in s["A-12"].exhibitors] == ["BONATTO"]
    assert importacao(db).status == ImportStatus.PENDENTE


# ------------------------------------------------------------- regras


def test_somente_revisoes_editaveis(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "N-01;;"))
    item = importacao(db)
    logged.post(
        f"/admin/edicoes/{cenario.id}/status",
        data={"csrf": csrf_of(logged), "target": "arquivada"},
    )
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "não está em edição" in resposta.text
    assert "N-01" not in por_codigo(db)
    assert enviar(logged, cenario, csv_bytes(CABECALHO, "N-02;;")).status_code == 400
    pagina = logged.get(f"{base(cenario)}/estandes")
    assert "/estandes/importar" not in pagina.text


def test_importacao_aplicada_nao_e_reaplicada(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "P-01;;"))
    item = importacao(db)
    assert confirmar(logged, cenario, item).status_code == 303
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "já foi aplicada" in resposta.text


def test_isolamento_entre_edicoes_e_tipos(logged, db, cenario):
    criar_edicao(logged, "outra-2026", "Outra feira")
    outra = edicao(db, "outra-2026")
    enviar(logged, cenario, csv_bytes(CABECALHO, "Q-01;;"))
    item_a = importacao(db)
    # A importação de A não é acessível pelo endereço de B...
    assert previa(logged, outra, item_a).status_code == 404
    assert confirmar(logged, outra, item_a).status_code == 404
    # ...nem como importação de expositores.
    assert logged.get(
        f"{base(cenario)}/expositores/importacoes/{item_a.id}"
    ).status_code == 404

    # Em B, o código A-12 (que existe em A) é estande novo de B.
    enviar(logged, outra, csv_bytes(CABECALHO, "A-12;Em B;"))
    item_b = importacao(db)
    assert confirmar(logged, outra, item_b).status_code == 303
    assert por_codigo(db, "outra-2026")["A-12"].label == "Em B"
    a12 = por_codigo(db)["A-12"]
    assert a12.label == "Esquina", "A não foi tocada"
    assert [x.name for x in a12.exhibitors] == ["BONATTO"]


def test_envio_e_confirmacao_exigem_csrf(logged, db, cenario):
    resposta = logged.post(
        f"{base(cenario)}/estandes/importar",
        data={"csrf": "x"},
        files={"arquivo": ("a.csv", csv_bytes(CABECALHO, "R-01;;"), "text/csv")},
    )
    assert resposta.status_code == 403
    enviar(logged, cenario, csv_bytes(CABECALHO, "R-01;;"))
    item = importacao(db)
    resposta = logged.post(
        f"{base(cenario)}/estandes/importacoes/{item.id}/confirmar",
        data={"csrf": "x", **MAPA},
    )
    assert resposta.status_code == 403
    assert "R-01" not in por_codigo(db)


def test_rotas_de_estande_continuam_funcionando(logged, db, cenario):
    a12 = por_codigo(db)["A-12"]
    assert logged.get(f"{base(cenario)}/estandes/{a12.id}").status_code == 200
    assert logged.get(f"{base(cenario)}/estandes/importar").status_code == 200
    assert "Importar planilha" in logged.get(f"{base(cenario)}/estandes").text
