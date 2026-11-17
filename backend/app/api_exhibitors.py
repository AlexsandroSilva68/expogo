"""API do contexto do expositor e da gestão da equipe (F6.1).

- `GET /exhibitors/{space_id}/context`: seleção explícita do expositor
  ativo (app ou portal): devolve o papel e as permissões em vigor.
- `/portal/...`: só com sessão de portal (o acesso administrativo principal
  da empresa ou um delegado). Login de portal revoga a sessão de portal
  anterior da conta.
- Gestão da equipe: quem tem `equipe.gerir` (o responsável ou um delegado,
  F6.2/E5), só no portal. As regras de quem altera quem ficam em
  `app/exhibitor_access.py`.

Publicações, feed e métricas ficam em `app/publications.py`,
`app/api_feed.py`, `app/metrics.py` e no portal web (`app/portal_web.py`,
Painel dos Expositores). Contratos em docs/ExpoGo_F61_Identidade.md e
docs/ExpoGo_Painel_Expositores.md.
"""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response
from pydantic import Field
from sqlalchemy.orm import Session

from . import exhibitor_access as access
from . import identity
from .access_errors import AccessError
from .api_auth import LoginBody, _iso, session_payload
from .api_common import (
    ANY_SESSION,
    API_PREFIX,
    ApiDb,
    Body,
    MailerDep,
    PortalSession,
    client_ip,
    require_exhibitor,
)
from .authz import ExhibitorContext
from .exhibitor_access import Permission
from .models import (
    ExhibitorMembership,
    MembershipStatus,
    SessionPurpose,
)

router = APIRouter(prefix=API_PREFIX)

AnyContext = Annotated[ExhibitorContext, Depends(require_exhibitor(*ANY_SESSION))]
TeamManager = Annotated[
    ExhibitorContext,
    Depends(
        require_exhibitor(
            SessionPurpose.PORTAL,
            permission=Permission.EQUIPE_GERIR,
        )
    ),
]
#: Gestão da equipe que **altera** dados: bloqueada em edição arquivada.
TeamWriter = Annotated[
    ExhibitorContext,
    Depends(
        require_exhibitor(
            SessionPurpose.PORTAL,
            permission=Permission.EQUIPE_GERIR,
            writable=True,
        )
    ),
]


@router.get("/exhibitors/{space_id}/context")
def context(ctx: AnyContext):
    return {
        "space_id": ctx.space.public_id,
        "exhibitor_name": ctx.space.display_name,
        "edition": ctx.space.edition.slug,
        "role": ctx.membership.role.value,
        "permissions": sorted(ctx.permissions),
    }


# -------------------------------------------------------------- portal


@router.post("/portal/auth/login")
def portal_login(body: LoginBody, request: Request, db: ApiDb):
    """Sessão de portal (8 h). Só para a conta com acesso ao painel de algum
    expositor **ativo**: o acesso principal ativo ou um funcionário ativo com
    ao menos uma permissão (Painel dos Expositores; antes, só o delegado).
    Um espaço suspenso ou pendente não conta, mas também não impede o acesso
    pelos outros espaços ativos da conta. Revoga a sessão de portal anterior.
    Funcionários sem nenhuma permissão não acessam o portal. Cada operação
    continua conferida em `app/authz.py`, espaço a espaço."""
    auth = identity.authenticate(db, body.email, body.password, client_ip(request))
    raw, record = open_portal_session(db, auth)
    return session_payload(raw, record)


