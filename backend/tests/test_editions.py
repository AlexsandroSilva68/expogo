"""Gestão de edições: criação, nome, duplicação e ciclo de vida."""

from __future__ import annotations

import pytest
from sqlalchemy import select

from app import editions as svc
from app.models import Edition, EditionRevision, EditionStatus

from .conftest import csrf_of


def criar(client, slug="abcasa-2026", name="ABCasa Fair 2026"):
    return client.post(
        "/admin/edicoes",
        data={"csrf": csrf_of(client), "slug": slug, "name": name},
        follow_redirects=False,
    )


def edicao(db, slug) -> Edition:
    db.expire_all()
    return db.scalar(select(Edition).where(Edition.slug == slug))


# ------------------------------------------------------------- criação


def test_criar_edicao_em_rascunho_com_revisao_1(logged, db, admin):
    response = criar(logged)
    assert response.status_code == 303
    e = edicao(db, "abcasa-2026")
    assert e.name == "ABCasa Fair 2026"
    assert e.status == EditionStatus.RASCUNHO
    assert e.created_by_id == admin.id
    assert [r.package_version for r in e.revisions] == [1]
    assert e.revisions[0].source_revision_id is None

    page = logged.get(response.headers["location"])
    assert "Edição criada em rascunho." in page.text
    assert "abcasa-2026" in page.text


@pytest.mark.parametrize(
    "slug", ["", "ABCasa-2026", "abcasa 2026", "abcasa--2026", "-abcasa", "a" * 65]
)
def test_identificador_invalido_e_recusado(logged, db, slug):
    response = criar(logged, slug=slug)
    assert response.status_code == 400
    assert "Identificador inválido" in response.text
    assert db.scalar(select(Edition.id)) is None


def test_identificador_repetido_e_recusado(logged, db):
    criar(logged)
    response = criar(logged, name="Outra")
    assert response.status_code == 400
    assert "Já existe uma edição" in response.text
    assert svc.count_editions(db) == 1


def test_nome_obrigatorio(logged, db):
    response = criar(logged, name="   ")
    assert response.status_code == 400
    assert "Informe o nome" in response.text


def test_html_do_nome_e_escapado(logged, db):
    criar(logged, name="<script>alert(1)</script>")
    page = logged.get("/admin/edicoes")
    assert "<script>alert(1)</script>" not in page.text
    assert "&lt;script&gt;" in page.text


def test_criar_exige_csrf(logged, db):
    response = logged.post(
        "/admin/edicoes", data={"csrf": "x", "slug": "a-1", "name": "A"}
    )
    assert response.status_code == 403
    assert db.scalar(select(Edition.id)) is None


# ------------------------------------------------------------- nome


def test_renomear_muda_so_o_nome(logged, db):
    criar(logged)
    e = edicao(db, "abcasa-2026")
    logged.post(
        f"/admin/edicoes/{e.id}/nome",
        data={"csrf": csrf_of(logged), "name": "ABCasa 2026 (revisada)"},
    )
    e = edicao(db, "abcasa-2026")
    assert e.name == "ABCasa 2026 (revisada)"
    assert e.slug == "abcasa-2026"


