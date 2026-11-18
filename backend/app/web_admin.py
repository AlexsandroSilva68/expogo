"""Rotas do Painel Administrativo acrescentadas sobre o painel existente.

- Edição padrão do aplicativo, histórico (trilha) e indicadores da edição;
- restauração de uma revisão publicada anterior e comparação entre
  revisões (prévia antes de publicar);
- moderação do feed.

Mesmas regras de todo o painel: administrador logado (`Admin`), CSRF em
todo POST, recurso de outra edição = 404, operação recusada = mensagem e
nada gravado.
"""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse, Response
from sqlalchemy import select

from . import dashboard_insights
from . import admin_dashboard
from . import edition_admin as eadm
from . import metrics
from . import moderation as mod
from . import publications as pubs
from .api_feed import image_response
from .identity import as_utc
from .models import Edition, ExhibitorSpace, PublicationImage
from .publication import PublicationError, create_revision
from .revision_diff import compare
from .web import Admin, CsrfField, Db, _check_csrf, _edition_or_404, _redirect, _render
from .web_revision import _base, _revision_or_404

router = APIRouter(prefix="/admin")


# ------------------------------------------------------- edição padrão


@router.post("/edicoes/{edition_id}/padrao", response_class=HTMLResponse)
def set_default(request: Request, edition_id: int, db: Db, admin: Admin,
                csrf: CsrfField) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    try:
        previous = eadm.set_default_edition(db, edition, admin)
    except eadm.EditionAdminError as e:
        db.rollback()
        return _redirect(f"/admin/edicoes/{edition.id}", str(e), request, error=True)
    message = f"{edition.name} é agora a edição padrão do aplicativo."
    if previous is not None:
        message += f" Antes era {previous.name}; para voltar, defina-a como padrão de novo."
    return _redirect(f"/admin/edicoes/{edition.id}", message, request)


# --------------------------------------------------------- restauração


@router.post("/edicoes/{edition_id}/revisoes/{revision_id}/restaurar",
             response_class=HTMLResponse)
def restore(request: Request, edition_id: int, revision_id: int, db: Db, admin: Admin,
            csrf: CsrfField) -> Response:
    _check_csrf(request, csrf)
    source = _revision_or_404(db, edition_id, revision_id)
    edition = source.edition
    try:
        revision = create_revision(db, edition, created_by=admin, from_revision=source)
    except PublicationError as e:
        db.rollback()
        return _redirect(f"/admin/edicoes/{edition.id}", str(e), request, error=True)
    eadm.audit(db, admin, "revisao_restaurada",
               f"Revisão {revision.package_version} criada com os dados da revisão "
               f"{source.package_version}, para restaurá-la.",
               edition=edition, revision=revision,
               details={"origem": source.package_version})
    return _redirect(
        f"{_base(revision)}/diferencas",
        f"Revisão {revision.package_version} criada com os dados da revisão "
        f"{source.package_version}. Confira as diferenças, exporte, certifique e publique.",
        request)


# ----------------------------------------------------------- diferenças


@router.get("/edicoes/{edition_id}/revisoes/{revision_id}/diferencas",
            response_class=HTMLResponse)
def differences(request: Request, edition_id: int, revision_id: int, db: Db,
                admin: Admin) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    diff = compare(db, revision)
    plans = list(revision.floor_plans)
    marks = {}
    for section in diff.sections:
        for change in section.changes:
            if change.where is not None:
                x, y, plan_id = change.where
                marks.setdefault(plan_id, []).append((x, y, change))
    return _render(request, "revision_diff.html", {
        "edition": revision.edition, "revision": revision, "base": _base(revision),
        "diff": diff, "plans": [p for p in plans if p.id in marks], "marks": marks,
    }, admin=admin)


# ------------------------------------------------------------ histórico


@router.get("/edicoes/{edition_id}/historico", response_class=HTMLResponse)
def edition_history(request: Request, edition_id: int, db: Db, admin: Admin) -> Response:
    from .package_export import published_export_of

    edition = _edition_or_404(db, edition_id)
    return _render(request, "edition_history.html", {
        "edition": edition, "events": eadm.history(db, edition, limit=300),
        "labels": eadm.ACTION_LABELS,
        # Revisões, diferenças, restauração e nova edição (antes na visão geral).
        "states": eadm.revision_states(edition),
        "restorable": {r.id for r in edition.revisions
                       if r.status.value == "substituida"
                       and published_export_of(db, r) is not None},
    }, admin=admin)


