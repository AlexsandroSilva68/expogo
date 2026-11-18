"""Métricas de interesse por expositor: recebimento e agregação.

**Recebimento** ([ingest]). O app envia lotes de eventos, inclusive os
guardados offline e enviados depois, **autenticado** pela sessão do app de
uma conta verificada (auditoria do painel, P2): envio anônimo é recusado,
e nada que o cliente informe (e-mail, id de aparelho) vale como prova. A
conta autentica o envio e limita o volume, mas não é gravada no evento.
Cada evento traz um `event_id`
(UUID gerado no aparelho), o tipo, o código do expositor no pacote (ex.:
``EXP201``), o momento original (`occurred_at`) e, opcionalmente, a
publicação de origem. O servidor:

- confere o formato de tudo e recusa o que não reconhece (sem guardar);
- associa o código ao **espaço** do expositor na edição, pela associação
  explícita feita pelo administrador (`exhibitor_space_links`); código sem
  espaço é recusado;
- grava o momento original e o de recebimento, e recusa momentos no futuro
  ou antigos demais;
- deduplica pelo `event_id`: reenviar o mesmo lote não conta duas vezes.

O que **não** é feito, de propósito: não há identificação do visitante
(nada de aparelho, conta ou IP gravado no evento), então não se contam
visitantes únicos; e `chegada_confirmada` é o toque em "Cheguei aqui" no
checkpoint final, não prova de presença física no estande.

**Taxa de conclusão.** Só com jornadas correlacionadas: a
`navegacao_iniciada` e a `chegada_confirmada` da mesma rota levam o mesmo
`journey_id` (UUID gerado no aparelho ao iniciar a rota). A coorte é a das
jornadas **iniciadas** no período (pelo momento original do início); conta
como concluída a que tem chegada da mesma jornada, mesmo que a chegada
tenha ocorrido depois do fim do período ou chegado depois, offline. Por
isso a taxa de um período pode subir quando eventos atrasados chegam.
Eventos sem jornada entram nas contagens, nunca na taxa. Com menos de
[MIN_JOURNEYS] jornadas, não há taxa (ausência de dados, não um
percentual enganoso).

**Agregação** ([dashboard]). Contagens por tipo e por dia (horário de
Brasília) no período, mais curtidas, comentários e publicações. Tudo vem
dos registros gravados; sem registros, o resultado é zero.
"""

from __future__ import annotations

import re
import uuid
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta, timezone

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from . import account_throttle as throttle
from .access_errors import AccessError
from .identity import as_utc
from .models import (
    Edition,
    EditionStatus,
    Exhibitor,
    EditionRevision,
    ExhibitorSpace,
    ExhibitorSpaceLink,
    MetricEvent,
    MetricKind,
    Publication,
    PublicationComment,
    PublicationLike,
    PublicationStatus,
    utcnow,
)

#: Horário de Brasília (sem horário de verão desde 2019).
BRT = timezone(timedelta(hours=-3), "BRT")

MAX_BATCH = 200
#: Tolerância para o relógio do aparelho adiantado.
FUTURE_TOLERANCE = timedelta(minutes=10)
#: Eventos guardados offline por mais tempo que isso são recusados.
MAX_AGE = timedelta(days=90)
INGEST_IP = throttle.Rule("metricas_ip", 120, timedelta(minutes=10))
INGEST_ACCOUNT = throttle.Rule("metricas_conta", 60, timedelta(minutes=10))
#: Amostra mínima de jornadas para mostrar a taxa de conclusão.
MIN_JOURNEYS = 5

_CODE = re.compile(r"^[A-Z0-9][A-Z0-9_-]{0,31}$")


@dataclass
class IngestResult:
    accepted: int = 0
    duplicates: int = 0
    rejected: list[dict[str, str]] = field(default_factory=list)

    def payload(self) -> dict[str, object]:
        return {"accepted": self.accepted, "duplicates": self.duplicates,
                "rejected": self.rejected}


def _parse_time(value: object) -> datetime | None:
    if not isinstance(value, str) or len(value) > 40:
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None:
        return None  # sem fuso, o momento é ambíguo
    return parsed.astimezone(timezone.utc)


def _parse_uuid(value: object) -> str | None:
    if not isinstance(value, str) or len(value) != 36:
        return None
    try:
        return str(uuid.UUID(value))
    except ValueError:
        return None


