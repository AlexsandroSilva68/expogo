"""Base da API JSON das contas externas (`/api/v1`, F6.1).

- Banco: uma sessão por requisição, confirmada no fim (como no painel).
- Erros: [AccessError] vira ``{"error": {"code", "message"}}`` com o status
  dele. Um erro com ``persist`` confirma a transação antes de responder.
- Autenticação: ``Authorization: Bearer <token>``. O Portal do Expositor
  (F6.2) usará cookie seguro (HttpOnly, SameSite=Strict) com proteção CSRF
  sobre as mesmas sessões; nesta fase as duas finalidades usam Bearer.
"""

# Sem `from __future__ import annotations`: o FastAPI precisa das anotações
# avaliadas para resolver as dependências criadas dentro de funções.
from collections.abc import Callable, Iterator
from typing import Annotated

from fastapi import Depends, FastAPI, Path, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict
from sqlalchemy.exc import DBAPIError
from sqlalchemy.orm import Session

from .access_errors import AccessError
from .authz import ExhibitorContext, Principal, authenticate_bearer, exhibitor_context
from .identity import confirm_sessions, touch_sessions
from .mailer import Mailer
from .models import MembershipRole, SessionPurpose

API_PREFIX = "/api/v1"


class Body(BaseModel):
    """Corpo de requisição: campos desconhecidos são recusados (o cliente
    não consegue "mandar" um papel ou uma permissão a mais)."""

    model_config = ConfigDict(extra="forbid")


#: Conflitos transacionais do PostgreSQL que pedem uma nova tentativa:
#: deadlock detectado, falha de serialização, trava indisponível. Viram 409
#: `concurrent_change` (a transação é desfeita; nada fica pela metade).
#: Qualquer outro erro do banco continua sendo um erro (500).
_RETRYABLE_SQLSTATES = {"40P01", "40001", "55P03"}


def _is_retryable(error: DBAPIError) -> bool:
    return getattr(error.orig, "sqlstate", None) in _RETRYABLE_SQLSTATES


def _conflict_or_raise(session: Session, error: DBAPIError) -> AccessError:
    """Desfaz a transação. Um conflito transacional reconhecido vira 409
    `concurrent_change`; qualquer outro erro do banco segue como erro."""
    session.rollback()
    if not _is_retryable(error):
        raise error
    return AccessError(
        409, "concurrent_change",
        "Outra operação alterou o acesso ao mesmo tempo. Tente novamente.",
    )


def _finish(session: Session, *, touch: bool) -> None:
    """Registra o último uso (se pedido) e confirma a transação."""
    try:
        if touch:
            # A sessão autenticada continua valendo depois das travas da
            # operação (E5-B); depois, o último uso.
            confirm_sessions(session)
            touch_sessions(session)
        session.commit()
    except DBAPIError as error:
        raise _conflict_or_raise(session, error) from error


def get_api_db(request: Request) -> Iterator[Session]:
    """Uma sessão do banco por requisição, **confirmada antes da resposta**.

    A dependência é declarada com `scope="function"` ([ApiDb]): o FastAPI
    encerra esta função logo depois do endpoint e **antes** de enviar a
    resposta. Com o escopo padrão (`"request"`), o encerramento só
    acontece depois do envio, e uma falha no `commit` deixaria o cliente
    com um 2xx de uma operação desfeita. Assim, qualquer falha aqui (no
    registro de último uso ou no `commit`) vira a própria resposta.
    """
    session = request.app.state.session_factory()
    try:
        try:
            yield session
        except AccessError as error:
            if error.persist:
                # Ex.: a falha de login precisa contar para o limite.
                _finish(session, touch=False)
            raise
        except DBAPIError as error:
            # Falha do banco dentro do endpoint.
            raise _conflict_or_raise(session, error) from error
        _finish(session, touch=True)
    except BaseException:
        session.rollback()
        raise
    finally:
        session.close()


#: `scope="function"`: confirma antes de responder (ver [get_api_db]).
ApiDb = Annotated[Session, Depends(get_api_db, scope="function")]


def get_mailer(request: Request) -> Mailer:
    return request.app.state.mailer


MailerDep = Annotated[Mailer, Depends(get_mailer)]


def client_ip(request: Request) -> str:
    return request.client.host if request.client else "desconhecido"


def require_session(*purposes: SessionPurpose) -> Callable[..., Principal]:
    def dependency(request: Request, db: ApiDb) -> Principal:
        return authenticate_bearer(
            db, request.headers.get("authorization"), purposes
        )

    return dependency


ANY_SESSION = (SessionPurpose.MOBILE, SessionPurpose.PORTAL)

AnySession = Annotated[Principal, Depends(require_session(*ANY_SESSION))]
MobileSession = Annotated[Principal, Depends(require_session(SessionPurpose.MOBILE))]
PortalSession = Annotated[Principal, Depends(require_session(SessionPurpose.PORTAL))]


def require_exhibitor(
    *purposes: SessionPurpose,
    permission: str | None = None,
    role: MembershipRole | None = None,
    writable: bool = False,
) -> Callable[..., ExhibitorContext]:
    """Contexto do expositor da URL (`space_id`), conferido em `app/authz.py`.
    [writable]: a rota altera dados (bloqueada em edição arquivada)."""
    principal_dep = require_session(*purposes)

    def dependency(
        db: ApiDb,
        space_id: Annotated[str, Path(max_length=64)],
        principal: Annotated[Principal, Depends(principal_dep)],
    ) -> ExhibitorContext:
        return exhibitor_context(
            db, principal, space_id, permission=permission, role=role,
            writable=writable,
        )

    return dependency


def install_error_handler(app: FastAPI) -> None:
    @app.exception_handler(AccessError)
    def _access_error(request: Request, error: AccessError) -> JSONResponse:
        headers = (
            {"WWW-Authenticate": "Bearer"} if error.status == 401 else None
        )
        return JSONResponse(error.body(), status_code=error.status, headers=headers)
