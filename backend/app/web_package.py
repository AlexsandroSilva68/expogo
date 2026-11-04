"""Rotas do pacote espacial de uma revisão (ADR-F53-001, Fase 6).

Como as demais rotas da revisão, tudo leva a edição e a revisão no
endereço (revisão de outra edição = 404) e exige o administrador logado; a
exportação é um POST com o token CSRF. A página mostra só identidades e
hashes: nenhum caminho interno nem arquivo temporário. O registro da
origem é feito pela linha de comando (`python -m app.cli package-source`).
"""

from __future__ import annotations

from fastapi import APIRouter, Request
from fastapi.responses import HTMLResponse, Response

from .package_export import PackageError, export_package, exports_of, source_of
from .web import Admin, CsrfField, Db, _check_csrf, _redirect, _render
from .web_revision import _base, _revision_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")


def _page(request, db, revision, admin, *, problems=None, status_code=200):
    return _render(
        request,
        "revision_package.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "source": source_of(db, revision),
            "exports": exports_of(db, revision),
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
