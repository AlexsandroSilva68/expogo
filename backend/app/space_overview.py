"""Consultas administrativas dos espaços dos expositores (F6.2 / E1 e E3).

Só leitura, para o painel global e para a linha de comando. Sempre dentro
de uma edição: um espaço de outra edição não é encontrado.

O que nunca sai daqui: tokens (nem o hash deles), senhas, hashes de senha.
O e-mail do acesso principal, da equipe e dos convites é mostrado por
inteiro ao administrador global (decisão D7). A equipe é só para consulta
(D8).

**Custo (E3):** a lista da edição usa um número **fixo** de consultas,
agrupadas pela edição (espaços, associações da revisão atual, acessos
principais, convites pendentes, tamanho das equipes), qualquer que seja o
número de espaços. Nada é carregado espaço a espaço. A expiração dos
convites é calculada na hora da consulta, sem gravar nada.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime

from sqlalchemy import and_, case, exists, func, select
from sqlalchemy.orm import Session, selectinload

from . import access_validity as validity
from .access_errors import AccessError
from .exhibitor_access import effective_permissions, grant_of, invitation_state
from .identity import as_utc
from .models import (
    AdminUser,
    AppUser,
    Edition,
    EditionRevision,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    ExhibitorSpaceLink,
    MembershipRole,
    MembershipStatus,
    SpaceEventKind,
    SpaceStatus,
    utcnow,
)


@dataclass(frozen=True)
class LinkView:
    revision_id: int
    package_version: int
    exhibitor_id: int
    exhibitor_name: str
    exhibitor_code: str | None
    copied: bool
    exhibitor_category: str | None = None


@dataclass(frozen=True)
class InvitationView:
    """Convite de acesso principal pendente, sem o token."""

    invitation_id: int
    email: str
    created_at: datetime
    expires_at: datetime
    expired: bool


@dataclass(frozen=True)
class InvitationRecord:
    """Um convite no histórico (de acesso principal ou de funcionário),
    sem o token. [state]: `pendente`, `expirado`, `revogado` ou `aceito`,
    calculado na hora da consulta."""

    invitation_id: int
    email: str
    role: str
    state: str
    permissions: tuple[str, ...]
    created_at: datetime
    expires_at: datetime
    accepted_at: datetime | None
    revoked_at: datetime | None


@dataclass(frozen=True)
class MemberView:
    membership_id: int
    name: str
    email: str
    role: str
    status: str
    permissions: tuple[str, ...]


@dataclass(frozen=True)
class EventView:
    kind: SpaceEventKind
    created_at: datetime
    admin_email: str
    revision_id: int | None
    exhibitor_name: str | None
    exhibitor_code: str | None
    email: str | None
    #: Canal de entrega dos convites (`manual` ou `email`, E2).
    delivery: str | None = None


@dataclass(frozen=True)
class OwnerView:
    """O acesso principal ativo, lido **numa só consulta**: o e-mail
    mostrado e a concessão (`exhibitor_access.owner_grant`) que o
    formulário de revogação envia são sempre do mesmo responsável."""

    email: str
    grant: str


@dataclass(frozen=True)
class SpaceSummary:
    public_id: str
    name: str
    status: SpaceStatus
    #: Cadastro associado na revisão mais recente da edição, se houver.
    current_link: LinkView | None
    owner_email: str | None
    pending_invitation: InvitationView | None
    team_size: int
    #: Situação calculada: `pendente`, `ativo`, `suspenso` ou `expirado`.
    access_state: str = ""
    #: Fim da validade (instante UTC exclusivo) ou `None` sem validade.
    access_ends_at: datetime | None = None
    #: Associado a algum cadastro da edição (qualquer revisão).
    linked: bool = True
    #: E-mail de contato (destino do convite), se informado.
    contact_email: str | None = None


@dataclass(frozen=True)
class SpaceDetail:
    summary: SpaceSummary
    links: tuple[LinkView, ...]
    team: tuple[MemberView, ...]
    events: tuple[EventView, ...]
    owner_invitations: tuple[InvitationRecord, ...] = ()
    staff_invitations: tuple[InvitationRecord, ...] = ()
    created_at: datetime | None = None
    enabled_at: datetime | None = None
    suspended_at: datetime | None = None
    #: O acesso principal ativo (e-mail e concessão juntos); `None` sem.
    owner: OwnerView | None = None


@dataclass(frozen=True)
class AccessCounts:
    """Contadores da edição inteira (independentes da busca e do filtro)."""

    total: int
    active: int
    pending: int
    suspended: int
    #: Espaços sem acesso principal ativo (de qualquer situação).
    without_owner: int
    #: Convites de acesso principal pendentes e **ainda válidos**.
    pending_invitations: int
    #: Cadastros da revisão atual ainda sem espaço.
    unlinked_exhibitors: int


@dataclass(frozen=True)
class AccessOverview:
    counts: AccessCounts
    #: Espaços que atendem à busca e ao filtro.
    spaces: tuple[SpaceSummary, ...]


def _latest_revision(edition: Edition) -> EditionRevision | None:
    return edition.revisions[-1] if edition.revisions else None


def _invitation_view(invitation: ExhibitorInvitation) -> InvitationView:
    return InvitationView(
        invitation_id=invitation.id,
        email=invitation.email,
        created_at=as_utc(invitation.created_at),
        expires_at=as_utc(invitation.expires_at),
        expired=as_utc(invitation.expires_at) <= utcnow(),
    )


# ======================================================== lista (agrupada)


def list_spaces(session: Session, edition: Edition) -> list[SpaceSummary]:
    """Os espaços da edição, por nome, com o resumo de cada um.

    Número fixo de consultas (agrupadas pela edição), sem carregar nada
    espaço a espaço. Mesmo resultado da versão da E1.
    """
    spaces = session.scalars(
        select(ExhibitorSpace)
        .where(ExhibitorSpace.edition_id == edition.id)
        .order_by(ExhibitorSpace.display_name, ExhibitorSpace.id)
    ).all()
    if not spaces:
        return []
    in_edition = ExhibitorSpace.edition_id == edition.id

    latest = _latest_revision(edition)
    links: dict[int, LinkView] = {}
    if latest is not None:
        for link, exhibitor in session.execute(
            select(ExhibitorSpaceLink, Exhibitor)
            .join(Exhibitor, Exhibitor.id == ExhibitorSpaceLink.exhibitor_id)
            .where(ExhibitorSpaceLink.revision_id == latest.id)
        ).all():
            links[link.space_id] = LinkView(
                revision_id=latest.id,
                package_version=latest.package_version,
                exhibitor_id=exhibitor.id,
                exhibitor_name=exhibitor.name,
                exhibitor_code=exhibitor.external_code,
                copied=link.copied_from_id is not None,
                exhibitor_category=exhibitor.category,
            )

    owners = dict(
        session.execute(
            select(ExhibitorMembership.space_id, AppUser.email)
            .join(AppUser, AppUser.id == ExhibitorMembership.user_id)
            .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorMembership.space_id)
            .where(
                in_edition,
                ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
                ExhibitorMembership.status == MembershipStatus.ATIVO,
            )
        ).all()
    )

    pending: dict[int, InvitationView] = {}
    for invitation in session.scalars(
        select(ExhibitorInvitation)
        .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorInvitation.space_id)
        .where(
            in_edition,
            ExhibitorInvitation.role == MembershipRole.RESPONSAVEL,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
        )
        .order_by(ExhibitorInvitation.id.desc())
    ):
        # O mais recente por espaço (pela regra D3, há no máximo um).
        pending.setdefault(invitation.space_id, _invitation_view(invitation))

    team_sizes = dict(
        session.execute(
            select(ExhibitorMembership.space_id, func.count(ExhibitorMembership.id))
            .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorMembership.space_id)
            .where(in_edition)
            .group_by(ExhibitorMembership.space_id)
        ).all()
    )
    linked = set(session.scalars(
        select(ExhibitorSpaceLink.space_id)
        .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorSpaceLink.space_id)
        .where(in_edition)
        .distinct()
    ))

    return [
        SpaceSummary(
            public_id=space.public_id,
            name=space.display_name,
            status=space.status,
            current_link=links.get(space.id),
            owner_email=owners.get(space.id),
            pending_invitation=pending.get(space.id),
            team_size=team_sizes.get(space.id, 0),
            access_state=validity.access_state(space),
            access_ends_at=as_utc(space.access_ends_at) if space.access_ends_at else None,
            linked=space.id in linked,
            contact_email=space.contact_email,
        )
        for space in spaces
    ]


def unlinked_count(session: Session, edition: Edition) -> int:
    """Cadastros da revisão atual ainda sem espaço (uma consulta)."""
    latest = _latest_revision(edition)
    if latest is None:
        return 0
    linked = select(ExhibitorSpaceLink.exhibitor_id)
    return session.scalar(
        select(func.count(Exhibitor.id)).where(
            Exhibitor.revision_id == latest.id, Exhibitor.id.not_in(linked)
        )
    ) or 0


def _matches(summary: SpaceSummary, query: str) -> bool:
    """Busca sem diferenciar maiúsculas: nome do espaço, nome e código do
    cadastro associado, e-mail do acesso principal e do convite pendente."""
    needle = query.casefold()
    fields = [summary.name, summary.owner_email, summary.contact_email]
    if summary.current_link:
        fields += [summary.current_link.exhibitor_name, summary.current_link.exhibitor_code]
    if summary.pending_invitation:
        fields.append(summary.pending_invitation.email)
    return any(needle in (f or "").casefold() for f in fields)


def access_overview(
    session: Session,
    edition: Edition,
    *,
    query: str = "",
    status: SpaceStatus | None = None,
) -> AccessOverview:
    """A lista da tela de acessos: contadores da edição inteira e os
    espaços que atendem à busca e ao filtro (aplicados sobre o mesmo
    resultado, para os números baterem)."""
    summaries = list_spaces(session, edition)
    counts = AccessCounts(
        total=len(summaries),
        active=sum(1 for s in summaries if s.status == SpaceStatus.ATIVO),
        pending=sum(1 for s in summaries if s.status == SpaceStatus.PENDENTE),
        suspended=sum(1 for s in summaries if s.status == SpaceStatus.SUSPENSO),
        without_owner=sum(1 for s in summaries if s.owner_email is None),
        pending_invitations=sum(
            1 for s in summaries
            if s.pending_invitation and not s.pending_invitation.expired
        ),
        unlinked_exhibitors=unlinked_count(session, edition),
    )
    query = " ".join((query or "").split())
    selected = [
        s for s in summaries
        if (status is None or s.status == status) and (not query or _matches(s, query))
    ]
    return AccessOverview(counts=counts, spaces=tuple(selected))


def menu_counts(session: Session, edition: Edition) -> tuple[int, int]:
    """Para o menu: total de espaços da edição e quantos estão **ativos sem
    acesso principal**. Uma única consulta agregada."""
    owner = exists().where(
        ExhibitorMembership.space_id == ExhibitorSpace.id,
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
        ExhibitorMembership.status == MembershipStatus.ATIVO,
    )
    total, missing = session.execute(
        select(
            func.count(ExhibitorSpace.id),
            func.coalesce(func.sum(case(
                (and_(ExhibitorSpace.status == SpaceStatus.ATIVO, ~owner), 1),
                else_=0,
            )), 0),
        ).where(ExhibitorSpace.edition_id == edition.id)
    ).one()
    return int(total), int(missing)


# ========================================================== um espaço


def _links(session: Session, space: ExhibitorSpace) -> list[LinkView]:
    rows = session.execute(
        select(ExhibitorSpaceLink, EditionRevision, Exhibitor)
        .join(EditionRevision, EditionRevision.id == ExhibitorSpaceLink.revision_id)
        .join(Exhibitor, Exhibitor.id == ExhibitorSpaceLink.exhibitor_id)
        .where(ExhibitorSpaceLink.space_id == space.id)
        .order_by(EditionRevision.package_version)
    ).all()
    return [
        LinkView(
            revision_id=revision.id,
            package_version=revision.package_version,
            exhibitor_id=exhibitor.id,
            exhibitor_name=exhibitor.name,
            exhibitor_code=exhibitor.external_code,
            copied=link.copied_from_id is not None,
            exhibitor_category=exhibitor.category,
        )
        for link, revision, exhibitor in rows
    ]


def pending_owner_invitation(
    session: Session, space: ExhibitorSpace
) -> InvitationView | None:
    """O convite de acesso principal pendente (não aceito, não revogado),
    expirado ou não. Pela regra D3 há no máximo um."""
    invitation = session.scalar(
        select(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.space_id == space.id,
            ExhibitorInvitation.role == MembershipRole.RESPONSAVEL,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
        )
        .order_by(ExhibitorInvitation.id.desc())
    )
    return _invitation_view(invitation) if invitation is not None else None


def invitation_history(
    session: Session, space: ExhibitorSpace, role: MembershipRole
) -> list[InvitationRecord]:
    """Todos os convites do espaço com o papel [role], do mais recente ao
    mais antigo, com a situação calculada agora (sem gravar nada). As
    permissões de todos vêm numa consulta só (`selectinload`), e não uma
    por convite."""
    invitations = session.scalars(
        select(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.space_id == space.id,
            ExhibitorInvitation.role == role,
        )
        .order_by(ExhibitorInvitation.created_at.desc(), ExhibitorInvitation.id.desc())
        .options(selectinload(ExhibitorInvitation.permission_rows))
    ).all()
    return [
        InvitationRecord(
            invitation_id=i.id,
            email=i.email,
            role=i.role.value,
            state=invitation_state(i),
            permissions=tuple(row.permission for row in i.permission_rows),
            created_at=as_utc(i.created_at),
            expires_at=as_utc(i.expires_at),
            accepted_at=as_utc(i.accepted_at) if i.accepted_at else None,
            revoked_at=as_utc(i.revoked_at) if i.revoked_at else None,
        )
        for i in invitations
    ]


def _team(session: Session, space: ExhibitorSpace) -> list[ExhibitorMembership]:
    return list(
        session.scalars(
            select(ExhibitorMembership)
            .where(ExhibitorMembership.space_id == space.id)
            .order_by(ExhibitorMembership.id)
        )
    )


def _owner(session: Session, space: ExhibitorSpace) -> OwnerView | None:
    """O acesso principal ativo: e-mail e concessão da **mesma** linha,
    numa única consulta (não há como misturar dois responsáveis)."""
    row = session.execute(
        select(AppUser.email, ExhibitorMembership.id, ExhibitorMembership.invitation_id)
        .join(ExhibitorMembership, ExhibitorMembership.user_id == AppUser.id)
        .where(
            ExhibitorMembership.space_id == space.id,
            ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
            ExhibitorMembership.status == MembershipStatus.ATIVO,
        )
    ).one_or_none()
    if row is None:
        return None
    return OwnerView(email=row.email, grant=grant_of(row.id, row.invitation_id))


def _summary(
    session: Session,
    edition: Edition,
    space: ExhibitorSpace,
    owner: OwnerView | None = None,
    *,
    owner_known: bool = False,
) -> SpaceSummary:
    """Resumo de um espaço. Com [owner_known], usa o [owner] já lido (o
    detalhe lê o acesso principal uma vez só, para a página inteira)."""
    latest = _latest_revision(edition)
    links = _links(session, space)
    current = next(
        (link for link in links if latest and link.revision_id == latest.id), None
    )
    if not owner_known:
        owner = _owner(session, space)
    owner_email = owner.email if owner else None
    return SpaceSummary(
        public_id=space.public_id,
        name=space.display_name,
        status=space.status,
        current_link=current,
        owner_email=owner_email,
        pending_invitation=pending_owner_invitation(session, space),
        team_size=len(_team(session, space)),
        access_state=validity.access_state(space),
        access_ends_at=as_utc(space.access_ends_at) if space.access_ends_at else None,
        linked=bool(links),
        contact_email=space.contact_email,
    )


def space_in_edition(
    session: Session, edition: Edition, public_id: str
) -> ExhibitorSpace:
    """O espaço [public_id] **desta** edição; de outra edição, 404."""
    space = session.scalar(
        select(ExhibitorSpace).where(
            ExhibitorSpace.public_id == public_id,
            ExhibitorSpace.edition_id == edition.id,
        )
    )
    if space is None:
        raise AccessError(404, "not_found", "Expositor não encontrado nesta edição.")
    return space


def space_detail(session: Session, edition: Edition, public_id: str) -> SpaceDetail:
    space = space_in_edition(session, edition, public_id)
    team = [
        MemberView(
            membership_id=m.id,
            name=m.user.name,
            email=m.user.email,
            role=m.role.value,
            status=m.status.value,
            permissions=tuple(sorted(effective_permissions(m))),
        )
        for m in _team(session, space)
    ]
    events = [
        EventView(
            kind=event.kind,
            created_at=as_utc(event.created_at),
            admin_email=admin_email,
            revision_id=event.revision_id,
            exhibitor_name=event.exhibitor_name,
            exhibitor_code=event.exhibitor_code,
            email=event.email,
            delivery=event.delivery,
        )
        for event, admin_email in session.execute(
            select(ExhibitorSpaceEvent, AdminUser.email)
            .join(AdminUser, AdminUser.id == ExhibitorSpaceEvent.admin_id)
            .where(ExhibitorSpaceEvent.space_id == space.id)
            .order_by(ExhibitorSpaceEvent.id)
        ).all()
    ]
    # Uma leitura só do acesso principal para a página inteira: o card
    # "Situação" e o formulário de revogação mostram o mesmo responsável, e
    # a concessão enviada é a dele.
    owner = _owner(session, space)
    return SpaceDetail(
        summary=_summary(session, edition, space, owner, owner_known=True),
        owner=owner,
        links=tuple(_links(session, space)),
        team=tuple(team),
        events=tuple(events),
        owner_invitations=tuple(
            invitation_history(session, space, MembershipRole.RESPONSAVEL)
        ),
        staff_invitations=tuple(
            invitation_history(session, space, MembershipRole.FUNCIONARIO)
        ),
        created_at=as_utc(space.created_at),
        enabled_at=as_utc(space.enabled_at) if space.enabled_at else None,
        suspended_at=as_utc(space.suspended_at) if space.suspended_at else None,
    )


def unlinked_exhibitors(session: Session, revision: EditionRevision) -> list[Exhibitor]:
    """Cadastros da revisão ainda sem espaço (candidatos à associação; a
    escolha é sempre explícita, nunca por semelhança de nome)."""
    linked = select(ExhibitorSpaceLink.exhibitor_id)
    return list(
        session.scalars(
            select(Exhibitor)
            .where(Exhibitor.revision_id == revision.id, Exhibitor.id.not_in(linked))
            .order_by(Exhibitor.name, Exhibitor.id)
        )
    )
