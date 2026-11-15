"""Painel Administrativo modernizado: identificação das revisões, menu de
quatro áreas, seletor de edição, abas da edição e dos expositores,
moderação e indicadores. As regras são as mesmas das etapas anteriores;
aqui se confere a organização das telas e que nada ficou inacessível."""

from __future__ import annotations

import re

from sqlalchemy import select

from app.models import EditionRevision

from .conftest import csrf_of
from .test_publication import edicao, storage  # noqa: F401 (fixtures)


def _rev(db, edition, version) -> EditionRevision:
    db.expire_all()
    return db.scalar(select(EditionRevision).where(
        EditionRevision.edition_id == edition.id,
        EditionRevision.package_version == version))


def _criar_revisao_2(logged, edicao):  # noqa: F811
    r = logged.post(f"/admin/edicoes/{edicao.id}/revisoes",
                    data={"csrf": csrf_of(logged)}, follow_redirects=False)
    assert r.status_code == 303


# ===================================================== 1. revisões


def test_revisao_publicada_e_em_preparacao_nao_se_misturam(logged, db, edicao):  # noqa: F811
    pagina = logged.get(f"/admin/edicoes/{edicao.id}").text
    assert "No ar: revisão 1" in pagina and "Em preparação: revisão" not in pagina
    _criar_revisao_2(logged, edicao)
    rev2 = _rev(db, edicao, 2)
    pagina = logged.get(f"/admin/edicoes/{edicao.id}").text
    assert "No ar: revisão 1" in pagina
    assert "Em preparação: revisão 2" in pagina
    # O erro antigo: a situação da edição com o número do rascunho.
    assert not re.search(r"Publicada\s*·\s*revisão 2", pagina)
    # Também nas páginas da revisão em preparação.
    ferramenta = logged.get(f"/admin/edicoes/{edicao.id}/revisoes/{rev2.id}/plantas").text
    assert "No ar: revisão 1" in ferramenta and "Em preparação: revisão 2" in ferramenta
