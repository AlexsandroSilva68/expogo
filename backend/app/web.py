"""Rotas HTML do painel: login, logout e gestão de edições."""

from __future__ import annotations

from collections.abc import Iterator
from pathlib import Path
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Form, HTTPException, Request
from fastapi.responses import HTMLResponse, RedirectResponse, Response
from fastapi.templating import Jinja2Templates
from sqlalchemy import select
from sqlalchemy.orm import Session, object_session

from . import editions as svc
from . import throttle
from .admins import authenticate
from .db import session_scope
from .models import AdminUser, Edition, EditionStatus
from .security import csrf_token, csrf_valid
from . import navigation as nav
from .overview import edition_overview

router = APIRouter(prefix="/admin")
templates = Jinja2Templates(directory=Path(__file__).parent / "templates")

def _asset_version() -> str:
    """Versão dos estilos (CSS) para o endereço do arquivo: muda quando o
    arquivo muda, e o navegador não fica com uma cópia antiga em cache."""
    import hashlib
    static = Path(__file__).parent / "static"
    h = hashlib.sha256()
    for name in ("admin.css", "portal.css"):
        f = static / name
        if f.is_file():
            h.update(f.read_bytes())
    return h.hexdigest()[:10]


templates.env.globals["asset_v"] = _asset_version()


SESSION_ADMIN_KEY = "admin_id"
#: Edição em trabalho do administrador (só contexto de navegação: as rotas
#: continuam conferindo o `edition_id` da URL).
SESSION_EDITION_KEY = "edicao_atual"
SESSION_FLASH_KEY = "flash"
#: A mensagem pendente é de erro (mostrada com o estilo de erro).
SESSION_FLASH_ERROR_KEY = "flash_error"


def get_db(request: Request) -> Iterator[Session]:
    """Uma sessão do banco por requisição: confirma no fim, desfaz em erro
    (`session_scope`), **antes** de a resposta ser enviada.

    A dependência é declarada com `scope="function"` ([Db]): o FastAPI
    encerra esta função logo depois da rota e antes de enviar a resposta.
    Com o escopo padrão (`"request"`), o encerramento só acontece depois do
    envio, e um `commit` que falhasse deixaria o administrador com um
    redirecionamento de sucesso (303) de uma operação desfeita. Assim, uma
    falha no `commit` desfaz a transação e vira a própria resposta (500).
    """
    yield from session_scope(request.app.state.session_factory)


#: `scope="function"`: confirma antes de responder (ver [get_db]).
Db = Annotated[Session, Depends(get_db, scope="function")]


def _to_login() -> HTTPException:
    return HTTPException(status_code=303, headers={"Location": "/admin/login"})


def current_admin(request: Request, db: Db) -> AdminUser:
    """O administrador da sessão; sem sessão válida, vai para o login."""
    admin_id = request.session.get(SESSION_ADMIN_KEY)
    admin = db.get(AdminUser, admin_id) if isinstance(admin_id, int) else None
    if admin is None or not admin.is_active:
        request.session.pop(SESSION_ADMIN_KEY, None)
        raise _to_login()
    return admin


Admin = Annotated[AdminUser, Depends(current_admin)]
CsrfField = Annotated[str, Form(alias="csrf")]


def _check_csrf(request: Request, token: str | None) -> None:
    if not csrf_valid(request.session, token):
        raise HTTPException(status_code=403, detail="Formulário expirado.")


def _render(
    request: Request,
    name: str,
    context: dict[str, Any] | None = None,
    *,
    status_code: int = 200,
    admin: AdminUser | None = None,
) -> HTMLResponse:
    flash = request.session.pop(SESSION_FLASH_KEY, None)
    flash_error = bool(request.session.pop(SESSION_FLASH_ERROR_KEY, False))
    context = context or {}
    # Menu lateral e seletor de edição só para quem está logado. Usa a
    # sessão do banco da própria requisição (a do administrador).
    sidebar = None
    session = object_session(admin) if admin is not None else None
    if session is not None:
        edition = nav.context_edition(context)
        if edition is not None:
            request.session[SESSION_EDITION_KEY] = edition.id
        else:
            edition = _session_edition(request, session)
        sidebar = nav.build_sidebar(request.url.path, edition, nav.choices(session))
    return templates.TemplateResponse(
        request,
        name,
        {
            "csrf": csrf_token(request.session),
            "admin": admin,
            "flash": flash,
            "flash_error": flash_error,
            "status_labels": svc.STATUS_LABELS,
            "revision_label": svc.revision_status_label,
            "sidebar": sidebar,
            **context,
        },
        status_code=status_code,
    )


