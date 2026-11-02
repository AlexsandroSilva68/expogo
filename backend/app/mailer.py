"""Entrega de e-mails das contas externas (F6.1).

Ainda não há provedor de e-mail. Por isso:

- **Produção:** [UnconfiguredMailer]. `available` é falso e `send` falha;
  as rotas que dependem de e-mail respondem 503 **antes** de olhar a conta
  (sem simular envio e sem revelar se o e-mail existe).
- **Testes:** [MemoryMailer], passado explicitamente a `create_app`; guarda
  as mensagens numa lista. Nunca é escolhido por variável de ambiente.

O provedor real (pendência obrigatória antes da disponibilização pública)
implementará o mesmo protocolo.
"""

from __future__ import annotations

import enum
from dataclasses import dataclass, field
from typing import Protocol


class MailKind(enum.StrEnum):
    VERIFY_EMAIL = "verificar_email"
    #: Cadastro com um e-mail que já tem conta: avisa o dono, sem criar
    #: outra (a resposta da API é a mesma de um cadastro novo).
    ACCOUNT_EXISTS = "conta_existente"
    RESET_PASSWORD = "redefinir_senha"
    INVITATION = "convite_expositor"


@dataclass(frozen=True)
class OutgoingEmail:
    kind: MailKind
    to: str
    #: Token de uso único em texto (só existe na mensagem; o banco guarda o
    #: hash). Ausente no aviso de conta existente.
    token: str | None = None
    #: Dados para o texto da mensagem (ex.: nome do expositor do convite).
    data: dict[str, str] = field(default_factory=dict)


class MailerUnavailable(RuntimeError):
    """Não há provedor de e-mail configurado."""


class Mailer(Protocol):
    @property
    def available(self) -> bool: ...

    def send(self, message: OutgoingEmail) -> None: ...


class UnconfiguredMailer:
    """Sem provedor: nunca finge que enviou."""

    available = False

    def send(self, message: OutgoingEmail) -> None:
        raise MailerUnavailable("nenhum provedor de e-mail configurado")


class MemoryMailer:
    """Somente para testes: guarda as mensagens em [outbox]."""

    available = True

    def __init__(self) -> None:
        self.outbox: list[OutgoingEmail] = []

    def send(self, message: OutgoingEmail) -> None:
        self.outbox.append(message)

    def last(self, kind: MailKind, to: str | None = None) -> OutgoingEmail:
        for message in reversed(self.outbox):
            if message.kind == kind and (to is None or message.to == to):
                return message
        raise LookupError(f"nenhuma mensagem {kind} para {to}")