def test_identificador_nao_tem_rota_de_alteracao(logged, db):
    criar(logged)
    e = edicao(db, "abcasa-2026")
    response = logged.post(
        f"/admin/edicoes/{e.id}/nome",
        data={"csrf": csrf_of(logged), "name": "X", "slug": "outro-slug"},
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert edicao(db, "abcasa-2026") is not None
    assert edicao(db, "outro-slug") is None


# ------------------------------------------------------------- duplicação


def test_duplicar_cria_edicao_nova_sem_tocar_na_origem(logged, db):
    criar(logged)
    origem = edicao(db, "abcasa-2026")
    revisao_origem = origem.revisions[-1].id
    response = logged.post(
        f"/admin/edicoes/{origem.id}/duplicar",
        data={
            "csrf": csrf_of(logged),
            "slug": "abcasa-2027",
            "name": "ABCasa Fair 2027",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303

    nova = edicao(db, "abcasa-2027")
    assert nova.status == EditionStatus.RASCUNHO
    assert nova.source_edition_id == origem.id
    assert [r.package_version for r in nova.revisions] == [1]
    assert nova.revisions[0].source_revision_id == revisao_origem

    origem = edicao(db, "abcasa-2026")
    assert origem.name == "ABCasa Fair 2026"
    assert [r.package_version for r in origem.revisions] == [1]
    assert db.scalar(
        select(EditionRevision.id).where(
            EditionRevision.edition_id == origem.id
        )
    ) == revisao_origem

    page = logged.get(response.headers["location"])
    assert "Duplicada de" in page.text


def test_duplicar_com_identificador_existente_e_recusado(logged, db):
    criar(logged)
    origem = edicao(db, "abcasa-2026")
    response = logged.post(
        f"/admin/edicoes/{origem.id}/duplicar",
        data={"csrf": csrf_of(logged), "slug": "abcasa-2026", "name": "X"},
    )
    assert response.status_code == 400
    assert svc.count_editions(db) == 1


# ------------------------------------------------------------- estados


def mudar(client, edition_id, target):
    return client.post(
        f"/admin/edicoes/{edition_id}/status",
        data={"csrf": csrf_of(client), "target": target},
        follow_redirects=True,
    )


def test_rascunho_em_teste_e_volta(logged, db):
    criar(logged)
    e = edicao(db, "abcasa-2026")
    mudar(logged, e.id, "em_teste")
    assert edicao(db, "abcasa-2026").status == EditionStatus.EM_TESTE
    mudar(logged, e.id, "rascunho")
    assert edicao(db, "abcasa-2026").status == EditionStatus.RASCUNHO


def test_publicar_fica_bloqueado_sem_dados_validados(logged, db):
    """Fase 7: a edição não é publicada pela troca de estado, só pela
    publicação de uma revisão com pacote certificado (página Pacote)."""
    criar(logged)
    e = edicao(db, "abcasa-2026")
    mudar(logged, e.id, "em_teste")
    page = mudar(logged, e.id, "publicada")
    assert edicao(db, "abcasa-2026").status == EditionStatus.EM_TESTE
    assert "Não é possível passar" in page.text
    assert "ainda não tem pacote exportado e certificado" in page.text


def test_transicao_invalida_e_recusada(logged, db):
    criar(logged)
    e = edicao(db, "abcasa-2026")
    page = mudar(logged, e.id, "publicada")  # rascunho → publicada: não
    assert edicao(db, "abcasa-2026").status == EditionStatus.RASCUNHO
    assert "Não é possível passar" in page.text
    page = mudar(logged, e.id, "inexistente")
    assert "Estado inválido." in page.text


def test_arquivar_e_definitivo_e_nao_apaga(logged, db):
    criar(logged)
    e = edicao(db, "abcasa-2026")
    mudar(logged, e.id, "arquivada")
    assert edicao(db, "abcasa-2026").status == EditionStatus.ARQUIVADA
    page = mudar(logged, e.id, "rascunho")
    assert edicao(db, "abcasa-2026").status == EditionStatus.ARQUIVADA
    assert "Não é possível passar" in page.text
    logged.post(
        f"/admin/edicoes/{e.id}/nome",
        data={"csrf": csrf_of(logged), "name": "Novo"},
    )
    assert edicao(db, "abcasa-2026").name == "ABCasa Fair 2026"


def test_nao_existe_rota_de_exclusao(logged, db):
    criar(logged)
    e = edicao(db, "abcasa-2026")
    assert logged.delete(f"/admin/edicoes/{e.id}").status_code == 405


def test_edicao_inexistente_404(logged):
    assert logged.get("/admin/edicoes/999").status_code == 404


def test_regras_de_transicao_no_servico():
    assert svc.TRANSITIONS[EditionStatus.ARQUIVADA] == set()
    assert EditionStatus.PUBLICADA not in svc.TRANSITIONS[EditionStatus.RASCUNHO]
    assert svc.publication_blockers(Edition()) != []
