"""API das contas externas (F6.1): cadastro, verificação, login, sessões,
recuperação de senha, a própria identidade, os próprios vínculos e o aceite
de convites. Contratos em docs/ExpoGo_F61_Identidade.md."""

from __future__ import annotations

from datetime import datetime

from fastapi import APIRouter, Request, Response
from pydantic import Field
from sqlalchemy import select

from . import account_throttle as throttle
from . import access_validity as validity
from . import exhibitor_access as access
from . import identity
from .access_errors import AccessError
from .admins import normalize_email
from .api_common import (
    API_PREFIX,
    AnySession,
    ApiDb,
    Body,
    MailerDep,
    MobileSession,
    client_ip,
)
from .identity import as_utc
from .models import ExhibitorMembership, SessionPurpose, UserSession

router = APIRouter(prefix=API_PREFIX)

ACCEPTED = {"status": "accepted"}


def _iso(value: datetime | None) -> str | None:
    return as_utc(value).isoformat() if value is not None else None


def _too_many() -> AccessError:
    return AccessError(
        429, "too_many_attempts", "Muitas tentativas. Aguarde alguns minutos."
    )


def session_payload(raw: str, record: UserSession) -> dict[str, object]:
    return {
        "access_token": raw,
        "token_type": "Bearer",
        "session_id": record.id,
        "purpose": record.purpose.value,
        "expires_at": _iso(record.expires_at),
    }


def membership_payload(m: ExhibitorMembership) -> dict[str, object]:
    return {
        "space_id": m.space.public_id,
        "exhibitor_name": m.space.display_name,
        "edition": m.space.edition.slug,
        "space_status": m.space.status.value,
        "role": m.role.value,
        "status": m.status.value,
        "permissions": sorted(access.effective_permissions(m)),
        # Validade do acesso empresarial nesta edição (instante UTC
        # exclusivo; `null` sem validade definida). Só orienta a interface:
        # o servidor confere de novo a cada operação.
        "access_ends_at": _iso(m.space.access_ends_at),
        "access_expired": validity.is_expired(m.space),
    }


# ------------------------------------------------------------------ cadastro


class RegisterBody(Body):
    name: str = Field(max_length=200)
    public_name: str | None = Field(default=None, max_length=200)
    email: str = Field(max_length=320)
    password: str = Field(max_length=1024)


@router.post("/auth/register", status_code=202)
def register(body: RegisterBody, request: Request, db: ApiDb, mailer: MailerDep):
    """Mesma resposta para e-mail novo ou já cadastrado (sem enumeração)."""
    ip = client_ip(request)
    if throttle.is_blocked(db, (throttle.REGISTER_IP, ip)):
        raise _too_many()
    identity.register_user(
        db, mailer,
        name=body.name, public_name=body.public_name,
        email=body.email, password=body.password,
    )
    throttle.record(db, (throttle.REGISTER_IP, ip))
    return ACCEPTED


class TokenBody(Body):
    token: str = Field(max_length=200)


@router.post("/auth/email/verify")
def verify_email(body: TokenBody, db: ApiDb):
    """Confirma o e-mail. Se ele tiver sido cadastrado como vendedor por
    alguma empresa (pré-cadastro), a conta já sai vendedora:
    `seller_of` traz os nomes das empresas."""
    user = identity.verify_email(db, body.token)
    return {"status": "verified", "seller_of": access.claim_preregistrations(db, user)}


class EmailBody(Body):
    email: str = Field(max_length=320)


@router.post("/auth/email/resend", status_code=202)
def resend_verification(body: EmailBody, request: Request, db: ApiDb, mailer: MailerDep):
    checks = (
        (throttle.VERIFY_EMAIL, normalize_email(body.email)),
        (throttle.VERIFY_IP, client_ip(request)),
    )
    identity.require_mailer(mailer)
    if throttle.is_blocked(db, *checks):
        raise _too_many()
    throttle.record(db, *checks)
    identity.request_email_verification(db, mailer, body.email)
    return ACCEPTED


# --------------------------------------------------------------------- login


class LoginBody(Body):
    email: str = Field(max_length=320)
    password: str = Field(max_length=1024)


@router.post("/auth/login")
def login(body: LoginBody, request: Request, db: ApiDb):
    """Sessão do app (`mobile`, 30 dias)."""
    auth = identity.authenticate(db, body.email, body.password, client_ip(request))
    joined = access.claim_preregistrations(db, auth.user)
    raw, record = identity.create_session(db, auth, SessionPurpose.MOBILE)
    return {**session_payload(raw, record), "seller_of": joined}


