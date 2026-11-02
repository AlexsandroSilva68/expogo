"""Acesso dos expositores no painel (F6.2 / E3, E4.1 e E4.2).

Duas páginas no nível da edição (os espaços pertencem à edição, não à
revisão):

- ``GET /admin/edicoes/{edition_id}/acessos``: lista, com busca, filtro
  por situação e contadores;
- ``GET /admin/edicoes/{edition_id}/acessos/{public_id}``: detalhe de um
  espaço.

Ações (E4.1), todas pelos serviços da E1 (`app/exhibitor_access.py`):

- ``POST .../acessos``: cria o espaço (pendente) e, opcionalmente, o
  associa a um cadastro sem espaço da revisão atual, na mesma transação;
- ``POST .../acessos/{public_id}/associar``: associa um cadastro da
  revisão atual;
- ``POST .../acessos/{public_id}/desassociar``: desfaz a associação da
  revisão atual, com confirmação.

Ações (E4.2):

- ``POST .../acessos/{public_id}/habilitar``: habilita (pendente) ou
  reabilita (suspenso);
- ``POST .../acessos/{public_id}/suspender``: suspende, com confirmação.
  O serviço encerra as sessões de portal do acesso principal que não tiver
  outro espaço ativo (regra da E1).

Só para o administrador global logado (`Admin`), com CSRF. Um espaço de
outra edição dá 404; o cadastro e a revisão têm de ser os da revisão mais
recente desta edição (D7). Cada ação passa por [_attempt]: confirma antes
de responder e, em qualquer erro, desfaz tudo antes de responder. As
respostas das páginas têm `Cache-Control: no-store` (trazem e-mails). Nada
daqui mostra tokens ou hashes: as consultas (`app/space_overview.py`) nem
os carregam.
"""

from __future__ import annotations

from collections.abc import Callable
from typing import Annotated

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse, RedirectResponse, Response
from sqlalchemy import select
from sqlalchemy.exc import DBAPIError, IntegrityError
from sqlalchemy.orm import Session

from . import exhibitor_access as access
from . import space_overview as overview
from .access_errors import AccessError
from .api_common import _is_retryable
from .editions import latest_revision
from .models import (
    Edition,
    EditionRevision,
    EditionStatus,
    Exhibitor,
    ExhibitorSpaceEvent,
    SpaceEventKind,
    SpaceStatus,
)
from .revision_data import is_editable
from .web import Admin, CsrfField, Db, _check_csrf, _edition_or_404, _redirect, _render

router = APIRouter(prefix="/admin/edicoes/{edition_id}/acessos")

STATUS_LABELS = {
    SpaceStatus.ATIVO: "Ativo",
    SpaceStatus.PENDENTE: "Pendente",
    SpaceStatus.SUSPENSO: "Suspenso",
}
INVITATION_LABELS = {
    "pendente": "Pendente",
    "expirado": "Expirado",
    "revogado": "Revogado",
    "aceito": "Aceito",
}
ROLE_LABELS = {"responsavel": "Acesso principal", "funcionario": "Funcionário"}
MEMBER_LABELS = {"ativo": "Ativo", "suspenso": "Suspenso", "revogado": "Revogado"}
PERMISSION_LABELS = {
    "equipe.gerir": "Gerir equipe",
    "publicacoes.publicar": "Publicar",
    "publicacoes.gerir": "Gerir publicações",
    "estatisticas.ver": "Ver estatísticas",
}
EVENT_LABELS = {
    "criado": "Espaço criado",
    "associado": "Cadastro associado",
    "desassociado": "Associação desfeita",
    "habilitado": "Habilitado",
    "suspenso": "Suspenso",
    "reabilitado": "Reabilitado",
    "convite_emitido": "Convite de acesso principal emitido",
    "convite_reemitido": "Convite de acesso principal reemitido",
    "convite_revogado": "Convite de acesso principal revogado",
    "acesso_revogado": "Acesso principal revogado",
}
DELIVERY_LABELS = {"manual": "entrega manual", "email": "e-mail"}

_LABELS = {
    "status_labels": STATUS_LABELS,
    "invitation_labels": INVITATION_LABELS,
    "role_labels": ROLE_LABELS,
    "member_labels": MEMBER_LABELS,
    "permission_labels": PERMISSION_LABELS,
    "event_labels": EVENT_LABELS,
    "delivery_labels": DELIVERY_LABELS,
}


def _no_store(response: Response) -> Response:
    response.headers["Cache-Control"] = "no-store"
    return response


def _base(edition: Edition) -> str:
    return f"/admin/edicoes/{edition.id}/acessos"


