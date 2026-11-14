"""Contas externas (F6.1): cadastro, verificação de e-mail, login, sessões
e recuperação de senha.

Regras:

- **Senhas:** Argon2id e as mesmas primitivas do painel (`app/security.py`),
  mínimo de 12 caracteres.
- **Tokens** (sessão, verificação, recuperação): `secrets.token_urlsafe(32)`,
  opacos. O banco guarda só o SHA-256; o valor em texto só existe na
  resposta do login ou na mensagem enviada.
- **Uso único:** o consumo é um `UPDATE` condicional (não consumido, não
  revogado, não expirado) conferido pelo número de linhas afetadas. Dois
  consumos simultâneos do mesmo token: só um vence.
- **Sem enumeração:** cadastro, reenvio e recuperação respondem igual,
  exista a conta ou não; o login só diferencia o motivo (e-mail não
  verificado, conta inativa) depois da senha certa.
- **Portal do Expositor:** no máximo uma sessão ativa por conta; um login
  novo revoga a anterior. As sessões do app (`mobile`) não têm esse limite.
- **Geração das credenciais** (`AppUser.auth_generation`): lida junto com o
  hash da senha no login e conferida, com a linha da conta travada, na
  emissão da sessão. Redefinir a senha, revogar tudo ou desativar a conta
  sobe a geração (com a mesma trava) e revoga as sessões. Um login que
  conferiu a senha antiga antes da redefinição não emite sessão depois
  dela; e uma sessão só vale enquanto a geração dela for a da conta.
- **Ordem das travas (regra única): conta → tokens → sessões.** Emitir,
  consumir e invalidar tokens também exige a conta travada antes.
- **Várias contas na mesma transação (F6.2/E5):** sempre em ordem
  crescente de id ([lock_accounts]). [_lock_account] recusa
  (`AccountLockOrderError`) travar uma conta de id menor que outra já
  travada na mesma transação: uma inversão que poderia formar um ciclo com
  outra transação vira um erro imediato, em qualquer caminho, em vez de um
  deadlock eventual. Quem vai travar mais de uma conta trava todas de uma
  vez, antes; depois disso, só retrava as que já tem (sem espera).
- **Conta → sessões:** Nenhuma escrita em
  `user_sessions` acontece sem a linha da conta (`app_users`) travada antes,
  na mesma transação: emissão, renovação, revogação (uma ou todas),
  invalidação das credenciais e até o registro de último uso. Por isso o
  `last_used_at` não é mais gravado ao resolver a sessão (o que travava a
  sessão antes da conta e permitia uma espera circular com a redefinição
  de senha); ele é gravado no fim da requisição ([touch_sessions]).
- **Expiração da sessão ≠ acesso offline:** a validade aqui é só da sessão
  online. O acesso offline às funções locais do app é outra regra (do app),
  e nada aqui apaga dados locais.
"""

from __future__ import annotations

import hashlib
import re
import secrets
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

from sqlalchemy import event, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, SessionTransaction

from . import account_throttle as throttle
from .access_errors import AccessError
from .admins import normalize_email
from .mailer import Mailer, MailKind, OutgoingEmail
from .models import (
    AppUser,
    SessionPurpose,
    TokenPurpose,
    UserSession,
    UserToken,
    utcnow,
)
from .security import MIN_PASSWORD_LENGTH, hash_password, verify_password

#: Intervalo mínimo entre dois registros de último uso da mesma sessão.
TOUCH_INTERVAL = timedelta(minutes=1)
#: Chave, em `Session.info`, das sessões a registrar no fim da requisição.
_TOUCH_KEY = "expogo_touch_sessions"
#: Chave, em `Session.info`, das contas já travadas na transação atual:
#: {id da conta: savepoints abertos quando a trava foi obtida}.
_LOCKED_KEY = "expogo_contas_travadas"
#: Chave, em `Session.info`, das sessões autenticadas da requisição a
#: reconferir antes de confirmar ([confirm_sessions]).
_CONFIRM_KEY = "expogo_sessoes_a_confirmar"


