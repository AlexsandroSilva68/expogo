"""Portal do Expositor (Painel dos Expositores), páginas HTML em `/portal`.

**Sessão.** O login abre uma sessão de finalidade `portal` (a mesma da API
das contas externas, `app/identity.py`), e o token fica só no cookie de
sessão assinado (HttpOnly), nunca na URL nem na página. Toda requisição
resolve o token de novo no banco: revogar a sessão, suspender o vínculo ou
a empresa vale na requisição seguinte. No fim, antes de confirmar, a
sessão é reconferida com a conta travada ([get_portal_db], a regra E5-B da
API). Todo formulário leva o token CSRF da sessão.

**Contexto.** Toda página da empresa tem o espaço na URL e passa por
`app/authz.py:exhibitor_context` com a permissão exigida. Um espaço de
outra empresa responde 404. Uma conta com mais de uma empresa escolhe o
contexto explicitamente (`/portal/empresas`).

**Quem entra.** O acesso principal (responsável) e os funcionários com ao
menos uma permissão (`exhibitor_access.PORTAL_PERMISSIONS`). Cada página
confere a própria permissão: entrar não concede nada a mais.

**Convites.** O convite (do administrador ou da equipe) é aceito em
`/portal/convite`, com uma conta existente ou criando a conta do e-mail do
convite. Sem provedor de e-mail, o convite da equipe é mostrado **uma
vez** a quem o gerou, para repasse por um canal seguro (como o do
administrador, F6.2/E2).
"""

from __future__ import annotations

from collections.abc import Callable, Iterator
from dataclasses import dataclass
from datetime import date
from pathlib import Path
from typing import Annotated, Any, TypeVar

from fastapi import APIRouter, Depends, File, Form, Request, UploadFile
from fastapi.responses import HTMLResponse, RedirectResponse, Response
from fastapi.templating import Jinja2Templates
from sqlalchemy import func, select
from sqlalchemy.exc import DBAPIError
from sqlalchemy.orm import Session

from . import access_validity as validity
from . import account_throttle as throttle
from . import exhibitor_access as access
from . import identity
from . import metrics
from . import publications as pubs
from .access_errors import AccessError
from .api_exhibitors import open_portal_session
from .api_feed import exhibitor_card, image_response, reference_revision
from .authz import ExhibitorContext, Principal, authenticate_bearer, exhibitor_context
from .exhibitor_access import Permission
from .mailer import ManualDelivery, manual_invitation_link
from .models import (
    AppUser,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipRole,
    MembershipStatus,
    MetricEvent,
    MetricKind,
    PublicationImage,
    PublicationStatus,
    SessionPurpose,
    SpaceStatus,
    utcnow,
)
from .security import csrf_token, csrf_valid, hash_password

router = APIRouter(prefix="/portal")
templates = Jinja2Templates(directory=Path(__file__).parent / "templates")
from .web import templates as _admin_templates  # noqa: E402
templates.env.globals["asset_v"] = _admin_templates.env.globals["asset_v"]

TOKEN_KEY = "portal_token"
FLASH_KEY = "portal_flash"
FLASH_ERROR_KEY = "portal_flash_error"

PERMISSION_LABELS = {
    Permission.PUBLICACOES_PUBLICAR.value: ("Publicar", "Cria, edita, publica e exclui as próprias publicações."),
    Permission.PUBLICACOES_GERIR.value: ("Gerenciar publicações", "Gerencia todas as publicações da empresa."),
    Permission.ESTATISTICAS_VER.value: ("Ver indicadores", "Acompanha o painel de desempenho."),
    Permission.EQUIPE_GERIR.value: ("Gerenciar equipe", "Convida vendedores, define permissões e revoga acessos."),
}
PERMISSION_ORDER = [Permission.PUBLICACOES_PUBLICAR.value, Permission.PUBLICACOES_GERIR.value,
                    Permission.ESTATISTICAS_VER.value, Permission.EQUIPE_GERIR.value]
ROLE_LABELS = {MembershipRole.RESPONSAVEL: "Responsável", MembershipRole.FUNCIONARIO: "Vendedor"}
STATUS_LABELS = {MembershipStatus.ATIVO: "Ativo", MembershipStatus.SUSPENSO: "Suspenso",
                 MembershipStatus.REVOGADO: "Revogado"}
INVITATION_STATES = {"pendente": "Pendente", "aceito": "Aceito", "revogado": "Revogado",
                     "expirado": "Expirado"}


class PortalRedirect(Exception):
    """Interrompe a requisição com um redirecionamento (303)."""

    def __init__(self, url: str) -> None:
        super().__init__(url)
        self.url = url


def install(app) -> None:
    @app.exception_handler(PortalRedirect)
    def _redirect_handler(request: Request, error: PortalRedirect) -> RedirectResponse:
        return RedirectResponse(error.url, status_code=303)


# ------------------------------------------------------------ banco


def get_portal_db(request: Request) -> Iterator[Session]:
    """Uma sessão do banco por requisição, confirmada **antes** da resposta
    (`scope="function"`). Antes de confirmar, reconfere as sessões
    autenticadas com a conta travada; se alguma foi revogada durante a
    operação, tudo é desfeito e a pessoa volta ao login."""
    session = request.app.state.session_factory()
    try:
        yield session
        try:
            identity.confirm_sessions(session)
            identity.touch_sessions(session)
            session.commit()
        except AccessError:
            session.rollback()
            request.session.pop(TOKEN_KEY, None)
            raise PortalRedirect("/portal/entrar") from None
    except BaseException:
        session.rollback()
        raise
    finally:
        session.close()