def _edition(session: Session, slug: str) -> Edition:
    edition = session.scalar(select(Edition).where(Edition.slug == slug))
    if edition is None:
        raise AccessError(404, "edition_not_found", "Edição não encontrada.")
    if edition.status == EditionStatus.ARQUIVADA:
        raise AccessError(409, "edition_archived", "A edição está arquivada.")
    return edition


def _spaces_by_code(session: Session, edition: Edition, codes: set[str]) -> dict[str, int]:
    """Código do expositor → espaço, pela associação explícita feita pelo
    administrador em qualquer revisão da edição. Um código ligado a mais de
    um espaço é ambíguo e fica de fora (recusado)."""
    if not codes:
        return {}
    rows = session.execute(
        select(Exhibitor.external_code, ExhibitorSpaceLink.space_id)
        .join(ExhibitorSpaceLink, ExhibitorSpaceLink.exhibitor_id == Exhibitor.id)
        .join(EditionRevision, EditionRevision.id == Exhibitor.revision_id)
        .where(EditionRevision.edition_id == edition.id,
               Exhibitor.external_code.in_(sorted(codes)))
    ).all()
    found: dict[str, set[int]] = defaultdict(set)
    for code, space_id in rows:
        found[code].add(space_id)
    return {code: next(iter(ids)) for code, ids in found.items() if len(ids) == 1}


def ingest(session: Session, edition_slug: str, events: list, ip: str,
           account_id: int) -> IngestResult:
    """[account_id]: a conta da sessão do app que enviou (já autenticada
    pela rota). Só limita o volume; não é gravada nos eventos."""
    account = str(account_id)
    if throttle.is_blocked(session, (INGEST_IP, ip), (INGEST_ACCOUNT, account)):
        raise AccessError(429, "too_many_requests",
                          "Muitos envios em pouco tempo. Tente mais tarde.", persist=True)
    throttle.record(session, (INGEST_IP, ip), (INGEST_ACCOUNT, account))
    if not isinstance(events, list) or len(events) > MAX_BATCH:
        raise AccessError(422, "invalid_batch",
                          f"Envie uma lista com até {MAX_BATCH} eventos.")
    edition = _edition(session, edition_slug)
    now = utcnow()
    result = IngestResult()

    parsed: list[dict] = []
    seen: set[str] = set()
    for raw in events:
        raw = raw if isinstance(raw, dict) else {}
        event_id = _parse_uuid(raw.get("event_id"))
        label = event_id or str(raw.get("event_id"))[:36]

        def reject(reason: str) -> None:
            result.rejected.append({"event_id": label, "reason": reason})

        if event_id is None:
            reject("event_id_invalido")
            continue
        if event_id in seen:
            result.duplicates += 1
            continue
        seen.add(event_id)
        try:
            kind = MetricKind(raw.get("kind"))
        except ValueError:
            reject("tipo_invalido")
            continue
        code = raw.get("exhibitor_code")
        if not isinstance(code, str) or not _CODE.match(code.strip().upper()):
            reject("expositor_invalido")
            continue
        occurred = _parse_time(raw.get("occurred_at"))
        if occurred is None:
            reject("momento_invalido")
            continue
        if occurred > now + FUTURE_TOLERANCE:
            reject("momento_no_futuro")
            continue
        if occurred < now - MAX_AGE:
            reject("momento_antigo")
            continue
        publication = raw.get("publication_id")
        if publication is not None and (
            not isinstance(publication, str) or not 1 <= len(publication) <= 32
        ):
            reject("publicacao_invalida")
            continue
        journey = None
        if raw.get("journey_id") is not None:
            journey = _parse_uuid(raw.get("journey_id"))
            if journey is None:
                reject("jornada_invalida")
                continue
        parsed.append({"event_id": event_id, "kind": kind,
                       "code": code.strip().upper(), "occurred_at": occurred,
                       "publication": publication, "journey": journey})

    spaces = _spaces_by_code(session, edition, {p["code"] for p in parsed})
    publication_ids = {p["publication"] for p in parsed if p["publication"]}
    publications = {
        row.public_id: row for row in session.scalars(
            select(Publication).where(Publication.public_id.in_(sorted(publication_ids)),
                                      Publication.edition_id == edition.id)
        )
    } if publication_ids else {}
    existing = set(session.scalars(
        select(MetricEvent.event_id).where(
            MetricEvent.event_id.in_([p["event_id"] for p in parsed]))
    )) if parsed else set()

    for item in parsed:
        if item["event_id"] in existing:
            result.duplicates += 1
            continue
        space_id = spaces.get(item["code"])
        if space_id is None:
            result.rejected.append({"event_id": item["event_id"],
                                    "reason": "expositor_sem_espaco"})
            continue
        publication_pk = None
        if item["publication"]:
            pub = publications.get(item["publication"])
            if pub is None or pub.space_id != space_id:
                result.rejected.append({"event_id": item["event_id"],
                                        "reason": "publicacao_invalida"})
                continue
            publication_pk = pub.id
        try:
            with session.begin_nested():
                session.add(MetricEvent(
                    event_id=item["event_id"], kind=item["kind"],
                    edition_id=edition.id, space_id=space_id,
                    exhibitor_code=item["code"], publication_id=publication_pk,
                    journey_id=item["journey"],
                    occurred_at=item["occurred_at"], received_at=now,
                ))
                session.flush()
        except IntegrityError:
            # Envio simultâneo do mesmo evento: o outro já gravou.
            result.duplicates += 1
            continue
        result.accepted += 1
    return result


