"""Cópia somente leitura do grafo de navegação de uma revisão.

Lê os CSVs da base espacial no formato atual do app
(`assets/base_espacial/`):

- `nos.csv`: `id,tipo,rotulo,x,y,...` (as demais colunas são ignoradas);
- `arestas.csv`: `id,origem,destino,peso,tipo,via,sentido,...` (`via` e
  `sentido` alimentam a validação de rotas, com as mesmas regras do app;
  sem essas colunas a cópia é aceita, mas a validação a aponta);
- `arestas_geometria.csv` (opcional): `id_aresta,ordem,x,y`, pontos
  intermediários do traçado de uma aresta.

As coordenadas são guardadas **exatamente como no CSV**: coordenada de
imagem, +y para baixo (CLAUDE.md §7.4). Nada aqui converte eixos, recalcula
pesos, cria ou remove nós e arestas: é uma cópia para visualização e
alinhamento. O app continua lendo os próprios arquivos.
"""

from __future__ import annotations

import csv
import hashlib
import io
import math
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import AdminUser, AlignmentPoint, EditionRevision, GraphCopy
from .revision_data import RevisionDataError, _require_editable

MAX_GRAPH_FILE_BYTES = 5 * 1024 * 1024
NODE_TYPES = ("CRUZAMENTO", "APROXIMACAO", "POI", "POI_WC", "CONTROLE")
_NODE_COLUMNS = ("id", "tipo", "rotulo", "x", "y")
_EDGE_COLUMNS = ("id", "origem", "destino", "peso", "tipo")
#: Colunas usadas pelo roteador do app (`base_espacial_importer.dart`).
ROUTE_COLUMNS = ("via", "sentido")
#: Valores aceitos em `sentido`, como no app (`directionOf`).
DIRECTIONS = {
    "bidirecional": "bidirecional",
    "a_b": "a_b",
    "origem_destino": "a_b",
    "b_a": "b_a",
    "destino_origem": "b_a",
}
_GEOMETRY_COLUMNS = ("id_aresta", "ordem", "x", "y")
#: Quantos erros a mensagem mostra (o total é sempre informado).
_MAX_LISTED_ERRORS = 15


class GraphFileError(ValueError):
    """Arquivos recusados; `errors` traz cada problema encontrado."""

    def __init__(self, errors: list[str]):
        self.errors = errors
        listed = errors[:_MAX_LISTED_ERRORS]
        more = len(errors) - len(listed)
        text = " ".join(listed)
        if more:
            text += f" (e mais {more} problema(s))"
        super().__init__(text)


@dataclass
class ParsedGraph:
    nodes: list[list]
    edges: list[list]
    geometry: dict[str, list[list[float]]]
    source_files: dict[str, dict]


def _rows(name: str, data: bytes, columns: tuple[str, ...], errors: list[str]):
    if not data:
        errors.append(f"{name}: arquivo vazio ou não enviado.")
        return []
    if len(data) > MAX_GRAPH_FILE_BYTES:
        errors.append(f"{name}: o arquivo pode ter no máximo 5 MB.")
        return []
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError:
        errors.append(f"{name}: o arquivo precisa estar em UTF-8.")
        return []
    reader = csv.DictReader(io.StringIO(text))
    missing = [c for c in columns if c not in (reader.fieldnames or [])]
    if missing:
        errors.append(f"{name}: faltam as colunas {', '.join(missing)}.")
        return []
    return list(reader)


def _number(value: str) -> float | None:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