def _current_revision(edition: Edition) -> tuple[EditionRevision | None, bool]:
    """A revisão mais recente e se as associações dela podem mudar: edição
    não arquivada e revisão editável (D7)."""
    revision = latest_revision(edition)
    editable = (
        revision is not None
        and edition.status != EditionStatus.ARQUIVADA
        and is_editable(revision)
    )
    return revision, editable


@router.get("", response_class=HTMLResponse)
def spaces_list(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    q: str = "",
    situacao: str = "",
) -> Response:
    edition = _edition_or_404(db, edition_id)
    status = SpaceStatus(situacao) if situacao in {s.value for s in SpaceStatus} else None
    query = " ".join(q.split())[:100]
    data = overview.access_overview(db, edition, query=query, status=status)
    revision, editable = _current_revision(edition)
    return _no_store(_render(
        request,
        "spaces_list.html",
        {
            "edition": edition,
            "data": data,
            "query": query,
            "situacao": status.value if status else "",
            "archived": edition.status == EditionStatus.ARQUIVADA,
            "statuses": list(SpaceStatus),
            "editable": editable,
            "candidates": overview.unlinked_exhibitors(db, revision) if editable else [],
            **_LABELS,
        },
        admin=admin,
    ))


@router.get("/{public_id}", response_class=HTMLResponse)
def space_detail(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
) -> Response:
    edition = _edition_or_404(db, edition_id)
    try:
        detail = overview.space_detail(db, edition, public_id[:64])
    except AccessError:
        raise HTTPException(
            status_code=404, detail="Expositor não encontrado nesta edição."
        ) from None
    revision, editable = _current_revision(edition)
    current_link = next(
        (link for link in detail.links if revision and link.revision_id == revision.id),
        None,
    )
    return _no_store(_render(
        request,
        "space_detail.html",
        {
            "edition": edition,
            "detail": detail,
            "archived": edition.status == EditionStatus.ARQUIVADA,
            "revision": revision,
            "editable": editable,
            "current_link": current_link,
            "candidates": (
                overview.unlinked_exhibitors(db, revision)
                if editable and current_link is None else []
            ),
            **_LABELS,
        },
        admin=admin,
    ))


# ================================================================== ações

CONFLICT_MESSAGE = (
    "Outra operação alterou este expositor ao mesmo tempo. Nada foi "
    "gravado; tente novamente."
)
CONFIRM_MESSAGE = "Confirme a operação marcando a caixa de confirmação."
#: Violações de unicidade e de chave estrangeira: conflito com outra
#: operação simultânea (PostgreSQL e SQLite). Outras falhas de
#: integridade são erro de programação e continuam sendo erro (500).
_DATA_CONFLICT_SQLSTATES = {"23505", "23503"}
_DATA_CONFLICT_SQLITE = {
    "SQLITE_CONSTRAINT_UNIQUE",
    "SQLITE_CONSTRAINT_PRIMARYKEY",
    "SQLITE_CONSTRAINT_FOREIGNKEY",
}


def _is_data_conflict(error: IntegrityError) -> bool:
    orig = error.orig
    return (
        getattr(orig, "sqlstate", None) in _DATA_CONFLICT_SQLSTATES
        or getattr(orig, "sqlite_errorname", None) in _DATA_CONFLICT_SQLITE
    )


def _attempt(
    request: Request,
    db: Session,
    operation: Callable[[], tuple[str, str]],
    *,
    error_url: str,
) -> RedirectResponse:
    """Executa [operation] (que devolve o endereço e a mensagem de
    sucesso) e confirma a transação **antes** de responder.

    Em qualquer erro, desfaz a transação inteira antes de responder: nada
    feito pela metade é confirmado (ex.: criar o espaço e falhar ao
    associá-lo). Voltam para [error_url] com uma mensagem: erro de domínio
    (`AccessError`), conflito de integridade com outra operação e conflito
    transacional do PostgreSQL (deadlock, serialização, trava
    indisponível). Qualquer outro erro, inclusive de programação, continua
    sendo erro (500), já desfeito.
    """
    try:
        url, message = operation()
        db.commit()
    except AccessError as error:
        db.rollback()
        return _redirect(error_url, error.message, request)
    except IntegrityError as error:
        db.rollback()
        if not _is_data_conflict(error):
            raise
        return _redirect(error_url, CONFLICT_MESSAGE, request)
    except DBAPIError as error:
        db.rollback()
        if not _is_retryable(error):
            raise
        return _redirect(error_url, CONFLICT_MESSAGE, request)
    except BaseException:
        db.rollback()
        raise
    return _redirect(url, message, request)


def _parse_id(raw: str, what: str) -> int:
    try:
        return int(raw)
    except (TypeError, ValueError):
        raise AccessError(422, "invalid_choice", f"Escolha {what}.") from None


