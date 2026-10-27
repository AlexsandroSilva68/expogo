"""Importação de expositores por CSV/XLSX: leitura, mapeamento, prévia,
confirmação tudo-ou-nada, relatório de erros, isolamento e versionamento."""

from __future__ import annotations

import io

import pytest
from openpyxl import Workbook
from sqlalchemy import select

from app import exhibitor_import as imp
from app.exhibitor_import import ImportFileError, Mapping, read_table
from app.models import (
    Edition,
    Exhibitor,
    SpreadsheetImport,
    ExhibitorSource,
    ImportStatus,
)
from app.revision_data import RevisionDataError

from .conftest import csrf_of

CABECALHO = "Código;Nome do expositor;Categoria;Estandes"


def csv_bytes(*linhas: str, encoding="utf-8-sig") -> bytes:
    return ("\n".join(linhas) + "\n").encode(encoding)


def xlsx_bytes(rows: list[list]) -> bytes:
    wb = Workbook()
    ws = wb.active
    for row in rows:
        ws.append(row)
    out = io.BytesIO()
    wb.save(out)
    return out.getvalue()


# ------------------------------------------------------------- utilitários


def edicao(db, slug="abcasa-2026") -> Edition:
    db.expire_all()
    return db.scalar(select(Edition).where(Edition.slug == slug))


def base(e: Edition) -> str:
    return f"/admin/edicoes/{e.id}/revisoes/{e.revisions[-1].id}"


def criar_edicao(client, slug="abcasa-2026", name="ABCasa 2026"):
    client.post(
        "/admin/edicoes",
        data={"csrf": csrf_of(client), "slug": slug, "name": name},
    )


def estandes(client, e, *codes):
    for code in codes:
        client.post(
            f"{base(e)}/estandes",
            data={"csrf": csrf_of(client), "code": code, "label": "", "plan_id": ""},
        )


def expositor(client, e, name, code="", stands="", category=""):
    client.post(
        f"{base(e)}/expositores",
        data={"csrf": csrf_of(client), "name": name, "category": category,
              "external_code": code, "stand_codes": stands},
    )


def enviar(client, e, conteudo: bytes, filename="expositores.csv"):
    return client.post(
        f"{base(e)}/expositores/importar",
        data={"csrf": csrf_of(client, f"{base(e)}/expositores/importar")},
        files={"arquivo": (filename, conteudo, "text/csv")},
        follow_redirects=False,
    )


MAPA = {"col_external_code": "0", "col_name": "1", "col_category": "2",
        "col_stand_codes": "3"}


def importacao(db) -> SpreadsheetImport:
    db.expire_all()
    return db.scalars(select(SpreadsheetImport).order_by(SpreadsheetImport.id.desc())).first()


def previa(client, e, item, mapa=MAPA):
    return client.get(f"{base(e)}/expositores/importacoes/{item.id}", params=mapa)


def confirmar(client, e, item, mapa=MAPA):
    return client.post(
        f"{base(e)}/expositores/importacoes/{item.id}/confirmar",
        data={"csrf": csrf_of(client), **mapa},
        follow_redirects=False,
    )


def por_codigo(db, slug="abcasa-2026") -> dict[str | None, Exhibitor]:
    return {x.external_code or x.name: x for x in edicao(db, slug).revisions[-1].exhibitors}


@pytest.fixture
def cenario(logged, db):
    """Revisão com estandes A-12, B-07, C-01 e dois expositores."""
    criar_edicao(logged)
    e = edicao(db)
    estandes(logged, e, "A-12", "B-07", "C-01")
    expositor(logged, e, "BONATTO", code="EXP001", stands="A-12", category="Decoração")
    expositor(logged, e, "FORA DA PLANILHA", code="EXP050", stands="C-01")
    return e


# ------------------------------------------------------------- leitura


