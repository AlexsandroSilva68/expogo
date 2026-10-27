"""Alinhamento entre a planta e a cópia do grafo, por pontos de referência.

Cada ponto diz: "o nó N do grafo fica aqui na imagem da planta". Com os
pontos, ajusta-se por mínimos quadrados uma **similaridade** (escala
uniforme, rotação e deslocamento) que leva a coordenada do grafo ao pixel
da planta:

    X = a·x − b·y + tx
    Y = b·x + a·y + ty      (escala = √(a² + b²), rotação = atan2(b, a))

Os dois lados estão em coordenada de imagem (+y para baixo), então não há
reflexão; a rotação positiva é no sentido horário, como se vê na tela.

**Precisão.** Para cada ponto, além do resíduo do ajuste, calcula-se o
**erro de verificação**: o ajuste refeito *sem* aquele ponto e a distância
entre onde ele foi previsto e onde foi marcado. É o que mede se o
alinhamento acerta lugares que não foram usados para construí-lo. O
alinhamento é **válido** com pelo menos 3 pontos, todos com erro de
verificação dentro da tolerância e espalhados pela planta.

Nada aqui altera o grafo: a transformação é derivada, e as coordenadas
originais da cópia continuam como estavam.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

from sqlalchemy import select
from sqlalchemy.orm import Session

from .graph_copy import graph_of
from .models import AlignmentPoint, EditionRevision, FloorPlan
from .revision_data import (
    RevisionDataError,
    _require_editable,
    _require_same_revision,
    parse_position,
)

#: Pontos mínimos para medir a precisão (com 2, o ajuste é sempre exato).
MIN_POINTS = 3
#: Tolerância do erro de verificação, em fração da diagonal da planta
#: (0,25%: cerca de 10 px na planta da ABCasa, de 2918 × 3040).
TOLERANCE_RATIO = 0.0025
#: Distância mínima entre os pontos mais afastados, em fração da diagonal:
#: pontos concentrados num canto não garantem o resto da planta.
MIN_SPREAD_RATIO = 0.3


@dataclass(frozen=True)
class Similarity:
    a: float = 1.0
    b: float = 0.0
    tx: float = 0.0
    ty: float = 0.0

    @property
    def scale(self) -> float:
        return math.hypot(self.a, self.b)

    @property
    def rotation_deg(self) -> float:
        return math.degrees(math.atan2(self.b, self.a))

    def apply(self, x: float, y: float) -> tuple[float, float]:
        return (
            self.a * x - self.b * y + self.tx,
            self.b * x + self.a * y + self.ty,
        )


def fit_similarity(
    pairs: list[tuple[tuple[float, float], tuple[float, float]]],
) -> Similarity:
    """Similaridade de mínimos quadrados de `grafo → planta`.

    Sem pontos: identidade (o grafo é desenhado como está no CSV). Com um
    ponto: só deslocamento. Com dois ou mais: escala, rotação e
    deslocamento (com dois, o ajuste é exato).
    """
    if not pairs:
        return Similarity()
    n = len(pairs)
    gx = sum(g[0] for g, _ in pairs) / n
    gy = sum(g[1] for g, _ in pairs) / n
    px = sum(p[0] for _, p in pairs) / n
    py = sum(p[1] for _, p in pairs) / n
    if n == 1:
        return Similarity(tx=px - gx, ty=py - gy)
    # Em números complexos: c = Σ conj(z)·w / Σ |z|², com z e w centrados.
    num_re = num_im = den = 0.0
    for (x, y), (u, v) in pairs:
        x, y, u, v = x - gx, y - gy, u - px, v - py
        num_re += x * u + y * v
        num_im += x * v - y * u
        den += x * x + y * y
    if den == 0:
        raise RevisionDataError(
            "Os nós escolhidos estão no mesmo lugar do grafo; escolha nós "
            "distantes entre si."
        )
    a, b = num_re / den, num_im / den
    return Similarity(a=a, b=b, tx=px - (a * gx - b * gy), ty=py - (b * gx + a * gy))


# ---------------------------------------------------------------- estado


@dataclass
class PointState:
    id: int
    node_id: str
    label: str
    graph: tuple[float, float]
    plan: tuple[float, float]  # pixels da planta
    residual: float  # pixels, no ajuste com todos os pontos
    check_error: float | None  # pixels, ajuste sem este ponto


@dataclass
class AlignmentState:
    has_graph: bool
    transform: Similarity
    points: list[PointState]
    tolerance_px: float
    rms_px: float | None = None
    max_check_px: float | None = None
    spread_ratio: float | None = None
    status: str = "sem_pontos"
    messages: list[str] = field(default_factory=list)

    @property
    def valid(self) -> bool:
        return self.status == "valido"


STATUS_LABELS = {
    "sem_grafo": "Sem cópia do grafo",
    "sem_pontos": "Sem pontos",
    "provisorio": "Provisório",
    "concentrado": "Pontos concentrados",
    "impreciso": "Impreciso",
    "valido": "Válido",
}


def _px(value: float) -> str:
    """Pixels com vírgula decimal, como no restante do painel."""
    return f"{value:.1f}".replace(".", ",") + " px"


def _points_of(session: Session, plan: FloorPlan) -> list[AlignmentPoint]:
    return list(
        session.scalars(
            select(AlignmentPoint)
            .where(AlignmentPoint.floor_plan_id == plan.id)
            .order_by(AlignmentPoint.id)
        )
    )


def alignment_state(
    session: Session, revision: EditionRevision, plan: FloorPlan
) -> AlignmentState:
    diagonal = math.hypot(plan.width, plan.height)
    tolerance = TOLERANCE_RATIO * diagonal
    graph = graph_of(session, revision)
    if graph is None:
        return AlignmentState(
            has_graph=False, transform=Similarity(), points=[],
            tolerance_px=tolerance, status="sem_grafo",
            messages=["Envie a cópia do grafo desta revisão para alinhar."],
        )
    nodes = {n[0]: n for n in graph.nodes}
    rows = [p for p in _points_of(session, plan) if p.node_id in nodes]
    pairs = [
        (
            (nodes[p.node_id][3], nodes[p.node_id][4]),
            (p.plan_x * plan.width, p.plan_y * plan.height),
        )
        for p in rows
    ]
    transform = fit_similarity(pairs)

    points: list[PointState] = []
    for i, (p, (g, q)) in enumerate(zip(rows, pairs, strict=True)):
        fx, fy = transform.apply(*g)
        check = None
        if len(pairs) >= MIN_POINTS:
            others = pairs[:i] + pairs[i + 1:]
            cx, cy = fit_similarity(others).apply(*g)
            check = math.hypot(cx - q[0], cy - q[1])
        points.append(
            PointState(
                id=p.id, node_id=p.node_id, label=nodes[p.node_id][2],
                graph=g, plan=q, residual=math.hypot(fx - q[0], fy - q[1]),
                check_error=check,
            )
        )

    state = AlignmentState(
        has_graph=True, transform=transform, points=points, tolerance_px=tolerance
    )
    n = len(points)
    if n == 0:
        state.messages.append(
            "Sem pontos: o grafo aparece com as coordenadas originais do CSV."
        )
        return state
    state.rms_px = math.sqrt(sum(p.residual ** 2 for p in points) / n)
    state.spread_ratio = (
        max(
            math.dist(p.plan, q.plan) for p in points for q in points
        ) / diagonal
    )
    if n < MIN_POINTS:
        state.status = "provisorio"
        state.messages.append(
            f"Com {n} ponto(s) não dá para medir a precisão: marque pelo menos "
            f"{MIN_POINTS}, espalhados pela planta."
        )
        return state
    state.max_check_px = max(p.check_error for p in points)
    worst = max(points, key=lambda p: p.check_error)
    if state.max_check_px > tolerance:
        state.status = "impreciso"
        state.messages.append(
            f"O ponto do nó {worst.node_id} erra {_px(worst.check_error)} quando "
            f"previsto pelos demais (tolerância {_px(tolerance)}). Confira se "
            "ele foi marcado no lugar certo."
        )
    elif state.spread_ratio < MIN_SPREAD_RATIO:
        state.status = "concentrado"
        state.messages.append(
            "Os pontos estão concentrados numa parte da planta: marque pontos "
            "também em regiões afastadas."
        )
    else:
        state.status = "valido"
    return state


# ---------------------------------------------------------------- edição


def set_point(
    session: Session,
    revision: EditionRevision,
    plan: FloorPlan,
    *,
    node_id: str,
    x: str | float,
    y: str | float,
) -> AlignmentPoint:
    """Marca (ou move) o ponto do nó [node_id] na planta."""
    _require_editable(revision)
    _require_same_revision(revision, plan)
    graph = graph_of(session, revision)
    if graph is None:
        raise RevisionDataError("Esta revisão ainda não tem cópia do grafo.")
    if node_id not in {n[0] for n in graph.nodes}:
        raise RevisionDataError(f"O nó {node_id} não existe no grafo desta revisão.")
    plan_x, plan_y = parse_position(x), parse_position(y)
    point = session.scalar(
        select(AlignmentPoint).where(
            AlignmentPoint.floor_plan_id == plan.id,
            AlignmentPoint.node_id == node_id,
        )
    )
    if point is None:
        point = AlignmentPoint(
            revision_id=revision.id, floor_plan_id=plan.id, node_id=node_id,
            plan_x=plan_x, plan_y=plan_y,
        )
        session.add(point)
    else:
        point.plan_x, point.plan_y = plan_x, plan_y
    session.flush()
    return point


def remove_point(
    session: Session, revision: EditionRevision, plan: FloorPlan, point_id: int
) -> None:
    _require_editable(revision)
    _require_same_revision(revision, plan)
    point = session.get(AlignmentPoint, point_id)
    if point is None or point.floor_plan_id != plan.id:
        raise RevisionDataError("Ponto não encontrado nesta planta.")
    session.delete(point)
    session.flush()


def state_json(state: AlignmentState) -> dict:
    t = state.transform
    return {
        "status": state.status,
        "statusLabel": STATUS_LABELS[state.status],
        "messages": state.messages,
        "transform": {
            "a": t.a, "b": t.b, "tx": t.tx, "ty": t.ty,
            "scale": t.scale, "rotationDeg": t.rotation_deg,
        },
        "tolerancePx": state.tolerance_px,
        "rmsPx": state.rms_px,
        "maxCheckPx": state.max_check_px,
        "spreadRatio": state.spread_ratio,
        "minPoints": MIN_POINTS,
        "points": [
            {
                "id": p.id, "nodeId": p.node_id, "label": p.label,
                "graph": list(p.graph), "plan": list(p.plan),
                "residualPx": p.residual, "checkErrorPx": p.check_error,
            }
            for p in state.points
        ],
    }