Db = Annotated[Session, Depends(get_portal_db, scope="function")]
CsrfField = Annotated[str, Form(alias="csrf")]
T = TypeVar("T")


def _check_csrf(request: Request, token: str | None) -> None:
    if not csrf_valid(request.session, token):
        _flash(request, "O formulário expirou. Tente novamente.", error=True)
        raise PortalRedirect(str(request.url.path))


def _flash(request: Request, message: str, *, error: bool = False) -> None:
    request.session[FLASH_KEY] = message
    if error:
        request.session[FLASH_ERROR_KEY] = True
    else:
        request.session.pop(FLASH_ERROR_KEY, None)


def _go(request: Request, url: str, message: str | None = None, *,
        error: bool = False) -> RedirectResponse:
    if message:
        _flash(request, message, error=error)
    return RedirectResponse(url, status_code=303)


def _attempt(db: Session, action: Callable[[], T]) -> tuple[T | None, AccessError | None]:
    """Executa [action] num ponto de salvamento: um [AccessError] desfaz só
    o que a ação gravou, e a página mostra a mensagem."""
    try:
        with db.begin_nested():
            return action(), None
    except AccessError as error:
        return None, error
    except DBAPIError as error:
        db.rollback()
        raise error


# ----------------------------------------------------------- sessão


def current_principal(request: Request, db: Db) -> Principal:
    token = request.session.get(TOKEN_KEY)
    if not isinstance(token, str) or not token:
        raise PortalRedirect("/portal/entrar")
    try:
        return authenticate_bearer(db, f"Bearer {token}", (SessionPurpose.PORTAL,))
    except AccessError:
        request.session.pop(TOKEN_KEY, None)
        _flash(request, "A sua sessão terminou. Entre novamente.", error=True)
        raise PortalRedirect("/portal/entrar") from None


Me = Annotated[Principal, Depends(current_principal)]


def portal_memberships(db: Session, user: AppUser) -> list[ExhibitorMembership]:
    """Vínculos da conta que dão acesso ao portal, em empresas ativas e
    dentro da validade do acesso."""
    return [
        m for m in access.memberships_of(db, user)
        if m.status == MembershipStatus.ATIVO and m.space.status == SpaceStatus.ATIVO
        and not validity.is_expired(m.space) and access.portal_capable(m)
    ]


def expired_memberships(db: Session, user: AppUser) -> list[ExhibitorMembership]:
    """Vínculos que dariam acesso ao portal, mas cujo prazo terminou: para
    explicar a recusa ("acesso expirado"), sem confundir com suspensão."""
    return [
        m for m in access.memberships_of(db, user)
        if m.status == MembershipStatus.ATIVO and m.space.status == SpaceStatus.ATIVO
        and validity.is_expired(m.space) and access.portal_capable(m)
    ]


def _expired_message(memberships: list[ExhibitorMembership]) -> str:
    names = "; ".join(
        f"{m.space.display_name} ({m.space.edition.name}): terminou em "
        f"{validity.format_end(m.space.access_ends_at)}"
        for m in memberships
    )
    return (f"O acesso ao Painel dos Expositores expirou. {names}. "
            "Fale com a organização do evento para prorrogar.")


def context(db: Session, me: Principal, space_id: str, *, permission: str | None = None,
            writable: bool = False, request: Request | None = None) -> ExhibitorContext:
    try:
        return exhibitor_context(db, me, space_id[:64], permission=permission,
                                 writable=writable)
    except AccessError as error:
        if request is not None and error.status in (403, 409):
            _flash(request, error.message, error=True)
            raise PortalRedirect("/portal/empresas") from None
        raise


@dataclass
class NavItem:
    label: str
    url: str
    icon: str
    active: bool


@dataclass
class NavGroup:
    title: str
    items: list[NavItem]


def _nav(ctx: ExhibitorContext, path: str) -> list[NavGroup]:
    """O menu em grupos, no mesmo padrão do painel administrativo. Cada
    item aparece só para quem tem a permissão da página."""
    base = f"/portal/e/{ctx.space.public_id}"
    pubs_url, new_url = f"{base}/publicacoes", f"{base}/publicacoes/nova"
    overview = [NavItem(
        "Dashboard" if ctx.has(Permission.ESTATISTICAS_VER) else "Início",
        base, "target" if ctx.has(Permission.ESTATISTICAS_VER) else "home", path == base)]
    feed = [NavItem("Publicações", pubs_url, "list",
                    path.startswith(pubs_url) and path != new_url)]
    if pubs.can_create(ctx):
        feed.append(NavItem("Nova publicação", new_url, "plus", path == new_url))
    company = []
    if ctx.has(Permission.EQUIPE_GERIR):
        company.append(NavItem("Vendedores", f"{base}/equipe", "key",
                               path.startswith(f"{base}/equipe")))
    company.append(NavItem("Dados da empresa", f"{base}/empresa", "store",
                           path.startswith(f"{base}/empresa")))
    return [NavGroup("Visão geral", overview), NavGroup("Feed", feed),
            NavGroup("Empresa", company)]


