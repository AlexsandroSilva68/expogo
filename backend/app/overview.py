"""Visão geral de uma edição: prontidão, próximo passo, indicadores, roteiro
e a miniatura do mapa. Só leitura: tudo é calculado dos dados da revisão
mais recente, com as mesmas regras das pendências de publicação."""

from __future__ import annotations

from dataclasses import dataclass, field

from sqlalchemy.orm import Session

from .alignment import STATUS_LABELS, AlignmentState, alignment_state
from .editions import latest_revision, load_stand_links, publication_issues
from .graph_copy import graph_of
from .issues import Issue, revision_base
from .models import Edition, FloorPlan, RevisionStatus
from .revision_data import is_positioned


def _br(value: float, digits: int = 1) -> str:
    return f"{value:,.{digits}f}".replace(",", "X").replace(".", ",").replace("X", ".")


def _int(value: int) -> str:
    return f"{value:,}".replace(",", ".")


@dataclass
class Step:
    number: int
    title: str
    detail: str
    progress: float  # 0 a 1
    url: str
    cta: str
    state: str = "todo"  # done | doing | todo


@dataclass
class Kpi:
    label: str
    icon: str
    value: str
    total: str | None
    ratio: float
    hint: str
    tone: str = "blue"  # blue | amber


@dataclass
class MapPreview:
    plan: FloorPlan
    image_url: str
    editor_url: str
    edges_path: str
    dots: list[tuple[float, float, str]]  # x, y (pixels da planta), tom
    alignment: str


@dataclass
class Overview:
    base: str
    readiness: int
    steps: list[Step]
    next_step: Step | None
    kpis: list[Kpi]
    issues: list[Issue]
    map: MapPreview | None
    editor_url: str | None
    counts: dict = field(default_factory=dict)


def _graph_path(graph, state: AlignmentState) -> str:
    """Arestas da cópia do grafo levadas à planta pelo alinhamento, num
    único `path` SVG (coordenadas em pixels da planta)."""
    t = state.transform
    nodes = {n[0]: (n[3], n[4]) for n in graph.nodes}
    parts: list[str] = []
    for edge in graph.edges:
        edge_id, origin, target = edge[0], edge[1], edge[2]
        points = [nodes[origin], *graph.geometry.get(edge_id, []), nodes[target]]
        for i, (x, y) in enumerate(points):
            px, py = t.apply(x, y)
            parts.append(f"{'M' if i == 0 else 'L'}{px:.1f} {py:.1f}")
    return "".join(parts)


