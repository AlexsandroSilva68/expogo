"""Consultas administrativas dos espaços dos expositores (F6.2 / E1).

Só leitura, para o painel global (E3) e para a linha de comando. Sempre
dentro de uma edição: um espaço de outra edição não é encontrado.

O que nunca sai daqui: tokens (nem o hash deles), senhas, hashes de senha.
O e-mail do acesso principal e dos convites é mostrado por inteiro ao
administrador global (decisão D7). A equipe é só para consulta (D8).
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from .access_errors import AccessError
from .exhibitor_access import active_owner, effective_permissions
from .identity import as_utc
from .models import (
    AdminUser,
    Edition,
    EditionRevision,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    ExhibitorSpaceLink,
    MembershipRole,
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


@dataclass(frozen=True)
class InvitationView:
    """Convite de acesso principal pendente, sem o token."""

    invitation_id: int
    email: str
    created_at: datetime
    expires_at: datetime
    expired: bool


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


@dataclass(frozen=True)
class SpaceDetail:
    summary: SpaceSummary
    links: tuple[LinkView, ...]
    team: tuple[MemberView, ...]
    events: tuple[EventView, ...]


def _latest_revision(edition: Edition) -> EditionRevision | None:
    return edition.revisions[-1] if edition.revisions else None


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
    if invitation is None:
        return None
    return InvitationView(
        invitation_id=invitation.id,
        email=invitation.email,
        created_at=as_utc(invitation.created_at),
        expires_at=as_utc(invitation.expires_at),
        expired=as_utc(invitation.expires_at) <= utcnow(),
    )


def _team(session: Session, space: ExhibitorSpace) -> list[ExhibitorMembership]:
    return list(
        session.scalars(
            select(ExhibitorMembership)
            .where(ExhibitorMembership.space_id == space.id)
            .order_by(ExhibitorMembership.id)
        )
    )


def _summary(session: Session, edition: Edition, space: ExhibitorSpace) -> SpaceSummary:
    latest = _latest_revision(edition)
    links = _links(session, space)
    current = next(
        (link for link in links if latest and link.revision_id == latest.id), None
    )
    owner = active_owner(session, space)
    return SpaceSummary(
        public_id=space.public_id,
        name=space.display_name,
        status=space.status,
        current_link=current,
        owner_email=owner.user.email if owner else None,
        pending_invitation=pending_owner_invitation(session, space),
        team_size=len(_team(session, space)),
    )


def list_spaces(session: Session, edition: Edition) -> list[SpaceSummary]:
    """Os espaços da edição, por nome."""
    spaces = session.scalars(
        select(ExhibitorSpace)
        .where(ExhibitorSpace.edition_id == edition.id)
        .order_by(ExhibitorSpace.display_name, ExhibitorSpace.id)
    ).all()
    return [_summary(session, edition, space) for space in spaces]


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
        )
        for event, admin_email in session.execute(
            select(ExhibitorSpaceEvent, AdminUser.email)
            .join(AdminUser, AdminUser.id == ExhibitorSpaceEvent.admin_id)
            .where(ExhibitorSpaceEvent.space_id == space.id)
            .order_by(ExhibitorSpaceEvent.id)
        ).all()
    ]
    return SpaceDetail(
        summary=_summary(session, edition, space),
        links=tuple(_links(session, space)),
        team=tuple(team),
        events=tuple(events),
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
