"""Plantas e estandes por revisão: cadastro, isolamento entre edições,
versionamento (só rascunho é editável) e cópia na duplicação."""

from __future__ import annotations

import hashlib
import struct
import zlib

import pytest
from sqlalchemy import select

from app import revision_data as data
from app.models import Edition, FloorPlan, Stand
from app.storage import MAX_PLAN_BYTES, ImageError, inspect_image

from .conftest import csrf_of


def png(width: int, height: int, seed: int = 0) -> bytes:
    """PNG mínimo válido (escala de cinza, 1 bit) com as dimensões dadas."""

    def chunk(kind: bytes, payload: bytes) -> bytes:
        return (
            struct.pack(">I", len(payload))
            + kind
            + payload
            + struct.pack(">I", zlib.crc32(kind + payload) & 0xFFFFFFFF)
        )

    row = b"\x00" + bytes((width + 7) // 8)
    raw = row * height + bytes([seed])  # seed: conteúdos (e hashes) distintos
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 1, 0, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


def jpeg(width: int, height: int) -> bytes:
    """Cabeçalho JPEG com um APP0 e um SOF0 (o suficiente para dimensões)."""
    app0 = b"\xff\xe0" + struct.pack(">H", 16) + b"JFIF\x00" + bytes(9)
    sof0 = (
        b"\xff\xc0"
        + struct.pack(">HBHHB", 11, 8, height, width, 1)
        + b"\x01\x11\x00"
    )
    return b"\xff\xd8" + app0 + sof0 + b"\xff\xd9"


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


def enviar_planta(client, e, name="Pavilhão", content=None, filename="p.png"):
    return client.post(
        f"{base(e)}/plantas",
        data={"csrf": csrf_of(client, f"{base(e)}/plantas"), "name": name},
        files={"arquivo": (filename, content or png(40, 30), "image/png")},
        follow_redirects=False,
    )


def cadastrar_estande(client, e, code="A-12", label="", plan_id=""):
    return client.post(
        f"{base(e)}/estandes",
        data={
            "csrf": csrf_of(client, f"{base(e)}/estandes"),
            "code": code,
            "label": label,
            "plan_id": plan_id,
        },
        follow_redirects=False,
    )


# ------------------------------------------------------------- imagens


def test_dimensoes_lidas_do_png_e_do_jpeg():
    assert inspect_image(png(2918, 3040)).width == 2918
    info = inspect_image(jpeg(800, 600))
    assert (info.content_type, info.width, info.height) == ("image/jpeg", 800, 600)


@pytest.mark.parametrize(
    "conteudo",
    [b"", b"GIF89a....", b"\x89PNG\r\n\x1a\n curto", b"%PDF-1.7"],
)
def test_arquivo_que_nao_e_planta_e_recusado(conteudo):
    with pytest.raises(ImageError):
        inspect_image(conteudo)


def test_planta_grande_demais_e_recusada():
    with pytest.raises(ImageError, match="30 MB"):
        inspect_image(png(10, 10) + bytes(MAX_PLAN_BYTES))


# ------------------------------------------------------------- plantas


def test_enviar_planta_registra_metadados_e_guarda_arquivo(logged, db, app):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    conteudo = png(2918, 3040)
    assert enviar_planta(logged, e, content=conteudo).status_code == 303

    plan = edicao(db, "abcasa-2026").revisions[-1].floor_plans[0]
    assert plan.name == "Pavilhão"
    assert (plan.width, plan.height) == (2918, 3040)
    assert plan.file_sha256 == hashlib.sha256(conteudo).hexdigest()
    assert plan.byte_size == len(conteudo)
    assert plan.content_type == "image/png"
    arquivo = app.state.plan_storage.path_for(plan.file_sha256)
    assert arquivo.read_bytes() == conteudo

    imagem = logged.get(f"{base(e)}/plantas/{plan.id}/imagem")
    assert imagem.status_code == 200
    assert imagem.content == conteudo
    assert imagem.headers["content-type"] == "image/png"


def test_planta_invalida_ou_nome_repetido(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    resposta = enviar_planta(logged, e, content=b"nao e imagem")
    assert resposta.status_code == 400
    assert "PNG ou JPEG" in resposta.text
    enviar_planta(logged, e)
    resposta = enviar_planta(logged, e, content=png(10, 10, seed=1))
    assert resposta.status_code == 400
    assert "Já existe uma planta" in resposta.text
    assert len(edicao(db, "abcasa-2026").revisions[-1].floor_plans) == 1


def test_imagem_exige_login(client, logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    enviar_planta(logged, e)
    plan = edicao(db, "abcasa-2026").revisions[-1].floor_plans[0]
    logged.cookies.clear()
    resposta = client.get(
        f"{base(e)}/plantas/{plan.id}/imagem", follow_redirects=False
    )
    assert resposta.status_code == 303


def test_renomear_e_remover_planta(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    enviar_planta(logged, e)
    plan = edicao(db, "abcasa-2026").revisions[-1].floor_plans[0]
    logged.post(
        f"{base(e)}/plantas/{plan.id}/nome",
        data={"csrf": csrf_of(logged), "name": "Pavilhão Azul"},
    )
    assert edicao(db, "abcasa-2026").revisions[-1].floor_plans[0].name == (
        "Pavilhão Azul"
    )
    logged.post(
        f"{base(e)}/plantas/{plan.id}/remover", data={"csrf": csrf_of(logged)}
    )
    assert edicao(db, "abcasa-2026").revisions[-1].floor_plans == []


def test_planta_com_estandes_nao_pode_ser_removida(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    enviar_planta(logged, e)
    plan = edicao(db, "abcasa-2026").revisions[-1].floor_plans[0]
    cadastrar_estande(logged, e, plan_id=str(plan.id))
    pagina = logged.post(
        f"{base(e)}/plantas/{plan.id}/remover",
        data={"csrf": csrf_of(logged)},
    )
    assert "tem estandes associados" in pagina.text
    assert len(edicao(db, "abcasa-2026").revisions[-1].floor_plans) == 1


# ------------------------------------------------------------- estandes


def test_cadastrar_estande_normaliza_a_identificacao(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    assert cadastrar_estande(logged, e, code="  a-12 ", label="Esquina").status_code == 303
    stand = edicao(db, "abcasa-2026").revisions[-1].stands[0]
    assert stand.code == "A-12"
    assert stand.label == "Esquina"
    assert stand.floor_plan_id is None


@pytest.mark.parametrize("code", ["", "A_12", "-A", "A" * 33, "<b>"])
def test_identificacao_invalida(logged, db, code):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    resposta = cadastrar_estande(logged, e, code=code)
    assert resposta.status_code == 400
    assert "inválida" in resposta.text


def test_identificacao_unica_na_revisao(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    cadastrar_estande(logged, e, code="A-12")
    resposta = cadastrar_estande(logged, e, code="a-12")
    assert resposta.status_code == 400
    assert "já existe nesta revisão" in resposta.text


def test_editar_e_remover_estande(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    enviar_planta(logged, e)
    plan = edicao(db, "abcasa-2026").revisions[-1].floor_plans[0]
    cadastrar_estande(logged, e, code="A-12")
    stand = edicao(db, "abcasa-2026").revisions[-1].stands[0]
    logged.post(
        f"{base(e)}/estandes/{stand.id}",
        data={
            "csrf": csrf_of(logged),
            "code": "B-07",
            "label": "Perto da entrada",
            "plan_id": str(plan.id),
        },
    )
    stand = edicao(db, "abcasa-2026").revisions[-1].stands[0]
    assert (stand.code, stand.label, stand.floor_plan_id) == (
        "B-07",
        "Perto da entrada",
        plan.id,
    )
    logged.post(
        f"{base(e)}/estandes/{stand.id}/remover", data={"csrf": csrf_of(logged)}
    )
    assert edicao(db, "abcasa-2026").revisions[-1].stands == []


# ------------------------------------------------------------- isolamento


def test_dados_de_uma_edicao_nao_aparecem_nem_servem_em_outra(logged, db):
    criar_edicao(logged, "abcasa-2026", "ABCasa 2026")
    criar_edicao(logged, "outra-2026", "Outra feira")
    a = edicao(db, "abcasa-2026")
    b = edicao(db, "outra-2026")
    enviar_planta(logged, a)
    plano_a = edicao(db, "abcasa-2026").revisions[-1].floor_plans[0]
    cadastrar_estande(logged, a, code="A-12")
    estande_a = edicao(db, "abcasa-2026").revisions[-1].stands[0]

    # A mesma identificação pode existir em outra edição.
    assert cadastrar_estande(logged, b, code="A-12").status_code == 303

    # Revisão de A com a edição B no endereço: 404.
    rev_a = a.revisions[-1].id
    assert logged.get(f"/admin/edicoes/{b.id}/revisoes/{rev_a}/plantas").status_code == 404
    # Planta e estande de A pelo endereço de B: 404.
    assert logged.get(f"{base(b)}/plantas/{plano_a.id}/imagem").status_code == 404
    assert logged.get(f"{base(b)}/estandes/{estande_a.id}").status_code == 404
    # Associar um estande de B a uma planta de A: recusado.
    resposta = cadastrar_estande(logged, b, code="B-01", plan_id=str(plano_a.id))
    assert resposta.status_code == 400
    assert "não é desta revisão" in resposta.text

    pagina_b = logged.get(f"{base(b)}/plantas").text
    assert "Nenhuma planta nesta revisão." in pagina_b
    assert "Ver imagem" not in pagina_b


# ------------------------------------------------------------- versionamento


def test_edicao_arquivada_fica_somente_leitura(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    enviar_planta(logged, e)
    cadastrar_estande(logged, e, code="A-12")
    logged.post(
        f"/admin/edicoes/{e.id}/status",
        data={"csrf": csrf_of(logged), "target": "arquivada"},
    )
    pagina = logged.get(f"{base(e)}/estandes")
    assert "Somente leitura" in pagina.text
    assert cadastrar_estande(logged, e, code="C-01").status_code == 400
    assert enviar_planta(logged, e, name="Outra",
                         content=png(5, 5, seed=2)).status_code == 400
    revisao = edicao(db, "abcasa-2026").revisions[-1]
    assert [s.code for s in revisao.stands] == ["A-12"]
    with pytest.raises(data.RevisionDataError):
        data.remove_stand(db, revisao, revisao.stands[0])


def test_duplicar_copia_plantas_e_estandes_sem_tocar_na_origem(logged, db, app):
    criar_edicao(logged)
    origem = edicao(db, "abcasa-2026")
    enviar_planta(logged, origem, name="Pavilhão")
    plano = edicao(db, "abcasa-2026").revisions[-1].floor_plans[0]
    cadastrar_estande(logged, origem, code="A-12", plan_id=str(plano.id))
    cadastrar_estande(logged, origem, code="B-07")

    logged.post(
        f"/admin/edicoes/{origem.id}/duplicar",
        data={"csrf": csrf_of(logged), "slug": "abcasa-2027", "name": "ABCasa 2027",
              "copiar": ["plantas", "estandes", "posicoes", "expositores", "associacoes", "grafo"]},
    )
    copia = edicao(db, "abcasa-2027")
    rev_copia = copia.revisions[-1]
    assert [p.name for p in rev_copia.floor_plans] == ["Pavilhão"]
    nova_planta = rev_copia.floor_plans[0]
    assert nova_planta.id != plano.id, "linha nova, não a mesma"
    assert nova_planta.file_sha256 == plano.file_sha256, "mesmo arquivo"
    estandes = {s.code: s for s in rev_copia.stands}
    assert set(estandes) == {"A-12", "B-07"}
    assert estandes["A-12"].floor_plan_id == nova_planta.id
    assert estandes["B-07"].floor_plan_id is None

    # Alterar a cópia não altera a origem.
    logged.post(
        f"{base(copia)}/estandes/{estandes['A-12'].id}",
        data={"csrf": csrf_of(logged), "code": "A-13", "label": "", "plan_id": ""},
    )
    logged.post(
        f"{base(copia)}/plantas/{nova_planta.id}/nome",
        data={"csrf": csrf_of(logged), "name": "Pavilhão 2027"},
    )
    rev_origem = edicao(db, "abcasa-2026").revisions[-1]
    assert sorted(s.code for s in rev_origem.stands) == ["A-12", "B-07"]
    assert rev_origem.floor_plans[0].name == "Pavilhão"
    assert db.scalar(select(Stand).where(Stand.code == "A-12",
                                         Stand.revision_id == rev_origem.id)
                     ).floor_plan_id == plano.id
    # O arquivo da imagem continua um só no armazenamento.
    assert app.state.plan_storage.path_for(plano.file_sha256).exists()
    assert len(db.scalars(select(FloorPlan)).all()) == 2


def test_edicao_nova_comeca_sem_plantas_e_estandes(logged, db):
    criar_edicao(logged)
    rev = edicao(db, "abcasa-2026").revisions[-1]
    assert rev.floor_plans == [] and rev.stands == []
    # A tabela de revisões fica na aba Histórico da edição.
    pagina = logged.get(f"/admin/edicoes/{edicao(db, 'abcasa-2026').id}/historico")
    assert "Criada vazia" in pagina.text


def test_rotas_de_revisao_exigem_csrf(logged, db):
    criar_edicao(logged)
    e = edicao(db, "abcasa-2026")
    resposta = logged.post(
        f"{base(e)}/estandes", data={"csrf": "x", "code": "A-1"}
    )
    assert resposta.status_code == 403
    assert edicao(db, "abcasa-2026").revisions[-1].stands == []