def _current_exhibitor(db: Session, edition: Edition, raw_id: str) -> Exhibitor:
    """O cadastro escolhido, só se for da revisão mais recente desta edição
    (D7). As demais regras (revisão editável, cadastro sem espaço) são do
    serviço da E1."""
    exhibitor = db.get(Exhibitor, _parse_id(raw_id, "um cadastro"))
    revision = latest_revision(edition)
    if exhibitor is None or revision is None or exhibitor.revision_id != revision.id:
        raise AccessError(
            422, "exhibitor_not_current",
            "O cadastro escolhido não é da revisão atual desta edição.",
        )
    return exhibitor


def _space_or_404(db: Session, edition: Edition, public_id: str):
    try:
        return overview.space_in_edition(db, edition, public_id[:64])
    except AccessError:
        raise HTTPException(
            status_code=404, detail="Expositor não encontrado nesta edição."
        ) from None


@router.post("", response_class=HTMLResponse)
def space_create(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    display_name: Annotated[str, Form()] = "",
    exhibitor_id: Annotated[str, Form()] = "",
) -> Response:
    """Cria o espaço (pendente) e, se um cadastro foi escolhido, o associa
    na mesma transação: se a associação falhar, o espaço não é criado."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)

    def operation() -> tuple[str, str]:
        space = access.create_space(db, edition, display_name, admin)
        url = f"{_base(edition)}/{space.public_id}"
        if not exhibitor_id:
            return url, f"Espaço criado (pendente): {space.display_name}."
        exhibitor = _current_exhibitor(db, edition, exhibitor_id)
        access.link_exhibitor(db, space, exhibitor, admin)
        return url, (
            f"Espaço criado (pendente) e associado ao cadastro {exhibitor.name}."
        )

    return _attempt(request, db, operation, error_url=_base(edition))


@router.post("/{public_id}/associar", response_class=HTMLResponse)
def space_link(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    exhibitor_id: Annotated[str, Form()] = "",
) -> Response:
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        exhibitor = _current_exhibitor(db, edition, exhibitor_id)
        access.link_exhibitor(db, space, exhibitor, admin)
        return url, f"Cadastro associado: {exhibitor.name}."

    return _attempt(request, db, operation, error_url=url)


@router.post("/{public_id}/desassociar", response_class=HTMLResponse)
def space_unlink(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    revision_id: Annotated[str, Form()] = "",
    confirmar: Annotated[str, Form()] = "",
) -> Response:
    """Desfaz a associação da revisão mais recente (D7), com confirmação
    conferida aqui (D6). As demais regras (revisão editável, associação
    não copiada) são do serviço da E1."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        if confirmar != "sim":
            raise AccessError(422, "confirmation_required", CONFIRM_MESSAGE)
        revision = latest_revision(edition)
        if revision is None or _parse_id(revision_id, "a revisão") != revision.id:
            raise AccessError(
                422, "revision_not_current",
                "Só a associação da revisão atual pode ser desfeita no painel.",
            )
        exhibitor = access.unlink_exhibitor(db, space, revision, admin)
        return url, f"Associação desfeita: {exhibitor.name}."

    return _attempt(request, db, operation, error_url=url)


@router.post("/{public_id}/habilitar", response_class=HTMLResponse)
def space_enable(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
) -> Response:
    """Habilita (pendente) ou reabilita (suspenso). Já ativo: nada muda."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        if not access.enable_space(db, space, admin):
            return url, "O espaço já estava ativo: nada foi alterado."
        # O tipo registrado pelo serviço, decidido com o espaço já travado.
        kind = db.scalar(
            select(ExhibitorSpaceEvent.kind)
            .where(ExhibitorSpaceEvent.space_id == space.id)
            .order_by(ExhibitorSpaceEvent.id.desc())
            .limit(1)
        )
        return url, (
            "Espaço reabilitado." if kind == SpaceEventKind.REABILITADO
            else "Espaço habilitado."
        )

    return _attempt(request, db, operation, error_url=url)


@router.post("/{public_id}/suspender", response_class=HTMLResponse)
def space_suspend(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    confirmar: Annotated[str, Form()] = "",
) -> Response:
    """Suspende, com confirmação conferida aqui (D6). Já suspenso: nada
    muda."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        if confirmar != "sim":
            raise AccessError(422, "confirmation_required", CONFIRM_MESSAGE)
        if not access.suspend_space(db, space, admin):
            return url, "O espaço já estava suspenso: nada foi alterado."
        return url, (
            "Espaço suspenso. O acesso principal perde o portal se não tiver "
            "outro espaço ativo."
        )

    return _attempt(request, db, operation, error_url=url)