# ------------------------------------------------------------ indicadores


def _chart(values, days, width=640, height=150):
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


@router.get("/edicoes/{edition_id}/painel", response_class=HTMLResponse)
def dashboard(request: Request, edition_id: int, db: Db, admin: Admin,
              periodo: str | None = None, inicio: str | None = None,
              fim: str | None = None) -> Response:
    edition = _edition_or_404(db, edition_id)
    first = as_utc(edition.created_at).astimezone(metrics.BRT).date()
    period = metrics.period_from(periodo, inicio, fim, first)
    board = admin_dashboard.build(db, edition, period)
    editions = list(db.scalars(select(Edition).order_by(Edition.created_at.desc())))
    # Dashboard: além das métricas do período, a preparação da feira e a
    # situação dos acessos das empresas (só leitura, cálculos existentes).
    from . import access_validity as validity
    from . import space_overview
    from .overview import edition_overview, roadmap

    ov = edition_overview(db, edition)
    steps, done = roadmap(edition, ov) if ov else ([], 0)
    access = space_overview.access_overview(db, edition).counts
    expired = sum(1 for sp in db.scalars(select(ExhibitorSpace).where(
        ExhibitorSpace.edition_id == edition.id)) if validity.is_expired(sp))
    t = board.totals
    funnel = [("Rotas solicitadas", t.get("rota_solicitada", 0)),
              ("Navegações iniciadas", t.get("navegacao_iniciada", 0)),
              ("Chegadas confirmadas", t.get("chegada_confirmada", 0))]
    return _render(request, "edition_dashboard.html", {
        "edition": edition, "board": board, "period": period, "editions": editions,
        "min_journeys": metrics.MIN_JOURNEYS,
        "charts": {k: _chart(v, board.days) for k, v in board.series.items()},
        "quick": metrics.quick_periods(period),
        "roadmap": steps, "roadmap_done": done, "issues": ov.issues if ov else [],
        "access": access, "expired": expired,
        "funnel": funnel, "funnel_top": max((n for _, n in funnel), default=0),
        "top_max": max((n for _, n in board.top_spaces), default=0),
        # Dados extras do Dashboard (por expositor, variação, horários de
        # pico, categorias, feed, base publicada, atividade recente).
        "ins": dashboard_insights.build(db, edition, period,
                                        request.app.state.plan_storage),
        "weekdays": dashboard_insights.WEEKDAYS,
        "kpi_icons": {"rota_solicitada": "route", "navegacao_iniciada": "map",
                      "chegada_confirmada": "check", "favorito_adicionado": "flag",
                      "visita_marcada": "list"},
        "brt": metrics.BRT,
    }, admin=admin)


# ------------------------------------------------------------- moderação


@router.get("/moderacao", response_class=HTMLResponse)
def moderation_list(request: Request, db: Db, admin: Admin,
                    edicao: str | None = None, empresa: str | None = None,
                    status: str | None = None, moderada: str | None = None,
                    q: str | None = None) -> Response:
    edition_id = int(edicao) if edicao and edicao.isdigit() else None
    space_id = int(empresa) if empresa and empresa.isdigit() else None
    editions = list(db.scalars(select(Edition).order_by(Edition.created_at.desc())))
    spaces = list(db.scalars(
        select(ExhibitorSpace).where(ExhibitorSpace.edition_id == edition_id)
        .order_by(ExhibitorSpace.display_name))) if edition_id else []
    items = mod.search(db, edition_id=edition_id, space_id=space_id, status=status,
                       moderated=moderada, q=q)
    edition = db.get(Edition, edition_id) if edition_id else None
    return _render(request, "moderation_list.html", {
        "items": items, "editions": editions, "spaces": spaces,
        "engagement": pubs.engagement(db, [p.id for p in items]),
        "filters": {"edicao": edition_id, "empresa": space_id, "status": status or "",
                    "moderada": moderada or "", "q": q or ""},
        "pub_status": pubs.STATUS_LABELS, "edition": edition,
    }, admin=admin)


