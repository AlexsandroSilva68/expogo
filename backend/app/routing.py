"""Roteamento para **validação** na retaguarda: as mesmas regras do app.

Porta fiel, em Python, do critério oficial do app (Flutter), sem alterá-lo:

- `lib/domain/routing/transit_policy.dart`: POI, POI_WC e CONTROLE são
  **destino, nunca passagem**. Só se expandem quando são a origem.
- `lib/domain/routing/min_weight_search.dart`: Dijkstra puro (`h = 0`) com
  essa regra, aresta por aresta (multigrafo) e respeitando o `sentido`.
- `lib/domain/routing/multicriteria_router.dart`: `Dmin` = menor peso até
  **qualquer** destino candidato; admissível é toda rota com
  `peso <= Dmin × 1,02`; entre elas vence a de menos mudanças de via e,
  empatando, a de menor peso.
- `lib/domain/routing/via_progress.dart`: aresta sem via é conector (não
  conta mudança e preserva a última via nomeada).

O peso é **custo geométrico relativo da planta, nunca metro** (CLAUDE.md
§7.1). Os pesos usados são os cadastrados na cópia do grafo, sem
recalcular nada. Este módulo só lê: não altera o grafo nem o app.

Diferença conhecida: em empates exatos de (mudanças, peso), a ordem da
fila pode escolher outra rota **equivalente pelo critério** do que o app.
"""

from __future__ import annotations

import heapq
import itertools
from dataclasses import dataclass, field

#: Tipos que nunca são nó intermediário (TransitPolicy.nonTransitTypes).
NON_TRANSIT_TYPES = frozenset({"POI", "POI_WC", "CONTROLE"})
#: RoutingConstants.viaToleranceFactor.
VIA_TOLERANCE_FACTOR = 1.02
#: RoutingConstants.toleranceRelativeEpsilon.
TOLERANCE_RELATIVE_EPSILON = 1e-9


def within_limit(weight: float, limit: float) -> bool:
    return weight <= limit + abs(limit) * TOLERANCE_RELATIVE_EPSILON


@dataclass(frozen=True)
class Edge:
    id: str
    a: str
    b: str
    weight: float
    kind: str
    via: str | None
    direction: str  # bidirecional | a_b | b_a

    def traversable_from(self, node_id: str) -> bool:
        if self.direction == "a_b":
            return node_id == self.a
        if self.direction == "b_a":
            return node_id == self.b
        return True

    def other(self, node_id: str) -> str:
        return self.b if node_id == self.a else self.a


@dataclass(frozen=True)
class Node:
    id: str
    type: str
    label: str
    x: float
    y: float


class Graph:
    """Grafo navegável montado a partir de uma cópia (`GraphCopy`)."""

    def __init__(self, nodes: list[list], edges: list[list]):
        self.nodes: dict[str, Node] = {
            n[0]: Node(n[0], n[1], n[2], n[3], n[4]) for n in nodes
        }
        #: A cópia traz `via` e `sentido`? (cópias antigas têm 5 campos)
        self.has_route_fields = bool(edges) and all(len(e) >= 7 for e in edges)
        self.edges: list[Edge] = [
            Edge(
                e[0], e[1], e[2], float(e[3]), e[4],
                e[5] if len(e) >= 7 else None,
                e[6] if len(e) >= 7 else "bidirecional",
            )
            for e in edges
        ]
        self.by_id: dict[str, Edge] = {e.id: e for e in self.edges}
        self.adjacent: dict[str, list[Edge]] = {n: [] for n in self.nodes}
        for e in self.edges:
            self.adjacent.setdefault(e.a, []).append(e)
            if e.b != e.a:
                self.adjacent.setdefault(e.b, []).append(e)

    @classmethod
    def from_copy(cls, graph_copy) -> Graph:
        return cls(graph_copy.nodes, graph_copy.edges)

    def can_expand_from(self, node_id: str, origin_id: str) -> bool:
        if node_id == origin_id:
            return True
        node = self.nodes.get(node_id)
        return node is not None and node.type not in NON_TRANSIT_TYPES


# ---------------------------------------------------------------- Stage A


def shortest_weights(graph: Graph, origin_id: str) -> dict[str, float]:
    """Menor peso da origem até cada nó alcançável (MinWeightSearch).

    Um nó restrito é **alcançado** (recebe peso), mas não é expandido.
    """
    best: dict[str, float] = {}
    if origin_id not in graph.nodes:
        return best
    best[origin_id] = 0.0
    settled: set[str] = set()
    queue: list[tuple[float, str]] = [(0.0, origin_id)]
    while queue:
        weight, node_id = heapq.heappop(queue)
        if node_id in settled:
            continue
        settled.add(node_id)
        if not graph.can_expand_from(node_id, origin_id):
            continue
        for edge in graph.adjacent.get(node_id, []):
            if not edge.traversable_from(node_id):
                continue
            neighbor = edge.other(node_id)
            candidate = weight + edge.weight
            known = best.get(neighbor)
            if known is None or candidate < known:
                best[neighbor] = candidate
                heapq.heappush(queue, (candidate, neighbor))
    return best


# ---------------------------------------------------------------- Stage B


@dataclass
class _Label:
    node_id: str
    last_via: str | None
    changes: int
    weight: float
    previous: _Label | None
    edge: Edge | None

    @property
    def state(self) -> tuple[str, str | None]:
        return (self.node_id, self.last_via)

    def weakly_dominates(self, other: _Label) -> bool:
        return self.weight <= other.weight and self.changes <= other.changes

    def dominates(self, other: _Label) -> bool:
        return self.weakly_dominates(other) and (
            self.weight < other.weight or self.changes < other.changes
        )