@router.post("/auth/session/refresh")
def refresh(principal: MobileSession, db: ApiDb):
    """Renovação: o token atual deixa de valer e um novo é emitido."""
    raw, record = identity.rotate_session(db, principal.session)
    return session_payload(raw, record)


@router.post("/auth/logout", status_code=204)
def logout(principal: AnySession, db: ApiDb):
    identity.revoke_session(db, principal.session, "logout")
    return Response(status_code=204)


@router.get("/auth/sessions")
def list_sessions(principal: AnySession, db: ApiDb):
    """Sessões ativas da própria conta."""
    now = identity.utcnow()
    records = db.scalars(
        select(UserSession)
        .where(
            UserSession.user_id == principal.user.id,
            UserSession.revoked_at.is_(None),
        )
        .order_by(UserSession.created_at.desc(), UserSession.id.desc())
    ).all()
    return {
        "sessions": [
            {
                "session_id": r.id,
                "purpose": r.purpose.value,
                "created_at": _iso(r.created_at),
                "expires_at": _iso(r.expires_at),
                "last_used_at": _iso(r.last_used_at),
                "current": r.id == principal.session.id,
            }
            for r in records
            if as_utc(r.expires_at) > now
        ]
    }


@router.delete("/auth/sessions/{session_id}", status_code=204)
def revoke_one(session_id: int, principal: AnySession, db: ApiDb):
    """Revoga uma sessão da própria conta (de outra conta: 404)."""
    record = db.get(UserSession, session_id)
    if record is None or record.user_id != principal.user.id:
        raise AccessError(404, "not_found", "Sessão não encontrada.")
    identity.revoke_session(db, record, "revogada_pelo_usuario")
    return Response(status_code=204)


@router.post("/auth/sessions/revoke-all", status_code=204)
def revoke_all(principal: AnySession, db: ApiDb):
    """Encerra todas as sessões da conta, inclusive a atual, e invalida as
    autenticações em andamento (geração das credenciais)."""
    identity.invalidate_credentials(db, principal.user.id, "revogacao_global")
    return Response(status_code=204)


# ---------------------------------------------------- recuperação de senha


@router.post("/auth/password/forgot", status_code=202)
def forgot_password(body: EmailBody, request: Request, db: ApiDb, mailer: MailerDep):
    checks = (
        (throttle.RESET_EMAIL, normalize_email(body.email)),
        (throttle.RESET_IP, client_ip(request)),
    )
    identity.require_mailer(mailer)
    if throttle.is_blocked(db, *checks):
        raise _too_many()
    throttle.record(db, *checks)
    identity.request_password_reset(db, mailer, body.email)
    return ACCEPTED


class ResetBody(Body):
    token: str = Field(max_length=200)
    new_password: str = Field(max_length=1024)


@router.post("/auth/password/reset", status_code=204)
def reset_password(body: ResetBody, db: ApiDb):
    identity.reset_password(db, body.token, body.new_password)
    return Response(status_code=204)


# ------------------------------------------------- identidade e vínculos


@router.get("/me")
def me(principal: AnySession):
    user = principal.user
    return {
        "id": user.id,
        "name": user.name,
        "public_name": user.public_name,
        "email": user.email,
        "email_verified": user.email_verified_at is not None,
    }


@router.get("/me/exhibitors")
def my_exhibitors(principal: AnySession, db: ApiDb):
    """Vínculos da conta com expositores (inclusive suspensos), para a
    escolha explícita do expositor ativo nas interfaces futuras.

    Antes, liga a conta (verificada) aos pré-cadastros de vendedor do
    e-mail dela: quem já estava com o app aberto vira vendedor sem precisar
    sair e entrar. `joined` traz as empresas novas desta consulta (o app
    mostra o aviso uma vez)."""
    joined = access.claim_preregistrations(db, principal.user)
    return {
        "joined": joined,
        "exhibitors": [
            membership_payload(m)
            for m in access.memberships_of(db, principal.user)
            if m.status != access.MembershipStatus.REVOGADO
        ]
    }


@router.post("/me/exhibitors/{space_id}/leave", status_code=204)
def leave_exhibitor(space_id: str, principal: AnySession, db: ApiDb):
    """O próprio vendedor sai da equipe de uma empresa."""
    access.leave_team(db, principal.user, space_id[:64])
    return Response(status_code=204)


@router.post("/invitations/accept")
def accept_invitation(body: TokenBody, principal: AnySession, db: ApiDb):
    membership = access.accept_invitation(db, principal.user, body.token)
    return membership_payload(membership)