def parse_graph(
    nodes_csv: bytes, edges_csv: bytes, geometry_csv: bytes | None = None
) -> ParsedGraph:
    """Lê e valida os três arquivos; reúne **todos** os problemas numa
    [GraphFileError] em vez de parar no primeiro."""
    errors: list[str] = []
    node_rows = _rows("nos.csv", nodes_csv, _NODE_COLUMNS, errors)
    edge_rows = _rows("arestas.csv", edges_csv, _EDGE_COLUMNS, errors)
    geometry_rows = (
        _rows("arestas_geometria.csv", geometry_csv, _GEOMETRY_COLUMNS, errors)
        if geometry_csv
        else []
    )
    if errors:
        raise GraphFileError(errors)

    nodes: list[list] = []
    node_ids: set[str] = set()
    for line, row in enumerate(node_rows, start=2):
        node_id = (row["id"] or "").strip()
        x, y = _number(row["x"]), _number(row["y"])
        if not node_id:
            errors.append(f"nos.csv, linha {line}: id ausente.")
            continue
        if node_id in node_ids:
            errors.append(f"nos.csv, linha {line}: id {node_id} repetido.")
        if row["tipo"] not in NODE_TYPES:
            errors.append(
                f"nos.csv, linha {line}: tipo {row['tipo']!r} desconhecido."
            )
        if x is None or y is None:
            errors.append(f"nos.csv, linha {line}: coordenadas inválidas.")
        node_ids.add(node_id)
        nodes.append([node_id, row["tipo"], row["rotulo"] or "", x, y])
    if not nodes and not errors:
        errors.append("nos.csv: nenhum nó.")

    edges: list[list] = []
    edge_ids: set[str] = set()
    route_columns = bool(edge_rows) and all(c in edge_rows[0] for c in ROUTE_COLUMNS)
    for line, row in enumerate(edge_rows, start=2):
        edge_id = (row["id"] or "").strip()
        if not edge_id:
            errors.append(f"arestas.csv, linha {line}: id ausente.")
            continue
        if edge_id in edge_ids:
            errors.append(f"arestas.csv, linha {line}: id {edge_id} repetido.")
        for end in ("origem", "destino"):
            if row[end] not in node_ids:
                errors.append(
                    f"arestas.csv, linha {line}: {end} {row[end]!r} não existe "
                    "em nos.csv."
                )
        weight = _number(row["peso"])
        if weight is None or weight < 0:
            errors.append(f"arestas.csv, linha {line}: peso inválido.")
        via = (row.get("via") or "").strip() or None
        raw_direction = (row.get("sentido") or "bidirecional").strip().lower()
        direction = DIRECTIONS.get(raw_direction)
        if direction is None:
            errors.append(
                f"arestas.csv, linha {line}: sentido {row.get('sentido')!r} "
                "desconhecido."
            )
        edge_ids.add(edge_id)
        # [id, origem, destino, peso, tipo, via, sentido]
        edges.append([edge_id, row["origem"], row["destino"], weight, row["tipo"],
                      via, direction])

    by_edge: dict[str, list[tuple[int, list[float]]]] = {}
    for line, row in enumerate(geometry_rows, start=2):
        edge_id = row["id_aresta"]
        x, y = _number(row["x"]), _number(row["y"])
        order = _number(row["ordem"])
        if edge_id not in edge_ids:
            errors.append(
                f"arestas_geometria.csv, linha {line}: aresta {edge_id!r} não "
                "existe em arestas.csv."
            )
        if x is None or y is None or order is None:
            errors.append(f"arestas_geometria.csv, linha {line}: valores inválidos.")
            continue
        by_edge.setdefault(edge_id, []).append((int(order), [x, y]))

    if errors:
        raise GraphFileError(errors)
    geometry = {
        edge_id: [point for _, point in sorted(points, key=lambda p: p[0])]
        for edge_id, points in by_edge.items()
    }
    source_files = {
        "nos.csv": _file_info(nodes_csv),
        "arestas.csv": {**_file_info(edges_csv), "route_columns": route_columns},
    }
    if geometry_csv:
        source_files["arestas_geometria.csv"] = _file_info(geometry_csv)
    return ParsedGraph(nodes, edges, geometry, source_files)


def _file_info(data: bytes) -> dict:
    return {"sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}


def graph_of(session: Session, revision: EditionRevision) -> GraphCopy | None:
    return session.scalar(
        select(GraphCopy).where(GraphCopy.revision_id == revision.id)
    )


def save_graph_copy(
    session: Session,
    revision: EditionRevision,
    parsed: ParsedGraph,
    *,
    created_by: AdminUser | None,
) -> GraphCopy:
    """Grava (ou substitui) a cópia do grafo da revisão.

    A substituição é recusada se algum ponto de alinhamento ou nó de
    chegada de estande usa um nó que não existe (ou deixa de ser de
    aproximação) na nova cópia: nada é desfeito por omissão.
    """
    _require_editable(revision)
    new_ids = {n[0] for n in parsed.nodes}
    orphans = sorted(
        {
            p.node_id
            for p in session.scalars(
                select(AlignmentPoint).where(
                    AlignmentPoint.revision_id == revision.id
                )
            )
            if p.node_id not in new_ids
        }
    )
    if orphans:
        raise RevisionDataError(
            "A nova cópia não tem os nós usados no alinhamento: "
            f"{', '.join(orphans)}. Remova esses pontos antes de substituir."
        )
    # Nós de chegada dos estandes também não são desfeitos por omissão.
    approach = {n[0] for n in parsed.nodes if n[1] == "APROXIMACAO"}
    lost = sorted(
        f"{s.code} ({s.arrival_node_id})"
        for s in revision.stands
        if s.arrival_node_id and s.arrival_node_id not in approach
    )
    if lost:
        raise RevisionDataError(
            "A nova cópia não tem os nós de chegada destes estandes: "
            f"{', '.join(lost)}. Troque ou remova esses nós antes de substituir."
        )
    current = graph_of(session, revision)
    if current is None:
        current = GraphCopy(revision_id=revision.id)
        session.add(current)
    current.created_by_id = created_by.id if created_by else None
    current.source_files = parsed.source_files
    current.node_count = len(parsed.nodes)
    current.edge_count = len(parsed.edges)
    current.nodes = parsed.nodes
    current.edges = parsed.edges
    current.geometry = parsed.geometry
    session.flush()
    return current


def copy_graph(
    session: Session,
    source: EditionRevision,
    target: EditionRevision,
    plan_ids: dict[int, int],
) -> None:
    """Duplicação: copia a cópia do grafo e os pontos de alinhamento (com as
    plantas novas) para a revisão de destino, como linhas novas."""
    graph = graph_of(session, source)
    if graph is not None:
        session.add(
            GraphCopy(
                revision_id=target.id,
                created_by_id=graph.created_by_id,
                source_files=graph.source_files,
                node_count=graph.node_count,
                edge_count=graph.edge_count,
                nodes=graph.nodes,
                edges=graph.edges,
                geometry=graph.geometry,
            )
        )
    for point in session.scalars(
        select(AlignmentPoint).where(AlignmentPoint.revision_id == source.id)
    ):
        session.add(
            AlignmentPoint(
                revision_id=target.id,
                floor_plan_id=plan_ids[point.floor_plan_id],
                node_id=point.node_id,
                plan_x=point.plan_x,
                plan_y=point.plan_y,
            )
        )
    session.flush()
