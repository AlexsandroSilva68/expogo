"""Rotas de plantas e estandes de uma revisão.

Toda rota leva a edição **e** a revisão no endereço e confere que uma
pertence à outra (e que a planta ou o estande pertence à revisão): um
identificador de outra edição dá 404, nunca acesso cruzado.
"""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, Response
from sqlalchemy.orm import Session

from . import editions as svc
from . import revision_data as data
from .exhibitors import (
    ExhibitorInput,
    add_exhibitor,
    parse_stand_codes,
    remove_exhibitor,
    search_exhibitors,
    update_exhibitor,
)
from .models import EditionRevision, Exhibitor, FloorPlan, Stand
from .storage import MAX_PLAN_BYTES, ImageError
from .web import Admin, CsrfField, Db, _check_csrf, _redirect, _render

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")


def _revision_or_404(db: Session, edition_id: int, revision_id: int) -> EditionRevision:
    revision = db.get(EditionRevision, revision_id)
    if revision is None or revision.edition_id != edition_id:
        raise HTTPException(status_code=404, detail="Revisão não encontrada.")
    return revision


def _plan_or_404(db: Session, revision: EditionRevision, plan_id: int) -> FloorPlan:
    plan = db.get(FloorPlan, plan_id)
    if plan is None or plan.revision_id != revision.id:
        raise HTTPException(status_code=404, detail="Planta não encontrada.")
    return plan


def _stand_or_404(db: Session, revision: EditionRevision, stand_id: int) -> Stand:
    stand = db.get(Stand, stand_id)
    if stand is None or stand.revision_id != revision.id:
        raise HTTPException(status_code=404, detail="Estande não encontrado.")
    return stand


def _base(revision: EditionRevision) -> str:
    return f"/admin/edicoes/{revision.edition_id}/revisoes/{revision.id}"


def _optional_int(value: str) -> int | None:
    value = (value or "").strip()
    if not value:
        return None
    try:
        return int(value)
    except ValueError:
        raise data.RevisionDataError("Planta inválida.") from None


# ---------------------------------------------------------------- plantas


def _plans_page(
    request: Request,
    revision: EditionRevision,
    admin,
    *,
    error: str | None = None,
    name: str = "",
    status_code: int = 200,
) -> HTMLResponse:
    return _render(
        request,
        "revision_plans.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "editable": data.is_editable(revision),
            "error": error,
            "name": name,
            "max_mb": MAX_PLAN_BYTES // (1024 * 1024),
        },
        status_code=status_code,
        admin=admin,
    )


@router.get("/plantas", response_class=HTMLResponse)
def plans(
    request: Request, edition_id: int, revision_id: int, db: Db, admin: Admin
) -> Response:
    return _plans_page(request, _revision_or_404(db, edition_id, revision_id), admin)


