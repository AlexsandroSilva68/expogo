"""Comparação entre duas revisões de uma edição (prévia antes de publicar).

Compara a revisão em preparação com a de referência (a publicada ou, se a
preparação veio de uma restauração, a revisão de origem dela) e lista, em
termos que o administrador reconhece:

- **estandes** adicionados, removidos e alterados (rótulo, planta,
  posição, nó de chegada), pelo código oficial do estande;
- **expositores** adicionados, removidos e alterados (nome, categoria,
  estandes), pelo código oficial ou, sem ele, pelo nome;
- **grafo**: nós e arestas adicionados, removidos e alterados (tipo,
  rótulo, coordenadas, extremidades, peso, via, sentido), com destaque para
  os pontos de interesse (POI, POI_WC, CONTROLE) e os corredores.

Só lê: nada aqui altera revisão alguma.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from sqlalchemy.orm import Session

from .editions import load_stand_links
from .graph_copy import graph_of
from .models import EditionRevision, RevisionStatus

POI_TYPES = {"POI", "POI_WC", "CONTROLE"}


@dataclass
class Change:
    key: str
    label: str
    kind: str  # "adicionado", "removido" ou "alterado"
    details: list[str] = field(default_factory=list)
    #: Posição relativa na planta (x, y de 0 a 1, id da planta da revisão
    #: nova), para o mapa.
    where: tuple[float, float, int] | None = None


@dataclass
class Section:
    title: str
    changes: list[Change]

    def count(self, kind: str) -> int:
        return sum(1 for c in self.changes if c.kind == kind)


@dataclass
class RevisionDiff:
    base: EditionRevision | None
    target: EditionRevision
    sections: list[Section]

    @property
    def total(self) -> int:
        return sum(len(s.changes) for s in self.sections)


def reference_of(target: EditionRevision) -> EditionRevision | None:
    """A revisão com que a preparação é comparada: a de origem (a
    publicada de quando foi criada, ou a restaurada) ou, sem origem
    conhecida, a publicada atual."""
    edition = target.edition
    by_id = {r.id: r for r in edition.revisions}
    if target.source_revision_id in by_id and by_id[target.source_revision_id] is not target:
        return by_id[target.source_revision_id]
    return next((r for r in edition.revisions
                 if r.status == RevisionStatus.PUBLICADA and r is not target), None)


def _fmt(value) -> str:
    if value is None or value == "":
        return "—"
    if isinstance(value, float):
        return f"{value:.1f}".replace(".", ",")
    return str(value)


def _stands(base: EditionRevision | None, target: EditionRevision) -> Section:
    def index(revision):
        if revision is None:
            return {}
        plans = {p.id: p.name for p in revision.floor_plans}
        return {s.code: (s, plans.get(s.floor_plan_id)) for s in revision.stands}

    old, new = index(base), index(target)
    changes = []
    for code in sorted(new.keys() - old.keys()):
        s, _ = new[code]
        changes.append(Change(code, f"Estande {code}", "adicionado",
                              where=_where(s)))
    for code in sorted(old.keys() - new.keys()):
        changes.append(Change(code, f"Estande {code}", "removido"))
    for code in sorted(old.keys() & new.keys()):
        (a, plan_a), (b, plan_b) = old[code], new[code]
        details = []
        if (a.label or "") != (b.label or ""):
            details.append(f"rótulo: {_fmt(a.label)} → {_fmt(b.label)}")
        if plan_a != plan_b:
            details.append(f"planta: {_fmt(plan_a)} → {_fmt(plan_b)}")
        if (a.pos_x, a.pos_y) != (b.pos_x, b.pos_y):
            details.append("posição: "
                           + ("sem posição" if a.pos_x is None else
                              f"({_fmt(a.pos_x)}; {_fmt(a.pos_y)})")
                           + " → "
                           + ("sem posição" if b.pos_x is None else
                              f"({_fmt(b.pos_x)}; {_fmt(b.pos_y)})"))
        if a.arrival_node_id != b.arrival_node_id:
            details.append(f"nó de chegada: {_fmt(a.arrival_node_id)} → "
                           f"{_fmt(b.arrival_node_id)}")
        if details:
            changes.append(Change(code, f"Estande {code}", "alterado", details,
                                  where=_where(b)))
    return Section("Estandes", changes)


def _where(stand) -> tuple[float, float, int] | None:
    if stand.pos_x is None or stand.pos_y is None or stand.floor_plan_id is None:
        return None
    return (stand.pos_x, stand.pos_y, stand.floor_plan_id)


def _exhibitors(base: EditionRevision | None, target: EditionRevision) -> Section:
    def index(revision):
        if revision is None:
            return {}
        out = {}
        for e in revision.exhibitors:
            key = e.external_code or f"nome:{e.name.strip().upper()}"
            out[key] = e
        return out

    old, new = index(base), index(target)

    def label(key, e):
        return f"{e.name} ({e.external_code})" if e.external_code else e.name

    changes = []
    for key in sorted(new.keys() - old.keys()):
        changes.append(Change(key, label(key, new[key]), "adicionado"))
    for key in sorted(old.keys() - new.keys()):
        changes.append(Change(key, label(key, old[key]), "removido"))
    for key in sorted(old.keys() & new.keys()):
        a, b = old[key], new[key]
        details = []
        if a.name != b.name:
            details.append(f"nome: {a.name} → {b.name}")
        if (a.category or "") != (b.category or ""):
            details.append(f"categoria: {_fmt(a.category)} → {_fmt(b.category)}")
        sa = sorted(s.code for s in a.stands)
        sb = sorted(s.code for s in b.stands)
        if sa != sb:
            details.append(f"estandes: {', '.join(sa) or '—'} → {', '.join(sb) or '—'}")
        if details:
            changes.append(Change(key, label(key, b), "alterado", details))
    return Section("Expositores", changes)


def _graph(session: Session, base: EditionRevision | None,
           target: EditionRevision) -> list[Section]:
    gb = graph_of(session, base) if base is not None else None
    gt = graph_of(session, target)
    nodes_a = {n[0]: n for n in (gb.nodes if gb else [])}
    nodes_b = {n[0]: n for n in (gt.nodes if gt else [])}
    edges_a = {e[0]: e for e in (gb.edges if gb else [])}
    edges_b = {e[0]: e for e in (gt.edges if gt else [])}

    pois, nodes = [], []
    for nid in sorted(nodes_b.keys() - nodes_a.keys()):
        n = nodes_b[nid]
        (pois if n[1] in POI_TYPES else nodes).append(
            Change(nid, f"{n[1]} {nid} {n[2]}".strip(), "adicionado"))
    for nid in sorted(nodes_a.keys() - nodes_b.keys()):
        n = nodes_a[nid]
        (pois if n[1] in POI_TYPES else nodes).append(
            Change(nid, f"{n[1]} {nid} {n[2]}".strip(), "removido"))
    for nid in sorted(nodes_a.keys() & nodes_b.keys()):
        a, b = nodes_a[nid], nodes_b[nid]
        details = []
        if a[1] != b[1]:
            details.append(f"tipo: {a[1]} → {b[1]}")
        if a[2] != b[2]:
            details.append(f"rótulo: {_fmt(a[2])} → {_fmt(b[2])}")
        if (a[3], a[4]) != (b[3], b[4]):
            details.append(f"coordenadas: ({_fmt(a[3])}; {_fmt(a[4])}) → "
                           f"({_fmt(b[3])}; {_fmt(b[4])})")
        if details:
            (pois if b[1] in POI_TYPES or a[1] in POI_TYPES else nodes).append(
                Change(nid, f"{b[1]} {nid} {b[2]}".strip(), "alterado", details))

    corridors, edges = [], []

    def bucket(e):
        return corridors if e[4] == "CORREDOR" else edges

    def elabel(e):
        return f"{e[4]} {e[0]}: {e[1]} ↔ {e[2]}"

    for eid in sorted(edges_b.keys() - edges_a.keys()):
        bucket(edges_b[eid]).append(Change(eid, elabel(edges_b[eid]), "adicionado"))
    for eid in sorted(edges_a.keys() - edges_b.keys()):
        bucket(edges_a[eid]).append(Change(eid, elabel(edges_a[eid]), "removido"))
    names = ("id", "origem", "destino", "peso", "tipo", "via", "sentido")
    for eid in sorted(edges_a.keys() & edges_b.keys()):
        a, b = edges_a[eid], edges_b[eid]
        details = [f"{names[i]}: {_fmt(a[i])} → {_fmt(b[i])}"
                   for i in range(1, min(len(a), len(b))) if a[i] != b[i]]
        if details:
            bucket(b).append(Change(eid, elabel(b), "alterado", details))
    return [Section("Pontos de interesse (POI, banheiros, controle)", pois),
            Section("Nós do grafo", nodes),
            Section("Corredores", corridors),
            Section("Outras arestas (acessos e portões)", edges)]


def compare(session: Session, target: EditionRevision,
            base: EditionRevision | None = None) -> RevisionDiff:
    base = base if base is not None else reference_of(target)
    for revision in (base, target):
        if revision is not None:
            load_stand_links(revision)
    sections = [_stands(base, target), _exhibitors(base, target),
                *_graph(session, base, target)]
    return RevisionDiff(base, target, sections)