class AccountLockOrderError(RuntimeError):
    """Trava de conta fora da ordem crescente na mesma transação (defeito
    de programação: poderia formar um ciclo de espera com outra transação)."""


@event.listens_for(Session, "after_transaction_end")
def _forget_account_locks(session: Session, transaction: SessionTransaction) -> None:
    """As travas terminam com a transação externa (commit ou rollback)."""
    if transaction.parent is None:
        session.info.pop(_LOCKED_KEY, None)
        session.info.pop(_CONFIRM_KEY, None)


@event.listens_for(Session, "after_soft_rollback")
def _forget_savepoint_locks(session: Session, previous: SessionTransaction) -> None:
    """Um `ROLLBACK TO SAVEPOINT` solta, no PostgreSQL, as travas de linha
    obtidas depois do savepoint: a conta travada dentro dele deixa de estar
    travada. Confirmar o savepoint (`RELEASE`) mantém a trava, e esse caso
    não passa por aqui."""
    if not previous.nested:
        return
    held = session.info.get(_LOCKED_KEY)
    if held:
        for user_id in [u for u, chain in held.items() if previous in chain]:
            del held[user_id]


def _savepoints(session: Session) -> tuple:
    """Os savepoints abertos agora, do mais interno ao mais externo."""
    chain = []
    transaction = session.get_nested_transaction()
    while transaction is not None and transaction.nested:
        chain.append(transaction)
        transaction = transaction.parent
    return tuple(chain)

SESSION_TTL = {
    SessionPurpose.MOBILE: timedelta(days=30),
    SessionPurpose.PORTAL: timedelta(hours=8),
}
VERIFY_EMAIL_TTL = timedelta(hours=24)
RESET_PASSWORD_TTL = timedelta(hours=1)

#: Teto da senha: evita gastar o Argon2 com entradas enormes.
MAX_PASSWORD_LENGTH = 256
MAX_NAME_LENGTH = 120
MAX_PUBLIC_NAME_LENGTH = 60

_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


# ----------------------------------------------------------------- apoio


def as_utc(value: datetime) -> datetime:
    """O SQLite devolve datas sem fuso; todas as datas gravadas são UTC."""
    return value if value.tzinfo else value.replace(tzinfo=UTC)


def secret_hash(raw: str) -> str:
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def new_secret() -> tuple[str, str]:
    """Um token opaco e o hash que vai para o banco."""
    raw = secrets.token_urlsafe(32)
    return raw, secret_hash(raw)


def clean_email(email: str) -> str:
    value = normalize_email(email)
    if len(value) > 254 or not _EMAIL.match(value):
        raise AccessError(422, "invalid_email", "Informe um e-mail válido.")
    return value


def check_password(password: str) -> None:
    if not isinstance(password, str) or not (
        MIN_PASSWORD_LENGTH <= len(password) <= MAX_PASSWORD_LENGTH
    ):
        raise AccessError(
            422,
            "invalid_password",
            f"A senha precisa ter de {MIN_PASSWORD_LENGTH} a "
            f"{MAX_PASSWORD_LENGTH} caracteres.",
        )


def _clean_name(value: str | None, max_length: int, *, required: bool) -> str | None:
    text = " ".join((value or "").split())
    if not text:
        if required:
            raise AccessError(422, "invalid_name", "Informe o nome.")
        return None
    if len(text) > max_length:
        raise AccessError(
            422, "invalid_name", f"O nome pode ter até {max_length} caracteres."
        )
    return text


def require_mailer(mailer: Mailer) -> None:
    """Sem provedor de e-mail, a operação falha (nunca simula o envio)."""
    if not mailer.available:
        raise AccessError(
            503,
            "email_unavailable",
            "O envio de e-mails ainda não está disponível.",
        )


def find_user(session: Session, email: str) -> AppUser | None:
    return session.scalar(
        select(AppUser).where(AppUser.email == normalize_email(email))
    )


# ------------------------------------------------------- tokens de uso único


