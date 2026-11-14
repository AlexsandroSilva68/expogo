"""Menu lateral do painel: as seções da revisão em contexto, com contagens e
um ponto onde há pendência. Só leitura."""

from __future__ import annotations

from dataclasses import dataclass

from sqlalchemy.orm import object_session

from .alignment import STATUS_LABELS, alignment_state
from .editions import latest_revision, load_stand_links, publication_issues
from .graph_copy import graph_of
from .issues import revision_base
from .models import Edition, EditionRevision
from .revision_data import is_positioned
from .route_validation import validate_routes
from .space_overview import menu_counts


@dataclass
class NavItem:
    label: str
    icon: str
    url: str
    note: str = ""
    alert: bool = False
    active: bool = False


@dataclass
class NavGroup:
    title: str | None
    items: list[NavItem]


@dataclass
class Sidebar:
    edition: Edition | None
    revision: EditionRevision | None
    groups: list[NavGroup]


def _int(value: int) -> str:
    return f"{value:,}".replace(",", ".")


def build_sidebar(path: str, context: dict) -> Sidebar:
    """Menu da página em [path]. Com uma edição (ou revisão) no contexto,
    mostra as seções dela; sem isso, só a lista de edições."""
    revision: EditionRevision | None = context.get("revision")
    edition: Edition | None = context.get("edition")
    if revision is None and edition is not None:
        revision = latest_revision(edition)
    if revision is not None:
        edition = revision.edition

    home = NavItem("Edições", "list", "/admin/edicoes",
                   active=path in ("/admin/edicoes", "/admin/edicoes/nova"))
    moderation = NavItem("Moderação do feed", "flag", "/admin/moderacao",
                         active=path.startswith("/admin/moderacao"))
    if revision is None or edition is None:
        return Sidebar(None, None, [NavGroup(None, [home, moderation])])

    session = object_session(revision)
    base = revision_base(revision)
    plans = list(revision.floor_plans)
    graph = graph_of(session, revision)
    load_stand_links(revision)
    stands = list(revision.stands)
    navigable = [s for s in stands if s.exhibitors]
    pending_places = any(
        not is_positioned(s) or not s.arrival_node_id or s.arrival_needs_review
        for s in navigable
    )
    issues = publication_issues(edition)
    route_alert = graph is not None and bool(validate_routes(session, revision).blocking)

    if graph is None or not plans:
        align_note, align_url, align_alert = "—", f"{base}/grafo", False
    else:
        states = [alignment_state(session, revision, p) for p in plans]
        valid = sum(1 for s in states if s.valid)
        if len(plans) == 1:
            align_note = STATUS_LABELS[states[0].status].lower()
            align_url = f"{base}/plantas/{plans[0].id}/alinhamento"
        else:
            align_note = f"{valid} de {len(plans)}"
            align_url = f"{base}/grafo"
        align_alert = valid < len(plans)

    main_plan = max(
        plans, key=lambda p: sum(1 for s in stands if s.floor_plan_id == p.id),
        default=None,
    )
    places_url = (
        f"{base}/plantas/{main_plan.id}/posicionar" if main_plan else f"{base}/plantas"
    )
    edition_url = f"/admin/edicoes/{edition.id}"
    # Acesso dos expositores (F6.2 / E3): uma consulta agregada.
    spaces_total, spaces_without_owner = menu_counts(session, edition)

    def item(label, icon, url, note="", alert=False, prefix=None):
        return NavItem(label, icon, url, note, alert,
                       active=path.startswith(prefix) if prefix else path == url)

    groups = [
        NavGroup(None, [item("Visão geral", "home", edition_url),
                        item("Indicadores", "target", f"{edition_url}/painel")]),
        NavGroup("Mapa", [
            item("Plantas", "map", f"{base}/plantas", _int(len(plans)),
                 prefix=None),
            item("Grafo", "graph", f"{base}/grafo",
                 f"{_int(graph.node_count)} nós" if graph else "—"),
            item("Alinhamento", "target", align_url, align_note, align_alert,
                 prefix=None),
            item("Rotas", "route", f"{base}/rotas", "—" if graph is None else "",
                 route_alert, prefix=f"{base}/rotas"),
        ]),
        NavGroup("Feira", [
            item("Estandes", "grid", f"{base}/estandes", _int(len(stands)),
                 prefix=f"{base}/estandes"),
            item("Expositores", "store", f"{base}/expositores",
                 _int(len(revision.exhibitors)), prefix=f"{base}/expositores"),
            item("Posições e chegadas", "pin", places_url, alert=pending_places),
            item("Acesso dos expositores", "key", f"{edition_url}/acessos",
                 _int(spaces_total), spaces_without_owner > 0,
                 prefix=f"{edition_url}/acessos"),
        ]),
        NavGroup("Edição", [
            item("Publicação", "flag", f"{edition_url}#publicacao", alert=bool(issues)),
            item("Diferenças da revisão", "list", f"{base}/diferencas"),
            item("Histórico", "settings", f"{edition_url}/historico"),
            item("Preparar nova edição", "copy", f"{edition_url}/duplicar"),
        ]),
    ]
    # Páginas que não têm item próprio acendem a seção mais próxima.
    by_label = {i.label: i for g in groups for i in g.items}
    if not any(i.active for i in by_label.values()):
        if "/alinhamento" in path:
            by_label["Alinhamento"].active = True
        elif "/posicionar" in path:
            by_label["Posições e chegadas"].active = True
        elif path.startswith(f"{base}/plantas"):
            by_label["Plantas"].active = True
    return Sidebar(edition, revision, [NavGroup(None, [home, moderation]), *groups])
