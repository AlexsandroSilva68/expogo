"""Posicionamento visual dos estandes na planta.

A página do editor mostra a imagem da planta com zoom e movimentação, os
estandes da revisão (posicionados e sem posição) e grava cada posição em
coordenadas **relativas à imagem** (0 a 1), por requisições JSON com o
token CSRF. Como as demais rotas da revisão, tudo leva a edição e a
revisão no endereço: uma planta ou um estande de outra revisão dá 404.

Nada aqui mexe nos grafos, nos checkpoints ou no aplicativo.
"""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Form, Query, Request
from fastapi.responses import HTMLResponse, JSONResponse, Response

from . import revision_data as data
from .arrival import (
    arrival_options,
    clear_arrival_node,
    confirm_arrival_node,
    set_arrival_node,
)
from .graph_copy import graph_of
from .models import FloorPlan, Stand
from .web import Admin, CsrfField, Db, _check_csrf, _render
from .web_revision import _base, _plan_or_404, _revision_or_404, _stand_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")


def _stand_json(stand: Stand, plan: FloorPlan) -> dict:
    return {
        "id": stand.id,
        "code": stand.code,
        "label": stand.label or "",
        "x": stand.pos_x if stand.floor_plan_id == plan.id else None,
        "y": stand.pos_y if stand.floor_plan_id == plan.id else None,
        # Sem planta: ao ser posicionado, passa a ser desta planta.
        "withoutPlan": stand.floor_plan_id is None,
        "arrivalNodeId": stand.arrival_node_id,
        "arrivalNeedsReview": stand.arrival_needs_review,
        # Destino de rota: com expositores, precisa de nó de chegada.
        "navigable": bool(stand.exhibitors),
    }


@router.get("/plantas/{plan_id:int}/posicionar", response_class=HTMLResponse)
def editor(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    db: Db,
    admin: Admin,
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    base = _base(revision)
    candidates = [
        s for s in revision.stands if s.floor_plan_id in (None, plan.id)
    ]
    elsewhere = len(revision.stands) - len(candidates)
    return _render(
        request,
        "plan_positions.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": base,
            "plan": plan,
            "editable": data.is_editable(revision),
            "elsewhere": elsewhere,
            "editor": {
                "plan": {
                    "id": plan.id,
                    "name": plan.name,
                    "width": plan.width,
                    "height": plan.height,
                    "image": f"{base}/plantas/{plan.id}/imagem",
                },
                "stands": [_stand_json(s, plan) for s in candidates],
                "saveUrl": f"{base}/plantas/{plan.id}/posicoes",
                "arrivalUrl": f"{base}/plantas/{plan.id}/chegada",
                "hasGraph": graph_of(db, revision) is not None,
                "graphUrl": f"{base}/grafo",
                "alignmentUrl": f"{base}/plantas/{plan.id}/alinhamento",
                "editable": data.is_editable(revision),
            },
        },
        admin=admin,
    )


def _error(message: str, status_code: int = 400) -> JSONResponse:
    return JSONResponse({"error": message}, status_code=status_code)


@router.post("/plantas/{plan_id:int}/posicoes")
def save_position(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    stand_id: Annotated[int, Form()],
    x: Annotated[str, Form()] = "",
    y: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    stand = _stand_or_404(db, revision, stand_id)
    try:
        data.set_stand_position(db, revision, plan, stand, x=x, y=y)
    except data.RevisionDataError as e:
        return _error(str(e))
    return JSONResponse(_stand_json(stand, plan))


@router.post("/plantas/{plan_id:int}/posicoes/{stand_id:int}/remover")
def clear_position(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    stand_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    stand = _stand_or_404(db, revision, stand_id)
    if stand.floor_plan_id != plan.id:
        return _error("Este estande não está nesta planta.")
    try:
        data.clear_stand_position(db, revision, stand)
    except data.RevisionDataError as e:
        return _error(str(e))
    return JSONResponse(_stand_json(stand, plan))


# ---------------------------------------------------------------- chegada


@router.get("/plantas/{plan_id:int}/chegada/opcoes")
def arrival_choices(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    db: Db,
    admin: Admin,
    stand_id: Annotated[int, Query()],
    q: Annotated[str, Query(max_length=120)] = "",
) -> Response:
    """Sugestões de nós de chegada (ou busca): só consulta, não grava."""
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    stand = _stand_or_404(db, revision, stand_id)
    try:
        return JSONResponse(arrival_options(db, revision, plan, stand, query=q))
    except data.RevisionDataError as e:
        return _error(str(e))


@router.post("/plantas/{plan_id:int}/chegada")
def choose_arrival(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    stand_id: Annotated[int, Form()],
    node_id: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    stand = _stand_or_404(db, revision, stand_id)
    try:
        set_arrival_node(db, revision, stand, node_id.strip())
    except data.RevisionDataError as e:
        return _error(str(e))
    return JSONResponse(_stand_json(stand, plan))


@router.post("/plantas/{plan_id:int}/chegada/{stand_id:int}/remover")
def remove_arrival(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    stand_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    stand = _stand_or_404(db, revision, stand_id)
    try:
        clear_arrival_node(db, revision, stand)
    except data.RevisionDataError as e:
        return _error(str(e))
    return JSONResponse(_stand_json(stand, plan))


@router.post("/plantas/{plan_id:int}/chegada/{stand_id:int}/confirmar")
def confirm_arrival(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    stand_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    """Mantém o nó de chegada atual depois de o estande mudar de lugar."""
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    stand = _stand_or_404(db, revision, stand_id)
    try:
        confirm_arrival_node(db, revision, stand)
    except data.RevisionDataError as e:
        return _error(str(e))
    return JSONResponse(_stand_json(stand, plan))