# ------------------------------------------------------------ agregação


#: "5": a duração típica de uma feira (o padrão dos dashboards).
PERIODS = {"5": 5, "7": 7, "30": 30, "90": 90}


@dataclass(frozen=True)
class Period:
    start: date  # inclusivo, horário de Brasília
    end: date    # inclusivo
    key: str     # "7", "30", "90", "tudo" ou "personalizado"

    @property
    def start_utc(self) -> datetime:
        return datetime.combine(self.start, datetime.min.time(), BRT).astimezone(timezone.utc)

    @property
    def end_utc(self) -> datetime:
        return datetime.combine(self.end + timedelta(days=1), datetime.min.time(),
                                BRT).astimezone(timezone.utc)

    def days(self) -> list[date]:
        return [self.start + timedelta(days=n) for n in range((self.end - self.start).days + 1)]


def today_brt() -> date:
    return utcnow().astimezone(BRT).date()


def period_from(key: str | None, start: str | None, end: str | None,
                first_day: date) -> Period:
    """Período do filtro. "tudo" começa na criação do espaço; datas
    personalizadas inválidas voltam ao padrão de 30 dias."""
    today = today_brt()
    if key == "personalizado":
        try:
            a, b = date.fromisoformat(start or ""), date.fromisoformat(end or "")
            if a <= b and (b - a).days <= 366:
                return Period(a, b, key)
        except ValueError:
            pass
        key = "5"
    if key == "tudo":
        return Period(min(first_day, today), today, key)
    days = PERIODS.get(key or "5", 5)
    return Period(today - timedelta(days=days - 1), today, key if key in PERIODS else "5")


def quick_periods(period: "Period") -> list[tuple[str, str, bool]]:
    """Atalhos do filtro dos dashboards: (rótulo, query string, ativo).
    Hoje e Ontem são períodos personalizados de um dia."""
    today = today_brt()
    weekdays = ("Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom")

    def one_day(d):
        return f"?periodo=personalizado&inicio={d.isoformat()}&fim={d.isoformat()}"

    def is_day(d):
        return period.key == "personalizado" and period.start == period.end == d

    # A feira dura no máximo 5 dias: a feira toda e cada um dos dias.
    days = [today - timedelta(days=n) for n in range(4, -1, -1)]
    return [("Feira toda", "?periodo=5", period.key == "5")] + [
        (("Hoje" if d == today else f"{weekdays[d.weekday()]} {d.strftime('%d/%m')}"),
         one_day(d), is_day(d))
        for d in days
    ]


def _local_day(value: datetime) -> date:
    return as_utc(value).astimezone(BRT).date()


@dataclass
class PublicationStats:
    publication: Publication
    likes: int
    comments: int
    route_requests: int


@dataclass
class Dashboard:
    period: Period
    totals: dict[str, int]
    #: Taxa só com jornadas correlacionadas ([completion]); `None` sem
    #: amostra suficiente.
    completion_rate: float | None
    journeys_started: int
    journeys_completed: int
    likes: int
    comments: int
    publications_published: int
    publications_total: int
    series: dict[str, list[int]]
    days: list[date]
    per_publication: list[PublicationStats]

    @property
    def has_data(self) -> bool:
        return any(self.totals.values()) or self.likes or self.comments