def _render(request: Request, name: str, data: dict[str, Any] | None = None, *,
            ctx: ExhibitorContext | None = None, status_code: int = 200,
            no_store: bool = True, db: Session | None = None) -> HTMLResponse:
    flash = request.session.pop(FLASH_KEY, None)
    flash_error = bool(request.session.pop(FLASH_ERROR_KEY, False))
    others = []
    if ctx is not None and db is not None:
        others = [m for m in portal_memberships(db, ctx.principal.user)
                  if m.space_id != ctx.space.id]
    response = templates.TemplateResponse(
        request, name,
        {
            "csrf": csrf_token(request.session),
            "flash": flash,
            "flash_error": flash_error,
            "ctx": ctx,
            "nav": _nav(ctx, request.url.path) if ctx else None,
            "other_contexts": others,
            "perm": PERMISSION_LABELS,
            "perm_order": PERMISSION_ORDER,
            "role_labels": ROLE_LABELS,
            "status_labels": STATUS_LABELS,
            "pub_status": pubs.STATUS_LABELS,
            "PublicationStatus": PublicationStatus,
            "format_end": validity.format_end,
            **(data or {}),
        },
        status_code=status_code,
    )
    if no_store:
        response.headers["Cache-Control"] = "no-store"
    return response


# ------------------------------------------------------------- login


@router.get("", include_in_schema=False)
@router.get("/", include_in_schema=False)
def home() -> RedirectResponse:
    return RedirectResponse("/portal/empresas", status_code=303)


@router.get("/entrar", response_class=HTMLResponse)
def login_page(request: Request) -> Response:
    return _render(request, "portal/entrar.html")


@router.post("/entrar", response_class=HTMLResponse)
def login(
    request: Request, db: Db, csrf: CsrfField,
    email: Annotated[str, Form(max_length=320)] = "",
    password: Annotated[str, Form(max_length=256)] = "",
) -> Response:
    _check_csrf(request, csrf)
    try:
        # Conta provisória (e-mail não verificado) entra só no portal, pelo
        # acesso empresarial do convite aceito; nunca no app.
        auth = identity.authenticate(db, email, password, _ip(request),
                                     allow_unverified=True)
    except AccessError as error:
        # A falha conta para o limite de tentativas: a transação é confirmada.
        return _render(request, "portal/entrar.html",
                       {"error": error.message, "email": email}, status_code=400)
    raw, _ = _attempt_portal_session(db, auth)
    if raw is None:
        expired = expired_memberships(db, auth.user)
        return _render(request, "portal/entrar.html", {
            "error": _expired_message(expired) if expired else
                     "Esta conta não tem acesso ao Painel dos Expositores. "
                     "O acesso é liberado pelo responsável da empresa.",
            "email": email}, status_code=403)
    request.session[TOKEN_KEY] = raw
    return _go(request, "/portal/empresas")


def _attempt_portal_session(db: Session, auth) -> tuple[str | None, object]:
    result, error = _attempt(db, lambda: open_portal_session(db, auth))
    if error is not None:
        return None, error
    return result


def _ip(request: Request) -> str:
    return request.client.host if request.client else "desconhecido"


@router.post("/sair")
def logout(request: Request, db: Db, csrf: CsrfField) -> Response:
    _check_csrf(request, csrf)
    token = request.session.pop(TOKEN_KEY, None)
    if isinstance(token, str):
        record = identity.resolve_session(db, token)
        if record is not None and record.purpose == SessionPurpose.PORTAL:
            identity.revoke_session(db, record, "logout")
    return _go(request, "/portal/entrar", "Você saiu do painel.")


# ------------------------------------------------------------ convite


def _pending_invitation(db: Session, code: str) -> ExhibitorInvitation | None:
    digest = identity.secret_hash((code or "").strip())
    invitation = db.scalar(select(ExhibitorInvitation).where(
        ExhibitorInvitation.token_hash == digest))
    if (invitation is None or invitation.accepted_at is not None
            or invitation.revoked_at is not None
            or identity.as_utc(invitation.expires_at) <= utcnow()):
        return None
    return invitation


def _invite_blocked(db: Session, request: Request) -> bool:
    return throttle.is_blocked(db, (throttle.INVITE_IP, _ip(request)))


def _invite_failed(db: Session, request: Request) -> None:
    """Um código errado conta para o limite por IP (a tentativa fica
    gravada mesmo que a página mostre erro)."""
    throttle.record(db, (throttle.INVITE_IP, _ip(request)))


INVITE_BLOCKED = ("Muitas tentativas com códigos inválidos. Aguarde uma hora e use o "
                  "link do e-mail do convite.")
ROLE_INVITE = {MembershipRole.RESPONSAVEL: "responsável (acesso principal)",
               MembershipRole.FUNCIONARIO: "vendedor"}


def _invite_summary(db: Session, invitation: ExhibitorInvitation) -> dict[str, Any]:
    """O que a etapa 2 mostra: para quem é o convite e de qual empresa. Só
    para quem já apresentou o código válido (que veio no e-mail)."""
    has_account = identity.find_user(db, invitation.email) is not None
    return {
        "invite_email": invitation.email,
        "invite_company": invitation.space.display_name,
        "invite_edition": invitation.space.edition.name,
        "invite_role": ROLE_INVITE.get(invitation.role, ""),
        "invite_expires": invitation.expires_at,
        "has_account": has_account,
        "mode": "entrar" if has_account else "criar",
    }


