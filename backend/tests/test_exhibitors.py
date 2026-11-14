"""Expositores por revisão: cadastro, edição, pesquisa, remoção, vínculo
com estandes, isolamento entre edições, edição só em rascunho, cópia na
duplicação e preparação para a importação por planilha."""

from __future__ import annotations

import pytest
from sqlalchemy import select

from app import exhibitors as svc
from app import revision_data as data
from app.models import Edition, Exhibitor, ExhibitorSource, Stand

from .conftest import csrf_of


# ------------------------------------------------------------- utilitários


def criar_edicao(client, slug="abcasa-2026", name="ABCasa 2026"):
    client.post(
        "/admin/edicoes",
        data={"csrf": csrf_of(client), "slug": slug, "name": name},
    )


def edicao(db, slug) -> Edition:
    db.expire_all()
    return db.scalar(select(Edition).where(Edition.slug == slug))


def base(e: Edition) -> str:
    return f"/admin/edicoes/{e.id}/revisoes/{e.revisions[-1].id}"


def estandes(client, e, *codes):
    for code in codes:
        client.post(
            f"{base(e)}/estandes",
            data={"csrf": csrf_of(client), "code": code, "label": "", "plan_id": ""},
        )


def cadastrar(client, e, name="BONATTO PRESENTES", category="Decoração",
              external_code="", stand_codes=""):
    return client.post(
        f"{base(e)}/expositores",
        data={
            "csrf": csrf_of(client, f"{base(e)}/expositores"),
            "name": name,
            "category": category,
            "external_code": external_code,
            "stand_codes": stand_codes,
        },
        follow_redirects=False,
    )


def expositores(db, slug) -> list[Exhibitor]:
    return edicao(db, slug).revisions[-1].exhibitors