def test_le_csv_com_ponto_e_virgula_e_acentos():
    fmt, headers, rows = read_table(
        "x.csv", csv_bytes(CABECALHO, "EXP001;Decoração São João;Utilidades;A-12")
    )
    assert fmt == "csv"
    assert headers == ["Código", "Nome do expositor", "Categoria", "Estandes"]
    assert rows == [["EXP001", "Decoração São João", "Utilidades", "A-12"]]


def test_le_csv_com_virgula_em_cp1252():
    _, headers, rows = read_table(
        "x.csv", csv_bytes("Código,Nome", "EXP001,Ação", encoding="cp1252")
    )
    assert headers == ["Código", "Nome"] and rows == [["EXP001", "Ação"]]


def test_le_xlsx_com_numeros_e_linhas_vazias():
    conteudo = xlsx_bytes([
        ["Código", "Nome", "Estandes"],
        [None, None, None],
        [1001, "LOJA", "A-12"],
        ["EXP2", "Outra"],
    ])
    fmt, headers, rows = read_table("x.xlsx", conteudo)
    assert fmt == "xlsx"
    assert headers == ["Código", "Nome", "Estandes"]
    assert rows == [["1001", "LOJA", "A-12"], ["EXP2", "Outra", ""]]


@pytest.mark.parametrize(
    ("nome", "conteudo", "mensagem"),
    [
        ("x.csv", b"", "Envie a planilha"),
        ("x.csv", csv_bytes("Nome"), "não tem linhas"),
        ("x.pdf", b"%PDF-1.7", "CSV ou XLSX"),
        ("x.xlsx", b"PK\x03\x04 corrompido", "XLSX"),
        ("x.csv", csv_bytes("Nome", *["a"] * (imp.MAX_IMPORT_ROWS + 1)), "no máximo"),
    ],
)
def test_arquivos_recusados(nome, conteudo, mensagem):
    with pytest.raises(ImportFileError, match=mensagem):
        read_table(nome, conteudo)


def test_sugestao_de_colunas():
    m = imp.suggest_mapping(["Código", "Nome do expositor", "Segmento", "Obs"])
    assert m == Mapping(name=1, category=2, external_code=0, stand_codes=None)
    assert imp.suggest_mapping(["id_expositor", "Empresa", "Estandes"]) == Mapping(
        name=1, external_code=0, stand_codes=2
    )


# ------------------------------------------------------------- fluxo completo


def test_previa_classifica_e_confirmacao_grava(logged, db, cenario):
    assert enviar(logged, cenario, csv_bytes(
        CABECALHO,
        "EXP001;BONATTO PRESENTES;Decoração;A-12, B-07",  # atualizar
        "EXP002;3UD PLASTIC;Utilidades;B-07",  # novo
        ";SEM CÓDIGO;;",  # novo, sem código
    )).status_code == 303
    item = importacao(db)
    assert item.status == ImportStatus.PENDENTE
    assert len(por_codigo(db)) == 2, "nada gravado no envio"

    pagina = previa(logged, cenario, item)
    assert pagina.status_code == 200
    assert "2 novo(s)" in pagina.text
    assert "1 atualização(ões)" in pagina.text
    assert "0 com erro" in pagina.text
    assert "1 expositor(es) desta revisão não estão na planilha" in pagina.text
    assert len(por_codigo(db)) == 2, "a prévia não grava"

    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 303
    x = por_codigo(db)
    assert x["EXP001"].name == "BONATTO PRESENTES"
    assert [s.code for s in x["EXP001"].stands] == ["A-12", "B-07"]
    assert x["EXP001"].source == ExhibitorSource.PLANILHA
    assert x["EXP002"].source == ExhibitorSource.PLANILHA
    assert "SEM CÓDIGO" in x
    # Sem exclusão automática: quem não estava na planilha continua.
    assert x["EXP050"].name == "FORA DA PLANILHA"
    assert [s.code for s in x["EXP050"].stands] == ["C-01"]

    item = importacao(db)
    assert item.status == ImportStatus.APLICADA
    assert item.summary == {"novos": 2, "atualizados": 1,
                            "sem_alteracao": 0, "mantidos": 1}
    pagina = logged.get(resposta.headers["location"])
    assert "Importação concluída: 2 novo(s), 1 atualizado(s)" in pagina.text