def _redirect(url: str, flash: str | None = None, request: Request | None = None,
              *, error: bool = False) -> RedirectResponse:
    """Redireciona (303) com uma mensagem opcional; [error] a mostra com o
    estilo de erro."""
    if flash and request is not None:
        request.session[SESSION_FLASH_KEY] = flash
        if error:
            request.session[SESSION_FLASH_ERROR_KEY] = True
        else:
            request.session.pop(SESSION_FLASH_ERROR_KEY, None)
    return RedirectResponse(url, status_code=303)


def _session_edition(request: Request, db: Session) -> Edition | None:
    """A edição em trabalho guardada na sessão, se ainda existir."""
    selected = request.session.get(SESSION_EDITION_KEY)
    edition = db.get(Edition, selected) if isinstance(selected, int) else None
    if edition is None:
        request.session.pop(SESSION_EDITION_KEY, None)
    return edition


def working_edition(request: Request, db: Session) -> Edition | None:
    """A edição em trabalho: a escolhida no seletor; senão a padrão do
    aplicativo; senão a mais recente. `None` sem edições."""
    return (
        _session_edition(request, db)
        or db.scalar(select(Edition).where(Edition.is_default.is_(True)))
        or db.scalar(select(Edition).order_by(Edition.id.desc()).limit(1))
    )


def _edition_or_404(db: Session, edition_id: int) -> Edition:
    edition = db.get(Edition, edition_id)
    if edition is None:
        raise HTTPException(status_code=404, detail="Edição não encontrada.")
    return edition


# ---------------------------------------------------------------- login


@router.get("", include_in_schema=False)
@router.get("/", include_in_schema=False)
def home() -> Response:
    return RedirectResponse("/admin/edicoes", status_code=303)


@router.get("/login", response_class=HTMLResponse)
def login_page(request: Request) -> Response:
    if request.session.get(SESSION_ADMIN_KEY):
        return RedirectResponse("/admin/edicoes", status_code=303)
    return _render(request, "login.html")


