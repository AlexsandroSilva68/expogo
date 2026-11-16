"""Dados extras do Dashboard do Painel Administrativo (só leitura).

Complementa `admin_dashboard.build` com o que o autor pediu (2026-11-16):

- **por expositor:** rotas pedidas ("Como chegar"), navegações, chegadas
  confirmadas, favoritos, visitas planejadas e curtidas; Top 10 de cada um;
- **variação** de cada indicador em relação ao período anterior, de mesma
  duração;
- **horários de pico:** eventos por dia da semana × hora (Brasília);
- **categorias:** expositores e rotas por categoria;
- **feed:** publicações que mais levaram a um "Como chegar";
- **a feira em números:** contagens da base **publicada** (expositores,
  estandes, ruas, avenidas, cruzamentos, pontos de interesse, banheiros);
- **atividade recente:** convites, acessos, importações e publicações.

Tudo vem de registros gravados. Os eventos não identificam o visitante
(sem contagem de pessoas únicas), e **gastos nunca chegam ao servidor** —
o app promete isso ao visitante, então não há métrica de gastos.
"""

from __future__ import annotations

import csv
import io
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import datetime

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from . import metrics
from .editions import latest_revision
from .identity import as_utc
from .models import (
    AppUser,
    Edition,
    EditionRevision,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    MetricEvent,
    MetricKind,
    PackageExport,
    Publication,
    PublicationLike,
    RevisionStatus,
    SpaceEventKind,
    SpaceStatus,
    SpreadsheetImport,
)

#: Indicadores da faixa do topo (chave do evento → rótulo).
KPI_KINDS = {
    "rota_solicitada": "Rotas solicitadas",
    "navegacao_iniciada": "Navegações iniciadas",
    "chegada_confirmada": "Chegadas confirmadas",
    "favorito_adicionado": "Favoritos adicionados",
    "visita_marcada": "Visitas marcadas",
}

#: Eventos que contam como "uso do app" no mapa de horários de pico.
_ACTIVITY = {
    MetricKind.ROTA_SOLICITADA, MetricKind.NAVEGACAO_INICIADA,
    MetricKind.CHEGADA_CONFIRMADA, MetricKind.FAVORITO_ADICIONADO,
    MetricKind.VISITA_MARCADA,
}

WEEKDAYS = ["Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom"]

_SPACE_EVENT_LABELS = {
    SpaceEventKind.CRIADO: "Acesso criado",
    SpaceEventKind.HABILITADO: "Acesso habilitado",
    SpaceEventKind.SUSPENSO: "Acesso suspenso",
    SpaceEventKind.REABILITADO: "Acesso reabilitado",
    SpaceEventKind.CONVITE_EMITIDO: "Convite enviado",
    SpaceEventKind.CONVITE_REEMITIDO: "Convite reenviado",
    SpaceEventKind.CONVITE_REVOGADO: "Convite revogado",
    SpaceEventKind.ACESSO_REVOGADO: "Acesso revogado",
    SpaceEventKind.VALIDADE_DEFINIDA: "Validade alterada",
    SpaceEventKind.ASSOCIADO: "Cadastro associado",
    SpaceEventKind.DESASSOCIADO: "Cadastro desassociado",
}


@dataclass
class ExhibitorMetrics:
    code: str
    name: str
    category: str | None
    rotas: int = 0
    navegacoes: int = 0
    chegadas: int = 0
    favoritos: int = 0
    visitas: int = 0
    curtidas: int = 0

    @property
    def arrival_rate(self) -> float | None:
        """Chegadas por rota pedida, só com amostra mínima."""
        return self.chegadas / self.rotas if self.rotas >= metrics.MIN_JOURNEYS else None


@dataclass
class Kpi:
    key: str
    label: str
    value: int
    previous: int

    @property
    def delta(self) -> float | None:
        """Variação percentual sobre o período anterior; `None` sem base."""
        if self.previous == 0:
            return None
        return (self.value - self.previous) / self.previous * 100