def _advance(last_via: str | None, changes: int, edge_via: str | None):
    """ViaProgress.advance."""
    if edge_via is None:
        return last_via, changes
    if last_via is None or last_via == edge_via:
        return edge_via, changes
    return edge_via, changes + 1


@dataclass
class RouteFound:
    nodes: list[Node]
    edges: list[Edge]
    total_weight: float
    via_changes: int
    destination_id: str
    dmin: float
    limit: float

    @property
    def vias(self) -> list[str]:
        """Sequência de vias nomeadas (namedViaSequence)."""
        sequence: list[str] = []
        for e in self.edges:
            if e.via is not None and (not sequence or sequence[-1] != e.via):
                sequence.append(e.via)
        return sequence


@dataclass
class RouteNotFound:
    reason: str


def find_route(
    graph: Graph,
    origin_id: str,
    destination_ids: set[str],
    *,
    tolerance_factor: float = VIA_TOLERANCE_FACTOR,
) -> RouteFound | RouteNotFound:
    """Rota oficial entre a origem e o melhor dos destinos candidatos."""
    if origin_id not in graph.nodes:
        return RouteNotFound("origem não existe no grafo")
    if not destination_ids:
        return RouteNotFound("nenhum destino candidato informado")
    known = {d for d in destination_ids if d in graph.nodes}
    if not known:
        return RouteNotFound("nenhum destino candidato existe no grafo")
    if origin_id in known:
        return RouteFound([graph.nodes[origin_id]], [], 0.0, 0, origin_id, 0.0, 0.0)

    weights = shortest_weights(graph, origin_id)
    reachable = [weights[d] for d in known if d in weights]
    if not reachable:
        return RouteNotFound("nenhum destino candidato é alcançável a partir da origem")
    dmin = min(reachable)
    limit = dmin * tolerance_factor

    frontiers: dict[tuple[str, str | None], list[_Label]] = {}
    counter = itertools.count()
    start = _Label(origin_id, None, 0, 0.0, None, None)
    frontiers[start.state] = [start]
    queue: list[tuple[int, float, int, _Label]] = [(0, 0.0, next(counter), start)]
    while queue:
        _, _, _, current = heapq.heappop(queue)
        if current.node_id in known:
            return _build(graph, current, dmin, limit)
        frontier = frontiers.get(current.state)
        if frontier is None or not any(label is current for label in frontier):
            continue
        if not graph.can_expand_from(current.node_id, origin_id):
            continue
        for edge in graph.adjacent.get(current.node_id, []):
            if not edge.traversable_from(current.node_id):
                continue
            next_weight = current.weight + edge.weight
            if not within_limit(next_weight, limit):
                continue
            last_via, changes = _advance(current.last_via, current.changes, edge.via)
            candidate = _Label(
                edge.other(current.node_id), last_via, changes, next_weight,
                current, edge,
            )
            target = frontiers.setdefault(candidate.state, [])
            if any(existing.weakly_dominates(candidate) for existing in target):
                continue
            target[:] = [label for label in target if not candidate.dominates(label)]
            target.append(candidate)
            heapq.heappush(
                queue, (candidate.changes, candidate.weight, next(counter), candidate)
            )
    return RouteNotFound("nenhuma rota admissível dentro da tolerância sobre Dmin")


def _build(graph: Graph, label: _Label, dmin: float, limit: float) -> RouteFound:
    nodes: list[Node] = []
    edges: list[Edge] = []
    cursor: _Label | None = label
    while cursor is not None:
        nodes.append(graph.nodes[cursor.node_id])
        if cursor.edge is not None:
            edges.append(cursor.edge)
        cursor = cursor.previous
    nodes.reverse()
    edges.reverse()
    return RouteFound(nodes, edges, label.weight, label.changes, label.node_id, dmin, limit)


# ---------------------------------------------------------------- conectividade


def components(graph: Graph) -> list[set[str]]:
    """Partes conexas do grafo (ignorando sentido e regra de passagem), da
    maior para a menor."""
    seen: set[str] = set()
    parts: list[set[str]] = []
    for start in graph.nodes:
        if start in seen:
            continue
        part = {start}
        stack = [start]
        while stack:
            node_id = stack.pop()
            for edge in graph.adjacent.get(node_id, []):
                other = edge.other(node_id)
                if other not in part:
                    part.add(other)
                    stack.append(other)
        seen |= part
        parts.append(part)
    return sorted(parts, key=len, reverse=True)


def isolated_nodes(graph: Graph) -> list[str]:
    return sorted(n for n, edges in graph.adjacent.items() if not edges)


@dataclass
class Reach:
    """Alcance a partir de cada entrada (nós CONTROLE)."""

    gates: list[Node]
    reachable: dict[str, set[str]] = field(default_factory=dict)

    def unreachable_from(self, node_id: str) -> list[Node]:
        return [g for g in self.gates if node_id not in self.reachable[g.id]]


def reach_from_gates(graph: Graph) -> Reach:
    gates = sorted(
        (n for n in graph.nodes.values() if n.type == "CONTROLE"), key=lambda n: n.id
    )
    reach = Reach(gates)
    for gate in gates:
        reach.reachable[gate.id] = set(shortest_weights(graph, gate.id))
    return reach