@router.get("/convite", response_class=HTMLResponse)
def invitation_page(request: Request) -> Response:
    """Etapa 1: o código do convite (preenchido pelo link do e-mail)."""
    return _render(request, "portal/convite.html", {"step": "codigo"})


@router.post("/convite/verificar", response_class=HTMLResponse)
def invitation_check(
    request: Request, db: Db, csrf: CsrfField,
    code: Annotated[str, Form(max_length=128)] = "",
) -> Response:
    """Confere o código e passa para a etapa 2 (criar a senha ou entrar).
    Nada é consumido aqui: o convite só é usado no aceite."""
    _check_csrf(request, csrf)
    if _invite_blocked(db, request):
        return _render(request, "portal/convite.html",
                       {"step": "codigo", "error": INVITE_BLOCKED}, status_code=429)
    invitation = _pending_invitation(db, code)
    if invitation is None:
        _invite_failed(db, request)
        return _render(request, "portal/convite.html", {
            "step": "codigo", "error": "Convite inválido, expirado ou já utilizado."},
            status_code=400)
    return _render(request, "portal/convite.html", {
        "step": "senha", "code": code.strip(), **_invite_summary(db, invitation)})


@router.post("/convite", response_class=HTMLResponse)
def accept_invitation(
    request: Request, db: Db, csrf: CsrfField,
    code: Annotated[str, Form(max_length=128)] = "",
    mode: Annotated[str, Form(max_length=10)] = "entrar",
    email: Annotated[str, Form(max_length=320)] = "",
    name: Annotated[str, Form(max_length=120)] = "",
    password: Annotated[str, Form(max_length=256)] = "",
    password2: Annotated[str, Form(max_length=256)] = "",
) -> Response:
    """Aceita o convite. Com conta existente: e-mail e senha. Sem conta:
    cria a conta **provisória** do e-mail do convite.

    Aceitar o convite dá o acesso empresarial, mas **não** verifica o
    e-mail (auditoria do painel, P1): o código pode ter sido repassado por
    um canal manual, que não prova o controle do endereço. A conta
    provisória entra só no portal; o login do app, as sessões `mobile` e
    tudo o que exige identidade verificada continuam fechados até a
    verificação pelo próprio e-mail."""
    _check_csrf(request, csrf)
    page = {"step": "senha", "mode": mode, "email": email, "name": name, "code": code}
    created: list[AppUser] = []

    def fail(message: str, status: int = 400) -> Response:
        if created:
            # A conta nova só existe junto com o aceite: desfaz tudo.
            db.rollback()
        return _render(request, "portal/convite.html", {**page, "error": message},
                       status_code=status)

    if _invite_blocked(db, request):
        return _render(request, "portal/convite.html",
                       {"step": "codigo", "error": INVITE_BLOCKED}, status_code=429)
    invitation = _pending_invitation(db, code)
    if invitation is None:
        _invite_failed(db, request)
        return _render(request, "portal/convite.html", {
            "step": "codigo", "error": "Convite inválido, expirado ou já utilizado."},
            status_code=400)
    page.update(_invite_summary(db, invitation), mode=mode)

    if mode == "criar":
        if identity.find_user(db, invitation.email) is not None:
            return fail("Já existe uma conta com o e-mail deste convite. "
                        "Use \"Já tenho conta\".")
        if password != password2:
            return fail("As senhas não conferem.")
        try:
            identity.check_password(password)
            clean_name = identity._clean_name(name, identity.MAX_NAME_LENGTH, required=True)
        except AccessError as error:
            return fail(error.message, error.status)
        user = AppUser(email=invitation.email, name=clean_name,
                       password_hash=hash_password(password))
        db.add(user)
        db.flush()
        created.append(user)
        login_email = invitation.email
    else:
        login_email = email
    try:
        auth = identity.authenticate(db, login_email, password, _ip(request),
                                     allow_unverified=True)
    except AccessError as error:
        return fail(error.message, error.status)
    if auth.user.email != invitation.email:
        return fail("Este convite foi enviado para outro e-mail.", 403)
    _, error = _attempt(db, lambda: access.accept_invitation(
        db, auth.user, code.strip(), allow_unverified=True))
    if error is not None:
        return fail(error.message, error.status)
    raw, _ = _attempt_portal_session(db, auth)
    if raw is None:
        return _render(request, "portal/convite.html", {
            "mode": "aceito",
            "message": "Convite aceito. A sua conta ainda não tem permissões no painel: "
                       "peça ao responsável da empresa para liberá-las."})
    request.session[TOKEN_KEY] = raw
    return _go(request, "/portal/empresas", "Convite aceito. Bem-vindo ao Painel dos Expositores.")


# --------------------------------------------------------- empresas


@router.get("/empresas", response_class=HTMLResponse)
def choose_context(request: Request, db: Db, me: Me) -> Response:
    memberships = portal_memberships(db, me.user)
    if len(memberships) == 1:
        return _go(request, f"/portal/e/{memberships[0].space.public_id}")
    expired = expired_memberships(db, me.user)
    return _render(request, "portal/empresas.html", {
        "memberships": memberships, "me": me,
        "expired_message": _expired_message(expired) if expired else None})


# ------------------------------------------------------------- início