@dataclass
class FairNumbers:
    package_version: int
    published_at: datetime | None
    exhibitors: int
    stands: int
    stands_linked: int
    ruas: int
    avenidas: int
    crossings: int
    pois: int
    pois_routable: int
    wcs: int
    wcs_routable: int
    categories: int


@dataclass
class Insights:
    kpis: list[Kpi]
    accounts: int
    accounts_new: int
    exhibitors: list[ExhibitorMetrics]
    tops: dict[str, list[ExhibitorMetrics]]
    heatmap: list[list[int]]
    heat_max: int
    categories: list[tuple[str, int, int]]
    top_posts: list[tuple[str, str, int]]
    access: list[tuple[str, int]]
    recent: list[tuple[datetime, str, str]]
    numbers: FairNumbers | None = None
    tops_labels: dict[str, str] = field(default_factory=dict)


# ------------------------------------------------------------ base publicada

_numbers_cache: dict[str, dict] = {}


def _published_counts(storage, export: PackageExport) -> dict | None:
    """Contagens dos CSVs do pacote publicado (imutável: guardadas por hash)."""
    cached = _numbers_cache.get(export.package_hash)
    if cached is not None:
        return cached
    from .package_export import FOLDER, PackageError, load_files

    wanted = {f"{FOLDER}/nos.csv", f"{FOLDER}/pois.csv", f"{FOLDER}/expositores.csv"}
    inventory = {p: i for p, i in export.files.items() if p in wanted}
    try:
        files = load_files(storage, inventory)
    except PackageError:
        return None

    def rows(name: str) -> list[dict]:
        data = files.get(f"{FOLDER}/{name}")
        return list(csv.DictReader(io.StringIO(data.decode("utf-8-sig")))) if data else []

    nodes = rows("nos.csv")
    node_ids = {n.get("id", "") for n in nodes}
    crossings = [n for n in nodes if n.get("tipo") == "CRUZAMENTO"]
    pois = rows("pois.csv")
    wcs = [p for p in pois if (p.get("id_poi") or "").startswith("WC")]
    others = [p for p in pois if not (p.get("id_poi") or "").startswith("WC")]
    expositores = rows("expositores.csv")
    counts = {
        "catalog": [
            (e["id_expositor"], e.get("nome") or e["id_expositor"], e.get("categoria") or None)
            for e in expositores if e.get("id_expositor")
        ],
        "ruas": len({c["rua"] for c in crossings if c.get("rua")}),
        "avenidas": len({c["avenida"] for c in crossings if c.get("avenida")}),
        "crossings": len(crossings),
        "pois": len(others),
        "pois_routable": sum(1 for p in others if f"I|{p['id_poi']}" in node_ids),
        "wcs": len(wcs),
        "wcs_routable": sum(1 for p in wcs if f"W|{p['id_poi']}" in node_ids),
        "categories": len({e["categoria"] for e in expositores if e.get("categoria")}),
    }
    _numbers_cache[export.package_hash] = counts
    return counts


def _published(session: Session, storage, edition: Edition):
    """A revisão publicada, o pacote dela e as contagens dos CSVs."""
    from .package_export import published_export_of

    published = next((r for r in edition.revisions
                      if r.status == RevisionStatus.PUBLICADA), None)
    if published is None or storage is None:
        return None, None, None
    export = published_export_of(session, published)
    counts = _published_counts(storage, export) if export is not None else None
    return published, export, counts


def fair_numbers(session: Session, storage, edition: Edition) -> FairNumbers | None:
    """A feira em números, pela revisão **publicada** (a que o app usa):
    expositores e categorias do próprio pacote; estandes do painel."""
    from .editions import load_stand_links

    published, export, counts = _published(session, storage, edition)
    if counts is None:
        return None
    load_stand_links(published)
    stands = list(published.stands)
    numbers = {k: v for k, v in counts.items() if k != "catalog"}
    return FairNumbers(
        package_version=published.package_version,
        published_at=export.published_at,
        exhibitors=len(counts["catalog"]),
        stands=len(stands),
        stands_linked=sum(1 for s in stands if s.exhibitors),
        **numbers,
    )


