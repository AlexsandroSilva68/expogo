"""Validação das rotas de navegação de uma revisão, antes da publicação.

Só leitura: usa a cópia do grafo da revisão e as regras do app
(`app/routing.py`). Nada é gravado.

Verificações:

1. **Dados de rota da cópia:** sem `via` e `sentido` (cópia antiga ou
   arquivo sem as colunas), as rotas não seguem o critério do app.
2. **Conectividade:** nós isolados (sem aresta) e partes desconectadas.
3. **Alcance a partir das entradas** (nós CONTROLE), com a regra de
   passagem: destinos (POI, POI_WC e os nós de chegada dos estandes com
   expositores) inalcançáveis a partir de alguma entrada.
4. **Nós de chegada** dos estandes com expositores: existência, tipo,
   alcance e distância até a posição do estande na planta.
5. **Pesos:** arestas com peso zero.

Alcance por Dijkstra basta para garantir rota: se o destino é alcançável,
existe rota de peso `Dmin`, e ela é admissível pelo critério do app
(`peso <= Dmin × 1,02`).

Cada problema diz se **impede a publicação** e, quando possível, o
endereço da tela onde se resolve.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

from sqlalchemy.orm import Session

from .alignment import alignment_state
from .graph_copy import graph_of
from .issues import revision_base
from .models import EditionRevision
from .revision_data import is_positioned
from .routing import Graph, components, isolated_nodes, reach_from_gates

DESTINATION_TYPES = ("POI", "POI_WC")
#: Nó de chegada mais longe que isto do estande (fração da diagonal da
#: planta, ~2% ≈ 84 px na ABCasa) merece conferência.
FAR_ARRIVAL_RATIO = 0.02
#: Quantos ids uma mensagem lista (o total é sempre informado).
_LISTED = 8


@dataclass(frozen=True)
class Problem:
    text: str
    blocking: bool
    url: str | None = None


@dataclass
class RouteValidation:
    has_graph: bool
    problems: list[Problem] = field(default_factory=list)
    stats: dict = field(default_factory=dict)

    @property
    def blocking(self) -> list[Problem]:
        return [p for p in self.problems if p.blocking]

    @property
    def warnings(self) -> list[Problem]:
        return [p for p in self.problems if not p.blocking]


def _ids(items: list[str]) -> str:
    shown = ", ".join(items[:_LISTED])
    more = len(items) - _LISTED
    return shown + (f" e mais {more}" if more > 0 else "")


def validate_routes(session: Session, revision: EditionRevision) -> RouteValidation:
    copy = graph_of(session, revision)
    if copy is None:
        return RouteValidation(has_graph=False)
    base = revision_base(revision)
    graph = Graph.from_copy(copy)
    result = RouteValidation(has_graph=True)
    add = result.problems.append

    # 1. Dados de rota.
    route_columns = copy.source_files.get("arestas.csv", {}).get("route_columns", False)
    if not graph.has_route_fields or not route_columns:
        add(Problem(
            "A cópia do grafo não tem a via e o sentido das arestas: as rotas "
            "não seguem o critério do app. Envie de novo os arquivos da base "
            "espacial.",
            True, f"{base}/grafo",
        ))

    # 2. Conectividade.
    isolated = isolated_nodes(graph)
    parts = components(graph)
    targets = [s for s in revision.stands if s.exhibitors]
    arrival_of = {
        s.arrival_node_id: s for s in targets if s.arrival_node_id in graph.nodes
    }
    destinations = {
        n.id for n in graph.nodes.values() if n.type in DESTINATION_TYPES
    } | set(arrival_of)
    if isolated:
        critical = [n for n in isolated if n in destinations]
        add(Problem(
            f"{len(isolated)} nó(s) isolado(s), sem nenhuma aresta: {_ids(isolated)}.",
            bool(critical), f"{base}/grafo",
        ))
    if len(parts) > 1:
        outside = sorted(n for part in parts[1:] for n in part)
        add(Problem(
            f"O grafo tem {len(parts)} partes desconectadas; a principal tem "
            f"{len(parts[0])} nós. Fora dela: {_ids(outside)}.",
            False, f"{base}/grafo",
        ))

    # 3. Alcance a partir das entradas.
    reach = reach_from_gates(graph)
    if not reach.gates:
        add(Problem(
            "O grafo não tem nós CONTROLE (entradas): o alcance dos destinos "
            "não pôde ser verificado a partir das entradas.",
            False, f"{base}/grafo",
        ))
    else:
        poi_out = sorted(
            n for n in destinations - set(arrival_of)
            if reach.unreachable_from(n)
        )
        if poi_out:
            add(Problem(
                f"{len(poi_out)} POI(s) inalcançável(is) a partir de alguma "
                f"entrada: {_ids(poi_out)}.",
                True, f"{base}/rotas",
            ))
        stands_out = sorted(
            f"{s.code} ({node_id})" for node_id, s in arrival_of.items()
            if reach.unreachable_from(node_id)
        )
        if stands_out:
            add(Problem(
                f"{len(stands_out)} estande(s) com expositores inalcançável(is) "
                f"a partir de alguma entrada: {_ids(stands_out)}.",
                True, f"{base}/rotas",
            ))
        approach_out = sorted(
            n.id for n in graph.nodes.values()
            if n.type == "APROXIMACAO" and n.id not in arrival_of
            and reach.unreachable_from(n.id)
        )
        if approach_out:
            add(Problem(
                f"{len(approach_out)} ponto(s) de aproximação sem estande "
                f"inalcançável(is) a partir de alguma entrada: {_ids(approach_out)}.",
                False, f"{base}/rotas",
            ))

    # 4. Nós de chegada dos estandes com expositores.
    wrong_type = sorted(
        f"{s.code} ({s.arrival_node_id})" for s in targets
        if s.arrival_node_id in graph.nodes
        and graph.nodes[s.arrival_node_id].type != "APROXIMACAO"
    )
    if wrong_type:
        add(Problem(
            f"Nó de chegada que não é de aproximação: {_ids(wrong_type)}.",
            True, None,
        ))
    far: list[str] = []
    for s in targets:
        node = graph.nodes.get(s.arrival_node_id or "")
        plan = s.floor_plan
        if node is None or plan is None or not is_positioned(s):
            continue
        t = alignment_state(session, revision, plan).transform
        nx, ny = t.apply(node.x, node.y)
        dist = math.hypot(nx - s.pos_x * plan.width, ny - s.pos_y * plan.height)
        if dist > FAR_ARRIVAL_RATIO * math.hypot(plan.width, plan.height):
            far.append(f"{s.code} ({round(dist)} px)")
    if far:
        add(Problem(
            f"{len(far)} nó(s) de chegada distante(s) do estande na planta — "
            f"confira a escolha: {_ids(sorted(far))}.",
            False, None,
        ))

    # 5. Pesos.
    zero = sorted(e.id for e in graph.edges if e.weight == 0)
    if zero:
        add(Problem(
            f"{len(zero)} aresta(s) com peso zero: {_ids(zero)}.",
            False, f"{base}/grafo",
        ))

    result.stats = {
        "nodes": len(graph.nodes),
        "edges": len(graph.edges),
        "components": len(parts),
        "isolated": len(isolated),
        "gates": [g.label or g.id for g in reach.gates],
        "destinations": len(destinations),
        "targets": len(targets),
        "with_arrival": len(arrival_of),
    }
    return result
