"""Validação das rotas e ferramenta de teste de rota de uma revisão.

Só consulta: nada é gravado, então a página também funciona (em modo de
consulta) em revisões somente leitura. Como as demais rotas da revisão,
tudo leva a edição e a revisão no endereço; dados de outra revisão dão 404.
"""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, HTTPException, Query, Request
from fastapi.responses import HTMLResponse, JSONResponse, Response

from . import revision_data as data
from .alignment import STATUS_LABELS, Similarity, alignment_state
from .graph_copy import graph_of
from .route_validation import validate_routes
from .routing import Graph, RouteNotFound, find_route
from .web import Admin, Db, _render
from .web_revision import _base, _plan_or_404, _revision_or_404, _stand_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")


def _main_plan(revision, plan_id: int | None):
    plans = list(revision.floor_plans)
    if plan_id is not None:
        return next((p for p in plans if p.id == plan_id), None)
    return max(
        plans,
        key=lambda p: sum(1 for s in revision.stands if s.floor_plan_id == p.id),
        default=None,
    )


@router.get("/rotas", response_class=HTMLResponse)
def routes_page(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    planta: Annotated[int | None, Query()] = None,
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    base = _base(revision)
    plan = _main_plan(revision, planta)
    if planta is not None and plan is None:
        raise HTTPException(status_code=404, detail="Planta não encontrada.")
    copy = graph_of(db, revision)
    validation = validate_routes(db, revision)
    editor = None
    if copy is not None and plan is not None:
        state = alignment_state(db, revision, plan)
        t = state.transform
        index = {n[0]: i for i, n in enumerate(copy.nodes)}
        editor = {
            "plan": {"id": plan.id, "width": plan.width, "height": plan.height},
            "transform": {"a": t.a, "b": t.b, "tx": t.tx, "ty": t.ty},
            "nodes": [n[:5] for n in copy.nodes],
            "edges": [
                [index[e[1]], index[e[2]], copy.geometry.get(e[0], [])]
                for e in copy.edges
            ],
            "stands": [
                {
                    "id": s.id,
                    "code": s.code,
                    "exhibitors": [e.name for e in s.exhibitors],
                    "nodeId": s.arrival_node_id,
                }
                for s in revision.stands
                if s.arrival_node_id
            ],
            "computeUrl": f"{base}/rotas/calcular?planta={plan.id}",
        }
    return _render(
        request,
        "revision_routes.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": base,
            "plan": plan,
            "plans": list(revision.floor_plans),
            "graph": copy,
            "validation": validation,
            "alignment": (
                alignment_state(db, revision, plan) if copy and plan else None
            ),
            "status_labels_alignment": STATUS_LABELS,
            "editable": data.is_editable(revision),
            "editor": editor,
        },
        admin=admin,
    )


def _points(route, graph_copy, t: Similarity, plan) -> list[list[float]]:
    """Traçado da rota na planta (fração da imagem), com a geometria
    intermediária de cada aresta no sentido percorrido."""
    out: list[list[float]] = []

    def add(x: float, y: float) -> None:
        px, py = t.apply(x, y)
        out.append([px / plan.width, py / plan.height])

    add(route.nodes[0].x, route.nodes[0].y)
    for i, edge in enumerate(route.edges):
        middle = graph_copy.geometry.get(edge.id, [])
        if route.nodes[i].id != edge.a:
            middle = list(reversed(middle))
        for x, y in middle:
            add(x, y)
        add(route.nodes[i + 1].x, route.nodes[i + 1].y)
    return out


def _node_json(node) -> dict:
    return {"id": node.id, "type": node.type, "label": node.label}


@router.get("/rotas/calcular")
def compute_route(
    request: Request,
    edition_id: int,
    revision_id: int,
    db: Db,
    admin: Admin,
    planta: Annotated[int, Query()],
    origem: Annotated[str, Query(max_length=120)] = "",
    destino: Annotated[str, Query(max_length=120)] = "",
) -> Response:
    """Rota de teste entre dois pontos, com as regras do app. Só consulta.

    `destino` é o id de um nó ou `estande:<id>` (o nó de chegada dele).
    """
    revision = _revision_or_404(db, edition_id, revision_id)
    plan = _plan_or_404(db, revision, planta)
    stand = None
    if destino.startswith("estande:"):
        raw = destino.removeprefix("estande:")
        if not raw.isdigit():
            return JSONResponse({"error": "Estande inválido."}, status_code=400)
        stand = _stand_or_404(db, revision, int(raw))
    copy = graph_of(db, revision)
    if copy is None:
        return JSONResponse({"error": "Esta revisão ainda não tem cópia do grafo."},
                            status_code=400)
    graph = Graph.from_copy(copy)
    destination_label = None
    if stand is not None:
        if not stand.arrival_node_id:
            return JSONResponse(
                {"error": f"O estande {stand.code} não tem nó de chegada."},
                status_code=400,
            )
        target = stand.arrival_node_id
        destination_label = f"Estande {stand.code}"
    else:
        target = destino
    if origem not in graph.nodes:
        return JSONResponse({"error": "Escolha uma origem que exista no grafo."},
                            status_code=400)
    if target not in graph.nodes:
        return JSONResponse({"error": "Escolha um destino que exista no grafo."},
                            status_code=400)

    route = find_route(graph, origem, {target})
    base = {
        "origin": _node_json(graph.nodes[origem]),
        "destination": {**_node_json(graph.nodes[target]),
                        "stand": destination_label},
    }
    if isinstance(route, RouteNotFound):
        return JSONResponse({**base, "found": False, "reason": route.reason})
    t = alignment_state(db, revision, plan).transform
    return JSONResponse({
        **base,
        "found": True,
        "totalWeight": route.total_weight,
        "viaChanges": route.via_changes,
        "vias": route.vias,
        "dmin": route.dmin,
        "limit": route.limit,
        "nodes": [_node_json(n) for n in route.nodes],
        "edgeIds": [e.id for e in route.edges],
        "points": _points(route, copy, t, plan),
    })