def _issue_token(
    session: Session, user: AppUser, purpose: TokenPurpose, ttl: timedelta
) -> str:
    """Emite um token novo e invalida os anteriores da mesma finalidade,
    com a conta travada antes (ordem conta → tokens): duas emissões
    simultâneas não deixam dois tokens válidos, e a emissão fica em série
    com o consumo."""
    _lock_account(session, user.id)
    now = utcnow()
    session.execute(
        update(UserToken)
        .where(
            UserToken.user_id == user.id,
            UserToken.purpose == purpose,
            UserToken.consumed_at.is_(None),
            UserToken.revoked_at.is_(None),
        )
        .values(revoked_at=now)
    )
    raw, digest = new_secret()
    session.add(
        UserToken(
            user_id=user.id,
            purpose=purpose,
            token_hash=digest,
            created_at=now,
            expires_at=now + ttl,
        )
    )
    session.flush()
    return raw


def _consume_token(session: Session, raw: str, purpose: TokenPurpose) -> UserToken:
    """Consome o token de forma atômica, ou falha sem dizer por quê.

    Ordem conta → tokens: primeiro descobre de qual conta é o token (só
    leitura), trava a conta e só então tenta o consumo condicional. Duas
    redefinições com tokens diferentes da mesma conta ficam em série na
    trava da conta, antes de tocar em qualquer token (sem espera circular).
    """
    digest = secret_hash(raw or "")
    owner = session.scalar(
        select(UserToken.user_id).where(
            UserToken.token_hash == digest, UserToken.purpose == purpose
        )
    )
    if owner is None:
        raise AccessError(400, "invalid_token", "Link inválido ou expirado.")
    _lock_account(session, owner)
    now = utcnow()
    result = session.execute(
        update(UserToken)
        .where(
            UserToken.token_hash == digest,
            UserToken.purpose == purpose,
            UserToken.consumed_at.is_(None),
            UserToken.revoked_at.is_(None),
            UserToken.expires_at > now,
        )
        .values(consumed_at=now)
        .execution_options(synchronize_session=False)
    )
    if result.rowcount != 1:
        raise AccessError(400, "invalid_token", "Link inválido ou expirado.")
    token = session.scalar(select(UserToken).where(UserToken.token_hash == digest))
    session.refresh(token)
    return token


# ------------------------------------------------------------------ cadastro


def register_user(
    session: Session,
    mailer: Mailer,
    *,
    name: str,
    public_name: str | None,
    email: str,
    password: str,
) -> AppUser | None:
    """Cria a conta (e-mail pendente) e envia a verificação.

    Se o e-mail já tem conta, nada é criado e o dono recebe um aviso; quem
    chama recebe a mesma resposta nos dois casos. Devolve a conta criada
    (para os testes), ou `None`.
    """
    email = clean_email(email)
    clean_name = _clean_name(name, MAX_NAME_LENGTH, required=True)
    clean_public = _clean_name(public_name, MAX_PUBLIC_NAME_LENGTH, required=False)
    check_password(password)
    require_mailer(mailer)

    if find_user(session, email) is None:
        user = AppUser(
            email=email,
            name=clean_name,
            public_name=clean_public,
            password_hash=hash_password(password),
        )
        try:
            with session.begin_nested():
                session.add(user)
                session.flush()
        except IntegrityError:
            user = None  # cadastro simultâneo do mesmo e-mail
        if user is not None:
            raw = _issue_token(session, user, TokenPurpose.VERIFY_EMAIL,
                               VERIFY_EMAIL_TTL)
            mailer.send(OutgoingEmail(MailKind.VERIFY_EMAIL, email, raw))
            return user
    mailer.send(OutgoingEmail(MailKind.ACCOUNT_EXISTS, email))
    return None


def request_email_verification(session: Session, mailer: Mailer, email: str) -> None:
    """Reenvia a verificação, se a conta existir, estiver ativa e pendente."""
    require_mailer(mailer)
    user = find_user(session, email)
    if user is None or not user.is_active or user.email_verified_at is not None:
        return
    raw = _issue_token(session, user, TokenPurpose.VERIFY_EMAIL, VERIFY_EMAIL_TTL)
    mailer.send(OutgoingEmail(MailKind.VERIFY_EMAIL, user.email, raw))