@router.post("/plantas", response_class=HTMLResponse)
async def upload_plan(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    arquivo: Annotated[UploadFile, File()],
    name: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    # Lê no máximo 1 byte além do limite: um arquivo maior é recusado sem
    # carregar tudo na memória.
    content = await arquivo.read(MAX_PLAN_BYTES + 1)
    try:
        data.add_floor_plan(
            db,
            request.app.state.plan_storage,
            revision,
            name=name,
            data=content,
            filename=arquivo.filename,
        )
    except (data.RevisionDataError, ImageError) as e:
        return _plans_page(
            request, revision, admin, error=str(e), name=name, status_code=400
        )
    return _redirect(f"{_base(revision)}/plantas", "Planta adicionada.", request)


@router.get("/plantas/{plan_id}/imagem")
def plan_image(
    edition_id: int, revision_id: int, plan_id: int, request: Request, db: Db,
    admin: Admin,
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    path = request.app.state.plan_storage.path_for(plan.file_sha256)
    if not path.exists():
        raise HTTPException(status_code=404, detail="Arquivo da planta ausente.")
    return FileResponse(path, media_type=plan.content_type)


@router.post("/plantas/{plan_id}/nome", response_class=HTMLResponse)
def rename_plan(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    name: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    try:
        data.rename_floor_plan(db, revision, plan, name)
    except data.RevisionDataError as e:
        return _redirect(f"{_base(revision)}/plantas", str(e), request)
    return _redirect(f"{_base(revision)}/plantas", "Planta renomeada.", request)


@router.post("/plantas/{plan_id}/remover", response_class=HTMLResponse)
def remove_plan(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    try:
        data.remove_floor_plan(db, revision, plan)
    except data.RevisionDataError as e:
        return _redirect(f"{_base(revision)}/plantas", str(e), request)
    return _redirect(f"{_base(revision)}/plantas", "Planta removida.", request)


# ---------------------------------------------------------------- estandes


def _stands_page(
    request: Request,
    revision: EditionRevision,
    admin,
    *,
    error: str | None = None,
    form: dict | None = None,
    status_code: int = 200,
) -> HTMLResponse:
    # Vínculos estande ↔ expositor numa consulta agrupada (antes o menu
    # lateral fazia essa carga; sem ela, a lista buscaria um por um).
    svc.load_stand_links(revision)
    return _render(
        request,
        "revision_stands.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "editable": data.is_editable(revision),
            "error": error,
            "form": form or {},
        },
        status_code=status_code,
        admin=admin,
    )


@router.get("/estandes", response_class=HTMLResponse)
def stands(
    request: Request, edition_id: int, revision_id: int, db: Db, admin: Admin
) -> Response:
    return _stands_page(request, _revision_or_404(db, edition_id, revision_id), admin)


@router.post("/estandes", response_class=HTMLResponse)
def create_stand(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    code: Annotated[str, Form()] = "",
    label: Annotated[str, Form()] = "",
    plan_id: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    form = {"code": code, "label": label, "plan_id": plan_id}
    try:
        data.add_stand(
            db, revision, code=code, label=label, plan_id=_optional_int(plan_id)
        )
    except data.RevisionDataError as e:
        return _stands_page(
            request, revision, admin, error=str(e), form=form, status_code=400
        )
    return _redirect(f"{_base(revision)}/estandes", "Estande cadastrado.", request)


@router.get("/estandes/{stand_id:int}", response_class=HTMLResponse)
def stand_page(
    request: Request,
    edition_id: int,
    revision_id: int,
    stand_id: int,
    db: Db,
    admin: Admin,
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    stand = _stand_or_404(db, revision, stand_id)
    return _render(
        request,
        "stand_edit.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "stand": stand,
            "editable": data.is_editable(revision),
        },
        admin=admin,
    )


@router.post("/estandes/{stand_id:int}", response_class=HTMLResponse)
def update_stand(
    request: Request,
    edition_id: int,
    revision_id: int,
    stand_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    code: Annotated[str, Form()] = "",
    label: Annotated[str, Form()] = "",
    plan_id: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    stand = _stand_or_404(db, revision, stand_id)
    try:
        data.update_stand(
            db, revision, stand, code=code, label=label,
            plan_id=_optional_int(plan_id),
        )
    except data.RevisionDataError as e:
        return _redirect(f"{_base(revision)}/estandes/{stand.id}", str(e), request)
    return _redirect(f"{_base(revision)}/estandes", "Estande atualizado.", request)


@router.post("/estandes/{stand_id:int}/remover", response_class=HTMLResponse)
def remove_stand(
    request: Request,
    edition_id: int,
    revision_id: int,
    stand_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    stand = _stand_or_404(db, revision, stand_id)
    try:
        data.remove_stand(db, revision, stand)
    except data.RevisionDataError as e:
        return _redirect(f"{_base(revision)}/estandes", str(e), request)
    return _redirect(f"{_base(revision)}/estandes", "Estande removido.", request)


# ---------------------------------------------------------------- expositores


def _exhibitor_or_404(
    db: Session, revision: EditionRevision, exhibitor_id: int
) -> Exhibitor:
    exhibitor = db.get(Exhibitor, exhibitor_id)
    if exhibitor is None or exhibitor.revision_id != revision.id:
        raise HTTPException(status_code=404, detail="Expositor não encontrado.")
    return exhibitor


def _exhibitor_input(
    name: str, category: str, external_code: str, stand_codes: str
) -> ExhibitorInput:
    return ExhibitorInput(
        name=name,
        category=category,
        external_code=external_code,
        stand_codes=parse_stand_codes(stand_codes),
    )


def _exhibitors_page(
    request: Request,
    revision: EditionRevision,
    admin,
    *,
    query: str = "",
    error: str | None = None,
    form: dict | None = None,
    status_code: int = 200,
) -> HTMLResponse:
    # Vínculos expositor ↔ estande numa consulta agrupada (antes o menu
    # lateral fazia essa carga; sem ela, a lista buscaria um por um).
    svc.load_stand_links(revision)
    return _render(
        request,
        "revision_exhibitors.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "editable": data.is_editable(revision),
            "query": query,
            "results": search_exhibitors(revision, query),
            "error": error,
            "form": form or {},
        },
        status_code=status_code,
        admin=admin,
    )


@router.get("/expositores", response_class=HTMLResponse)
def exhibitors(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    q: str = "",
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    return _exhibitors_page(request, revision, admin, query=q)


@router.post("/expositores", response_class=HTMLResponse)
def create_exhibitor(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    name: Annotated[str, Form()] = "",
    category: Annotated[str, Form()] = "",
    external_code: Annotated[str, Form()] = "",
    stand_codes: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    form = {
        "name": name,
        "category": category,
        "external_code": external_code,
        "stand_codes": stand_codes,
    }
    try:
        add_exhibitor(
            db,
            revision,
            _exhibitor_input(name, category, external_code, stand_codes),
        )
    except data.RevisionDataError as e:
        return _exhibitors_page(
            request, revision, admin, error=str(e), form=form, status_code=400
        )
    return _redirect(
        f"{_base(revision)}/expositores", "Expositor cadastrado.", request
    )


@router.get("/expositores/{exhibitor_id:int}", response_class=HTMLResponse)
def exhibitor_page(
    request: Request,
    edition_id: int,
    revision_id: int,
    exhibitor_id: int,
    db: Db,
    admin: Admin,
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    exhibitor = _exhibitor_or_404(db, revision, exhibitor_id)
    return _render(
        request,
        "exhibitor_edit.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "exhibitor": exhibitor,
            "editable": data.is_editable(revision),
        },
        admin=admin,
    )


@router.post("/expositores/{exhibitor_id:int}", response_class=HTMLResponse)
def update_exhibitor_route(
    request: Request,
    edition_id: int,
    revision_id: int,
    exhibitor_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    name: Annotated[str, Form()] = "",
    category: Annotated[str, Form()] = "",
    external_code: Annotated[str, Form()] = "",
    stand_codes: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    exhibitor = _exhibitor_or_404(db, revision, exhibitor_id)
    try:
        update_exhibitor(
            db,
            revision,
            exhibitor,
            _exhibitor_input(name, category, external_code, stand_codes),
        )
    except data.RevisionDataError as e:
        return _redirect(
            f"{_base(revision)}/expositores/{exhibitor.id}", str(e), request
        )
    return _redirect(
        f"{_base(revision)}/expositores", "Expositor atualizado.", request
    )


@router.post("/expositores/{exhibitor_id:int}/remover", response_class=HTMLResponse)
def remove_exhibitor_route(
    request: Request,
    edition_id: int,
    revision_id: int,
    exhibitor_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    exhibitor = _exhibitor_or_404(db, revision, exhibitor_id)
    try:
        remove_exhibitor(db, revision, exhibitor)
    except data.RevisionDataError as e:
        return _redirect(f"{_base(revision)}/expositores", str(e), request)
    return _redirect(
        f"{_base(revision)}/expositores", "Expositor removido.", request
    )
