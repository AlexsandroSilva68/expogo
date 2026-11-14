"""Consulta pública do pacote publicado (ADR-F53-001, Fase 7).

Somente leitura e sem autenticação: expõe **só** os arquivos certificados
que o aplicativo usa, com os bytes e hashes da publicação.

- ``GET /api/v1/edicoes``: catálogo das edições publicadas e a edição
  padrão do aplicativo (Painel Administrativo);
- ``GET /api/v1/edicoes/{editionId}/publicada``: a revisão oficialmente
  publicada da edição (versão, hash do pacote, data) e o inventário;
- ``GET /api/v1/edicoes/{editionId}/publicada/manifest.json``: o manifesto
  certificado da revisão publicada;
- ``GET /api/v1/pacotes/{packageHash}/{caminho}``: um arquivo do pacote,
  endereçado pelo hash (imutável). Vale para pacotes que foram publicados
  (o atual ou um substituído, para um download em andamento terminar).

Revisões em preparação, pacotes só exportados, edições arquivadas, dados
administrativos e caminhos internos nunca aparecem: tudo o que não é um
pacote publicado responde 404, sem dizer por quê. A sincronização pelo app
não existe nesta fase.
"""

from typing import Annotated

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse, Response
from sqlalchemy import select
from sqlalchemy.orm import Session

from .access_errors import AccessError
from .api_common import API_PREFIX
from .models import Edition, EditionRevision, EditionStatus, PackageExport, RevisionStatus
from .package_export import MANIFEST, PackageError, load_files
from .web import get_db

router = APIRouter(prefix=API_PREFIX)
Db = Annotated[Session, Depends(get_db, scope="function")]

_TYPES = {".csv": "text/csv; charset=utf-8", ".json": "application/json",
          ".png": "image/png"}


def _not_found() -> AccessError:
    return AccessError(404, "not_found", "Pacote publicado não encontrado.")


def _published(db: Session, slug: str) -> tuple[EditionRevision, PackageExport]:
    row = db.execute(
        select(EditionRevision, PackageExport)
        .join(Edition, Edition.id == EditionRevision.edition_id)
        .join(PackageExport, PackageExport.revision_id == EditionRevision.id)
        .where(
            Edition.slug == slug,
            Edition.status != EditionStatus.ARQUIVADA,
            EditionRevision.status == RevisionStatus.PUBLICADA,
            PackageExport.published_at.is_not(None),
        )
    ).first()
    if row is None:
        raise _not_found()
    return row[0], row[1]


def _file(request: Request, export: PackageExport, path: str, *, immutable: bool) -> Response:
    info = export.files.get(path)
    if info is None:
        raise _not_found()
    try:
        data = load_files(request.app.state.plan_storage, {path: info})[path]
    except PackageError:
        raise _not_found() from None
    suffix = path[path.rfind("."):]
    return Response(
        data,
        media_type=_TYPES.get(suffix, "application/octet-stream"),
        headers={
            "ETag": f'"{info["sha256"]}"',
            "Cache-Control": "public, max-age=31536000, immutable"
            if immutable else "no-cache",
        },
    )


@router.get("/edicoes")
def catalog(db: Db) -> JSONResponse:
    """Catálogo das edições disponíveis para o aplicativo (Painel
    Administrativo): só edições não arquivadas com revisão **publicada** e
    pacote publicado. `padrao` é a edição que o app abre por padrão (pode
    ser `null`, se o administrador ainda não escolheu).

    Para cada edição: a revisão ativa (`packageVersion`), o `packageHash`
    (SHA-256 do manifesto certificado, a identidade do pacote) e os
    endereços do manifesto e do inventário. O app compara `packageHash` e
    `packageVersion` com os da revisão ativa local para saber se há
    atualização; os arquivos são baixados por hash (imutáveis)."""
    from .edition_admin import catalog_rows

    rows = catalog_rows(db)
    default = next((e.slug for e, _, _ in rows if e.is_default), None)
    return JSONResponse(
        {
            "padrao": default,
            "edicoes": [
                {
                    "editionId": e.slug,
                    "nome": e.name,
                    "padrao": e.is_default,
                    "packageVersion": p.package_version,
                    "packageHash": p.package_hash,
                    "publicadaEm": p.published_at.isoformat(),
                    "manifesto": f"{API_PREFIX}/pacotes/{p.package_hash}/{MANIFEST}",
                    "publicada": f"{API_PREFIX}/edicoes/{e.slug}/publicada",
                }
                for e, _, p in rows
            ],
        },
        headers={"Cache-Control": "no-cache"},
    )


@router.get("/edicoes/{slug}/publicada")
def published_revision(slug: str, db: Db) -> JSONResponse:
    revision, export = _published(db, slug)
    return JSONResponse(
        {
            "editionId": slug,
            "packageVersion": export.package_version,
            "packageHash": export.package_hash,
            "publicadaEm": export.published_at.isoformat(),
            "manifesto": f"{API_PREFIX}/pacotes/{export.package_hash}/{MANIFEST}",
            "arquivos": [
                {"caminho": p, "bytes": i["bytes"], "sha256": i["sha256"],
                 "url": f"{API_PREFIX}/pacotes/{export.package_hash}/{p}"}
                for p, i in sorted(export.files.items())
            ],
        },
        headers={"Cache-Control": "no-cache"},
    )


@router.get("/edicoes/{slug}/publicada/manifest.json")
def published_manifest(slug: str, request: Request, db: Db) -> Response:
    _, export = _published(db, slug)
    return _file(request, export, MANIFEST, immutable=False)


@router.get("/pacotes/{package_hash}/{path:path}")
def package_file(package_hash: str, path: str, request: Request, db: Db) -> Response:
    export = db.execute(
        select(PackageExport)
        .join(EditionRevision, EditionRevision.id == PackageExport.revision_id)
        .join(Edition, Edition.id == EditionRevision.edition_id)
        .where(
            PackageExport.package_hash == package_hash,
            PackageExport.published_at.is_not(None),
            EditionRevision.status.in_(
                (RevisionStatus.PUBLICADA, RevisionStatus.SUBSTITUIDA)
            ),
            Edition.status != EditionStatus.ARQUIVADA,
        )
    ).scalars().first()
    if export is None:
        raise _not_found()
    return _file(request, export, path, immutable=True)
