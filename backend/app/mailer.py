"""Entrega de e-mails das contas externas (F6.1).

Ainda não há provedor de e-mail. Por isso:

- **Produção:** [UnconfiguredMailer]. `available` é falso e `send` falha;
  as rotas que dependem de e-mail respondem 503 **antes** de olhar a conta
  (sem simular envio e sem revelar se o e-mail existe).
- **Testes:** [MemoryMailer], passado explicitamente a `create_app`; guarda
  as mensagens numa lista. Nunca é escolhido por variável de ambiente.

O provedor real (pendência obrigatória antes da disponibilização pública)
implementará o mesmo protocolo.

**Entrega manual (F6.2 / E2):** [ManualDelivery] é um "carteiro" de uma
operação só, usado pela linha de comando (`space-invite-owner --manual`):
não envia nada; guarda em memória o convite de acesso principal daquela
operação e o entrega **uma vez** a quem a executou (o administrador
autenticado), para que ele o repasse por um canal seguro. Nada vai para o
banco (que guarda só o hash do token), para o histórico ou para logs.

Cada carteiro declara o seu canal ([DeliveryChannel]), registrado no
histórico administrativo.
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


class DeliveryChannel(enum.StrEnum):
    """Como a mensagem chega ao destinatário."""

    #: Enviada por e-mail (provedor real; nos testes, [MemoryMailer]).
    EMAIL = "email"
    #: Gerada e mostrada ao administrador, que a repassa ([ManualDelivery]).
    MANUAL = "manual"


class Mailer(Protocol):
    @property
    def available(self) -> bool: ...

    @property
    def channel(self) -> DeliveryChannel: ...

    def send(self, message: OutgoingEmail) -> None: ...


class UnconfiguredMailer:
    """Sem provedor: nunca finge que enviou."""

    available = False
    channel = DeliveryChannel.EMAIL

    def send(self, message: OutgoingEmail) -> None:
        raise MailerUnavailable("nenhum provedor de e-mail configurado")


class MemoryMailer:
    """Somente para testes: guarda as mensagens em [outbox] (simula o
    e-mail)."""

    available = True
    channel = DeliveryChannel.EMAIL

    def __init__(self) -> None:
        self.outbox: list[OutgoingEmail] = []

    def send(self, message: OutgoingEmail) -> None:
        self.outbox.append(message)

    def last(self, kind: MailKind, to: str | None = None) -> OutgoingEmail:
        for message in reversed(self.outbox):
            if message.kind == kind and (to is None or message.to == to):
                return message
        raise LookupError(f"nenhuma mensagem {kind} para {to}")


def manual_invitation_link(base_url: str, token: str) -> str:
    """O link da entrega manual, com o token no **fragmento** (o navegador
    não o envia ao servidor): ``<base>/convite#t=<token>``. Vazio sem a URL
    base. O mesmo formato na linha de comando e no painel."""
    if not base_url:
        return ""
    return f"{base_url.rstrip('/')}/convite#t={token}"


class ManualDelivery:
    """Entrega manual de **um** convite de acesso principal (F6.2 / E2).

    - Não envia nada: guarda a mensagem só em memória.
    - Aceita uma única mensagem, e só do tipo convite de **acesso
      principal**. Convites de funcionário, verificação de e-mail,
      recuperação de senha e qualquer outra coisa continuam sem canal
      (falham), como sem provedor.
    - [take] entrega a mensagem uma vez; depois disso, nada mais sai daqui.

    Um objeto por operação, criado por quem a executa (a linha de comando,
    já com o administrador autenticado). Nunca é o carteiro da aplicação.
    """

    available = True
    channel = DeliveryChannel.MANUAL

    def __init__(self, role: str = "responsavel") -> None:
        """[role]: o único papel de convite aceito. O padrão é o acesso
        principal (painel do administrador e linha de comando); o Portal do
        Expositor usa ``funcionario`` para o convite da equipe, quando não
        há provedor de e-mail."""
        self._role = role
        self._message: OutgoingEmail | None = None
        self._used = False

    def send(self, message: OutgoingEmail) -> None:
        if message.kind != MailKind.INVITATION or message.data.get("role") != self._role:
            raise MailerUnavailable(
                "entrega manual só para o convite do papel previsto"
            )
        if self._message is not None or self._used:
            raise MailerUnavailable("entrega manual de uma única mensagem")
        self._message = message

    def take(self) -> OutgoingEmail:
        """A mensagem gerada, uma única vez."""
        if self._message is None:
            raise LookupError("nenhuma mensagem para entregar")
        message, self._message, self._used = self._message, None, True
        return message
