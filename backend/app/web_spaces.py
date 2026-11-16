"""Acesso dos expositores no painel (F6.2 / E3, E4.1, E4.2 e E4.3).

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

Ações (E4.3), com entrega **manual** (E2; sem e-mail até existir SMTP):

- ``POST .../acessos/{public_id}/convite``: gera (ou reemite, com
  confirmação) o convite de acesso principal e mostra o código **uma
  vez**, na própria resposta, depois do commit (`Cache-Control:
  no-store`). Contra envio duplicado, o formulário leva a versão dos
  convites do espaço, conferida pelo serviço com o espaço travado
  (`expected_last`).
- ``POST .../acessos/{public_id}/convites/{invitation_id}/revogar``:
  revoga o convite pendente, com confirmação;
- ``POST .../acessos/{public_id}/revogar-acesso``: revoga o acesso
  principal ativo, com confirmação.

O código do convite nunca vai para o banco (só o hash), o histórico, a
sessão, o cookie, a mensagem (flash), a URL ou um redirecionamento.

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

from datetime import date

from . import access_validity as validity
from . import exhibitor_access as access
from . import space_overview as overview
from .access_errors import AccessError
from .api_common import _is_retryable
from .editions import latest_revision
from .mailer import ManualDelivery, manual_invitation_link
from .models import (
    Edition,
    EditionRevision,
    EditionStatus,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorSpaceEvent,
    MembershipRole,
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
#: Situação calculada (inclui o acesso ativo com o prazo vencido).
ACCESS_LABELS = {
    validity.PENDENTE: "Pendente",
    validity.ATIVO: "Ativo",
    validity.SUSPENSO: "Suspenso",
    validity.EXPIRADO: "Expirado",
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
    "validade_definida": "Validade do acesso definida",
}
DELIVERY_LABELS = {"manual": "entrega manual", "email": "e-mail"}

_LABELS = {
    "space_status_labels": STATUS_LABELS,
    "invitation_labels": INVITATION_LABELS,
    "role_labels": ROLE_LABELS,
    "member_labels": MEMBER_LABELS,
    "permission_labels": PERMISSION_LABELS,
    "event_labels": EVENT_LABELS,
    "delivery_labels": DELIVERY_LABELS,
    "access_labels": ACCESS_LABELS,
    "format_end": validity.format_end,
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


def _bulk_context(request: Request, edition: Edition, data) -> dict:
    from .web_access_bulk import list_context  # evita import circular

    return list_context(request, edition, data)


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
            **_bulk_context(request, edition, data),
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
    space = overview.space_in_edition(db, edition, public_id[:64])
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
            # Convites (E4.3): a versão vai no formulário de emissão.
            "invite_version": access.last_owner_invitation_id(db, space.id),
            # Fluxo de acessos: associação, validade e canal do convite.
            "linked": validity.is_linked(db, space),
            "access_state": validity.access_state(space),
            "access_ends_at": space.access_ends_at,
            "default_end": validity.default_access_end(edition),
            "today": validity.today_local().isoformat(),
            "email_available": bool(getattr(request.app.state.mailer, "available", False)),
            "has_pending_invitation": any(
                i.state in ("pendente", "expirado") for i in detail.owner_invitations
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
    result, failure = _transact(request, db, operation, error_url=error_url)
    if failure is not None:
        return failure
    url, message = result
    return _redirect(url, message, request)


def _transact(request: Request, db: Session, operation: Callable, *, error_url: str):
    """O núcleo de [_attempt]: devolve `(resultado, None)` depois do commit,
    ou `(None, redirecionamento com a mensagem)` depois do rollback. Usado
    direto pela emissão de convite, que responde com a página do código (e
    não com um redirecionamento) só depois de confirmar."""
    try:
        result = operation()
        db.commit()
    except AccessError as error:
        db.rollback()
        return None, _redirect(error_url, error.message, request, error=True)
    except IntegrityError as error:
        db.rollback()
        if not _is_data_conflict(error):
            raise
        return None, _redirect(error_url, CONFLICT_MESSAGE, request, error=True)
    except DBAPIError as error:
        db.rollback()
        if not _is_retryable(error):
            raise
        return None, _redirect(error_url, CONFLICT_MESSAGE, request, error=True)
    except BaseException:
        db.rollback()
        raise
    return result, None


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


@router.post("/{public_id}/validade", response_class=HTMLResponse)
def space_validity(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    acao: Annotated[str, Form()] = "",
    ate: Annotated[str, Form(max_length=10)] = "",
) -> Response:
    """Define a validade do acesso: `acao=padrao` (fim do último dia da
    feira) ou `acao=data` com `ate` (AAAA-MM-DD, até 23:59 desse dia em
    America/Sao_Paulo). Vale para o responsável e para os vendedores."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        if acao == "padrao":
            ends_at = validity.default_access_end(edition)
            if ends_at is None:
                raise AccessError(
                    422, "fair_dates_missing",
                    "Cadastre as datas da feira na página da edição para usar a "
                    "validade padrão.",
                )
        elif acao == "data":
            try:
                day = date.fromisoformat(ate)
            except ValueError:
                raise AccessError(422, "invalid_access_end", "Informe uma data válida.") from None
            ends_at = validity.validate_new_end(edition, day)
        else:
            raise AccessError(422, "invalid_choice", "Escolha a validade.")
        if not access.set_access_end(db, space, ends_at, admin):
            return url, "A validade já era essa: nada foi alterado."
        return url, f"Acesso válido até {validity.format_end(ends_at)}."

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


# =============================================================== convites