@router.post("/login", response_class=HTMLResponse)
def login(
    request: Request,
    db: Db,
    csrf: CsrfField,
    email: Annotated[str, Form()] = "",
    password: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    ip = request.client.host if request.client else "desconhecido"
    if throttle.is_blocked(db, email, ip):
        # A senha não é conferida durante o bloqueio, nem a certa.
        return _render(
            request,
            "login.html",
            {
                "error": "Muitas tentativas de login. Aguarde alguns minutos "
                "e tente novamente.",
                "email": email,
            },
            status_code=429,
        )
    admin = authenticate(db, email, password)
    if admin is None:
        throttle.record_failure(db, email, ip)
        return _render(
            request,
            "login.html",
            {"error": "E-mail ou senha incorretos.", "email": email},
            status_code=401,
        )
    throttle.clear_failures(db, email)
    # Sessão nova ao entrar: nada da sessão anônima é reaproveitado.
    request.session.clear()
    request.session[SESSION_ADMIN_KEY] = admin.id
    return RedirectResponse("/admin/edicoes", status_code=303)


@router.post("/logout")
def logout(request: Request, csrf: CsrfField) -> Response:
    _check_csrf(request, csrf)
    request.session.clear()
    return RedirectResponse("/admin/login", status_code=303)


# ---------------------------------------------------------------- edições


@router.get("/edicao-atual")
def choose_edition(
    request: Request, db: Db, admin: Admin, id: str = "", secao: str = ""
) -> Response:
    """Seletor do topo: guarda a edição em trabalho e abre a mesma área
    nela. Só contexto de navegação; nenhuma permissão muda."""
    try:
        edition = _edition_or_404(db, int(id))
    except ValueError:
        raise HTTPException(status_code=404, detail="Edição não encontrada.") from None
    request.session[SESSION_EDITION_KEY] = edition.id
    return RedirectResponse(nav.section_url(secao, edition.id), status_code=303)


def _no_edition(request: Request, admin: AdminUser, area: str) -> Response:
    return _render(request, "no_edition.html", {"area": area}, admin=admin)


@router.get("/expositores")
def exhibitors_home(request: Request, db: Db, admin: Admin) -> Response:
    """Cadastros da edição em trabalho: a página inicial dos cadastros
    (expositores, importação, exportação e estandes)."""
    edition = working_edition(request, db)
    if edition is None:
        return _no_edition(request, admin, "Expositores")
    return RedirectResponse(f"/admin/edicoes/{edition.id}/cadastros", status_code=303)


@router.get("/dashboard")
@router.get("/indicadores")
def dashboard_home(request: Request, db: Db, admin: Admin) -> Response:
    """Dashboard da feira em trabalho (`/admin/indicadores` é o endereço
    antigo, mantido)."""
    edition = working_edition(request, db)
    if edition is None:
        return _no_edition(request, admin, "Dashboard")
    return RedirectResponse(f"/admin/edicoes/{edition.id}/painel", status_code=303)


@router.get("/configurar")
def configure_home(request: Request, db: Db, admin: Admin) -> Response:
    """Configurar feira: visão geral da feira em trabalho."""
    edition = working_edition(request, db)
    if edition is None:
        return _no_edition(request, admin, "Configurar feira")
    return RedirectResponse(f"/admin/edicoes/{edition.id}", status_code=303)


def _go(request: Request, db: Session, admin: AdminUser, area: str, target) -> Response:
    """Atalho do menu: abre [target] na edição em trabalho."""
    edition = working_edition(request, db)
    if edition is None:
        return _no_edition(request, admin, area)
    return RedirectResponse(target(edition), status_code=303)


def _working_revision_url(edition: Edition, tail: str) -> str:
    revision = svc.latest_revision(edition)
    return f"/admin/edicoes/{edition.id}/revisoes/{revision.id}/{tail}"


@router.get("/atualizar")
def update_home(request: Request, db: Db, admin: Admin) -> Response:
    """Atualizar dados: preparação da revisão (planta, grafo, rotas)."""
    return _go(request, db, admin, "Atualizar dados",
               lambda e: f"/admin/edicoes/{e.id}/preparar")


@router.get("/publicar")
def publish_home(request: Request, db: Db, admin: Admin) -> Response:
    """Publicar no app: pacote da revisão em preparação (a mais recente)."""
    return _go(request, db, admin, "Publicar no app",
               lambda e: _working_revision_url(e, "pacote"))


@router.get("/historico")
def history_home(request: Request, db: Db, admin: Admin) -> Response:
    return _go(request, db, admin, "Histórico",
               lambda e: f"/admin/edicoes/{e.id}/historico")


@router.get("/convites")
def invitations_home(request: Request, db: Db, admin: Admin) -> Response:
    return _go(request, db, admin, "Convites e acessos",
               lambda e: f"/admin/edicoes/{e.id}/acessos")


@router.get("/estandes")
def stands_home(request: Request, db: Db, admin: Admin) -> Response:
    return _go(request, db, admin, "Estandes",
               lambda e: f"/admin/edicoes/{e.id}/expositores/gerenciar")


@router.get("/edicoes", response_class=HTMLResponse)
def list_editions(request: Request, db: Db, admin: Admin) -> Response:
    editions = db.scalars(select(Edition).order_by(Edition.created_at.desc()))
    return _render(
        request, "editions_list.html", {"editions": list(editions)}, admin=admin
    )


@router.get("/edicoes/nova", response_class=HTMLResponse)
def new_edition_page(request: Request, admin: Admin) -> Response:
    return _render(
        request,
        "edition_form.html",
        {"action": "/admin/edicoes", "title": "Nova edição"},
        admin=admin,
    )


@router.post("/edicoes", response_class=HTMLResponse)
def create_edition(
    request: Request,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    slug: Annotated[str, Form()] = "",
    name: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    try:
        edition = svc.create_edition(db, slug=slug, name=name, created_by=admin)
        from .edition_admin import audit
        audit(db, admin, "edicao_criada", f"{edition.name} criada do zero.",
              edition=edition)
    except svc.EditionError as e:
        return _render(
            request,
            "edition_form.html",
            {
                "action": "/admin/edicoes",
                "title": "Nova edição",
                "error": str(e),
                "slug": slug,
                "name": name,
            },
            status_code=400,
            admin=admin,
        )
    return _redirect(
        f"/admin/edicoes/{edition.id}", "Edição criada em rascunho.", request
    )


@router.get("/edicoes/{edition_id}", response_class=HTMLResponse)
def edition_detail(
    request: Request, edition_id: int, db: Db, admin: Admin
) -> Response:
    edition = _edition_or_404(db, edition_id)
    from . import edition_admin as eadm
    from .overview import roadmap

    ov = edition_overview(db, edition)
    steps, done = roadmap(edition, ov) if ov else ([], 0)
    return _render(
        request,
        "edition_detail.html",
        {
            "edition": edition,
            "targets": sorted(svc.TRANSITIONS[edition.status],
                              key=lambda s: list(EditionStatus).index(s)),
            "blockers": svc.publication_blockers(edition),
            "overview": ov,
            "roadmap": steps,
            "roadmap_done": done,
            "states": eadm.revision_states(edition),
            "can_be_default": eadm.has_published_package(db, edition),
            "current_default": eadm.default_edition(db),
        },
        admin=admin,
    )


@router.get("/edicoes/{edition_id}/expositores/gerenciar", response_class=HTMLResponse)
def exhibitors_manage(
    request: Request, edition_id: int, db: Db, admin: Admin
) -> Response:
    """Expositores > Gerenciar: estandes, associações, posições e chegadas da
    revisão mais recente, com as pendências deles. Só reúne os atalhos; as
    operações continuam nas páginas de sempre."""
    from .issues import revision_base

    edition = _edition_or_404(db, edition_id)
    revision = svc.latest_revision(edition)
    ov = edition_overview(db, edition)
    related = ("/estandes", "/expositores", "/posicionar")
    issues = [i for i in (ov.issues if ov else [])
              if i.url and any(part in i.url for part in related)]
    return _render(request, "exhibitors_manage.html", {
        "edition": edition, "revision": revision, "ov": ov,
        "base": revision_base(revision), "issues": issues,
    }, admin=admin)


@router.get("/edicoes/{edition_id}/preparar", response_class=HTMLResponse)
def edition_prepare(
    request: Request, edition_id: int, db: Db, admin: Admin
) -> Response:
    """Preparar edição: as ferramentas técnicas da revisão mais recente
    (plantas, grafo, alinhamento, rotas, estandes, expositores, posições e
    publicação), agrupadas, com a situação de cada uma. Só leitura: cada
    ferramenta continua na própria página."""
    from .graph_copy import graph_of
    from .overview import roadmap
    from .route_validation import validate_routes

    edition = _edition_or_404(db, edition_id)
    revision = svc.latest_revision(edition)
    ov = edition_overview(db, edition)
    steps, done = roadmap(edition, ov)
    plan, graph, align, fair, places, publication = steps
    base = ov.base
    if graph_of(db, revision) is None:
        routes = ("todo", "Precisa da cópia do grafo.")
    else:
        blocking = len(validate_routes(db, revision).blocking)
        routes = ("alert", f"{blocking} problema(s) impedem a publicação.") if blocking \
            else ("done", "Origens e destinos alcançáveis.")
    groups = [
        ("Mapa", [
            ("Plantas", "map", plan.url, plan.state, plan.detail),
            ("Grafo", "graph", graph.url, graph.state, graph.detail),
            ("Alinhamento", "target", align.url, align.state, align.detail),
            ("Rotas", "route", f"{base}/rotas", *routes),
        ]),
        ("Feira", [
            ("Estandes", "grid", f"{base}/estandes",
             "done" if revision.stands else "todo", f"{len(revision.stands)} estande(s)"),
            ("Expositores", "store", f"{base}/expositores", fair.state, fair.detail),
            ("Posições e chegadas", "pin", places.url, places.state, places.detail),
            ("Sugestões de posição", "copy", f"{base}/sugestoes-posicoes", "todo",
             "Propostas de posição a partir do grafo, para revisar."),
        ]),
        ("Publicação", [
            ("Pacote e publicação", "flag", publication.url, publication.state,
             publication.detail),
            ("Diferenças da revisão", "list", f"{base}/diferencas", "todo",
             "O que muda em relação à revisão publicada."),
            ("Estado e edição padrão", "settings", f"/admin/edicoes/{edition.id}#publicacao",
             "todo", "Mover de estado, criar revisão e definir a edição padrão."),
        ]),
    ]
    return _render(request, "edition_prepare.html", {
        "edition": edition, "revision": revision, "groups": groups,
        "roadmap": steps, "roadmap_done": done, "issues": ov.issues,
    }, admin=admin)


@router.post("/edicoes/{edition_id}/nome", response_class=HTMLResponse)
def rename_edition(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    name: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    try:
        svc.rename_edition(db, edition, name)
    except svc.EditionError as e:
        return _redirect(f"/admin/edicoes/{edition.id}", str(e), request)
    return _redirect(f"/admin/edicoes/{edition.id}", "Nome atualizado.", request)


@router.post("/edicoes/{edition_id}/datas", response_class=HTMLResponse)
def edition_dates(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    inicio: Annotated[str, Form(max_length=10)] = "",
    fim: Annotated[str, Form(max_length=10)] = "",
) -> Response:
    """Datas da feira (fluxo de acessos dos expositores), auditadas."""
    from datetime import date

    from . import edition_admin as eadm

    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    url = f"/admin/edicoes/{edition.id}#datas"
    try:
        starts, ends = date.fromisoformat(inicio), date.fromisoformat(fim)
    except ValueError:
        return _redirect(url, "Informe o primeiro e o último dia da feira.", request,
                         error=True)
    try:
        changed = svc.set_fair_dates(db, edition, starts, ends)
    except svc.EditionError as e:
        db.rollback()
        return _redirect(url, str(e), request, error=True)
    if not changed:
        return _redirect(url, "As datas já eram essas: nada foi alterado.", request)
    eadm.audit(db, admin, "datas_feira",
               f"Datas da feira: {starts.strftime('%d/%m/%Y')} a {ends.strftime('%d/%m/%Y')}",
               edition=edition,
               details={"inicio": starts.isoformat(), "fim": ends.isoformat()})
    db.commit()
    return _redirect(url, "Datas da feira salvas.", request)


@router.post("/edicoes/{edition_id}/status", response_class=HTMLResponse)
def change_status(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    target: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    try:
        svc.change_status(db, edition, EditionStatus(target))
    except ValueError as e:  # EditionError ou estado inexistente
        message = str(e) if isinstance(e, svc.EditionError) else (
            "Estado inválido."
        )
        return _redirect(f"/admin/edicoes/{edition.id}", message, request)
    return _redirect(
        f"/admin/edicoes/{edition.id}",
        f"Estado alterado para {svc.STATUS_LABELS[edition.status]}.",
        request,
    )


@router.get("/edicoes/{edition_id}/duplicar", response_class=HTMLResponse)
def duplicate_page(
    request: Request, edition_id: int, db: Db, admin: Admin
) -> Response:
    source = _edition_or_404(db, edition_id)
    return _render(
        request,
        "edition_form.html",
        {
            "action": f"/admin/edicoes/{source.id}/duplicar",
            "title": f"Preparar nova edição a partir de {source.name}",
            "source": source,
            "options": {"plantas", "estandes", "expositores", "grafo"},
        },
        admin=admin,
    )


@router.post("/edicoes/{edition_id}/duplicar", response_class=HTMLResponse)
def duplicate(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    slug: Annotated[str, Form()] = "",
    name: Annotated[str, Form()] = "",
    copiar: Annotated[list[str] | None, Form()] = None,
) -> Response:
    """Duplicação **seletiva** (Painel Administrativo): só as estruturas
    marcadas. Posições, associações e chegadas ficam de fora por padrão."""
    _check_csrf(request, csrf)
    source = _edition_or_404(db, edition_id)
    from . import edition_admin as eadm

    chosen = set(copiar or [])
    try:
        edition = eadm.duplicate_selective(
            db, source, slug=slug, name=name,
            options=eadm.CopyOptions.from_form(chosen), created_by=admin,
        )
    except (svc.EditionError, eadm.EditionAdminError) as e:
        db.rollback()
        return _render(
            request,
            "edition_form.html",
            {
                "action": f"/admin/edicoes/{source.id}/duplicar",
                "title": f"Preparar nova edição a partir de {source.name}",
                "source": source,
                "options": chosen,
                "error": str(e),
                "slug": slug,
                "name": name,
            },
            status_code=400,
            admin=admin,
        )
    return _redirect(
        f"/admin/edicoes/{edition.id}",
        f"{edition.name} criada a partir de {source.name}, em rascunho. "
        f"{source.name} continua como estava.",
        request,
    )
