"""Indicadores gerais de uma edição (Painel Administrativo).

Tudo vem de registros gravados; sem registros, zero (ou ausência de
dados, na taxa de conclusão). As métricas seguem os contratos já
implementados (`app/metrics.py`): eventos enviados pelo app com a sessão de
uma conta verificada, taxa só com jornadas correlacionadas e amostra
mínima. Uma chegada confirmada é a confirmação do visitante no último
checkpoint, **não** comprovação de visita física.
"""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
from datetime import date

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from . import metrics
from .editions import latest_revision, load_stand_links, revision_issues
from .identity import as_utc
from .models import (
    Edition,
    ExhibitorSpace,
    MetricEvent,
    MetricKind,
    Publication,
    PublicationComment,
    PublicationLike,
    PublicationStatus,
    SpaceStatus,
)


@dataclass
class EditionDashboard:
    period: metrics.Period
    exhibitors: int
    stands: int
    stands_linked: int
    spaces_total: int
    spaces_active: int
    pending_issues: int
    revisions: int
    publications_live: int
    publications_total: int
    publications_moderated: int
    likes: int
    comments: int
    totals: dict[str, int]
    journeys_started: int
    journeys_completed: int
    completion_rate: float | None
    days: list[date]
    series: dict[str, list[int]]
    top_spaces: list[tuple[str, int]]


def build(session: Session, edition: Edition, period: metrics.Period) -> EditionDashboard:
    revision = latest_revision(edition)
    if revision is not None:
        load_stand_links(revision)
    stands = list(revision.stands) if revision else []
    spaces = list(session.scalars(select(ExhibitorSpace).where(
        ExhibitorSpace.edition_id == edition.id)))
    space_names = {s.id: s.display_name for s in spaces}
    pubs = list(session.scalars(select(Publication).where(
        Publication.edition_id == edition.id, Publication.deleted_at.is_(None))))
    pub_ids = [p.id for p in pubs]
    start, end = period.start_utc, period.end_utc

    likes_rows = session.execute(
        select(PublicationLike.created_at).where(
            PublicationLike.publication_id.in_(pub_ids),
            PublicationLike.created_at >= start, PublicationLike.created_at < end)
    ).all() if pub_ids else []
    comments = session.scalar(
        select(func.count()).select_from(PublicationComment).where(
            PublicationComment.publication_id.in_(pub_ids),
            PublicationComment.deleted_at.is_(None),
            PublicationComment.created_at >= start, PublicationComment.created_at < end)
    ) if pub_ids else 0

    events = session.execute(
        select(MetricEvent.kind, MetricEvent.occurred_at, MetricEvent.space_id)
        .where(MetricEvent.edition_id == edition.id,
               MetricEvent.occurred_at >= start, MetricEvent.occurred_at < end)
    ).all()
    days = period.days()
    index = {d: n for n, d in enumerate(days)}
    # Séries diárias. Favoritos e visitas marcadas entram no Dashboard; as
    # demais são as de antes (mesmo cálculo).
    series = {k: [0] * len(days) for k in (
        "rota_solicitada", "navegacao_iniciada", "chegada_confirmada", "curtidas",
        "favorito_adicionado", "visita_marcada")}
    totals = Counter({k.value: 0 for k in MetricKind})
    routes_by_space: Counter[int] = Counter()
    for kind, occurred, space_id in events:
        totals[kind.value] += 1
        n = index.get(as_utc(occurred).astimezone(metrics.BRT).date())
        if n is not None and kind.value in series:
            series[kind.value][n] += 1
        if kind == MetricKind.ROTA_SOLICITADA:
            routes_by_space[space_id] += 1
    for (created,) in likes_rows:
        n = index.get(as_utc(created).astimezone(metrics.BRT).date())
        if n is not None:
            series["curtidas"][n] += 1

    started = completed = 0
    for space in spaces:
        s, c = metrics.completion(session, space, period)
        started += s
        completed += c
    return EditionDashboard(
        period=period,
        exhibitors=len(revision.exhibitors) if revision else 0,
        stands=len(stands),
        stands_linked=sum(1 for s in stands if s.exhibitors),
        spaces_total=len(spaces),
        spaces_active=sum(1 for s in spaces if s.status == SpaceStatus.ATIVO),
        pending_issues=len(revision_issues(session, revision)) if revision else 0,
        revisions=len(edition.revisions),
        publications_live=sum(1 for p in pubs if p.status == PublicationStatus.PUBLICADA),
        publications_total=len(pubs),
        publications_moderated=sum(1 for p in pubs if p.moderated_at is not None),
        likes=len(likes_rows),
        comments=comments or 0,
        totals=dict(totals),
        journeys_started=started,
        journeys_completed=completed,
        completion_rate=(completed / started) if started >= metrics.MIN_JOURNEYS else None,
        days=days,
        series=series,
        top_spaces=[(space_names.get(sid, "—"), n)
                    for sid, n in routes_by_space.most_common(10)],
    )