@pytest.fixture
def com_estandes(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    estandes(logged, e, "A-12", "B-07", "C-01")
    return e


# ------------------------------------------------------------- cadastro


def test_cadastrar_com_varios_estandes(logged, db, com_estandes):
    resposta = cadastrar(
        logged, com_estandes, external_code="exp001", stand_codes=" a-12 , B-07;a-12"
    )
    assert resposta.status_code == 303
    (x,) = expositores(db, "abcasa-2026")
    assert (x.name, x.category, x.external_code) == (
        "BONATTO PRESENTES", "Decoração", "EXP001"
    )
    assert x.source == ExhibitorSource.MANUAL
    assert [s.code for s in x.stands] == ["A-12", "B-07"], "sem repetidos"
    pagina = logged.get(f"{base(com_estandes)}/expositores")
    assert "A-12, B-07" in pagina.text


def test_estande_pode_ter_mais_de_um_expositor(logged, db, com_estandes):
    cadastrar(logged, com_estandes, name="Loja A", stand_codes="A-12")
    cadastrar(logged, com_estandes, name="Loja B", stand_codes="A-12")
    stand = db.scalar(select(Stand).where(Stand.code == "A-12"))
    assert sorted(x.name for x in stand.exhibitors) == ["Loja A", "Loja B"]


def test_expositor_sem_estande_fica_sinalizado(logged, db, com_estandes):
    cadastrar(logged, com_estandes, name="Sem lugar")
    pagina = logged.get(f"{base(com_estandes)}/expositores")
    assert "Sem estande" in pagina.text


def test_estande_inexistente_e_recusado(logged, db, com_estandes):
    resposta = cadastrar(logged, com_estandes, stand_codes="A-12, Z-99")
    assert resposta.status_code == 400
    assert "não encontrado(s) nesta revisão: Z-99" in resposta.text
    assert expositores(db, "abcasa-2026") == []


@pytest.mark.parametrize(
    ("campos", "mensagem"),
    [
        ({"name": "   "}, "Informe o nome"),
        ({"name": "X" * 151}, "no máximo 150"),
        ({"category": "C" * 81}, "no máximo 80"),
        ({"external_code": "EXP 001"}, "Código inválido"),
        ({"external_code": "-EXP"}, "Código inválido"),
    ],
)
def test_validacao(logged, db, com_estandes, campos, mensagem):
    resposta = cadastrar(logged, com_estandes, **campos)
    assert resposta.status_code == 400
    assert mensagem in resposta.text


def test_codigo_unico_na_revisao(logged, db, com_estandes):
    cadastrar(logged, com_estandes, name="A", external_code="EXP001")
    resposta = cadastrar(logged, com_estandes, name="B", external_code="exp001")
    assert resposta.status_code == 400
    assert "já é usado nesta revisão" in resposta.text
    # Sem código, quantos quiser.
    assert cadastrar(logged, com_estandes, name="C").status_code == 303
    assert cadastrar(logged, com_estandes, name="D").status_code == 303


def test_html_escapado(logged, db, com_estandes):
    cadastrar(logged, com_estandes, name="<img src=x onerror=alert(1)>")
    pagina = logged.get(f"{base(com_estandes)}/expositores")
    assert "<img src=x" not in pagina.text
    assert "&lt;img" in pagina.text


# ------------------------------------------------------------- edição e remoção


def test_editar_troca_dados_e_estandes(logged, db, com_estandes):
    cadastrar(logged, com_estandes, stand_codes="A-12")
    (x,) = expositores(db, "abcasa-2026")
    resposta = logged.post(
        f"{base(com_estandes)}/expositores/{x.id}",
        data={
            "csrf": csrf_of(logged),
            "name": "BONATTO",
            "category": "",
            "external_code": "EXP009",
            "stand_codes": "C-01",
        },
        follow_redirects=False,
    )
    assert resposta.status_code == 303
    (x,) = expositores(db, "abcasa-2026")
    assert (x.name, x.category, x.external_code) == ("BONATTO", None, "EXP009")
    assert [s.code for s in x.stands] == ["C-01"]


def test_editar_pode_manter_o_proprio_codigo(logged, db, com_estandes):
    cadastrar(logged, com_estandes, external_code="EXP001")
    (x,) = expositores(db, "abcasa-2026")
    resposta = logged.post(
        f"{base(com_estandes)}/expositores/{x.id}",
        data={"csrf": csrf_of(logged), "name": "Novo nome",
              "category": "", "external_code": "EXP001", "stand_codes": ""},
        follow_redirects=False,
    )
    assert resposta.status_code == 303
    assert expositores(db, "abcasa-2026")[0].name == "Novo nome"


def test_remover_expositor_mantem_os_estandes(logged, db, com_estandes):
    cadastrar(logged, com_estandes, stand_codes="A-12, B-07")
    (x,) = expositores(db, "abcasa-2026")
    logged.post(
        f"{base(com_estandes)}/expositores/{x.id}/remover",
        data={"csrf": csrf_of(logged)},
    )
    assert expositores(db, "abcasa-2026") == []
    rev = edicao(db, "abcasa-2026").revisions[-1]
    assert [s.code for s in rev.stands] == ["A-12", "B-07", "C-01"]


def test_estande_com_expositor_nao_pode_ser_removido(logged, db, com_estandes):
    cadastrar(logged, com_estandes, stand_codes="A-12")
    stand = db.scalar(select(Stand).where(Stand.code == "A-12"))
    pagina = logged.post(
        f"{base(com_estandes)}/estandes/{stand.id}/remover",
        data={"csrf": csrf_of(logged)},
    )
    assert "tem expositores vinculados" in pagina.text
    assert db.scalar(select(Stand).where(Stand.code == "A-12")) is not None


# ------------------------------------------------------------- pesquisa


@pytest.mark.parametrize(
    ("termo", "esperados"),
    [
        ("bonatto", ["BONATTO PRESENTES"]),
        ("DECORACAO", ["BONATTO PRESENTES"]),  # sem acento, maiúsculas
        ("utilidades", ["3UD PLASTIC"]),
        ("exp002", ["3UD PLASTIC"]),
        ("b-07", ["3UD PLASTIC"]),
        ("a-12", ["BONATTO PRESENTES"]),
        ("", ["3UD PLASTIC", "BONATTO PRESENTES"]),
        ("inexistente", []),
    ],
)
def test_pesquisa(logged, db, com_estandes, termo, esperados):
    cadastrar(logged, com_estandes, name="BONATTO PRESENTES",
              category="Decoração", external_code="EXP001", stand_codes="A-12")
    cadastrar(logged, com_estandes, name="3UD PLASTIC",
              category="Utilidades", external_code="EXP002", stand_codes="B-07")
    rev = edicao(db, "abcasa-2026").revisions[-1]
    assert [x.name for x in svc.search_exhibitors(rev, termo)] == esperados
    pagina = logged.get(f"{base(com_estandes)}/expositores", params={"q": termo})
    for nome in esperados:
        assert nome in pagina.text


# ------------------------------------------------------------- isolamento


def test_isolamento_entre_edicoes(logged, db):
    criar_edicao(logged, "abcasa-2026", "ABCasa 2026")
    criar_edicao(logged, "outra-2026", "Outra feira")
    a = edicao(db, "abcasa-2026")
    b = edicao(db, "outra-2026")
    estandes(logged, a, "A-12")
    cadastrar(logged, a, name="Só da A", external_code="EXP001", stand_codes="A-12")
    (xa,) = expositores(db, "abcasa-2026")

    # O estande A-12 de A não existe em B: o vínculo é recusado.
    resposta = cadastrar(logged, b, name="Em B", stand_codes="A-12")
    assert resposta.status_code == 400
    # O mesmo código externo pode existir em outra edição.
    estandes(logged, b, "A-12")
    assert cadastrar(logged, b, name="Em B", external_code="EXP001",
                     stand_codes="A-12").status_code == 303
    (xb,) = expositores(db, "outra-2026")
    assert xb.stands[0].id != xa.stands[0].id

    # Expositor de A pelo endereço de B: 404.
    assert logged.get(f"{base(b)}/expositores/{xa.id}").status_code == 404
    pagina_b = logged.get(f"{base(b)}/expositores").text
    assert "Só da A" not in pagina_b


# ------------------------------------------------------------- versionamento


def test_edicao_arquivada_somente_leitura(logged, db, com_estandes):
    cadastrar(logged, com_estandes, stand_codes="A-12")
    logged.post(
        f"/admin/edicoes/{com_estandes.id}/status",
        data={"csrf": csrf_of(logged), "target": "arquivada"},
    )
    assert cadastrar(logged, com_estandes, name="Novo").status_code == 400
    (x,) = expositores(db, "abcasa-2026")
    pagina = logged.get(f"{base(com_estandes)}/expositores/{x.id}")
    assert "Somente leitura" in pagina.text
    rev = edicao(db, "abcasa-2026").revisions[-1]
    with pytest.raises(data.RevisionDataError):
        svc.remove_exhibitor(db, rev, x)


def test_duplicar_copia_expositores_e_vinculos(logged, db, com_estandes):
    cadastrar(logged, com_estandes, name="BONATTO", external_code="EXP001",
              stand_codes="A-12, B-07")
    cadastrar(logged, com_estandes, name="Sem lugar")
    logged.post(
        f"/admin/edicoes/{com_estandes.id}/duplicar",
        data={"csrf": csrf_of(logged), "slug": "abcasa-2027", "name": "ABCasa 2027",
              "copiar": ["plantas", "estandes", "posicoes", "expositores", "associacoes", "grafo"]},
    )
    rev_copia = edicao(db, "abcasa-2027").revisions[-1]
    rev_origem = edicao(db, "abcasa-2026").revisions[-1]
    copia = {x.name: x for x in rev_copia.exhibitors}
    assert set(copia) == {"BONATTO", "Sem lugar"}
    assert copia["BONATTO"].external_code == "EXP001"
    assert [s.code for s in copia["BONATTO"].stands] == ["A-12", "B-07"]
    # Os vínculos apontam para os estandes **da cópia**.
    assert {s.revision_id for s in copia["BONATTO"].stands} == {rev_copia.id}
    assert copia["Sem lugar"].stands == []

    # Mudar a cópia não muda a origem.
    logged.post(
        f"{base(edicao(db, 'abcasa-2027'))}/expositores/{copia['BONATTO'].id}",
        data={"csrf": csrf_of(logged), "name": "BONATTO 2027", "category": "",
              "external_code": "EXP001", "stand_codes": "C-01"},
    )
    origem = {x.name: x for x in edicao(db, "abcasa-2026").revisions[-1].exhibitors}
    assert set(origem) == {"BONATTO", "Sem lugar"}
    assert [s.code for s in origem["BONATTO"].stands] == ["A-12", "B-07"]
    assert {s.revision_id for s in origem["BONATTO"].stands} == {rev_origem.id}


def test_rotas_exigem_csrf(logged, db, com_estandes):
    resposta = logged.post(
        f"{base(com_estandes)}/expositores", data={"csrf": "x", "name": "A"}
    )
    assert resposta.status_code == 403
    assert expositores(db, "abcasa-2026") == []


# ------------------------------------------------------------- importação (preparo)


def test_entrada_unica_registra_a_origem_planilha(logged, db, com_estandes):
    """A futura importação usa o mesmo caminho validado do formulário."""
    rev = edicao(db, "abcasa-2026").revisions[-1]
    linha = svc.ExhibitorInput(
        name="Importado", category="Flores", external_code="exp777",
        stand_codes=svc.parse_stand_codes("c-01"),
    )
    x = svc.add_exhibitor(db, rev, linha, source=ExhibitorSource.PLANILHA)
    db.commit()
    assert (x.source, x.external_code, [s.code for s in x.stands]) == (
        ExhibitorSource.PLANILHA, "EXP777", ["C-01"]
    )
    with pytest.raises(data.RevisionDataError):
        svc.add_exhibitor(db, rev, linha, source=ExhibitorSource.PLANILHA)


def test_parse_stand_codes():
    assert svc.parse_stand_codes(" a-12, B-07;\nc 3 ,, a-12 ") == (
        "A-12", "B-07", "C 3"
    )
    assert svc.parse_stand_codes("") == ()
