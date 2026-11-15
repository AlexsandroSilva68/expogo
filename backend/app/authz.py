"""Autorização centralizada das contas externas (F6.1).

Toda operação protegida passa por aqui, **no backend**, a cada requisição:

1. [authenticate_bearer]: o token `Bearer` resolve uma sessão válida (não
   revogada, não expirada, da finalidade aceita pela rota), de uma conta
   ativa.
2. [exhibitor_context]: o espaço indicado na URL existe, está **ativo**, e a
   conta tem nele um vínculo **ativo** com o papel e a permissão exigidos.

O cliente só **escolhe** o espaço (seleção explícita do contexto); quem
decide o que ele pode fazer é o vínculo gravado. Um espaço sem vínculo, ou
com vínculo revogado, responde 404, como se não existisse: um id de outra
empresa não revela nada.

As rotas declaram o que exigem pelas dependências de `app/api_common.py`;
nenhuma repete estas regras.
"""

from __future__ import annotations

from collections.abc import Collection
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from . import access_validity as validity
from .access_errors import AccessError
from .exhibitor_access import effective_permissions
from .identity import resolve_session
from .models import (
    AppUser,
    EditionStatus,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipRole,
    MembershipStatus,
    SessionPurpose,
    SpaceStatus,
    UserSession,
)


@dataclass(frozen=True)
class Principal:
    user: AppUser
    session: UserSession


@dataclass(frozen=True)
class ExhibitorContext:
    principal: Principal
    space: ExhibitorSpace
    membership: ExhibitorMembership
    permissions: frozenset[str]

    def has(self, permission: str) -> bool:
        return permission in self.permissions


def not_authenticated() -> AccessError:
    return AccessError(401, "not_authenticated", "Sessão inválida ou expirada.")


def bearer_token(header: str | None) -> str | None:
    if not header:
        return None
    scheme, _, value = header.strip().partition(" ")
    if scheme.lower() != "bearer" or not value.strip():
        return None
    return value.strip()


def authenticate_bearer(
    session: Session,
    authorization: str | None,
    purposes: Collection[SessionPurpose],
) -> Principal:
    record = resolve_session(session, bearer_token(authorization))
    if record is None:
        raise not_authenticated()
    if record.purpose not in purposes:
        raise AccessError(
            403, "wrong_session_purpose",
            "Esta sessão não dá acesso a esta operação.",
        )
    if record.purpose == SessionPurpose.MOBILE and record.user.email_verified_at is None:
        # Defesa: a sessão do app é a identidade global do comprador e só
        # vale para conta verificada (contas provisórias do portal não).
        raise AccessError(403, "email_not_verified", "Confirme o seu e-mail antes.")
    return Principal(user=record.user, session=record)


def exhibitor_context(
    session: Session,
    principal: Principal,
    space_public_id: str,
    *,
    permission: str | None = None,
    role: MembershipRole | None = None,
    writable: bool = False,
) -> ExhibitorContext:
    """[writable]: a operação altera dados do espaço. Numa edição
    arquivada (só leitura), é recusada com 409 `edition_archived`; a
    consulta continua permitida."""
    space = session.scalar(
        select(ExhibitorSpace).where(ExhibitorSpace.public_id == space_public_id)
    )
    membership = (
        session.scalar(
            select(ExhibitorMembership).where(
                ExhibitorMembership.user_id == principal.user.id,
                ExhibitorMembership.space_id == space.id,
            )
        )
        if space is not None
        else None
    )
    if membership is None or membership.status == MembershipStatus.REVOGADO:
        raise AccessError(404, "not_found", "Expositor não encontrado.")
    if space.status != SpaceStatus.ATIVO:
        raise AccessError(
            403, "space_unavailable", "Este expositor está indisponível."
        )
    # Validade do acesso empresarial nesta edição, conferida a cada
    # operação: uma sessão aberta antes do prazo não passa depois dele.
    validity.require_open(space)
    if membership.status != MembershipStatus.ATIVO:
        raise AccessError(
            403, "membership_suspended", "O seu vínculo com este expositor está suspenso."
        )
    permissions = effective_permissions(membership)
    if (role is not None and membership.role != role) or (
        permission is not None and permission not in permissions
    ):
        raise AccessError(403, "forbidden", "Sem permissão para esta operação.")
    if writable and space.edition.status == EditionStatus.ARQUIVADA:
        raise AccessError(
            409, "edition_archived",
            "A edição está arquivada: os expositores dela são só para consulta.",
        )
    return ExhibitorContext(principal, space, membership, permissions)
