"""Publica pela retaguarda as revisões 1 e 2 da ABCasa 2026 e baixa os
pacotes publicados pela consulta pública (ADR-F53-001, Fases 6 e 7). Usado
pelos testes do backend e pelo teste de compatibilidade do app
(`test/data/package/backend_export_compat_test.dart`), que prepara e ativa o
resultado com o `PackageStore`.

- revisão 1: o pacote embutido no APK registrado como origem, exportado sem
  alterações e publicado;
- revisão 2: criada a partir da publicada, com o expositor EXP001 renomeado
  no painel (com estande completo: posição, alinhamento e nó de chegada),
  exportada e publicada; a 1 passa a substituída.

Banco SQLite em memória e armazenamento numa subpasta da saída: nada fora
da pasta indicada é tocado. `rev1/` e `rev2/` são gravadas com os bytes
devolvidos pela API pública.

    python -m tests.exportar_para_app <pasta nova>
"""

from __future__ import annotations

import sys
from datetime import date
from pathlib import Path

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session

from app.alignment import set_point
from app.arrival import set_arrival_node
from app.config import Settings
from app.editions import create_edition
from app.exhibitors import ExhibitorInput, add_exhibitor
from app.graph_copy import graph_of
from app.main import create_app
from app.models import Base, EditionRevision
from app.package_export import (
    APP_ROOT,
    MANIFEST,
    _manifest_of,
    export_package,
    register_package_source,
)
from app.publication import create_revision, publish_revision
from app.revision_data import add_floor_plan, add_stand, set_stand_position
from app.storage import PlanStorage

#: O nome novo do EXP001 na revisão 2.
NOVO_NOME = "3UD PLASTIC INDÚSTRIA"
#: Ponto de aproximação do EXP001 (nó de chegada do estande).
NO_EXP001 = "P|PA0001"


def embedded_package() -> dict[str, bytes]:
    """O pacote embutido no APK (revisão 1), pelos caminhos publicados."""
    files = {MANIFEST: (APP_ROOT / MANIFEST).read_bytes()}
    manifest = _manifest_of(files)
    for item in manifest["arquivos"]:
        files[item["caminho"]] = (APP_ROOT / item["caminho"]).read_bytes()
    plan = manifest["planta"]["arquivo"]
    files[plan] = (APP_ROOT / plan).read_bytes()
    return files


def publish(session: Session, storage: PlanStorage, revision: EditionRevision,
            *, on: date | None = None):
    """Exporta e publica [revision] (o fluxo do painel, pelos serviços)."""
    export = export_package(session, storage, revision, created_by=None, published_on=on)
    return publish_revision(session, storage, revision, export.id, published_by=None)


def next_revision(
    session: Session, storage: PlanStorage, revision: EditionRevision
) -> EditionRevision:
    """Publica [revision] (se ainda em preparação) e cria a seguinte."""
    if revision.status.value == "rascunho":
        publish(session, storage, revision)
    return create_revision(session, revision.edition, created_by=None)


def complete_stand(
    session: Session, storage: PlanStorage, revision: EditionRevision,
    *, code: str, node_id: str, stand: str = "A-1",
) -> None:
    """Expositor [code] num estande completo para a publicação: planta,
    alinhamento válido com o grafo, posição e nó de chegada."""
    data = (APP_ROOT / _manifest_of(embedded_package())["planta"]["arquivo"]).read_bytes()
    plan = add_floor_plan(session, storage, revision, name="Pavilhão", data=data,
                          filename="planta.png")
    nodes = {n[0]: n for n in graph_of(session, revision).nodes}
    for pick in (min, max):
        for axis in (3, 4):
            node = pick(nodes.values(), key=lambda n: n[axis])
            set_point(session, revision, plan, node_id=node[0],
                      x=node[3] / plan.width, y=node[4] / plan.height)
    target = nodes[node_id]
    s = add_stand(session, revision, code=stand, label=None, plan_id=plan.id)
    set_stand_position(session, revision, plan, s,
                       x=target[3] / plan.width, y=target[4] / plan.height)
    set_arrival_node(session, revision, s, node_id)
    return s


def published_app(storage_dir: Path):
    """O painel (FastAPI real, SQLite em memória) com as revisões 1 e 2
    publicadas pelo fluxo da Fase 7 (a 1 substituída pela 2)."""
    app = create_app(Settings(
        database_url="sqlite:///:memory:", secret_key="x" * 40,
        storage_dir=str(storage_dir), cookie_secure=False,
    ))
    Base.metadata.create_all(app.state.engine)
    storage = app.state.plan_storage
    session = app.state.session_factory()
    try:
        edition = create_edition(
            session, slug="abcasa-2026", name="ABCasa 2026", created_by=None
        )
        rev1 = edition.revisions[0]
        register_package_source(
            session, storage, rev1, embedded_package(), created_by=None
        )
        publish(session, storage, rev1)
        rev2 = create_revision(session, edition, created_by=None)
        complete_stand(session, storage, rev2, code="EXP001", node_id=NO_EXP001)
        add_exhibitor(
            session, rev2,
            ExhibitorInput(name=NOVO_NOME, external_code="EXP001", stand_codes=("A-1",)),
        )
        publish(session, storage, rev2, on=date(2026, 11, 4))
        session.commit()
    finally:
        session.close()
    return app


def export_revisions(out: Path) -> None:
    app = published_app(out / "armazenamento")
    with TestClient(app) as client:
        index = client.get("/api/v1/edicoes/abcasa-2026/publicada").json()
        _download(client, index, out / "rev2")
        # A revisão 1, substituída, continua disponível pelo hash dela.
        hash1 = _rev1_hash(app)
        _download(client, {"arquivos": [
            {"caminho": p, "url": f"/api/v1/pacotes/{hash1}/{p}"}
            for p in embedded_package()
        ]}, out / "rev1")
    app.state.engine.dispose()


def _rev1_hash(app) -> str:
    from app.package_export import published_export_of

    session = app.state.session_factory()
    try:
        rev1 = session.query(EditionRevision).filter_by(package_version=1).one()
        return published_export_of(session, rev1).package_hash
    finally:
        session.close()


def _download(client: TestClient, index: dict, root: Path) -> None:
    for item in index["arquivos"]:
        response = client.get(item["url"])
        response.raise_for_status()
        target = root / item["caminho"]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(response.content)


if __name__ == "__main__":
    export_revisions(Path(sys.argv[1]))