def edition_overview(session: Session, edition: Edition) -> Overview | None:
    revision = latest_revision(edition)
    if revision is None:
        return None
    base = revision_base(revision)
    plans = list(revision.floor_plans)
    graph = graph_of(session, revision)
    states = {p.id: alignment_state(session, revision, p) for p in plans}
    load_stand_links(revision)
    stands = list(revision.stands)
    exhibitors = list(revision.exhibitors)
    navigable = [s for s in stands if s.exhibitors]
    positioned = [s for s in stands if is_positioned(s)]
    unpositioned_targets = [s for s in navigable if not is_positioned(s)]
    without_arrival = [s for s in navigable if not s.arrival_node_id]
    to_review = [s for s in navigable if s.arrival_node_id and s.arrival_needs_review]
    ready = [
        s for s in navigable
        if is_positioned(s) and s.arrival_node_id and not s.arrival_needs_review
    ]
    with_stand = [e for e in exhibitors if e.stands]

    # Plantas que importam para o alinhamento: as que têm destinos; sem
    # destinos ainda, todas.
    target_plans = {s.floor_plan_id for s in navigable if s.floor_plan_id}
    relevant = [p for p in plans if p.id in target_plans] or plans
    aligned = [p for p in relevant if states[p.id].valid]

    # Planta principal: a que tem mais estandes (para a miniatura e atalhos).
    main_plan = max(
        plans, key=lambda p: sum(1 for s in stands if s.floor_plan_id == p.id),
        default=None,
    )
    editor_url = f"{base}/plantas/{main_plan.id}/posicionar" if main_plan else None
    alignment_url = (
        f"{base}/plantas/{relevant[0].id}/alinhamento"
        if graph is not None and len(relevant) == 1 else f"{base}/grafo"
    )

    # ------------------------------------------------------------ roteiro
    plan_detail = (
        f"{plans[0].name} · {plans[0].width} × {plans[0].height} px"
        if len(plans) == 1 else f"{len(plans)} plantas"
    ) if plans else "Envie a imagem da planta da feira."
    graph_detail = (
        f"{_int(graph.node_count)} nós · {_int(graph.edge_count)} arestas · "
        "cópia somente leitura"
        if graph else "Envie nos.csv e arestas.csv da base espacial."
    )
    if graph is None or not plans:
        align_detail = "Precisa da planta e da cópia do grafo."
        align_progress = 0.0
    elif len(relevant) == 1:
        st = states[relevant[0].id]
        align_detail = STATUS_LABELS[st.status]
        if st.points:
            align_detail += (
                f" · escala {_br(st.transform.scale, 3)} · rotação "
                f"{_br(st.transform.rotation_deg, 1)}°"
            )
        align_progress = 1.0 if st.valid else min(len(st.points), 3) / 3 * 0.9
    else:
        align_detail = f"{len(aligned)} de {len(relevant)} plantas com alinhamento válido"
        align_progress = len(aligned) / len(relevant)

    if not exhibitors:
        fair_detail = f"{len(stands)} estande(s) · importe os expositores"
        fair_progress = 0.0
    else:
        missing = len(exhibitors) - len(with_stand)
        fair_detail = (
            f"{len(stands)} estande(s) · {len(exhibitors)} expositor(es)"
            + (f" · {missing} sem estande" if missing else " · todos com estande")
        )
        fair_progress = len(with_stand) / len(exhibitors)

    if not navigable:
        place_detail = "Sem destinos ainda: vincule expositores a estandes."
        place_progress = 0.0
    else:
        bits = []
        if unpositioned_targets:
            bits.append(f"{len(unpositioned_targets)} sem posição")
        if without_arrival:
            bits.append(f"{len(without_arrival)} sem nó de chegada")
        if to_review:
            bits.append(f"{len(to_review)} a revisar")
        place_detail = " · ".join(bits) if bits else "Todos os destinos prontos"
        place_progress = len(ready) / len(navigable)

    steps = [
        Step(1, "Planta", plan_detail, 1.0 if plans else 0.0, f"{base}/plantas",
             "Ver" if plans else "Enviar"),
        Step(2, "Cópia do grafo", graph_detail, 1.0 if graph else 0.0,
             f"{base}/grafo", "Ver" if graph else "Enviar"),
        Step(3, "Alinhamento", align_detail, align_progress, alignment_url,
             "Ajustar" if align_progress == 1 else "Alinhar"),
        Step(4, "Estandes e expositores", fair_detail, fair_progress,
             f"{base}/expositores" if stands else f"{base}/estandes", "Continuar"),
        Step(5, "Posições e chegadas", place_detail, place_progress,
             editor_url or f"{base}/plantas", "Abrir"),
    ]
    first_open = next((s for s in steps if s.progress < 1), None)
    for s in steps:
        s.state = "done" if s.progress >= 1 else ("doing" if s is first_open else "todo")
    readiness = round(sum(s.progress for s in steps) / len(steps) * 100)

    next_step = None
    if first_open is not None:
        n = first_open.number
        if n == 1:
            text = "Enviar a planta da feira"
        elif n == 2:
            text = "Enviar a cópia do grafo"
        elif n == 3:
            text = "Alinhar a planta ao grafo"
        elif n == 4:
            text = (
                "Importar os expositores" if not exhibitors
                else "Cadastrar os estandes" if not stands
                else f"Vincular {len(exhibitors) - len(with_stand)} expositor(es) a estandes"
            )
        else:
            text = (
                f"Posicionar {len(unpositioned_targets)} estande(s) no mapa"
                if unpositioned_targets
                else f"Escolher {len(without_arrival)} nó(s) de chegada"
                if without_arrival
                else f"Revisar {len(to_review)} chegada(s)"
                if to_review else "Vincular expositores a estandes"
            )
        next_step = Step(n, text, first_open.detail, first_open.progress,
                         first_open.url, "Começar")

    # ------------------------------------------------------------ indicadores
    def ratio(a: int, b: int) -> float:
        return a / b if b else 0.0

    if graph is not None and len(relevant) == 1 and states[relevant[0].id].points:
        st = states[relevant[0].id]
        if st.max_check_px is not None:
            align_kpi = Kpi(
                "Alinhamento planta ↔ grafo", "target", _br(st.max_check_px),
                "px de erro", 1.0 if st.valid else 0.5,
                f"{len(st.points)} pontos · tolerância {_br(st.tolerance_px)} px · "
                f"{STATUS_LABELS[st.status].lower()}",
                "blue" if st.valid else "amber",
            )
        else:
            align_kpi = Kpi(
                "Alinhamento planta ↔ grafo", "target", str(len(st.points)),
                "ponto(s)", len(st.points) / 3 * 0.9,
                "Marque pelo menos 3 pontos para medir a precisão", "amber",
            )
    else:
        align_kpi = Kpi(
            "Alinhamento planta ↔ grafo", "target", str(len(aligned)),
            f"de {len(relevant)} planta(s)", ratio(len(aligned), len(relevant)),
            "válidas" if graph else "envie a cópia do grafo",
            "blue" if relevant and len(aligned) == len(relevant) else "amber",
        )
    kpis = [
        Kpi("Estandes no mapa", "grid", str(len(positioned)), f"de {len(stands)}",
            ratio(len(positioned), len(stands)),
            f"{len(stands) - len(positioned)} ainda sem posição" if stands
            else "nenhum estande cadastrado"),
        Kpi("Destinos com chegada", "pin", str(len(ready)), f"de {len(navigable)}",
            ratio(len(ready), len(navigable)),
            f"{len(to_review)} a revisar depois de mover" if to_review
            else "estandes com expositores"),
        Kpi("Expositores com estande", "store", str(len(with_stand)),
            f"de {len(exhibitors)}", ratio(len(with_stand), len(exhibitors)),
            f"{len(exhibitors) - len(with_stand)} sem estande vinculado"
            if exhibitors else "nenhum expositor importado",
            "blue" if exhibitors and len(with_stand) == len(exhibitors) else "amber"),
        align_kpi,
    ]

    # ------------------------------------------------------------ mapa
    preview = None
    if main_plan is not None:
        st = states[main_plan.id]
        dots = []
        for s in stands:
            if s.floor_plan_id != main_plan.id or not is_positioned(s):
                continue
            if not s.exhibitors:
                tone = "neutral"
            elif s.arrival_node_id and not s.arrival_needs_review:
                tone = "ok"
            else:
                tone = "warn"
            dots.append((s.pos_x * main_plan.width, s.pos_y * main_plan.height, tone))
        preview = MapPreview(
            plan=main_plan,
            image_url=f"{base}/plantas/{main_plan.id}/imagem",
            editor_url=f"{base}/plantas/{main_plan.id}/posicionar",
            edges_path=_graph_path(graph, st) if graph is not None else "",
            dots=dots,
            alignment=(
                STATUS_LABELS[st.status]
                + (f" · erro {_br(st.max_check_px)} px" if st.max_check_px is not None else "")
            ) if graph is not None else "Sem cópia do grafo",
        )

    return Overview(
        base=base,
        readiness=readiness,
        steps=steps,
        next_step=next_step,
        kpis=kpis,
        issues=publication_issues(edition),
        map=preview,
        editor_url=editor_url,
        counts={"done": sum(1 for s in steps if s.state == "done"), "total": len(steps)},
    )