def open_portal_session(db: Session, auth: identity.Authentication):
    """Abre a sessão de portal se a conta administrar o painel de algum
    espaço **ativo** (`access.portal_eligible`).

    A conferência é feita dentro de `create_session`, **com a conta já
    travada** (`require`). A suspensão do espaço e a revogação do acesso
    principal travam a mesma conta antes de confirmar e encerram as
    sessões de portal de quem ficou sem espaço ativo. Assim, uma delas
    concorrente com este login ou termina antes (e a conferência aqui a
    vê, recusando o login), ou espera este login e encerra a sessão criada
    aqui. O mesmo vale para a retirada da delegação, a suspensão e a
    revogação de um delegado. Ordem das travas: só a conta, como no login
    do app.
    """
    user_id = auth.user.id
    # Pré-cadastros de vendedor do e-mail (conta verificada) viram vínculo
    # antes de conferir o acesso ao painel.
    access.claim_preregistrations(db, auth.user)

    def require_portal_access() -> None:
        if not access.portal_eligible(db, user_id):
            raise AccessError(
                403, "portal_not_allowed",
                "Esta conta não administra o painel de nenhum expositor ativo.",
            )

    return identity.create_session(
        db, auth, SessionPurpose.PORTAL, require=require_portal_access
    )


@router.post("/portal/auth/logout", status_code=204)
def portal_logout(principal: PortalSession, db: ApiDb):
    identity.revoke_session(db, principal.session, "logout")
    return Response(status_code=204)


def _member_payload(m: ExhibitorMembership) -> dict[str, object]:
    return {
        "membership_id": m.id,
        "name": m.user.name,
        "email": m.user.email,
        "role": m.role.value,
        "status": m.status.value,
        "permissions": sorted(access.effective_permissions(m)),
        "since": _iso(m.created_at),
    }


@router.get("/portal/exhibitors/{space_id}/team")
def team(ctx: TeamManager, db: ApiDb):
    return {
        "members": [_member_payload(m) for m in access.list_team(db, ctx.space)]
    }


class InviteBody(Body):
    email: str = Field(max_length=320)
    permissions: list[str] = Field(default_factory=list, max_length=10)


@router.post("/portal/exhibitors/{space_id}/invitations", status_code=201)
def invite(body: InviteBody, ctx: TeamWriter, db: ApiDb, mailer: MailerDep):
    invitation = access.invite_staff(
        db, mailer, ctx.membership, body.email, body.permissions
    )
    return {
        "invitation_id": invitation.id,
        "email": invitation.email,
        "permissions": [row.permission for row in invitation.permission_rows],
        "expires_at": _iso(invitation.expires_at),
    }


@router.get("/portal/exhibitors/{space_id}/invitations")
def invitations(ctx: TeamManager, db: ApiDb):
    return {
        "invitations": [
            {
                "invitation_id": inv.id,
                "email": inv.email,
                "permissions": [row.permission for row in inv.permission_rows],
                "state": access.invitation_state(inv),
                "expires_at": _iso(inv.expires_at),
            }
            for inv in access.list_invitations(db, ctx.space)
        ]
    }


@router.delete(
    "/portal/exhibitors/{space_id}/invitations/{invitation_id}", status_code=204
)
def revoke_invitation(invitation_id: int, ctx: TeamWriter, db: ApiDb):
    access.revoke_invitation(db, ctx.membership, invitation_id)
    return Response(status_code=204)


class PermissionsBody(Body):
    permissions: list[str] = Field(max_length=10)


@router.put("/portal/exhibitors/{space_id}/members/{membership_id}/permissions")
def set_permissions(
    membership_id: int, body: PermissionsBody, ctx: TeamWriter, db: ApiDb
):
    target = access.set_staff_permissions(
        db, ctx.membership, membership_id, body.permissions
    )
    return _member_payload(target)


_STATUS_ACTIONS = {
    "suspend": MembershipStatus.SUSPENSO,
    "reactivate": MembershipStatus.ATIVO,
    "revoke": MembershipStatus.REVOGADO,
}


@router.post("/portal/exhibitors/{space_id}/members/{membership_id}/{action}")
def change_status(membership_id: int, action: str, ctx: TeamWriter, db: ApiDb):
    status = _STATUS_ACTIONS.get(action)
    if status is None:
        raise AccessError(404, "not_found", "Operação desconhecida.")
    target = access.set_staff_status(db, ctx.membership, membership_id, status)
    return _member_payload(target)