# --------------------------------------------------------------- principal


def build(session: Session, edition: Edition, period: metrics.Period,
          storage=None) -> Insights:
    revision = latest_revision(edition)
    # Cadastro dos expositores: o do painel (revisão mais recente); sem ele,
    # o do pacote publicado — o mesmo que o app usa.
    catalog = {
        e.external_code: (e.name, e.category)
        for e in (revision.exhibitors if revision else [])
        if e.external_code
    }
    if not catalog:
        _rev, _exp, counts = _published(session, storage, edition)
        if counts is not None:
            catalog = {code: (name, category) for code, name, category in counts["catalog"]}
    start, end = period.start_utc, period.end_utc
    span = end - start

    # ---- eventos do período e do anterior (mesma duração)
    events = session.execute(
        select(MetricEvent.kind, MetricEvent.occurred_at, MetricEvent.exhibitor_code,
               MetricEvent.publication_id)
        .where(MetricEvent.edition_id == edition.id,
               MetricEvent.occurred_at >= start, MetricEvent.occurred_at < end)
    ).all()
    previous = Counter(dict(session.execute(
        select(MetricEvent.kind, func.count())
        .where(MetricEvent.edition_id == edition.id,
               MetricEvent.occurred_at >= start - span, MetricEvent.occurred_at < start)
        .group_by(MetricEvent.kind)
    ).all()))

    by_code: dict[str, ExhibitorMetrics] = {}

    def row(code: str) -> ExhibitorMetrics:
        if code not in by_code:
            name, category = catalog.get(code, (code, None))
            by_code[code] = ExhibitorMetrics(code, name, category)
        return by_code[code]

    current = Counter()
    heat = [[0] * 24 for _ in range(7)]
    post_routes: Counter[int] = Counter()
    field_of = {
        MetricKind.ROTA_SOLICITADA: "rotas",
        MetricKind.NAVEGACAO_INICIADA: "navegacoes",
        MetricKind.CHEGADA_CONFIRMADA: "chegadas",
        MetricKind.FAVORITO_ADICIONADO: "favoritos",
        MetricKind.VISITA_MARCADA: "visitas",
    }
    for kind, occurred, code, publication_id in events:
        current[kind] += 1
        attr = field_of.get(kind)
        if attr and code:
            r = row(code)
            setattr(r, attr, getattr(r, attr) + 1)
        if kind in _ACTIVITY:
            local = as_utc(occurred).astimezone(metrics.BRT)
            heat[local.weekday()][local.hour] += 1
        if kind == MetricKind.ROTA_SOLICITADA and publication_id:
            post_routes[publication_id] += 1

    kpis = [Kpi(k, label, current[MetricKind(k)], previous.get(MetricKind(k), 0))
            for k, label in KPI_KINDS.items()]

    # ---- curtidas por expositor (publicação → acesso → cadastro)
    from .exhibitor_access import linked_exhibitor

    spaces = list(session.scalars(select(ExhibitorSpace).where(
        ExhibitorSpace.edition_id == edition.id)))
    code_of_space: dict[int, str | None] = {}
    for space in spaces:
        ex = linked_exhibitor(session, space, revision) if revision else None
        code_of_space[space.id] = ex.external_code if ex else None
    likes = session.execute(
        select(Publication.space_id, func.count())
        .join(PublicationLike, PublicationLike.publication_id == Publication.id)
        .where(Publication.edition_id == edition.id,
               PublicationLike.created_at >= start, PublicationLike.created_at < end)
        .group_by(Publication.space_id)
    ).all()
    for space_id, n in likes:
        code = code_of_space.get(space_id)
        if code:
            row(code).curtidas += n

    exhibitors = sorted(by_code.values(), key=lambda r: (-r.rotas, r.name))
    labels = {
        "rotas": "Mais procurados",
        "chegadas": "Mais chegadas",
        "favoritos": "Mais favoritados",
        "visitas": "Mais planejados",
        "curtidas": "Mais curtidos",
    }
    tops = {
        key: sorted([r for r in exhibitors if getattr(r, key) > 0],
                    key=lambda r, k=key: (-getattr(r, k), r.name))[:10]
        for key in labels
    }

    # ---- categorias: expositores cadastrados e rotas no período
    per_category: dict[str, list[int]] = defaultdict(lambda: [0, 0])
    for _name, category in catalog.values():
        per_category[category or "Sem categoria"][0] += 1
    for r in exhibitors:
        per_category[r.category or "Sem categoria"][1] += r.rotas
    categories = sorted(((c, n, rt) for c, (n, rt) in per_category.items()),
                        key=lambda t: (-t[1], t[0]))

    # ---- publicações que mais levaram a um "Como chegar"
    top_posts = []
    if post_routes:
        posts = {p.id: p for p in session.scalars(
            select(Publication).where(Publication.id.in_(list(post_routes))))}
        names = {s.id: s.display_name for s in spaces}
        for pid, n in post_routes.most_common(5):
            p = posts.get(pid)
            if p is not None:
                top_posts.append((p.title, names.get(p.space_id, "—"), n))

    # ---- situação dos acessos das empresas
    from . import access_validity as validity
    from . import space_overview

    counts = space_overview.access_overview(session, edition).counts
    expired = sum(1 for s in spaces if validity.is_expired(s))
    access = [
        ("Ativos", counts.active),
        ("Convite pendente", counts.pending_invitations),
        ("Sem responsável", counts.without_owner),
        ("Expirados", expired),
        ("Suspensos", counts.suspended),
    ]

    # ---- contas no app (todas as edições; o app é um só)
    accounts = session.scalar(select(func.count()).select_from(AppUser).where(
        AppUser.email_verified_at.is_not(None), AppUser.is_active.is_(True))) or 0
    accounts_new = session.scalar(select(func.count()).select_from(AppUser).where(
        AppUser.email_verified_at.is_not(None),
        AppUser.created_at >= start, AppUser.created_at < end)) or 0

    # ---- atividade recente
    recent: list[tuple[datetime, str, str]] = []
    for ev in session.scalars(
            select(ExhibitorSpaceEvent)
            .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorSpaceEvent.space_id)
            .where(ExhibitorSpace.edition_id == edition.id)
            .order_by(ExhibitorSpaceEvent.created_at.desc()).limit(8)):
        label = _SPACE_EVENT_LABELS.get(ev.kind, ev.kind.value)
        who = ev.exhibitor_name or ev.email or ""
        recent.append((as_utc(ev.created_at), label, who))
    revision_ids = [r.id for r in edition.revisions]
    if revision_ids:
        for imp in session.scalars(
                select(SpreadsheetImport)
                .where(SpreadsheetImport.revision_id.in_(revision_ids),
                       SpreadsheetImport.applied_at.is_not(None))
                .order_by(SpreadsheetImport.applied_at.desc()).limit(4)):
            recent.append((as_utc(imp.applied_at), "Planilha importada", imp.filename))
        for exp in session.scalars(
                select(PackageExport)
                .where(PackageExport.revision_id.in_(revision_ids),
                       PackageExport.published_at.is_not(None))
                .order_by(PackageExport.published_at.desc()).limit(4)):
            recent.append((as_utc(exp.published_at), "Publicado no app",
                           f"revisão {exp.package_version}"))
    recent.sort(key=lambda t: t[0], reverse=True)

    return Insights(
        kpis=kpis,
        accounts=accounts,
        accounts_new=accounts_new,
        exhibitors=exhibitors,
        tops=tops,
        tops_labels=labels,
        heatmap=heat,
        heat_max=max((v for line in heat for v in line), default=0),
        categories=categories,
        top_posts=top_posts,
        access=access,
        recent=recent[:8],
        numbers=fair_numbers(session, storage, edition) if storage is not None else None,
    )