def _chart(values: list[int], days: list[date], width: int = 640, height: int = 160):
    """Pontos de um gráfico de barras simples, em SVG, calculados aqui."""
    top = max(values) if values and max(values) > 0 else 0
    n = max(len(values), 1)
    gap = 2 if n < 60 else 1
    bar_w = max((width - gap * (n - 1)) / n, 1)
    bars = []
    for i, (v, d) in enumerate(zip(values, days)):
        h = 0 if top == 0 else round((height - 4) * v / top, 1)
        bars.append({"x": round(i * (bar_w + gap), 1), "y": round(height - h, 1),
                     "w": round(bar_w, 1), "h": h, "v": v, "d": d.strftime("%d/%m"),
                     "iso": d.isoformat(),
                     "pct": 0 if top == 0 else max(round(100 * v / top), 2 if v else 0)})
    return {"bars": bars, "top": top, "width": width, "height": height,
            "first": days[0].strftime("%d/%m") if days else "",
            "last": days[-1].strftime("%d/%m") if days else ""}


@router.get("/e/{space_id}", response_class=HTMLResponse)
def dashboard(
    request: Request, db: Db, me: Me, space_id: str,
    periodo: str | None = None, inicio: str | None = None, fim: str | None = None,
) -> Response:
    ctx = context(db, me, space_id, request=request)
    data: dict[str, Any] = {"counts": pubs.status_counts(db, ctx.space.id)}
    if ctx.has(Permission.ESTATISTICAS_VER):
        first = identity.as_utc(ctx.space.created_at).astimezone(metrics.BRT).date()
        period = metrics.period_from(periodo, inicio, fim, first)
        board = metrics.dashboard(db, ctx.space, period)
        t = board.totals
        funnel = [("Pediram a rota", t.get("rota_solicitada", 0)),
                  ("Começaram a navegação", t.get("navegacao_iniciada", 0)),
                  ("Confirmaram a chegada", t.get("chegada_confirmada", 0))]
        data.update(
            board=board, period=period, min_journeys=metrics.MIN_JOURNEYS,
            charts={key: _chart(values, board.days) for key, values in board.series.items()},
            quick=metrics.quick_periods(period),
            previous=_previous_totals(db, ctx.space, period),
            funnel=funnel, funnel_top=max(n for _, n in funnel),
            weekdays=WEEKDAYS, **_peak_hours(db, ctx.space, period),
            top_posts=sorted((s for s in board.per_publication if s.route_requests or s.likes),
                             key=lambda s: (-s.route_requests, -s.likes))[:5],
        )
    return _render(request, "portal/inicio.html", data, ctx=ctx, db=db)


WEEKDAYS = ("Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom")
_ACTIVITY = (MetricKind.ROTA_SOLICITADA, MetricKind.NAVEGACAO_INICIADA,
             MetricKind.CHEGADA_CONFIRMADA)


def _previous_totals(db: Session, space: ExhibitorSpace, period) -> dict[str, int]:
    """Contagens do período anterior, de mesma duração, para a variação."""
    span = period.end_utc - period.start_utc
    return {kind.value: n for kind, n in db.execute(
        select(MetricEvent.kind, func.count())
        .where(MetricEvent.space_id == space.id,
               MetricEvent.occurred_at >= period.start_utc - span,
               MetricEvent.occurred_at < period.start_utc)
        .group_by(MetricEvent.kind)).all()}


def _peak_hours(db: Session, space: ExhibitorSpace, period) -> dict[str, Any]:
    """Procura pela empresa por dia da semana e hora (horário de Brasília):
    rotas pedidas, navegações e chegadas, só deste expositor."""
    heat = [[0] * 24 for _ in range(7)]
    for (occurred,) in db.execute(
        select(MetricEvent.occurred_at)
        .where(MetricEvent.space_id == space.id, MetricEvent.kind.in_(_ACTIVITY),
               MetricEvent.occurred_at >= period.start_utc,
               MetricEvent.occurred_at < period.end_utc)):
        local = identity.as_utc(occurred).astimezone(metrics.BRT)
        heat[local.weekday()][local.hour] += 1
    top = max((v for line in heat for v in line), default=0)
    best = None
    if top:
        day, hour = max(((d, h) for d in range(7) for h in range(24)),
                        key=lambda dh: heat[dh[0]][dh[1]])
        best = f"{WEEKDAYS[day]}, {hour}h às {hour + 1}h"
    return {"heatmap": heat, "heat_max": top, "peak": best}


# -------------------------------------------------------- publicações


@router.get("/e/{space_id}/publicacoes", response_class=HTMLResponse)
def publications_list(
    request: Request, db: Db, me: Me, space_id: str,
    status: str | None = None, q: str | None = None, minhas: str | None = None,
) -> Response:
    ctx = context(db, me, space_id, request=request)
    items = pubs.list_for(db, ctx, status=status, q=(q or "")[:100], mine=bool(minhas))
    engagement = pubs.engagement(db, [p.id for p in items])
    return _render(request, "portal/publicacoes.html", {
        "items": items, "engagement": engagement, "status": status or "", "q": q or "",
        "minhas": bool(minhas), "counts": pubs.status_counts(db, ctx.space.id),
        "can_create": pubs.can_create(ctx), "can_manage": lambda p: pubs.can_manage(ctx, p),
    }, ctx=ctx, db=db)


