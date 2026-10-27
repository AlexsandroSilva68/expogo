"""Senhas (Argon2id) e proteção CSRF dos formulários."""

from __future__ import annotations

import hmac
import secrets

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

#: Tamanho mínimo da senha de um administrador.
MIN_PASSWORD_LENGTH = 12

_hasher = PasswordHasher()

#: Hash de referência: a verificação de um e-mail inexistente gasta o mesmo
#: tempo que a de um existente, sem revelar quais e-mails estão cadastrados.
_DUMMY_HASH = _hasher.hash(secrets.token_urlsafe(16))


def hash_password(password: str) -> str:
    if len(password) < MIN_PASSWORD_LENGTH:
        raise ValueError(
            f"a senha precisa de pelo menos {MIN_PASSWORD_LENGTH} caracteres"
        )
    return _hasher.hash(password)


def verify_password(password_hash: str | None, password: str) -> bool:
    """`True` só para a senha certa; um hash ausente nunca confere."""
    try:
        return _hasher.verify(password_hash or _DUMMY_HASH, password) and (
            password_hash is not None
        )
    except (VerificationError, InvalidHashError):
        return False


CSRF_SESSION_KEY = "csrf"


def csrf_token(session: dict) -> str:
    """Token CSRF da sessão (criado na primeira vez)."""
    token = session.get(CSRF_SESSION_KEY)
    if not token:
        token = secrets.token_urlsafe(32)
        session[CSRF_SESSION_KEY] = token
    return token


def csrf_valid(session: dict, submitted: str | None) -> bool:
    expected = session.get(CSRF_SESSION_KEY)
    return bool(expected and submitted) and hmac.compare_digest(
        expected, submitted
    )