def verify_email(session: Session, raw: str) -> AppUser:
    token = _consume_token(session, raw, TokenPurpose.VERIFY_EMAIL)
    user = session.get(AppUser, token.user_id)
    if user is None or not user.is_active:
        raise AccessError(400, "invalid_token", "Link inválido ou expirado.")
    if user.email_verified_at is None:
        user.email_verified_at = utcnow()
    session.flush()
    return user


# --------------------------------------------------------------------- login


@dataclass(frozen=True)
class Authentication:
    """Prova de que a senha conferiu, presa à geração das credenciais lida
    **junto** com o hash usado. Só [create_session] a transforma em
    sessão, e só se a geração ainda for a atual."""

    user: AppUser
    generation: int


def authenticate(
    session: Session, email: str, password: str, ip: str,
    *, allow_unverified: bool = False,
) -> Authentication:
    """A conta com essa senha, ativa e verificada; senão, [AccessError].

    [allow_unverified]: aceita a conta com o e-mail ainda **não**
    verificado. Só o Portal do Expositor usa (acesso empresarial dado por
    convite); a identidade continua não verificada, e o login do app e as
    sessões `mobile` seguem exigindo a verificação.

    Falhas de senha contam para o limite de tentativas (`persist=True`:
    o registro precisa sobreviver à resposta de erro).
    """
    key = normalize_email(email)
    if throttle.is_blocked(
        session, (throttle.LOGIN_EMAIL, key), (throttle.LOGIN_IP, ip)
    ):
        raise AccessError(
            429, "too_many_attempts",
            "Muitas tentativas. Aguarde alguns minutos.",
        )
    # Lida do banco agora (não da memória da sessão): o hash e a geração
    # vêm da mesma linha, no mesmo instante.
    user = session.scalar(
        select(AppUser)
        .where(AppUser.email == key)
        .execution_options(populate_existing=True)
    )
    generation = user.auth_generation if user else -1
    ok = verify_password(user.password_hash if user else None, password or "")
    if not ok or user is None:
        throttle.record(
            session, (throttle.LOGIN_EMAIL, key), (throttle.LOGIN_IP, ip)
        )
        raise AccessError(
            401, "invalid_credentials", "E-mail ou senha incorretos.",
            persist=True,
        )
    throttle.clear(session, throttle.LOGIN_EMAIL, key)
    if not user.is_active:
        raise AccessError(403, "account_disabled", "Esta conta está desativada.",
                          persist=True)
    if user.email_verified_at is None and not allow_unverified:
        raise AccessError(
            403, "email_not_verified",
            "Confirme o seu e-mail antes de entrar.",
            persist=True,
        )
    return Authentication(user, generation)


# ------------------------------------------------------------------- sessões


def _lock_account(session: Session, user_id: int) -> tuple[int, bool] | None:
    """Trava a linha da conta e devolve a geração e o estado **atuais**, já
    confirmados por outras transações.

    `FOR NO KEY UPDATE` (PostgreSQL): serializa entre si todos os caminhos
    que travam a conta, mas não conflita com o `FOR KEY SHARE` que o próprio
    PostgreSQL toma na conta quando outra tabela grava uma chave estrangeira
    para ela (eventos, vínculos, convites, sessões). Com `FOR UPDATE`, duas
    transações que já gravaram uma dessas chaves e depois travassem a conta
    esperariam uma pela outra (deadlock).

    Ordem entre contas: crescente na transação (ver [lock_accounts]).
    Retravar uma conta já travada não espera e é sempre permitido.
    """
    held: dict[int, tuple] = session.info.setdefault(_LOCKED_KEY, {})
    if user_id not in held and held and user_id < max(held):
        raise AccountLockOrderError(
            f"conta {user_id} travada depois da conta {max(held)}: as contas "
            "de uma transação são travadas juntas, em ordem crescente"
        )
    row = session.execute(
        select(AppUser.auth_generation, AppUser.is_active)
        .where(AppUser.id == user_id)
        .with_for_update(key_share=True)
    ).one_or_none()
    # A trava vale enquanto nenhum dos savepoints abertos agora for desfeito
    # (ver [_forget_savepoint_locks]); retravar não muda a origem.
    held.setdefault(user_id, _savepoints(session))
    return (row.auth_generation, row.is_active) if row else None