def test_xlsx_ponta_a_ponta(logged, db, cenario):
    enviar(logged, cenario, xlsx_bytes([
        ["Código", "Nome do expositor", "Categoria", "Estandes"],
        ["EXP003", "XLSX LTDA", "Flores", "C-01"],
    ]), filename="expositores.xlsx")
    item = importacao(db)
    assert item.file_format == "xlsx"
    assert confirmar(logged, cenario, item).status_code == 303
    assert [s.code for s in por_codigo(db)["EXP003"].stands] == ["C-01"]


def test_linha_igual_fica_sem_alteracao(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "EXP001;BONATTO;Decoração;A-12"))
    item = importacao(db)
    pagina = previa(logged, cenario, item)
    assert "1 sem alteração" in pagina.text
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "Nada a importar" in resposta.text


def test_colunas_nao_mapeadas_mantem_valores_na_atualizacao(logged, db, cenario):
    enviar(logged, cenario, csv_bytes("Código;Nome", "EXP001;BONATTO 2"))
    item = importacao(db)
    mapa = {"col_external_code": "0", "col_name": "1",
            "col_category": "", "col_stand_codes": ""}
    assert confirmar(logged, cenario, item, mapa).status_code == 303
    x = por_codigo(db)["EXP001"]
    assert (x.name, x.category) == ("BONATTO 2", "Decoração")
    assert [s.code for s in x.stands] == ["A-12"]


# ------------------------------------------------------------- erros


def test_erros_bloqueiam_tudo_e_geram_relatorio(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(
        CABECALHO,
        "EXP010;OK;;A-12",  # válida, mas não pode entrar sozinha
        "EXP011;DUPLA 1;;",
        "EXP011;DUPLA 2;;",
        "EXP012;ESTANDE ERRADO;;Z-99",
        "EXP013;;;",  # sem nome
        "=CMD;FORMULA;;",  # código inválido e injeção de fórmula
    ))
    item = importacao(db)
    pagina = previa(logged, cenario, item)
    assert "5 com erro" in pagina.text
    assert "aparece mais de uma vez" in pagina.text
    assert "Z-99" in pagina.text
    assert "Informe o nome" in pagina.text

    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "nada foi gravado" in resposta.text
    assert set(por_codigo(db)) == {"EXP001", "EXP050"}, "nenhuma linha gravada"
    assert importacao(db).status == ImportStatus.PENDENTE

    relatorio = logged.get(
        f"{base(cenario)}/expositores/importacoes/{item.id}/erros.csv", params=MAPA
    )
    assert relatorio.status_code == 200
    assert "attachment" in relatorio.headers["content-disposition"]
    texto = relatorio.content.decode("utf-8-sig")
    linhas = texto.strip().splitlines()
    assert linhas[0] == "linha;codigo;nome;erro"
    assert any(l.startswith("3;EXP011;DUPLA 1;") for l in linhas)
    assert any(l.startswith("5;EXP012;") and "Z-99" in l for l in linhas)
    assert "'=CMD" in texto, "fórmula neutralizada no relatório"
    assert not any(l.split(";")[1].startswith("=") for l in linhas[1:])


def test_falha_no_meio_da_gravacao_nao_deixa_alteracao_parcial(
    logged, db, cenario, monkeypatch
):
    enviar(logged, cenario, csv_bytes(
        CABECALHO,
        "EXP020;NOVO 1;;A-12",
        "EXP001;BONATTO ALTERADO;;A-12",
        "EXP021;NOVO 2;;B-07",
    ))
    item = importacao(db)
    original = imp.update_exhibitor

    def falha(*args, **kwargs):
        original(*args, **kwargs)
        raise RevisionDataError("falha simulada")

    monkeypatch.setattr(imp, "update_exhibitor", falha)
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "Nenhuma alteração foi gravada" in resposta.text
    x = por_codigo(db)
    assert set(x) == {"EXP001", "EXP050"}, "o NOVO 1 (antes da falha) foi desfeito"
    assert x["EXP001"].name == "BONATTO"
    assert importacao(db).status == ImportStatus.PENDENTE


