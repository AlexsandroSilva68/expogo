"""Limite de tentativas de login.

As falhas ficam no banco (`login_attempts`), não na memória do processo:
valem com vários processos do servidor e sobrevivem a reinícios.

- **Por e-mail:** [MAX_FAILURES_PER_EMAIL] falhas na janela bloqueiam novas
  tentativas para esse e-mail, exista ele ou não — o bloqueio não revela
  quais e-mails estão cadastrados.
- **Por IP:** [MAX_FAILURES_PER_IP] falhas na janela bloqueiam o IP, contra
  quem testa muitos e-mails diferentes.

Durante o bloqueio a senha **não é conferida**, nem a certa: senão o
bloqueio viraria um oráculo de senha. Um login bem-sucedido limpa as falhas
daquele e-mail.
"""

from __future__ import annotations

from datetime import datetime, timedelta

from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session

from . import models
from .admins import normalize_email
from .models import LoginAttempt

MAX_FAILURES_PER_EMAIL = 5
MAX_FAILURES_PER_IP = 20
WINDOW = timedelta(minutes=15)


def _now() -> datetime:
    return models.utcnow()


def _since() -> datetime:
    return _now() - WINDOW


def is_blocked(session: Session, email: str, ip: str) -> bool:
    since = _since()
    by_email = session.scalar(
        select(func.count(LoginAttempt.id)).where(
            LoginAttempt.email == normalize_email(email),
            LoginAttempt.attempted_at >= since,
        )
    )
    if (by_email or 0) >= MAX_FAILURES_PER_EMAIL:
        return True
    by_ip = session.scalar(
        select(func.count(LoginAttempt.id)).where(
            LoginAttempt.ip == ip,
            LoginAttempt.attempted_at >= since,
        )
    )
    return (by_ip or 0) >= MAX_FAILURES_PER_IP


def record_failure(session: Session, email: str, ip: str) -> None:
    # Limpeza do que já saiu da janela: a tabela não cresce sem limite.
    session.execute(
        delete(LoginAttempt).where(LoginAttempt.attempted_at < _since())
    )
    session.add(
        LoginAttempt(
            email=normalize_email(email)[:254],
            ip=ip[:64],
            attempted_at=_now(),
        )
    )
    session.flush()


def clear_failures(session: Session, email: str) -> None:
    session.execute(
        delete(LoginAttempt).where(LoginAttempt.email == normalize_email(email))
    )
    session.flush()