def lock_accounts(
    session: Session, user_ids
) -> dict[int, tuple[int, bool] | None]:
    """Trava as contas indicadas **juntas, em ordem crescente de id**, e
    devolve a geração e o estado atuais de cada uma. Quem vai precisar de
    mais de uma conta na transação (ator e destinatários de uma escrita da
    equipe, contas de um espaço suspenso) chama isto uma vez, antes de
    qualquer outra trava de conta."""
    return {uid: _lock_account(session, uid) for uid in sorted(set(user_ids))}


def lock_account(session: Session, user_id: int) -> None:
    """Trava a conta (`FOR NO KEY UPDATE`, ver [_lock_account]) até o fim
    da transação, para quem precisa decidir algo sobre as sessões dela
    com o estado já serializado (ex.: encerrar o portal de quem ficou sem
    espaço ativo)."""
    _lock_account(session, user_id)


def _authentication_expired() -> AccessError:
    return AccessError(
        401, "authentication_expired",
        "As credenciais mudaram durante o acesso. Entre novamente.",
    )


def create_session(
    session: Session,
    auth: Authentication,
    purpose: SessionPurpose,
    *,
    rotated_from: UserSession | None = None,
    require: Callable[[], None] | None = None,
) -> tuple[str, UserSession]:
    """Abre uma sessão e devolve o token (em texto, só desta vez).

    Com a conta travada, confere que ela continua ativa e que a geração das
    credenciais é a mesma da autenticação; senão, nada é emitido (401
    `authentication_expired`). Uma redefinição de senha concorrente ou
    acontece antes (e esta emissão falha) ou depois (e revoga a sessão
    criada aqui).

    [require], se informado, é uma condição de acesso conferida **com a
    conta já travada**, antes de emitir (levanta `AccessError` para
    recusar). Quem retira essa condição trava a mesma conta antes de
    confirmar e encerra as sessões; assim, ou a retirada vem antes (e a
    condição falha aqui), ou vem depois (e encerra a sessão criada aqui).

    No portal, revoga antes a sessão de portal anterior da conta; a trava
    impede dois logins simultâneos de deixarem duas sessões ativas, e o
    índice parcial `uq_portal_session_ativa` garante o mesmo no banco.
    """
    current = _lock_account(session, auth.user.id)
    if current is None or not current[1] or current[0] != auth.generation:
        raise _authentication_expired()
    if require is not None:
        require()
    now = utcnow()
    if purpose == SessionPurpose.PORTAL:
        session.execute(
            update(UserSession)
            .where(
                UserSession.user_id == auth.user.id,
                UserSession.purpose == SessionPurpose.PORTAL,
                UserSession.revoked_at.is_(None),
            )
            .values(revoked_at=now, revoked_reason="nova_sessao_portal")
            .execution_options(synchronize_session=False)
        )
    raw, digest = new_secret()
    record = UserSession(
        user_id=auth.user.id,
        purpose=purpose,
        token_hash=digest,
        auth_generation=auth.generation,
        created_at=now,
        expires_at=now + SESSION_TTL[purpose],
        rotated_from_id=rotated_from.id if rotated_from else None,
    )
    try:
        with session.begin_nested():
            session.add(record)
            session.flush()
    except IntegrityError:
        raise AccessError(
            409, "concurrent_change",
            "Outra operação alterou o acesso ao mesmo tempo. Tente novamente.",
        ) from None
    return raw, record


def resolve_session(session: Session, raw: str | None) -> UserSession | None:
    """A sessão válida desse token (não revogada, não expirada, conta ativa,
    geração atual), ou `None`.

    Só lê: não trava nem grava nada. O último uso é registrado no fim da
    requisição por [touch_sessions], depois da trava da conta.
    """
    if not raw:
        return None
    record = session.scalar(
        select(UserSession).where(UserSession.token_hash == secret_hash(raw))
    )
    if record is None:
        return None
    session.refresh(record)
    session.refresh(record.user)
    now = utcnow()
    if (
        record.revoked_at is not None
        or as_utc(record.expires_at) <= now
        or not record.user.is_active
        or record.auth_generation != record.user.auth_generation
    ):
        return None
    if record.last_used_at is None or as_utc(record.last_used_at) <= now - TOUCH_INTERVAL:
        session.info.setdefault(_TOUCH_KEY, {})[record.id] = record.user_id
    session.info.setdefault(_CONFIRM_KEY, {})[record.id] = record.user_id
    return record