def completion(session: Session, space: ExhibitorSpace, period: Period) -> tuple[int, int]:
    """(jornadas iniciadas no período, das quais concluídas).

    Coorte: `journey_id` distintos com `navegacao_iniciada` cujo **início**
    (o primeiro, pelo momento original) cai no período. Concluída: existe
    `chegada_confirmada` da mesma jornada e do mesmo espaço com momento
    igual ou posterior ao início, em qualquer data (chegada depois do fim
    do período, ou recebida depois, offline, conta). Eventos sem jornada
    ficam de fora. Uma chegada sem início correspondente não conta."""
    starts = dict(session.execute(
        select(MetricEvent.journey_id, func.min(MetricEvent.occurred_at))
        .where(MetricEvent.space_id == space.id,
               MetricEvent.kind == MetricKind.NAVEGACAO_INICIADA,
               MetricEvent.journey_id.is_not(None))
        .group_by(MetricEvent.journey_id)
    ).all())
    cohort = {j: as_utc(t) for j, t in starts.items()
              if period.start_utc <= as_utc(t) < period.end_utc}
    if not cohort:
        return 0, 0
    arrivals = session.execute(
        select(MetricEvent.journey_id, MetricEvent.occurred_at)
        .where(MetricEvent.space_id == space.id,
               MetricEvent.kind == MetricKind.CHEGADA_CONFIRMADA,
               MetricEvent.journey_id.in_(sorted(cohort)))
    ).all()
    done = {j for j, t in arrivals if as_utc(t) >= cohort[j]}
    return len(cohort), len(done)


def dashboard(session: Session, space: ExhibitorSpace, period: Period) -> Dashboard:
    start, end = period.start_utc, period.end_utc
    events = session.execute(
        select(MetricEvent.kind, MetricEvent.occurred_at, MetricEvent.publication_id)
        .where(MetricEvent.space_id == space.id,
               MetricEvent.occurred_at >= start, MetricEvent.occurred_at < end)
    ).all()
    totals = Counter({kind.value: 0 for kind in MetricKind})
    days = period.days()
    index = {d: n for n, d in enumerate(days)}
    series = {k: [0] * len(days) for k in (
        "rota_solicitada", "navegacao_iniciada", "chegada_confirmada", "curtidas")}
    routes_by_pub: Counter[int] = Counter()
    for kind, occurred, publication_id in events:
        totals[kind.value] += 1
        n = index.get(_local_day(occurred))
        if n is not None and kind.value in series:
            series[kind.value][n] += 1
        if publication_id and kind == MetricKind.ROTA_SOLICITADA:
            routes_by_pub[publication_id] += 1

    publications = list(session.scalars(
        select(Publication).where(Publication.space_id == space.id,
                                  Publication.deleted_at.is_(None))
        .order_by(Publication.published_at.desc().nullslast(), Publication.id.desc())
    ))
    ids = [p.id for p in publications]
    likes_rows = session.execute(
        select(PublicationLike.publication_id, PublicationLike.created_at)
        .where(PublicationLike.publication_id.in_(ids),
               PublicationLike.created_at >= start, PublicationLike.created_at < end)
    ).all() if ids else []
    comment_rows = session.execute(
        select(PublicationComment.publication_id, func.count())
        .where(PublicationComment.publication_id.in_(ids),
               PublicationComment.deleted_at.is_(None),
               PublicationComment.created_at >= start, PublicationComment.created_at < end)
        .group_by(PublicationComment.publication_id)
    ).all() if ids else []
    likes_by_pub: Counter[int] = Counter()
    for pid, created in likes_rows:
        likes_by_pub[pid] += 1
        n = index.get(_local_day(created))
        if n is not None:
            series["curtidas"][n] += 1
    comments_by_pub = dict(comment_rows)

    started, completed = completion(session, space, period)
    rate = completed / started if started >= MIN_JOURNEYS else None
    return Dashboard(
        period=period,
        totals=dict(totals),
        completion_rate=rate,
        journeys_started=started,
        journeys_completed=completed,
        likes=sum(likes_by_pub.values()),
        comments=sum(comments_by_pub.values()),
        publications_published=sum(
            1 for p in publications if p.status == PublicationStatus.PUBLICADA),
        publications_total=len(publications),
        series=series,
        days=days,
        per_publication=[
            PublicationStats(p, likes_by_pub.get(p.id, 0), comments_by_pub.get(p.id, 0),
                             routes_by_pub.get(p.id, 0))
            for p in publications
        ],
    )
