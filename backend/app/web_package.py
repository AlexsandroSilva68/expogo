"""Rotas do pacote espacial de uma revisão (ADR-F53-001, Fases 6 e 7).

Como as demais rotas da revisão, tudo leva a edição e a revisão no
endereço (revisão de outra edição = 404) e exige o administrador logado;
toda alteração é um POST com o token CSRF. A página mostra só identidades e
hashes: nenhum caminho interno nem arquivo temporário. O registro da
origem é feito pela linha de comando (`python -m app.cli package-source`).

Fase 7: criação de revisão (na edição), histórico de ids da revisão e
publicação (ver `app/publication.py`).
"""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse, Response

from . import revision_data as data
from .models import IdChangeKind, RevisionIdChange
from .package_export import (
    PackageError,
    add_id_change,
    export_package,
    exports_of,
    id_changes_of,
    published_export_of,
    remove_id_change,
    source_of,
)
from .publication import (
    PublicationError,
    create_revision,
    publication_problems,
    publish_revision,
)
from .web import Admin, CsrfField, Db, _check_csrf, _edition_or_404, _redirect, _render
from .web_revision import _base, _revision_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")
edition_router = APIRouter(prefix="/admin/edicoes/{edition_id}")


def _page(request, db, revision, admin, *, problems=None, status_code=200):
    editable = data.is_editable(revision)
    return _render(
        request,
        "revision_package.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "editable": editable,
            "source": source_of(db, revision),
            "exports": exports_of(db, revision),
            "published": published_export_of(db, revision),
            "changes": id_changes_of(db, revision),
            "pending": publication_problems(db, revision) if editable else [],
            "problems": problems or [],
        },
        status_code=status_code,
        admin=admin,
    )


@router.get("/pacote", response_class=HTMLResponse)
def package_page(
    request: Request, edition_id: int, revision_id: int, db: Db, admin: Admin
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    return _page(request, db, revision, admin)


@router.post("/pacote/exportar", response_class=HTMLResponse)
def export(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    try:
        exported = export_package(
            db, request.app.state.plan_storage, revision, created_by=admin
        )
    except PackageError as e:
        return _page(
            request, db, revision, admin, problems=e.problems, status_code=422
        )
    return _redirect(
        f"{_base(revision)}/pacote",
        f"Pacote exportado e certificado: revisão {exported.package_version}, "
        f"hash {exported.package_hash[:12]}.",
        request,
    )


@router.post("/pacote/publicar", response_class=HTMLResponse)
def publish(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    export_id: Annotated[int, Form()] = 0,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    try:
        published = publish_revision(
            db, request.app.state.plan_storage, revision, export_id,
            published_by=admin,
        )
        from .edition_admin import audit
        audit(db, admin, "revisao_publicada",
              f"Revisão {revision.package_version} publicada (pacote "
              f"{published.package_hash[:12]}).", revision=revision,
              details={"hash": published.package_hash})
    except PublicationError as e:
        db.rollback()
        return _page(
            request, db, revision, admin, problems=e.problems, status_code=409
        )
    return _redirect(
        f"{_base(revision)}/pacote",
        f"Revisão {revision.package_version} publicada: hash "
        f"{published.package_hash[:12]}.",
        request,
    )


@router.post("/pacote/historico", response_class=HTMLResponse)
def add_change(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    place_id: Annotated[str, Form()] = "",
    kind: Annotated[str, Form()] = "",
    justification: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    try:
        add_id_change(
            db, revision, place_id=place_id, kind=IdChangeKind(kind),
            justification=justification, created_by=admin,
        )
    except ValueError as e:  # PackageError, RevisionDataError ou tipo inválido
        problems = e.problems if isinstance(e, PackageError) else (
            [str(e)] if isinstance(e, data.RevisionDataError) else ["Mudança inválida."]
        )
        return _page(request, db, revision, admin, problems=problems, status_code=400)
    return _redirect(f"{_base(revision)}/pacote", "Mudança de id registrada.", request)


@router.post("/pacote/historico/{change_id:int}/remover", response_class=HTMLResponse)
def remove_change(
    request: Request,
    edition_id: int,
    revision_id: int,
    change_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    change = db.get(RevisionIdChange, change_id)
    if change is None or change.revision_id != revision.id:
        raise HTTPException(status_code=404, detail="Mudança não encontrada.")
    try:
        remove_id_change(db, revision, change)
    except (PackageError, data.RevisionDataError) as e:
        return _page(request, db, revision, admin, problems=[str(e)], status_code=400)
    return _redirect(f"{_base(revision)}/pacote", "Mudança de id removida.", request)


@edition_router.post("/revisoes", response_class=HTMLResponse)
def new_revision(
    request: Request, edition_id: int, db: Db, admin: Admin, csrf: CsrfField
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    try:
        revision = create_revision(db, edition, created_by=admin)
        from .edition_admin import audit
        audit(db, admin, "revisao_criada",
              f"Revisão {revision.package_version} criada a partir da publicada.",
              edition=edition, revision=revision)
    except PublicationError as e:
        db.rollback()
        return _redirect(f"/admin/edicoes/{edition.id}", str(e), request, error=True)
    return _redirect(
        f"{_base(revision)}/diferencas",
        f"Revisão {revision.package_version} criada a partir da publicada. Faça as "
        "alterações; esta página mostra o que mudou em relação à publicada.",
        request,
    )