def _released(session: Session, session_ids) -> None:
    """Sessões revogadas **por esta transação** (logout, renovação, revogar
    todas): não são reconferidas no fim, porque a revogação é a própria
    operação pedida."""
    pending = session.info.get(_CONFIRM_KEY)
    if pending:
        for session_id in session_ids:
            pending.pop(session_id, None)


def confirm_sessions(session: Session) -> None:
    """Reconfere, antes de confirmar a transação, cada sessão autenticada da
    requisição (F6.2/E5, item B).

    A sessão foi resolvida no início, antes de a operação esperar as travas
    dela; uma revogação (ou desativação, ou troca de senha) confirmada
    durante a espera precisa recusar a operação. Com a conta travada (a
    regra conta → sessões: toda revogação trava a conta antes), relê a
    sessão: revogada, expirada, de outra geração ou de conta inativa → 401
    `not_authenticated`, e a transação inteira é desfeita. Uma revogação que
    ainda espera a conta acontece depois desta transação, que a precede.
    """
    pending = session.info.pop(_CONFIRM_KEY, {})
    for session_id, user_id in sorted(pending.items(), key=lambda kv: (kv[1], kv[0])):
        account = _lock_account(session, user_id)
        row = session.execute(
            select(UserSession.revoked_at, UserSession.expires_at, UserSession.auth_generation)
            .where(UserSession.id == session_id)
        ).one_or_none()
        if (
            account is None
            or not account[1]
            or row is None
            or row.revoked_at is not None
            or as_utc(row.expires_at) <= utcnow()
            or row.auth_generation != account[0]
        ):
            raise AccessError(401, "not_authenticated", "Sessão inválida ou expirada.")


def touch_sessions(session: Session) -> None:
    """Registra o último uso das sessões resolvidas nesta transação, cada
    uma depois da trava da sua conta (regra conta → sessões). Chamado no
    fim da requisição, antes de confirmar."""
    pending = session.info.pop(_TOUCH_KEY, {})
    now = utcnow()
    # Em ordem de conta (e não de sessão): a mesma ordem de todas as travas
    # de conta. Em geral a conta já está travada pela operação da requisição
    # e a retrava não espera.
    for session_id, user_id in sorted(pending.items(), key=lambda kv: (kv[1], kv[0])):
        _lock_account(session, user_id)
        session.execute(
            update(UserSession)
            .where(UserSession.id == session_id, UserSession.revoked_at.is_(None))
            .values(last_used_at=now)
            .execution_options(synchronize_session=False)
        )


def rotate_session(session: Session, current: UserSession) -> tuple[str, UserSession]:
    """Renova a sessão: revoga a atual e abre outra, com validade nova.

    A conta é travada **antes** de tocar na sessão (regra conta → sessões).
    A revogação é condicional: duas renovações simultâneas do mesmo token
    não geram duas sessões.
    """
    current_account = _lock_account(session, current.user_id)
    if current_account is None:
        raise AccessError(401, "not_authenticated", "Sessão inválida ou expirada.")
    result = session.execute(
        update(UserSession)
        .where(UserSession.id == current.id, UserSession.revoked_at.is_(None))
        .values(revoked_at=utcnow(), revoked_reason="renovada")
        .execution_options(synchronize_session=False)
    )
    if result.rowcount != 1:
        raise AccessError(401, "not_authenticated", "Sessão inválida ou expirada.")
    _released(session, [current.id])
    session.refresh(current)
    return create_session(
        session,
        Authentication(current.user, current.auth_generation),
        current.purpose,
        rotated_from=current,
    )


