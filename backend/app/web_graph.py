"""Rotas da cópia do grafo e do alinhamento planta ↔ grafo de uma revisão.

Como as demais rotas da revisão, tudo leva a edição e a revisão no
endereço; uma planta ou um ponto de outra revisão dá 404. As gravações do
alinhamento são JSON, com o token CSRF. Nenhuma rota altera o grafo copiado
nem os arquivos do app.
"""

from __future__ import annotations

from collections import Counter
from typing import Annotated

from fastapi import APIRouter, File, Form, Request, UploadFile
from fastapi.responses import HTMLResponse, JSONResponse, Response

from . import revision_data as data
from .alignment import (
    STATUS_LABELS,
    alignment_state,
    remove_point,
    set_point,
    state_json,
)
from .graph_copy import (
    MAX_GRAPH_FILE_BYTES,
    NODE_TYPES,
    GraphFileError,
    graph_of,
    parse_graph,
    save_graph_copy,
)
from .web import Admin, CsrfField, Db, _check_csrf, _redirect, _render
from .web_revision import _base, _plan_or_404, _revision_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")


# ---------------------------------------------------------------- grafo


def _graph_page(request, db, revision, admin, *, error=None, status_code=200):
    graph = graph_of(db, revision)
    types = Counter(n[1] for n in graph.nodes) if graph else Counter()
    plans = [
        (p, alignment_state(db, revision, p)) for p in revision.floor_plans
    ]
    return _render(
        request,
        "revision_graph.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "editable": data.is_editable(revision),
            "graph": graph,
            "types": [(t, types.get(t, 0)) for t in NODE_TYPES],
            "plans": plans,
            "status_labels": STATUS_LABELS,
            "error": error,
            "max_mb": MAX_GRAPH_FILE_BYTES // (1024 * 1024),
        },
        status_code=status_code,
        admin=admin,
    )


@router.get("/grafo", response_class=HTMLResponse)
def graph_page(
    request: Request, edition_id: int, revision_id: int, db: Db, admin: Admin
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    return _graph_page(request, db, revision, admin)


@router.post("/grafo", response_class=HTMLResponse)
async def upload_graph(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    nos: Annotated[UploadFile, File()],
    arestas: Annotated[UploadFile, File()],
    geometria: Annotated[UploadFile | None, File()] = None,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    limit = MAX_GRAPH_FILE_BYTES + 1
    nodes_csv = await nos.read(limit)
    edges_csv = await arestas.read(limit)
    geometry_csv = await geometria.read(limit) if geometria else b""
    try:
        parsed = parse_graph(nodes_csv, edges_csv, geometry_csv or None)
        save_graph_copy(db, revision, parsed, created_by=admin)
    except (GraphFileError, data.RevisionDataError) as e:
        return _graph_page(
            request, db, revision, admin, error=str(e), status_code=400
        )
    return _redirect(
        f"{_base(revision)}/grafo",
        f"Cópia do grafo gravada: {len(parsed.nodes)} nós e "
        f"{len(parsed.edges)} arestas.",
        request,
    )


# ---------------------------------------------------------------- alinhamento


@router.get("/plantas/{plan_id:int}/alinhamento", response_class=HTMLResponse)
def alignment_page(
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
    graph = graph_of(db, revision)
    editor = None
    if graph is not None:
        index = {n[0]: i for i, n in enumerate(graph.nodes)}
        editor = {
            "plan": {
                "id": plan.id,
                "name": plan.name,
                "width": plan.width,
                "height": plan.height,
            },
            "nodes": graph.nodes,
            # [índice da origem, índice do destino, pontos intermediários]
            "edges": [
                [index[e[1]], index[e[2]], graph.geometry.get(e[0], [])]
                for e in graph.edges
            ],
            "state": state_json(alignment_state(db, revision, plan)),
            "saveUrl": f"{base}/plantas/{plan.id}/alinhamento/pontos",
            "editable": data.is_editable(revision),
        }
    return _render(
        request,
        "plan_alignment.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": base,
            "plan": plan,
            "graph": graph,
            "editable": data.is_editable(revision),
            "editor": editor,
        },
        admin=admin,
    )


def _error(message: str) -> JSONResponse:
    return JSONResponse({"error": message}, status_code=400)


@router.post("/plantas/{plan_id:int}/alinhamento/pontos")
def save_point(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    node_id: Annotated[str, Form()] = "",
    x: Annotated[str, Form()] = "",
    y: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    try:
        set_point(db, revision, plan, node_id=node_id, x=x, y=y)
        state = alignment_state(db, revision, plan)
    except data.RevisionDataError as e:
        db.rollback()  # nada fica gravado se o ajuste for recusado
        return _error(str(e))
    return JSONResponse(state_json(state))


@router.post("/plantas/{plan_id:int}/alinhamento/pontos/{point_id:int}/remover")
def delete_point(
    request: Request,
    edition_id: int,
    revision_id: int,
    plan_id: int,
    point_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, plan_id)
    try:
        remove_point(db, revision, plan, point_id)
        state = alignment_state(db, revision, plan)
    except data.RevisionDataError as e:
        db.rollback()  # nada fica gravado se o ajuste for recusado
        return _error(str(e))
    return JSONResponse(state_json(state))
