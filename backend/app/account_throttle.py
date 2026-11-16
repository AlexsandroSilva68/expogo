"""Limite de tentativas das contas externas (F6.1).

Mesma ideia de `app/throttle.py` (contagem no banco, por e-mail e por IP,
numa janela), em tabela própria (`account_auth_attempts`): o painel e as
contas externas não se bloqueiam um ao outro.

- **Login:** só as falhas contam. 5 por e-mail ou 20 por IP em 15 minutos
  bloqueiam; durante o bloqueio a senha **não** é conferida (senão o
  bloqueio viraria um oráculo de senha). Um login certo limpa as falhas do
  e-mail.
- **Recuperação de senha e reenvio de verificação:** todo pedido conta
  (3 por e-mail, 20 por IP por hora), exista a conta ou não.
- **Cadastro:** 10 por IP por hora.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import timedelta

from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session

from .models import AuthAttempt, utcnow


@dataclass(frozen=True)
class Rule:
    kind: str
    limit: int
    window: timedelta


LOGIN_EMAIL = Rule("login_email", 5, timedelta(minutes=15))
LOGIN_IP = Rule("login_ip", 20, timedelta(minutes=15))
RESET_EMAIL = Rule("reset_email", 3, timedelta(hours=1))
RESET_IP = Rule("reset_ip", 20, timedelta(hours=1))
VERIFY_EMAIL = Rule("verify_email", 3, timedelta(hours=1))
VERIFY_IP = Rule("verify_ip", 20, timedelta(hours=1))
REGISTER_IP = Rule("register_ip", 10, timedelta(hours=1))
#: Códigos de convite errados por IP (ativação do Painel dos Expositores).
INVITE_IP = Rule("convite_ip", 20, timedelta(hours=1))

#: Maior janela: o que é mais velho que ela pode ser apagado.
_LONGEST = max(
    r.window
    for r in (LOGIN_EMAIL, LOGIN_IP, RESET_EMAIL, RESET_IP, VERIFY_EMAIL,
              VERIFY_IP, REGISTER_IP, INVITE_IP)
)


def is_blocked(session: Session, *checks: tuple[Rule, str]) -> bool:
    """`True` se algum par (regra, chave) já atingiu o limite."""
    now = utcnow()
    for rule, key in checks:
        count = session.scalar(
            select(func.count(AuthAttempt.id)).where(
                AuthAttempt.kind == rule.kind,
                AuthAttempt.key == key[:254],
                AuthAttempt.attempted_at >= now - rule.window,
            )
        )
        if (count or 0) >= rule.limit:
            return True
    return False


def record(session: Session, *checks: tuple[Rule, str]) -> None:
    now = utcnow()
    session.execute(
        delete(AuthAttempt).where(AuthAttempt.attempted_at < now - _LONGEST)
    )
    for rule, key in checks:
        session.add(AuthAttempt(kind=rule.kind, key=key[:254], attempted_at=now))
    session.flush()


def clear(session: Session, rule: Rule, key: str) -> None:
    session.execute(
        delete(AuthAttempt).where(
            AuthAttempt.kind == rule.kind, AuthAttempt.key == key[:254]
        )
    )
    session.flush()