def revoke_session(session: Session, record: UserSession, reason: str) -> None:
    """Revoga uma sessão, com a conta travada antes (regra conta → sessões)."""
    _lock_account(session, record.user_id)
    session.execute(
        update(UserSession)
        .where(UserSession.id == record.id, UserSession.revoked_at.is_(None))
        .values(revoked_at=utcnow(), revoked_reason=reason)
        .execution_options(synchronize_session=False)
    )
    _released(session, [record.id])
    session.refresh(record)


def revoke_all_sessions(
    session: Session,
    user_id: int,
    reason: str,
    purpose: SessionPurpose | None = None,
) -> int:
    """Revoga todas as sessões ativas da conta (ou só as de [purpose]), com
    a conta travada antes (regra conta → sessões)."""
    _lock_account(session, user_id)
    conditions = [UserSession.user_id == user_id, UserSession.revoked_at.is_(None)]
    if purpose is not None:
        conditions.append(UserSession.purpose == purpose)
    # Com a conta travada, nenhuma sessão nova dela surge entre a leitura e
    # a revogação.
    _released(session, session.scalars(select(UserSession.id).where(*conditions)).all())
    result = session.execute(
        update(UserSession)
        .where(*conditions)
        .values(revoked_at=utcnow(), revoked_reason=reason)
        .execution_options(synchronize_session=False)
    )
    session.expire_all()
    return result.rowcount


def invalidate_credentials(session: Session, user_id: int, reason: str) -> int:
    """Sobe a geração das credenciais e revoga todas as sessões, com a conta
    travada: nenhuma autenticação anterior emite sessão depois disto, e
    nenhuma sessão anterior volta a valer. Devolve a geração nova."""
    current = _lock_account(session, user_id)
    if current is None:
        raise _authentication_expired()
    generation = current[0] + 1
    session.execute(
        update(AppUser)
        .where(AppUser.id == user_id)
        .values(auth_generation=generation)
        .execution_options(synchronize_session=False)
    )
    revoke_all_sessions(session, user_id, reason)
    return generation


def deactivate_user(session: Session, user: AppUser) -> None:
    """Desativa a conta (ação administrativa): nenhuma operação autenticada
    passa, e as sessões são revogadas."""
    invalidate_credentials(session, user.id, "conta_desativada")
    session.execute(
        update(AppUser)
        .where(AppUser.id == user.id)
        .values(is_active=False)
        .execution_options(synchronize_session=False)
    )
    session.expire_all()


# ---------------------------------------------------- recuperação de senha


def request_password_reset(session: Session, mailer: Mailer, email: str) -> None:
    """Envia o link de redefinição se a conta existir e estiver ativa."""
    require_mailer(mailer)
    user = find_user(session, email)
    if user is None or not user.is_active:
        return
    raw = _issue_token(session, user, TokenPurpose.RESET_PASSWORD,
                       RESET_PASSWORD_TTL)
    mailer.send(OutgoingEmail(MailKind.RESET_PASSWORD, user.email, raw))


def reset_password(session: Session, raw: str, new_password: str) -> AppUser:
    """Troca a senha e revoga **todas** as sessões da conta.

    A senha nova é validada antes de consumir o token (uma senha curta não
    gasta o link). Redefinir prova o acesso à caixa de e-mail, então o
    e-mail passa a contar como verificado.
    """
    check_password(new_password)
    new_hash = hash_password(new_password)  # antes das travas: é demorado
    # Conta → token (o consumo trava a conta antes) → sessões.
    token = _consume_token(session, raw, TokenPurpose.RESET_PASSWORD)
    invalidate_credentials(session, token.user_id, "senha_redefinida")
    user = session.get(AppUser, token.user_id, populate_existing=True)
    if user is None or not user.is_active:
        raise AccessError(400, "invalid_token", "Link inválido ou expirado.")
    now = utcnow()
    user.password_hash = new_hash
    user.password_changed_at = now
    if user.email_verified_at is None:
        user.email_verified_at = now
    session.execute(
        update(UserToken)
        .where(
            UserToken.user_id == user.id,
            UserToken.purpose == TokenPurpose.RESET_PASSWORD,
            UserToken.consumed_at.is_(None),
            UserToken.revoked_at.is_(None),
        )
        .values(revoked_at=now)
    )
    session.flush()
    return user
