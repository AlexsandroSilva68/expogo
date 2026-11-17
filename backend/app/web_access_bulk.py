"""Convites e acessos em lote, no painel (rotas de `app/access_bulk.py`).

Mesmo prefixo da página de acessos (`/admin/edicoes/{id}/acessos`):

- ``POST .../preparar``: cria e associa um acesso para cada cadastro da
  revisão atual que ainda não tem (uma transação);
- ``GET .../contatos/modelo.csv``: modelo da planilha de contatos, com os
  expositores da revisão atual;
- ``POST .../contatos``: lê a planilha de contatos e mostra o relatório;
  aplica tudo numa transação **só se não houver erro**;
- ``POST .../lote``: envia (ou reenvia) convites, ou define a validade,
  dos acessos marcados. Cada acesso numa transação própria; o resultado de
  cada um aparece no relatório;
- ``POST .../{public_id}/contato``: grava o e-mail de contato de um acesso.

Só para o administrador global logado, com CSRF. As respostas com e-mails
têm `Cache-Control: no-store`. Nenhum código de convite aparece aqui: no
lote, os convites saem só por e-mail.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date
from typing import Annotated
from urllib.parse import urlencode

from fastapi import APIRouter, File, Form, Request, UploadFile
from fastapi.responses import HTMLResponse, Response
from sqlalchemy.exc import DBAPIError, IntegrityError

from . import access_bulk as bulk
from . import access_validity as validity
from .access_errors import AccessError
from .api_common import _is_retryable
from .models import EditionStatus
from .spreadsheet import MAX_IMPORT_BYTES, ImportFileError
from .web import Admin, CsrfField, Db, _check_csrf, _edition_or_404, _redirect, _render
from .web_spaces import CONFLICT_MESSAGE, _attempt, _base, _no_store, _space_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/acessos")

ACTION_SEND, ACTION_VALIDITY = "convite", "validade"


def _back(edition, voltar: str) -> str:
    """Para onde voltar depois da ação: a lista com os filtros que estavam
    abertos. Só endereços da própria lista (nunca outro site)."""
    base = _base(edition)
    if voltar and (voltar == base or voltar.startswith(base + "?")):
        return voltar
    return base


@dataclass(frozen=True)
class BulkResult:
    name: str
    public_id: str
    #: `ok`, `ignorado` ou `erro`.
    outcome: str
    message: str


def _ends_at(edition, choice: str, raw: str):
    """A validade escolhida no formulário: `padrao` (fim do último dia da
    feira), `data` (o dia informado) ou `manter` (`None`)."""
    if choice == "padrao":
        ends_at = validity.default_access_end(edition)
        if ends_at is None:
            raise AccessError(
                422, "fair_dates_missing",
                "Cadastre as datas da feira para usar a validade padrão.",
            )
        return ends_at
    if choice == "data":
        try:
            day = date.fromisoformat(raw)
        except ValueError:
            raise AccessError(422, "invalid_access_end", "Informe uma data válida.") from None
        return validity.validate_new_end(edition, day)
    return None


@router.post("/preparar", response_class=HTMLResponse)
def prepare(
    request: Request, edition_id: int, db: Db, admin: Admin, csrf: CsrfField
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    url = _base(edition)

    def operation() -> tuple[str, str]:
        created = bulk.prepare_spaces(db, edition, admin)
        if not created:
            return url, "Todos os cadastros da revisão atual já têm acesso."
        return url, (
            f"{created} acesso(s) criado(s) e associado(s), pendentes. Informe os "
            "contatos e envie os convites."
        )

    return _attempt(request, db, operation, error_url=url)


@router.get("/contatos/modelo.csv")
def contacts_template(request: Request, edition_id: int, db: Db, admin: Admin) -> Response:
    edition = _edition_or_404(db, edition_id)
    body = bulk.contacts_template(db, edition)
    return Response(
        body.encode("utf-8"),
        media_type="text/csv; charset=utf-8",
        headers={
            "Content-Disposition": f'attachment; filename="contatos-{edition.slug}.csv"',
            "Cache-Control": "no-store",
        },
    )


@router.post("/contatos", response_class=HTMLResponse)
async def contacts_import(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    arquivo: Annotated[UploadFile, File()],
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    url = _base(edition)
    if edition.status == EditionStatus.ARQUIVADA:
        return _redirect(url, "Edição arquivada: somente leitura.", request, error=True)
    content = await arquivo.read(MAX_IMPORT_BYTES + 1)
    try:
        plan = bulk.plan_contacts(db, edition, arquivo.filename or "", content)
    except ImportFileError as error:
        return _redirect(url, str(error), request, error=True)
    applied = None
    if not plan.errors:
        # Tudo ou nada: qualquer falha desfaz a planilha inteira.
        try:
            applied = bulk.apply_contacts(db, edition, plan, admin)
            db.commit()
        except AccessError as error:
            db.rollback()
            return _redirect(url, error.message, request, error=True)
        except IntegrityError:
            db.rollback()
            return _redirect(url, CONFLICT_MESSAGE, request, error=True)
        except DBAPIError as error:
            db.rollback()
            if not _is_retryable(error):
                raise
            return _redirect(url, CONFLICT_MESSAGE, request, error=True)
        except BaseException:
            db.rollback()
            raise
    return _no_store(_render(
        request,
        "spaces_contacts_report.html",
        {
            "edition": edition,
            "plan": plan,
            "applied": applied,
            "filename": arquivo.filename or "planilha",
            "back_url": url,
        },
        admin=admin,
    ))


@router.post("/lote", response_class=HTMLResponse)
def bulk_action(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    ids: Annotated[list[str], Form()] = [],  # noqa: B006 - FastAPI copia
    acao: Annotated[str, Form()] = "",
    validade: Annotated[str, Form()] = "manter",
    ate: Annotated[str, Form(max_length=10)] = "",
    reenviar: Annotated[str, Form()] = "",
    voltar: Annotated[str, Form(max_length=500)] = "",
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    url = _back(edition, voltar)
    selected = list(dict.fromkeys(i for i in ids if i))
    if not selected:
        return _redirect(url, "Marque pelo menos um expositor.", request, error=True)
    if acao not in (ACTION_SEND, ACTION_VALIDITY):
        return _redirect(url, "Escolha a ação.", request, error=True)
    mailer = request.app.state.mailer
    if acao == ACTION_SEND:
        if not getattr(mailer, "available", False):
            return _redirect(
                url,
                "O envio de e-mail não está configurado neste servidor: os convites "
                "em lote saem só por e-mail.",
                request, error=True,
            )
        if len(selected) > bulk.MAX_SEND:
            return _redirect(
                url,
                f"Envie no máximo {bulk.MAX_SEND} convites por vez "
                f"({len(selected)} marcados).",
                request, error=True,
            )
    if acao == ACTION_VALIDITY and validade == "manter":
        return _redirect(url, "Escolha a nova validade.", request, error=True)
    try:
        ends_at = _ends_at(edition, validade, ate)
    except AccessError as error:
        return _redirect(url, error.message, request, error=True)

    results: list[BulkResult] = []
    for public_id in selected:
        try:
            space = _space_or_404(db, edition, public_id)
        except Exception:  # noqa: BLE001 - de outra edição ou inexistente
            results.append(BulkResult("?", public_id, "erro", "Acesso não encontrado."))
            continue
        name = space.display_name
        try:
            if acao == ACTION_SEND:
                message = bulk.send_invite(
                    db, mailer, space, admin, reissue=reenviar == "sim", ends_at=ends_at
                )
            else:
                message = bulk.set_validity(db, space, ends_at, admin)
            db.commit()
            results.append(BulkResult(name, public_id, "ok", message))
        except bulk.Skipped as skip:
            db.rollback()
            results.append(BulkResult(name, public_id, "ignorado", str(skip)))
        except AccessError as error:
            db.rollback()
            results.append(BulkResult(name, public_id, "erro", error.message))
        except IntegrityError:
            db.rollback()
            results.append(BulkResult(name, public_id, "erro", CONFLICT_MESSAGE))
        except DBAPIError as error:
            db.rollback()
            if not _is_retryable(error):
                raise
            results.append(BulkResult(name, public_id, "erro", CONFLICT_MESSAGE))
    if len(results) == 1 and voltar:
        # Ação de uma linha só: volta para a lista, com o resultado.
        only = results[0]
        return _redirect(url, f"{only.name}: {only.message}", request,
                         error=only.outcome != "ok")
    return _no_store(_render(
        request,
        "spaces_bulk_report.html",
        {
            "edition": edition,
            "results": results,
            "action": acao,
            "counts": {k: sum(1 for r in results if r.outcome == k)
                       for k in ("ok", "ignorado", "erro")},
            "back_url": url,
        },
        admin=admin,
    ))


@router.post("/novo", response_class=HTMLResponse)
def create_exhibitor(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    nome: Annotated[str, Form(max_length=150)] = "",
    codigo: Annotated[str, Form(max_length=32)] = "",
    categoria: Annotated[str, Form(max_length=80)] = "",
    email: Annotated[str, Form(max_length=254)] = "",
    voltar: Annotated[str, Form(max_length=500)] = "",
) -> Response:
    """Cadastra um expositor que não estava na lista: cadastro na revisão
    em preparação + acesso pendente + contato."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    url = _back(edition, voltar)

    def operation() -> tuple[str, str]:
        space = bulk.create_with_access(db, edition, admin, name=nome, code=codigo,
                                        category=categoria, email=email)
        return url, f"Expositor {space.display_name} cadastrado. Agora é só enviar o convite."

    return _attempt(request, db, operation, error_url=url)