def test_mapeamento_invalido(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "EXP001;A;;"))
    item = importacao(db)
    sem_nome = {**MAPA, "col_name": ""}
    assert "Escolha a coluna com o nome" in previa(logged, cenario, item, sem_nome).text
    repetida = {**MAPA, "col_category": "1"}
    assert "dois campos" in previa(logged, cenario, item, repetida).text
    assert confirmar(logged, cenario, item, sem_nome).status_code == 400


# ------------------------------------------------------------- regras


def test_somente_revisoes_editaveis(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "EXP030;NOVO;;"))
    item = importacao(db)
    logged.post(
        f"/admin/edicoes/{cenario.id}/status",
        data={"csrf": csrf_of(logged), "target": "arquivada"},
    )
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "não está em edição" in resposta.text
    assert "EXP030" not in por_codigo(db)
    resposta = enviar(logged, cenario, csv_bytes(CABECALHO, "EXP031;X;;"))
    assert resposta.status_code == 400


def test_importacao_aplicada_nao_e_reaplicada(logged, db, cenario):
    enviar(logged, cenario, csv_bytes(CABECALHO, "EXP040;NOVO;;"))
    item = importacao(db)
    assert confirmar(logged, cenario, item).status_code == 303
    resposta = confirmar(logged, cenario, item)
    assert resposta.status_code == 400
    assert "já foi aplicada" in resposta.text


def test_isolamento_entre_edicoes(logged, db, cenario):
    criar_edicao(logged, "outra-2026", "Outra feira")
    outra = edicao(db, "outra-2026")
    estandes(logged, outra, "A-12")
    enviar(logged, cenario, csv_bytes(CABECALHO, "EXP060;DA ABCASA;;"))
    item_a = importacao(db)
    # A importação de A não é acessível pelo endereço de B.
    assert previa(logged, outra, item_a).status_code == 404
    assert confirmar(logged, outra, item_a).status_code == 404

    # Em B, o código EXP001 (que existe em A) vira cadastro novo de B.
    enviar(logged, outra, csv_bytes(CABECALHO, "EXP001;BONATTO EM B;;A-12"))
    item_b = importacao(db)
    assert confirmar(logged, outra, item_b).status_code == 303
    assert por_codigo(db, "outra-2026")["EXP001"].name == "BONATTO EM B"
    assert por_codigo(db)["EXP001"].name == "BONATTO", "A não foi tocada"
    assert por_codigo(db, "outra-2026")["EXP001"].stands[0].revision_id == (
        edicao(db, "outra-2026").revisions[-1].id
    )


def test_envio_e_confirmacao_exigem_csrf(logged, db, cenario):
    resposta = logged.post(
        f"{base(cenario)}/expositores/importar",
        data={"csrf": "x"},
        files={"arquivo": ("a.csv", csv_bytes(CABECALHO), "text/csv")},
    )
    assert resposta.status_code == 403
    enviar(logged, cenario, csv_bytes(CABECALHO, "EXP070;X;;"))
    item = importacao(db)
    resposta = logged.post(
        f"{base(cenario)}/expositores/importacoes/{item.id}/confirmar",
        data={"csrf": "x", **MAPA},
    )
    assert resposta.status_code == 403
    assert "EXP070" not in por_codigo(db)


# ------------------------------------------------------------- publicação


def test_expositor_sem_estande_e_pendencia_de_publicacao(logged, db, cenario):
    expositor(logged, cenario, "SOLTO")
    pagina = logged.get(f"/admin/edicoes/{cenario.id}")
    assert "1 expositor(es) sem estande vinculado." in pagina.text