def _secret_page(response: Response) -> Response:
    """Cabeçalhos da página que mostra o código do convite: nada em cache
    (nem no histórico do navegador) e nenhum `Referer` a partir dela."""
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response


@router.post("/{public_id}/convite", response_class=HTMLResponse)
def space_invite(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    email: Annotated[str, Form()] = "",
    versao: Annotated[str, Form()] = "",
    confirmar: Annotated[str, Form()] = "",
    entrega: Annotated[str, Form()] = "manual",
) -> Response:
    """Gera o convite de acesso principal.

    **Por e-mail** (`entrega=email`, com provedor SMTP): o convite sai pelo
    carteiro da aplicação, na mesma transação. Uma falha de envio desfaz
    tudo (nenhum convite fica pendente, o anterior continua valendo) e o
    administrador pode tentar de novo. O código **nunca** aparece na tela.

    **Repasse manual** (`entrega=manual`, alternativa explícita): mostra o
    código **uma vez**, nesta resposta, só depois do commit. O aceite de um
    convite manual não confirma o e-mail da conta.

    - Reemissão (já há convite pendente): exige confirmação. A conferência
      é segura sem trava porque uma pendência só surge com um convite novo,
      que muda a versão e faz o serviço recusar o formulário.
    - Envio duplicado: a versão (`versao`) é conferida pelo serviço com o
      espaço travado; só a primeira de duas requisições iguais gera
      convite.
    - O carteiro (`ManualDelivery`) é desta requisição: o código só sai
      dele depois do commit. Com qualquer erro, nenhum código é mostrado.
    """
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = f"{_base(edition)}/{space.public_id}"
    by_email = entrega == "email"
    mailer = request.app.state.mailer
    delivery = mailer if by_email else ManualDelivery()

    def operation():
        expected = _parse_id(versao, "o formulário de convite")
        if by_email and not getattr(mailer, "available", False):
            raise AccessError(
                503, "mailer_unavailable",
                "O envio de e-mail não está configurado neste servidor. Use o "
                "repasse manual do código.",
            )
        pending = overview.pending_owner_invitation(db, space)
        if pending is not None and confirmar != "sim":
            raise AccessError(422, "confirmation_required", CONFIRM_MESSAGE)
        return access.invite_owner(
            db, delivery, space, email, admin, expected_last=expected
        )

    invitation, failure = _transact(request, db, operation, error_url=url)
    if failure is not None:
        return failure
    if by_email:
        return _redirect(
            url,
            f"Convite enviado por e-mail para {invitation.email}. Ele vale por 7 "
            "dias e confirma o e-mail de quem o ativar.",
            request,
        )
    message = delivery.take()  # depois do commit, uma única vez
    settings = request.app.state.settings
    return _secret_page(_render(
        request,
        "space_invite_code.html",
        {
            "edition": edition,
            "space_name": space.display_name,
            "detail_url": url,
            "email": invitation.email,
            "expires_at": invitation.expires_at,
            "code": message.token,
            "link": manual_invitation_link(settings.invite_base_url, message.token),
        },
        admin=admin,
    ))


@router.post(
    "/{public_id}/convites/{invitation_id}/revogar", response_class=HTMLResponse
)
def space_invite_revoke(
    request: Request,
    edition_id: int,
    public_id: str,
    invitation_id: int,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    confirmar: Annotated[str, Form()] = "",
) -> Response:
    """Revoga o convite de acesso principal pendente deste espaço. Convite
    de outro espaço, de funcionário ou inexistente: 404."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    invitation = db.get(ExhibitorInvitation, invitation_id)
    if (
        invitation is None
        or invitation.space_id != space.id
        or invitation.role != MembershipRole.RESPONSAVEL
    ):
        raise HTTPException(status_code=404, detail="Convite não encontrado.")
    url = f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        if confirmar != "sim":
            raise AccessError(422, "confirmation_required", CONFIRM_MESSAGE)
        if not access.revoke_owner_invitation(db, space, invitation_id, admin):
            return url, "O convite já estava revogado: nada foi alterado."
        return url, "Convite revogado: o código dele deixou de valer."

    return _attempt(request, db, operation, error_url=url)


@router.post("/{public_id}/revogar-acesso", response_class=HTMLResponse)
def space_owner_revoke(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
    csrf: CsrfField,
    concessao: Annotated[str, Form()] = "",
    confirmar: Annotated[str, Form()] = "",
) -> Response:
    """Revoga o acesso principal ativo (`revoke_owner`, E1): o vínculo fica
    revogado e o portal da conta é encerrado se ela não tiver outro espaço
    ativo; as sessões do app continuam.

    O formulário leva a concessão mostrada (`concessao`), conferida pelo
    serviço com o espaço e o vínculo travados: um formulário aberto antes
    de o acesso principal mudar (revogado, substituído ou reconcedido) é
    recusado e não revoga a concessão atual."""
    _check_csrf(request, csrf)
    edition = _edition_or_404(db, edition_id)
    space = _space_or_404(db, edition, public_id)
    url = f"{_base(edition)}/{space.public_id}"

    def operation() -> tuple[str, str]:
        if confirmar != "sim":
            raise AccessError(422, "confirmation_required", CONFIRM_MESSAGE)
        if access.revoke_owner(db, space, admin, expected_grant=concessao[:64]) is None:
            return url, "Não havia acesso principal ativo: nada foi alterado."
        return url, (
            "Acesso principal revogado. O portal da conta é encerrado se ela "
            "não tiver outro espaço ativo."
        )

    return _attempt(request, db, operation, error_url=url)