def publication_step(edition: Edition, ov: Overview) -> Step:
    """Etapa 6 do roteiro: a publicação, verificável pelo estado real das
    revisões (sem tocar no serviço de publicação).

    - concluída: a revisão mais recente está publicada (nada em preparação);
    - em andamento: há revisão em preparação e as etapas 1 a 5 terminaram;
    - a fazer: há revisão em preparação com etapas pendentes.
    """
    revision = latest_revision(edition)
    published = next((r for r in edition.revisions
                      if r.status == RevisionStatus.PUBLICADA), None)
    if revision is not None and revision.status == RevisionStatus.PUBLICADA:
        return Step(6, "Publicação", f"Revisão {revision.package_version} no ar",
                    1.0, f"{ov.base}/pacote", "Ver pacote", "done")
    detail = (f"Revisão {revision.package_version} em preparação"
              + (f" · revisão {published.package_version} no ar" if published else ""))
    if ov.issues:
        detail += f" · {len(ov.issues)} pendência(s)"
    ready = all(s.state == "done" for s in ov.steps) and not ov.issues
    return Step(6, "Publicação", detail, 0.0, f"{ov.base}/pacote",
                "Publicar" if ready else "Ver pacote", "doing" if ready else "todo")


def roadmap(edition: Edition, ov: Overview) -> tuple[list[Step], int]:
    """As seis etapas (as cinco de preparação e a publicação) e quantas
    estão concluídas. É o progresso mostrado: só condições verificáveis."""
    steps = [*ov.steps, publication_step(edition, ov)]
    return steps, sum(1 for s in steps if s.state == "done")
