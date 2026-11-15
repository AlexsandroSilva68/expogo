"""Validade do acesso empresarial e associação obrigatória (por edição).

**Datas da feira:** cada edição pode ter `fair_starts_on` e `fair_ends_on`
(datas locais da feira, sem hora). Edições antigas ficam sem datas até o
administrador cadastrá-las: nenhuma data é inventada.

**Validade do acesso:** `exhibitor_spaces.access_ends_at` é o **instante
de término, exclusivo**, gravado em UTC:

- o acesso vale enquanto ``agora < access_ends_at``;
- "válido até 23:59 de 18/03" é gravado como 00:00 de 19/03 em
  America/Sao_Paulo, convertido para UTC. Assim os segundos finais do dia
  (23:59:00 a 23:59:59,999…) continuam válidos, sem a lacuna de um
  "23:59:59" inclusivo, e a comparação é sempre entre instantes UTC;
- `None` (edições sem datas, espaços antigos): sem expiração automática.
  O painel mostra isso como pendência administrativa.

O padrão é o fim do último dia da feira. O administrador pode definir
outro dia, a partir de hoje e até 366 dias depois do fim da feira (ou de
hoje, sem datas).

A expiração é conferida **no servidor, a cada operação empresarial**
(`authz.exhibitor_context`, `publications.lock_writer`, gestão da equipe,
convites e aceite), sem tarefa agendada: uma sessão aberta antes do prazo
não passa depois dele. Cada espaço pertence a uma edição; a validade de um
não afeta a de outro.

**Associação obrigatória:** só se habilita ou convida um espaço associado
a um cadastro de expositor da própria edição (`exhibitor_space_links`,
sempre explícita, nunca por nome). Espaços antigos já ativos sem
associação continuam funcionando, mas o painel os marca como pendência, e
nenhum convite novo é emitido até a associação.
"""

from __future__ import annotations

from datetime import UTC, date, datetime, time, timedelta
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.orm import Session

from .access_errors import AccessError
from .models import Edition, ExhibitorSpace, ExhibitorSpaceLink, SpaceStatus, utcnow

#: Fuso das datas da feira (ABCasa, São Paulo).
FAIR_TZ = ZoneInfo("America/Sao_Paulo")
#: Maior prorrogação: até 366 dias depois do fim da feira (ou de hoje).
MAX_EXTENSION = timedelta(days=366)

#: Situação calculada do acesso.
PENDENTE, ATIVO, SUSPENSO, EXPIRADO = "pendente", "ativo", "suspenso", "expirado"


def _utc(value: datetime) -> datetime:
    return value.replace(tzinfo=UTC) if value.tzinfo is None else value.astimezone(UTC)


def end_of_day(day: date) -> datetime:
    """Instante (UTC) em que termina o dia local [day]: 00:00 do dia
    seguinte em America/Sao_Paulo. Limite **exclusivo**."""
    return datetime.combine(day + timedelta(days=1), time(0), tzinfo=FAIR_TZ).astimezone(UTC)


def last_valid_day(ends_at: datetime) -> date:
    """O último dia local em que o acesso vale (o dia que termina às 23:59)."""
    return (_utc(ends_at).astimezone(FAIR_TZ) - timedelta(microseconds=1)).date()


def today_local(now: datetime | None = None) -> date:
    return _utc(now or utcnow()).astimezone(FAIR_TZ).date()


def format_end(ends_at: datetime) -> str:
    return f"{last_valid_day(ends_at).strftime('%d/%m/%Y')} às 23:59"


def default_access_end(edition: Edition) -> datetime | None:
    """O padrão: fim do último dia da feira, ou `None` sem datas."""
    return end_of_day(edition.fair_ends_on) if edition.fair_ends_on else None


def is_expired(space: ExhibitorSpace, now: datetime | None = None) -> bool:
    return (
        space.access_ends_at is not None
        and _utc(now or utcnow()) >= _utc(space.access_ends_at)
    )


def access_state(space: ExhibitorSpace, now: datetime | None = None) -> str:
    """`pendente`, `ativo`, `suspenso` ou `expirado` (ativo com o prazo
    vencido). A suspensão prevalece sobre a expiração."""
    if space.status == SpaceStatus.PENDENTE:
        return PENDENTE
    if space.status == SpaceStatus.SUSPENSO:
        return SUSPENSO
    return EXPIRADO if is_expired(space, now) else ATIVO


def expired_error(space: ExhibitorSpace) -> AccessError:
    return AccessError(
        403, "access_expired",
        f"O acesso desta empresa à edição terminou em {format_end(space.access_ends_at)}. "
        "Fale com a organização do evento para prorrogar.",
    )


def require_open(space: ExhibitorSpace, now: datetime | None = None) -> None:
    """Recusa a operação empresarial com o acesso expirado (403
    `access_expired`, diferente de suspenso e de sem permissão)."""
    if is_expired(space, now):
        raise expired_error(space)


def is_linked(session: Session, space: ExhibitorSpace) -> bool:
    """O espaço tem associação explícita com um cadastro da edição."""
    return session.scalar(
        select(ExhibitorSpaceLink.id).where(ExhibitorSpaceLink.space_id == space.id).limit(1)
    ) is not None


def require_linked(session: Session, space: ExhibitorSpace) -> None:
    if not is_linked(session, space):
        raise AccessError(
            409, "space_not_linked",
            "Associe este acesso a um expositor cadastrado na edição antes de "
            "habilitá-lo ou de enviar o convite.",
        )


def validate_new_end(edition: Edition, day: date, now: datetime | None = None) -> datetime:
    """O instante de término para o dia escolhido pelo administrador: a
    partir de hoje e até 366 dias depois do fim da feira (ou de hoje)."""
    today = today_local(now)
    if day < today:
        raise AccessError(422, "invalid_access_end",
                          "A validade precisa ser hoje ou uma data futura.")
    base = edition.fair_ends_on if edition.fair_ends_on and edition.fair_ends_on > today else today
    if day > base + MAX_EXTENSION:
        raise AccessError(
            422, "invalid_access_end",
            f"A validade pode ir até {(base + MAX_EXTENSION).strftime('%d/%m/%Y')}.",
        )
    return end_of_day(day)
