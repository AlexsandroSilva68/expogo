"""Nó de chegada dos estandes: o nó de APROXIMACAO do grafo pelo qual a
rota chega ao estande.

- **Sugestões:** os nós de aproximação da cópia do grafo são levados à
  planta pela transformação do alinhamento (`app/alignment.py`) e
  ordenados pela distância até a posição do estande. A distância é em
  **pixels da planta**, só para comparar candidatos — nunca metros
  (CLAUDE.md §7.1).
- **Escolha sempre explícita:** nenhuma sugestão é gravada sem o
  administrador escolher. O nó precisa existir no grafo da revisão e ser
  de aproximação.
- **Estande movido:** o nó de chegada é mantido, mas fica marcado para
  revisão (`arrival_needs_review`) até ser escolhido de novo ou
  confirmado; enquanto isso, é pendência de publicação.
- **Nada muda no grafo:** guarda-se só o id do nó no estande; nós,
  arestas, pesos e coordenadas continuam como na cópia.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

from sqlalchemy.orm import Session

from .alignment import STATUS_LABELS, alignment_state
from .graph_copy import graph_of
from .issues import Issue, revision_base
from .models import EditionRevision, FloorPlan, Stand
from .revision_data import (
    RevisionDataError,
    _require_editable,
    _require_same_revision,
)

ARRIVAL_NODE_TYPE = "APROXIMACAO"
SUGGESTIONS = 5
SEARCH_RESULTS = 20


@dataclass
class Candidate:
    node_id: str
    label: str
    x: float  # fração da planta
    y: float
    distance_px: float | None  # até o estande, em pixels da planta
    used_by: list[str]  # outros estandes com este nó de chegada


def _approach_nodes(graph) -> list[list]:
    return [n for n in graph.nodes if n[1] == ARRIVAL_NODE_TYPE]


def arrival_options(
    session: Session,
    revision: EditionRevision,
    plan: FloorPlan,
    stand: Stand,
    *,
    query: str = "",
) -> dict:
    """Sugestões (os mais próximos) ou, com [query], a busca por id ou
    rótulo entre os nós de aproximação. Não grava nada."""
    _require_same_revision(revision, plan)
    _require_same_revision(revision, stand)
    graph = graph_of(session, revision)
    if graph is None:
        raise RevisionDataError("Esta revisão ainda não tem cópia do grafo.")
    state = alignment_state(session, revision, plan)
    t = state.transform
    used: dict[str, list[str]] = {}
    for s in revision.stands:
        if s.arrival_node_id and s.id != stand.id:
            used.setdefault(s.arrival_node_id, []).append(s.code)
    on_plan = (
        stand.floor_plan_id == plan.id
        and stand.pos_x is not None
        and stand.pos_y is not None
    )
    sx = stand.pos_x * plan.width if on_plan else None
    sy = stand.pos_y * plan.height if on_plan else None

    def candidate(node) -> Candidate:
        px, py = t.apply(node[3], node[4])
        return Candidate(
            node_id=node[0],
            label=node[2],
            x=px / plan.width,
            y=py / plan.height,
            distance_px=math.hypot(px - sx, py - sy) if on_plan else None,
            used_by=used.get(node[0], []),
        )

    nodes = _approach_nodes(graph)
    query = " ".join(query.split()).lower()
    if query:
        found = [n for n in nodes if query in f"{n[0]} {n[2]}".lower()]
        options = [candidate(n) for n in found[:SEARCH_RESULTS]]
    elif on_plan:
        ranked = sorted((candidate(n) for n in nodes), key=lambda c: c.distance_px)
        options = ranked[:SUGGESTIONS]
    else:
        options = []
    current = None
    if stand.arrival_node_id:
        node = next((n for n in graph.nodes if n[0] == stand.arrival_node_id), None)
        if node is not None:
            current = candidate(node)
    return {
        "alignmentStatus": state.status,
        "alignmentLabel": STATUS_LABELS[state.status],
        "alignmentValid": state.valid,
        "positioned": on_plan,
        "query": query,
        "options": [_candidate_json(c) for c in options],
        "current": _candidate_json(current) if current else None,
    }


def _candidate_json(c: Candidate) -> dict:
    return {
        "nodeId": c.node_id,
        "label": c.label,
        "x": c.x,
        "y": c.y,
        "distancePx": c.distance_px,
        "usedBy": c.used_by,
    }


def set_arrival_node(
    session: Session, revision: EditionRevision, stand: Stand, node_id: str
) -> None:
    _require_editable(revision)
    _require_same_revision(revision, stand)
    graph = graph_of(session, revision)
    if graph is None:
        raise RevisionDataError("Esta revisão ainda não tem cópia do grafo.")
    node = next((n for n in graph.nodes if n[0] == node_id), None)
    if node is None:
        raise RevisionDataError(f"O nó {node_id} não existe no grafo desta revisão.")
    if node[1] != ARRIVAL_NODE_TYPE:
        raise RevisionDataError(
            f"O nó {node_id} é do tipo {node[1]}: o nó de chegada de um estande "
            "precisa ser de aproximação (APROXIMACAO)."
        )
    stand.arrival_node_id = node_id
    stand.arrival_needs_review = False
    session.flush()


def confirm_arrival_node(
    session: Session, revision: EditionRevision, stand: Stand
) -> None:
    """Revisão feita: o nó de chegada atual continua valendo para a nova
    posição do estande."""
    _require_editable(revision)
    _require_same_revision(revision, stand)
    if not stand.arrival_node_id:
        raise RevisionDataError("Este estande não tem nó de chegada a confirmar.")
    stand.arrival_needs_review = False
    session.flush()


def clear_arrival_node(
    session: Session, revision: EditionRevision, stand: Stand
) -> None:
    _require_editable(revision)
    _require_same_revision(revision, stand)
    stand.arrival_node_id = None
    stand.arrival_needs_review = False
    session.flush()


def _editor_url(base: str, stands: list[Stand], show: str) -> str:
    """Editor de posições da planta do primeiro estande (já filtrado), ou a
    lista de plantas se nenhum deles tem planta."""
    plan_ids = sorted({s.floor_plan_id for s in stands if s.floor_plan_id})
    if not plan_ids:
        return f"{base}/plantas"
    return f"{base}/plantas/{plan_ids[0]}/posicionar?mostrar={show}"


def navigation_blockers(
    session: Session, revision: EditionRevision
) -> list[Issue]:
    """Pendências de navegação dos estandes com expositores (destinos de
    rota): cópia do grafo, alinhamento válido de cada planta usada e nó de
    chegada existente no grafo e revisado depois de o estande mudar de
    lugar. Cada uma leva o endereço da tela que a resolve."""
    from .route_validation import validate_routes  # evita import circular

    base = revision_base(revision)
    graph = graph_of(session, revision)
    # Problemas de rota que impedem a publicação (conectividade, alcance,
    # dados de via): valem sempre que há cópia do grafo.
    route_issues = [
        Issue(p.text, p.url)
        for p in validate_routes(session, revision).blocking
    ] if graph is not None else []
    targets = [s for s in revision.stands if s.exhibitors]
    if not targets:
        return route_issues
    if graph is None:
        return [Issue(
            "A revisão não tem cópia do grafo: os estandes com expositores não "
            "podem ser associados a nós de chegada.",
            f"{base}/grafo",
        )]
    blockers: list[Issue] = []
    plans = {s.floor_plan for s in targets if s.floor_plan is not None}
    for plan in sorted(plans, key=lambda p: p.name):
        state = alignment_state(session, revision, plan)
        if not state.valid:
            blockers.append(Issue(
                f"A planta {plan.name} não tem alinhamento válido com o grafo "
                f"({STATUS_LABELS[state.status].lower()}).",
                f"{base}/plantas/{plan.id}/alinhamento",
            ))
    without = [s for s in targets if not s.arrival_node_id]
    if without:
        blockers.append(Issue(
            f"{len(without)} estande(s) com expositores sem nó de chegada.",
            _editor_url(base, without, "chegada"),
        ))
    review = [s for s in targets if s.arrival_node_id and s.arrival_needs_review]
    if review:
        blockers.append(Issue(
            f"{len(review)} estande(s) com nó de chegada a revisar: o estande "
            "mudou de lugar depois da escolha.",
            _editor_url(base, review, "chegada"),
        ))
    approach = {n[0] for n in graph.nodes if n[1] == ARRIVAL_NODE_TYPE}
    lost = [
        s for s in targets
        if s.arrival_node_id and s.arrival_node_id not in approach
    ]
    if lost:
        blockers.append(Issue(
            "Nó de chegada inexistente no grafo da revisão: "
            f"{', '.join(sorted(s.code for s in lost))}.",
            _editor_url(base, lost, "chegada"),
        ))
    return blockers + route_issues