@router.post("/{public_id}/excluir", response_class=HTMLResponse)
def delete_access(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    confirmar: Annotated[str, Form()] = "",
    voltar: Annotated[str, Form(max_length=500)] = "",
) -> Response:
    """Exclui um acesso nunca usado (com confirmação). O cadastro do
    expositor continua na revisão."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = _back(edition, voltar)

    def operation() -> tuple[str, str]:
        if confirmar != "sim":
            raise AccessError(422, "confirmation_required", "Confirme a exclusão.")
        name = bulk.delete_space(db, space, admin)
        return url, f"Acesso de {name} excluído. O cadastro do expositor continua."

    return _attempt(request, db, operation, error_url=url)


@router.post("/{public_id}/contato", response_class=HTMLResponse)
def space_contact(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    email: Annotated[str, Form(max_length=254)] = "",
    voltar: Annotated[str, Form(max_length=500)] = "",
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = _back(edition, voltar) if voltar else f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        if not bulk.set_contact(db, space, email, admin):
            return url, f"{space.display_name}: o contato já era esse."
        return url, (f"{space.display_name}: contato gravado." if email.strip()
                     else f"{space.display_name}: contato retirado.")

    return _attempt(request, db, operation, error_url=url)


#: Filtros rápidos da lista (a ordem é a da tela).
BUCKETS = {
    "": "Todos",
    "sem_email": "Sem e-mail",
    "pronto": "Prontos para convidar",
    "convidado": "Convite enviado",
    "convite_vencido": "Convite vencido",
    "com_acesso": "Com acesso",
    "bloqueado": "Suspensos ou expirados",
}


def bucket_of(s) -> str:
    """Em que filtro rápido o expositor está (um só, o mais avançado)."""
    if s.access_state in ("suspenso", "expirado"):
        return "bloqueado"
    if s.owner_email:
        return "com_acesso"
    if s.pending_invitation is not None:
        return "convite_vencido" if s.pending_invitation.expired else "convidado"
    if s.contact_email:
        return "pronto"
    return "sem_email"


def list_context(request: Request, edition, data) -> dict:
    """A lista de convites e acessos: filtros rápidos (com contagem),
    categoria, integrações, validade padrão e a prévia do e-mail."""
    settings = request.app.state.settings
    mailer = request.app.state.mailer
    params = request.query_params
    filtro = params.get("filtro", "")
    filtro = filtro if filtro in BUCKETS else ""
    categoria = params.get("categoria", "")[:80]
    by_bucket = {key: 0 for key in BUCKETS}
    categories: dict[str, int] = {}
    for s in data.spaces:
        by_bucket[""] += 1
        by_bucket[bucket_of(s)] += 1
        cat = s.current_link.exhibitor_category if s.current_link else None
        if cat:
            categories[cat] = categories.get(cat, 0) + 1
    rows = [
        s for s in data.spaces
        if (not filtro or bucket_of(s) == filtro)
        and (not categoria or (s.current_link and s.current_link.exhibitor_category == categoria))
    ]
    # Como a planilha do organizador: pelo código oficial (sem código no fim).
    rows.sort(key=lambda s: (
        not (s.current_link and s.current_link.exhibitor_code),
        (s.current_link.exhibitor_code or "") if s.current_link else "",
        s.name.casefold()))
    default_end = validity.default_access_end(edition)
    sample = next(iter(rows), None)
    subject, body = bulk.invitation_preview(
        edition, settings.invite_base_url,
        sample.name if sample else "Nome do expositor",
        (sample.contact_email if sample else "") or "",
    )
    here = str(request.url.path) + (f"?{request.url.query}" if request.url.query else "")
    query = " ".join(params.get("q", "").split())[:100]

    def filter_url(key: str) -> str:
        values = {"filtro": key, "q": query, "categoria": categoria}
        return f"{request.url.path}?{urlencode({k: v for k, v in values.items() if v})}"

    return {
        "filter_url": filter_url,
        "rows": rows,
        "buckets": BUCKETS,
        "bucket_counts": by_bucket,
        "bucket_of": bucket_of,
        "filtro": filtro,
        "categoria": categoria,
        "categories": sorted(categories.items()),
        "here": here,
        "mail_ready": bool(getattr(mailer, "available", False)),
        "invite_base": settings.invite_base_url,
        "default_end": validity.format_end(default_end) if default_end else None,
        "preview_subject": subject,
        "preview_body": body,
        "max_send": bulk.MAX_SEND,
        "with_contact": sum(1 for s in data.spaces if s.contact_email),
    }


# ================================================ página inicial dos cadastros

hub_router = APIRouter(prefix="/admin/edicoes/{edition_id}")


@hub_router.get("/cadastros", response_class=HTMLResponse)
def registry_hub(request: Request, edition_id: int, db: Db, admin: Admin) -> Response:
    """Cadastros da edição, em cartões: expositores (a tabela de código,
    nome, e-mail e convite), importação, exportação e estandes."""
    from .editions import latest_revision
    from . import space_overview as overview

    edition = _edition_or_404(db, edition_id)
    revision = latest_revision(edition)
    spaces = overview.list_spaces(db, edition)
    return _render(request, "registry_hub.html", {
        "edition": edition,
        "revision": revision,
        "exhibitors": len(revision.exhibitors) if revision else 0,
        "spaces": len(spaces),
        "with_email": sum(1 for s in spaces if s.contact_email),
        "with_owner": sum(1 for s in spaces if s.owner_email),
        "stands": len(revision.stands) if revision else 0,
    }, admin=admin)