def _publication_or_404(db, public_id: str):
    publication = mod.get(db, public_id)
    if publication is None:
        raise HTTPException(status_code=404, detail="Publicação não encontrada.")
    return publication


@router.get("/moderacao/{public_id}", response_class=HTMLResponse)
def moderation_detail(request: Request, public_id: str, db: Db, admin: Admin) -> Response:
    publication = _publication_or_404(db, public_id)
    return _render(request, "moderation_detail.html", {
        "pub": publication, "history": mod.history(db, publication),
        "events": pubs.history(db, publication), "event_labels": pubs.EVENT_LABELS,
        "engagement": pubs.engagement(db, [publication.id]).get(publication.id),
        "pub_status": pubs.STATUS_LABELS, "author": pubs.author_name(publication),
        "edition": db.get(Edition, publication.edition_id),
    }, admin=admin)


@router.get("/moderacao/{public_id}/imagens/{image_id}")
def moderation_image(request: Request, public_id: str, image_id: int, db: Db,
                     admin: Admin) -> Response:
    publication = _publication_or_404(db, public_id)
    image = db.get(PublicationImage, image_id)
    if image is None or image.publication_id != publication.id:
        raise HTTPException(status_code=404, detail="Imagem não encontrada.")
    return image_response(request, image, public=False)


@router.post("/moderacao/{public_id}/{acao}", response_class=HTMLResponse)
def moderation_action(request: Request, public_id: str, acao: str, db: Db, admin: Admin,
                      csrf: CsrfField,
                      justificativa: Annotated[str, Form(max_length=2000)] = "") -> Response:
    _check_csrf(request, csrf)
    publication = _publication_or_404(db, public_id)
    action = {"retirar": mod.moderate, "liberar": mod.release}.get(acao)
    if action is None:
        raise HTTPException(status_code=404, detail="Operação desconhecida.")
    try:
        action(db, publication, admin, justificativa)
    except mod.ModerationError as e:
        db.rollback()
        return _redirect(f"/admin/moderacao/{public_id}", str(e), request, error=True)
    message = ("Publicação retirada do feed. O expositor não consegue publicá-la de novo "
               "até ela ser liberada." if acao == "retirar" else
               "Publicação liberada: o expositor pode publicá-la de novo.")
    return _redirect(f"/admin/moderacao/{public_id}", message, request)


# ------------------------------------------------- sugestões de posição


@router.get("/edicoes/{edition_id}/revisoes/{revision_id}/sugestoes-posicoes",
            response_class=HTMLResponse)
def placement_page(request: Request, edition_id: int, revision_id: int, db: Db,
                   admin: Admin) -> Response:
    from . import placement_suggestions as ps
    from .revision_data import is_editable

    revision = _revision_or_404(db, edition_id, revision_id)
    return _render(request, "placement_suggestions.html", {
        "edition": revision.edition, "revision": revision, "base": _base(revision),
        "items": ps.suggestions(db, revision), "editable": is_editable(revision),
        "without": [s for s in revision.stands if s.pos_x is None],
    }, admin=admin)


@router.post("/edicoes/{edition_id}/revisoes/{revision_id}/sugestoes-posicoes",
             response_class=HTMLResponse)
def placement_apply(request: Request, edition_id: int, revision_id: int, db: Db,
                    admin: Admin, csrf: CsrfField,
                    estandes: Annotated[list[int] | None, Form()] = None) -> Response:
    from . import placement_suggestions as ps
    from .revision_data import RevisionDataError

    _check_csrf(request, csrf)
    revision = _revision_or_404(db, edition_id, revision_id)
    url = f"{_base(revision)}/sugestoes-posicoes"
    if not estandes:
        return _redirect(url, "Nenhuma sugestão escolhida: nada foi gravado.", request,
                         error=True)
    try:
        applied = ps.apply(db, revision, set(estandes))
    except RevisionDataError as e:
        db.rollback()
        return _redirect(url, str(e), request, error=True)
    eadm.audit(db, admin, "posicoes_sugeridas",
               f"{applied} posição(ões) de estande aplicada(s) a partir da edição anterior.",
               revision=revision)
    return _redirect(url, f"{applied} posição(ões) aplicada(s). Confira no editor e "
                          "defina os nós de chegada.", request)
