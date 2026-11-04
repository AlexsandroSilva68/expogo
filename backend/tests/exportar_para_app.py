"""Exporta pela retaguarda as revisões 1 e 2 da ABCasa 2026 para uma pasta
(ADR-F53-001, Fase 6). Usado pelos testes do backend e pelo teste de
compatibilidade do app (`test/data/package/backend_export_compat_test.dart`),
que prepara e ativa o resultado com o `PackageStore`.

- revisão 1: o pacote embutido no APK registrado como origem e exportado
  sem alterações;
- revisão 2: duplicata da 1 com o expositor EXP001 renomeado no painel.

Banco SQLite em memória e armazenamento numa subpasta da saída: nada fora
da pasta indicada é tocado.

    python -m tests.exportar_para_app <pasta nova>
"""

from __future__ import annotations

import sys
from datetime import date
from pathlib import Path

from sqlalchemy.orm import Session

from app.db import make_engine, make_session_factory
from app.editions import create_edition
from app.exhibitors import ExhibitorInput, add_exhibitor
from app.models import Base, EditionRevision
from app.package_export import (
    APP_ROOT,
    MANIFEST,
    _manifest_of,
    export_package,
    register_package_source,
    write_package,
)
from app.revision_data import add_stand, copy_revision_data
from app.storage import PlanStorage

#: O nome novo do EXP001 na revisão 2.
NOVO_NOME = "3UD PLASTIC INDÚSTRIA"


def embedded_package() -> dict[str, bytes]:
    """O pacote embutido no APK (revisão 1), pelos caminhos publicados."""
    files = {MANIFEST: (APP_ROOT / MANIFEST).read_bytes()}
    manifest = _manifest_of(files)
    for item in manifest["arquivos"]:
        files[item["caminho"]] = (APP_ROOT / item["caminho"]).read_bytes()
    plan = manifest["planta"]["arquivo"]
    files[plan] = (APP_ROOT / plan).read_bytes()
    return files


def next_revision(session: Session, revision: EditionRevision) -> EditionRevision:
    """Revisão seguinte da mesma edição, com os dados copiados da anterior
    (a criação de revisões no painel é da fase de publicação)."""
    target = EditionRevision(
        edition_id=revision.edition_id,
        package_version=revision.package_version + 1,
        source_revision_id=revision.id,
    )
    session.add(target)
    session.flush()
    copy_revision_data(session, revision, target)
    session.refresh(target)
    return target


def export_revisions(out: Path) -> None:
    engine = make_engine("sqlite:///:memory:")
    Base.metadata.create_all(engine)
    storage = PlanStorage(out / "armazenamento")
    session = make_session_factory(engine)()
    try:
        edition = create_edition(
            session, slug="abcasa-2026", name="ABCasa 2026", created_by=None
        )
        rev1 = edition.revisions[0]
        register_package_source(
            session, storage, rev1, embedded_package(), created_by=None
        )
        write_package(
            storage, export_package(session, storage, rev1, created_by=None),
            out / "rev1",
        )
        rev2 = next_revision(session, rev1)
        add_stand(session, rev2, code="A-1", label=None, plan_id=None)
        add_exhibitor(
            session, rev2,
            ExhibitorInput(name=NOVO_NOME, external_code="EXP001", stand_codes=("A-1",)),
        )
        write_package(
            storage,
            export_package(
                session, storage, rev2, created_by=None, published_on=date(2026, 11, 4)
            ),
            out / "rev2",
        )
        session.commit()
    finally:
        session.close()
        engine.dispose()


if __name__ == "__main__":
    export_revisions(Path(sys.argv[1]))