@router.get("/e/{space_id}/publicacoes/nova", response_class=HTMLResponse)
def publication_new(request: Request, db: Db, me: Me, space_id: str) -> Response:
    ctx = context(db, me, space_id, request=request)
    if not pubs.can_create(ctx):
        return _go(request, f"/portal/e/{space_id}/publicacoes",
                   "Você não tem permissão para criar publicações.", error=True)
    return _render(request, "portal/publicacao.html", {
        "pub": None, "title": "", "body": "", "limits": _limits()}, ctx=ctx, db=db)


def _limits() -> dict[str, int]:
    return {"title_max": pubs.TITLE_MAX, "body_max": pubs.BODY_MAX,
            "images": pubs.MAX_IMAGES, "mb": pubs.MAX_IMAGE_BYTES // (1024 * 1024)}


@router.post("/e/{space_id}/publicacoes", response_class=HTMLResponse)
async def publication_create(
    request: Request, db: Db, me: Me, space_id: str, csrf: CsrfField,
    title: Annotated[str, Form(max_length=500)] = "",
    body: Annotated[str, Form(max_length=8000)] = "",
    publicar: Annotated[str, Form(max_length=3)] = "",
    imagens: Annotated[list[UploadFile] | None, File()] = None,
) -> Response:
    """Nova publicação numa tela só: título, descrição, fotos e, se pedido,
    já publicada. Tudo num ponto de salvamento: uma foto inválida desfaz a
    publicação inteira, e a página volta com o erro e o texto digitado."""
    _check_csrf(request, csrf)
    ctx = context(db, me, space_id, writable=True, request=request)
    files = [f for f in (imagens or []) if f.filename]
    if len(files) > pubs.MAX_IMAGES:
        files_error = AccessError(
            422, "too_many_images", f"Escolha no máximo {pubs.MAX_IMAGES} fotos.")
    else:
        files_error = None
    datas = []
    for f in files[: pubs.MAX_IMAGES]:
        datas.append(await f.read(pubs.MAX_IMAGE_BYTES + 1))
        await f.close()
    storage = pubs.image_storage(request.app.state.settings.storage_dir)

    def create():
        if files_error is not None:
            raise files_error
        pub = pubs.create(db, ctx, title, body)
        for data in datas:
            pubs.add_image(db, ctx, pub.public_id, data, storage)
        if publicar == "sim":
            pubs.publish(db, ctx, pub.public_id)
        return pub

    pub, error = _attempt(db, create)
    if error is not None:
        return _render(request, "portal/publicacao.html", {
            "pub": None, "title": title, "body": body, "error": error.message,
            "limits": _limits()}, ctx=ctx, db=db, status_code=error.status)
    if publicar == "sim":
        return _go(request, f"/portal/e/{space_id}/publicacoes",
                   "Publicação no ar: ela já aparece no feed do aplicativo.")
    return _go(request, f"/portal/e/{space_id}/publicacoes/{pub.public_id}",
               "Rascunho salvo. Quando quiser, toque em Publicar no feed.")


@router.get("/e/{space_id}/publicacoes/{pub_id}", response_class=HTMLResponse)
def publication_detail(request: Request, db: Db, me: Me, space_id: str, pub_id: str) -> Response:
    ctx = context(db, me, space_id, request=request)
    try:
        pub = pubs.get(db, ctx, pub_id[:32])
    except AccessError:
        return _go(request, f"/portal/e/{space_id}/publicacoes",
                   "Publicação não encontrada.", error=True)
    revision = reference_revision(db, ctx.space.edition_id)
    return _render(request, "portal/publicacao.html", {
        "pub": pub, "title": pub.title, "body": pub.body,
        "history": pubs.history(db, pub), "event_labels": pubs.EVENT_LABELS,
        "can_manage": pubs.can_manage(ctx, pub), "author": pubs.author_name(pub),
        "card": exhibitor_card(db, ctx.space, revision),
        "engagement": pubs.engagement(db, [pub.id]).get(pub.id),
        "limits": _limits(),
    }, ctx=ctx, db=db)


def _pub_action(request: Request, db: Session, me: Principal, space_id: str, pub_id: str,
                action: Callable[[ExhibitorContext], object], success: str,
                *, back_to_list: bool = False) -> Response:
    ctx = context(db, me, space_id, writable=True, request=request)
    result, error = _attempt(db, lambda: action(ctx))
    target = (f"/portal/e/{space_id}/publicacoes" if back_to_list and error is None
              else f"/portal/e/{space_id}/publicacoes/{pub_id}")
    if error is not None:
        return _go(request, target, error.message, error=True)
    return _go(request, target, success)


@router.post("/e/{space_id}/publicacoes/{pub_id}/salvar")
def publication_save(
    request: Request, db: Db, me: Me, space_id: str, pub_id: str, csrf: CsrfField,
    title: Annotated[str, Form(max_length=500)] = "",
    body: Annotated[str, Form(max_length=8000)] = "",
    publicar: Annotated[str, Form(max_length=3)] = "",
) -> Response:
    _check_csrf(request, csrf)

    def save(ctx):
        pubs.update(db, ctx, pub_id, title, body)
        if publicar == "sim":
            pubs.publish(db, ctx, pub_id)

    return _pub_action(request, db, me, space_id, pub_id, save,
                       "Publicação salva e publicada no feed." if publicar == "sim"
                       else "Alterações salvas.")


@router.post("/e/{space_id}/publicacoes/{pub_id}/publicar")
def publication_publish(request: Request, db: Db, me: Me, space_id: str, pub_id: str,
                        csrf: CsrfField) -> Response:
    _check_csrf(request, csrf)
    return _pub_action(request, db, me, space_id, pub_id,
                       lambda ctx: pubs.publish(db, ctx, pub_id), "Publicação publicada no feed.")


@router.post("/e/{space_id}/publicacoes/{pub_id}/retirar")
def publication_withdraw(request: Request, db: Db, me: Me, space_id: str, pub_id: str,
                         csrf: CsrfField) -> Response:
    _check_csrf(request, csrf)
    return _pub_action(request, db, me, space_id, pub_id,
                       lambda ctx: pubs.withdraw(db, ctx, pub_id),
                       "Publicação retirada de circulação.")


@router.post("/e/{space_id}/publicacoes/{pub_id}/excluir")
def publication_delete(
    request: Request, db: Db, me: Me, space_id: str, pub_id: str, csrf: CsrfField,
    confirmar: Annotated[str, Form(max_length=3)] = "",
) -> Response:
    _check_csrf(request, csrf)
    if confirmar != "sim":
        return _go(request, f"/portal/e/{space_id}/publicacoes/{pub_id}",
                   "Confirme a exclusão marcando a caixa.", error=True)
    # Os arquivos das imagens não são apagados (ver pubs.remove_image).
    return _pub_action(request, db, me, space_id, pub_id,
                       lambda ctx: pubs.delete(db, ctx, pub_id),
                       "Publicação excluída.", back_to_list=True)


@router.post("/e/{space_id}/publicacoes/{pub_id}/imagens")
async def publication_add_image(
    request: Request, db: Db, me: Me, space_id: str, pub_id: str, csrf: CsrfField,
    imagem: Annotated[UploadFile | None, File()] = None,
) -> Response:
    _check_csrf(request, csrf)
    data = b""
    if imagem is not None:
        data = await imagem.read(pubs.MAX_IMAGE_BYTES + 1)
        await imagem.close()
    storage = pubs.image_storage(request.app.state.settings.storage_dir)
    return _pub_action(request, db, me, space_id, pub_id,
                       lambda ctx: pubs.add_image(db, ctx, pub_id, data, storage),
                       "Imagem adicionada.")


@router.post("/e/{space_id}/publicacoes/{pub_id}/imagens/{image_id}/{acao}")
def publication_image_action(
    request: Request, db: Db, me: Me, space_id: str, pub_id: str, image_id: int,
    acao: str, csrf: CsrfField,
) -> Response:
    _check_csrf(request, csrf)
    if acao == "remover":
        return _pub_action(request, db, me, space_id, pub_id,
                           lambda ctx: pubs.remove_image(db, ctx, pub_id, image_id),
                           "Imagem removida.")
    if acao in ("subir", "descer"):
        offset = -1 if acao == "subir" else 1
        return _pub_action(request, db, me, space_id, pub_id,
                           lambda ctx: pubs.move_image(db, ctx, pub_id, image_id, offset),
                           "Ordem das imagens atualizada.")
    return _go(request, f"/portal/e/{space_id}/publicacoes/{pub_id}",
               "Operação desconhecida.", error=True)


@router.get("/e/{space_id}/imagens/{image_id}")
def portal_image(request: Request, db: Db, me: Me, space_id: str, image_id: int) -> Response:
    ctx = context(db, me, space_id)
    image = db.get(PublicationImage, image_id)
    if (image is None or image.publication.space_id != ctx.space.id
            or image.publication.deleted_at is not None):
        return Response(status_code=404)
    return image_response(request, image, public=False)


# -------------------------------------------------------------- equipe


@router.get("/e/{space_id}/equipe", response_class=HTMLResponse)
def team(request: Request, db: Db, me: Me, space_id: str) -> Response:
    ctx = context(db, me, space_id, permission=Permission.EQUIPE_GERIR, request=request)
    return _team_page(request, db, ctx)


def _team_page(request: Request, db: Session, ctx: ExhibitorContext,
               extra: dict[str, Any] | None = None, status_code: int = 200) -> Response:
    members = access.list_team(db, ctx.space)
    grantable = access.grantable_by(ctx.membership)
    return _render(request, "portal/equipe.html", {
        "members": members,
        "effective": {m.id: access.effective_permissions(m) for m in members},
        "invitations": access.list_invitations(db, ctx.space),
        "invitation_state": access.invitation_state,
        "invitation_states": INVITATION_STATES,
        "grantable": [p for p in PERMISSION_ORDER if p in grantable],
        "can_edit": lambda m: (m.role == MembershipRole.FUNCIONARIO
                               and m.id != ctx.membership.id
                               and m.status != MembershipStatus.REVOGADO
                               and (access.effective_permissions(m) <= grantable)),
        "email_available": request.app.state.mailer.available,
        **(extra or {}),
    }, ctx=ctx, db=db, status_code=status_code)


def _team_url(space_id: str) -> str:
    return f"/portal/e/{space_id}/equipe"


@router.post("/e/{space_id}/equipe/convites", response_class=HTMLResponse)
def team_invite(
    request: Request, db: Db, me: Me, space_id: str, csrf: CsrfField,
    email: Annotated[str, Form(max_length=320)] = "",
    permissions: Annotated[list[str] | None, Form()] = None,
) -> Response:
    _check_csrf(request, csrf)
    ctx = context(db, me, space_id, permission=Permission.EQUIPE_GERIR, writable=True,
                  request=request)
    # Pré-cadastro: sem convite com código. O vendedor entra pelo app com
    # este e-mail; ao confirmar o e-mail, já vira vendedor.
    invitation, error = _attempt(db, lambda: access.preregister_staff(
        db, ctx.membership, email, permissions or []))
    if error is not None:
        return _team_page(request, db, ctx, {"invite_error": error.message,
                                             "invite_email": email},
                          status_code=error.status)
    joined = []
    existing = identity.find_user(db, invitation.email)
    if existing is not None and existing.email_verified_at is not None:
        # A conta já existe e está confirmada: vira vendedora agora.
        joined = access.claim_preregistrations(db, existing)
    notice = _send_seller_notice(request, ctx, invitation.email)
    if joined:
        return _go(request, _team_url(space_id),
                   f"{invitation.email} já tinha conta confirmada no ExpoGo e já é vendedor(a).")
    return _go(request, _team_url(space_id),
               f"{invitation.email} cadastrado(a). " + (
                   "Enviamos um aviso por e-mail: é só entrar no aplicativo com este "
                   "e-mail e confirmá-lo." if notice else
                   "Avise a pessoa para entrar no aplicativo com este e-mail e "
                   "confirmá-lo (o aviso por e-mail não pôde ser enviado)."))


def _send_seller_notice(request: Request, ctx: ExhibitorContext, email: str) -> bool:
    """Aviso ao vendedor, sem código: só orienta a entrar no app. Uma falha
    no envio não desfaz o cadastro (o aviso é só informativo)."""
    from .mailer import MailKind, OutgoingEmail

    mailer = request.app.state.mailer
    if not getattr(mailer, "available", False):
        return False
    try:
        mailer.send(OutgoingEmail(MailKind.SELLER_NOTICE, email, None, {
            "exhibitor": ctx.space.display_name, "edition": ctx.space.edition.name}))
    except Exception:  # noqa: BLE001 - aviso opcional
        return False
    return True


@router.post("/e/{space_id}/equipe/convites/{invitation_id}/revogar")
def team_revoke_invitation(request: Request, db: Db, me: Me, space_id: str,
                           invitation_id: int, csrf: CsrfField) -> Response:
    _check_csrf(request, csrf)
    ctx = context(db, me, space_id, permission=Permission.EQUIPE_GERIR, writable=True,
                  request=request)
    _, error = _attempt(db, lambda: access.revoke_invitation(db, ctx.membership, invitation_id))
    return _go(request, _team_url(space_id), error.message if error else "Convite revogado.",
               error=error is not None)


@router.post("/e/{space_id}/equipe/membros/{membership_id}/permissoes")
def team_permissions(
    request: Request, db: Db, me: Me, space_id: str, membership_id: int, csrf: CsrfField,
    permissions: Annotated[list[str] | None, Form()] = None,
) -> Response:
    _check_csrf(request, csrf)
    ctx = context(db, me, space_id, permission=Permission.EQUIPE_GERIR, writable=True,
                  request=request)
    _, error = _attempt(db, lambda: access.set_staff_permissions(
        db, ctx.membership, membership_id, permissions or []))
    return _go(request, _team_url(space_id),
               error.message if error else "Permissões atualizadas.", error=error is not None)


_ACTIONS = {
    "suspender": (MembershipStatus.SUSPENSO, "Acesso suspenso."),
    "reativar": (MembershipStatus.ATIVO, "Acesso reativado."),
    "revogar": (MembershipStatus.REVOGADO, "Acesso revogado."),
}


@router.post("/e/{space_id}/equipe/membros/{membership_id}/{acao}")
def team_status(
    request: Request, db: Db, me: Me, space_id: str, membership_id: int, acao: str,
    csrf: CsrfField, confirmar: Annotated[str, Form(max_length=3)] = "",
) -> Response:
    _check_csrf(request, csrf)
    ctx = context(db, me, space_id, permission=Permission.EQUIPE_GERIR, writable=True,
                  request=request)
    if acao not in _ACTIONS:
        return _go(request, _team_url(space_id), "Operação desconhecida.", error=True)
    if acao == "revogar" and confirmar != "sim":
        return _go(request, _team_url(space_id), "Confirme a revogação marcando a caixa.",
                   error=True)
    status, message = _ACTIONS[acao]
    _, error = _attempt(db, lambda: access.set_staff_status(
        db, ctx.membership, membership_id, status))
    return _go(request, _team_url(space_id), error.message if error else message,
               error=error is not None)


# ------------------------------------------------------------- empresa


@router.get("/e/{space_id}/empresa", response_class=HTMLResponse)
def company(request: Request, db: Db, me: Me, space_id: str) -> Response:
    ctx = context(db, me, space_id, request=request)
    revision = reference_revision(db, ctx.space.edition_id)
    owner = access.active_owner(db, ctx.space)
    return _render(request, "portal/empresa.html", {
        "card": exhibitor_card(db, ctx.space, revision), "revision": revision,
        "owner": owner, "members": len(access.list_team(db, ctx.space)),
        "my_permissions": [p for p in PERMISSION_ORDER if ctx.has(p)],
    }, ctx=ctx, db=db)
