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
import html
from pathlib import Path
from dataclasses import dataclass, field
from typing import Protocol


class MailKind(enum.StrEnum):
    VERIFY_EMAIL = "verificar_email"
    #: Cadastro com um e-mail que já tem conta: avisa o dono, sem criar
    #: outra (a resposta da API é a mesma de um cadastro novo).
    ACCOUNT_EXISTS = "conta_existente"
    RESET_PASSWORD = "redefinir_senha"
    INVITATION = "convite_expositor"
    #: Aviso ao vendedor pré-cadastrado: sem código e sem acesso nenhum;
    #: só diz para entrar no app com este e-mail (a liberação vem da
    #: confirmação do e-mail na conta).
    SELLER_NOTICE = "aviso_vendedor"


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
    #: Pré-cadastro de vendedor: nada é entregue; a conta do e-mail, ao ser
    #: verificada no app, recebe o vínculo (`claim_preregistrations`).
    APP = "app"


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


# ------------------------------------------------------------------ SMTP


@dataclass(frozen=True)
class SmtpConfig:
    """Provedor de e-mail real por SMTP (ex.: Gmail com senha de app).

    A senha nunca aparece em `repr` nem em mensagens de erro."""

    host: str
    port: int
    user: str
    password: str = field(repr=False)
    sender: str = ""
    #: ``starttls`` (porta 587) ou ``ssl`` (porta 465).
    security: str = "starttls"
    timeout: float = 20.0


_SUBJECTS = {
    MailKind.VERIFY_EMAIL: "ExpoGo: confirme o seu e-mail",
    MailKind.ACCOUNT_EXISTS: "ExpoGo: tentativa de cadastro com o seu e-mail",
    MailKind.RESET_PASSWORD: "ExpoGo: redefinição de senha",
    MailKind.INVITATION: "ExpoGo: convite para o Painel dos Expositores",
    MailKind.SELLER_NOTICE: "ExpoGo: você foi cadastrado(a) como vendedor(a)",
}


def compose_text(message: OutgoingEmail, invite_base_url: str = "") -> str:
    """Texto do e-mail, em português. O token aparece só aqui (o banco
    guarda o hash)."""
    if message.kind == MailKind.VERIFY_EMAIL:
        return (
            "Olá!\n\n"
            "Para confirmar o seu e-mail no ExpoGo, abra o aplicativo em "
            "Perfil → Minha conta → Confirmar e cole este código:\n\n"
            f"{message.token}\n\n"
            "O código vale por 24 horas e só pode ser usado uma vez.\n"
            "Se você não pediu isso, ignore esta mensagem."
        )
    if message.kind == MailKind.ACCOUNT_EXISTS:
        return (
            "Olá!\n\n"
            "Alguém tentou criar uma conta no ExpoGo com este e-mail, mas ele "
            "já tem conta. Se foi você, use \"Entrar\" no aplicativo.\n"
            "Se não foi você, ignore esta mensagem: nada foi alterado."
        )
    if message.kind == MailKind.RESET_PASSWORD:
        return (
            "Olá!\n\n"
            "Para redefinir a sua senha do ExpoGo, use este código:\n\n"
            f"{message.token}\n\n"
            "O código vale por 1 hora e só pode ser usado uma vez.\n"
            "Se você não pediu isso, ignore esta mensagem."
        )
    if message.kind == MailKind.SELLER_NOTICE:
        exhibitor = message.data.get("exhibitor", "uma empresa")
        edition = message.data.get("edition")
        onde = f" na {edition}" if edition else ""
        return (
            "Olá!\n\n"
            f"{exhibitor} cadastrou você como vendedor(a){onde} no ExpoGo.\n\n"
            "Como começar:\n"
            "1. Baixe o aplicativo ExpoGo.\n"
            "2. Em Perfil → Entrar ou criar conta, crie a sua conta com ESTE e-mail "
            "(ou entre, se já tiver conta).\n"
            "3. Confirme o e-mail com o código que o aplicativo enviar.\n"
            "Pronto: com o e-mail confirmado, você já aparece como vendedor(a) e "
            "pode publicar no feed da feira.\n\n"
            "Esta mensagem não tem código nem link de acesso. Se você não esperava "
            "este cadastro, ignore: nada acontece sem a confirmação do seu e-mail."
        )
    exhibitor = message.data.get("exhibitor", "um expositor")
    role = message.data.get("role", "")
    edition = message.data.get("edition")
    papel = "responsável" if role == "responsavel" else "vendedor(a)"
    link = manual_invitation_link(invite_base_url, message.token or "")
    onde = f" na edição {edition}" if edition else ""
    text = (
        "Olá!\n\n"
        f"Você foi convidado(a) como {papel} de {exhibitor}{onde}, no Painel "
        "dos Expositores do ExpoGo.\n\n"
        "Como ativar o seu acesso:\n"
    )
    if link:
        text += (
            f"1. Abra o link individual de ativação:\n   {link}\n"
            "2. Confira a empresa e o seu e-mail, informe o seu nome e crie a "
            "sua senha (se já usa o ExpoGo com este e-mail, entre com a senha "
            "atual).\n"
            "3. Pronto: o seu e-mail fica confirmado e você entra no painel.\n\n"
            f"Se o link não abrir, use este código na página de ativação:\n{message.token}\n\n"
        )
        portal = invite_base_url.rstrip("/")
        text += f"Depois disso, entre sempre por {portal}/entrar com este e-mail e a sua senha.\n"
        text += "Vendedores também podem entrar no aplicativo ExpoGo com o mesmo e-mail.\n\n"
    else:
        text += (
            f"Use este código na página de ativação do Painel dos Expositores:\n"
            f"{message.token}\n\n"
        )
    return text + (
        "O convite vale por 7 dias, só para este e-mail, e pode ser usado "
        "uma única vez. Se você não esperava este convite, ignore esta mensagem."
    )


#: Logo do cabeçalho dos e-mails (fundo azul-marinho), embutida na própria
#: mensagem (`cid:`), sem depender de imagem externa.
EMAIL_LOGO = Path(__file__).parent / "static" / "email" / "expogo_logo.png"
_LOGO_CID = "expogo-logo"


@dataclass(frozen=True)
class _EmailView:
    """O conteúdo de um e-mail, para a versão em HTML."""

    title: str
    paragraphs: list[str]
    code: str | None = None
    code_label: str = "Seu código"
    button: tuple[str, str] | None = None
    steps: list[str] = field(default_factory=list)
    note: str = ""


def _view(message: OutgoingEmail, invite_base_url: str) -> _EmailView:
    data = message.data
    if message.kind == MailKind.VERIFY_EMAIL:
        return _EmailView(
            title="Confirme o seu e-mail",
            paragraphs=["Falta pouco para usar a sua conta no ExpoGo."],
            code=message.token,
            steps=[
                "Abra o aplicativo ExpoGo.",
                "Vá em Perfil → Minha conta → Confirmar.",
                "Cole o código acima.",
            ],
            note="O código vale por 24 horas e só pode ser usado uma vez. "
                 "Se você não pediu isso, ignore esta mensagem.",
        )
    if message.kind == MailKind.ACCOUNT_EXISTS:
        return _EmailView(
            title="Você já tem conta no ExpoGo",
            paragraphs=[
                "Alguém tentou criar uma conta com este e-mail, mas ele já está "
                "cadastrado. Se foi você, é só tocar em Entrar no aplicativo.",
            ],
            note="Se não foi você, ignore esta mensagem: nada foi alterado.",
        )
    if message.kind == MailKind.RESET_PASSWORD:
        return _EmailView(
            title="Redefinição de senha",
            paragraphs=["Use o código abaixo para criar uma nova senha no ExpoGo."],
            code=message.token,
            note="O código vale por 1 hora e só pode ser usado uma vez. "
                 "Se você não pediu isso, ignore esta mensagem: a sua senha continua a mesma.",
        )
    if message.kind == MailKind.SELLER_NOTICE:
        exhibitor = data.get("exhibitor", "uma empresa")
        edition = data.get("edition")
        onde = f" na {edition}" if edition else ""
        return _EmailView(
            title="Você agora faz parte da equipe",
            paragraphs=[f"{exhibitor} cadastrou você como vendedor(a){onde} no ExpoGo."],
            steps=[
                "Baixe o aplicativo ExpoGo.",
                "Em Perfil → Entrar ou criar conta, use ESTE e-mail.",
                "Confirme o e-mail com o código que o aplicativo enviar.",
                "Pronto: você já aparece como vendedor(a) e pode publicar no feed da feira.",
            ],
            note="Esta mensagem não tem código nem link de acesso. Se você não "
                 "esperava este cadastro, ignore: nada acontece sem a confirmação do seu e-mail.",
        )
    exhibitor = data.get("exhibitor", "um expositor")
    papel = "responsável" if data.get("role", "") == "responsavel" else "vendedor(a)"
    edition = data.get("edition")
    onde = f" na edição {edition}" if edition else ""
    link = manual_invitation_link(invite_base_url, message.token or "")
    portal = invite_base_url.rstrip("/")
    return _EmailView(
        title="Convite para o Painel dos Expositores",
        paragraphs=[f"Você foi convidado(a) como {papel} de {exhibitor}{onde}."],
        button=("Ativar meu acesso", link) if link else None,
        code=message.token,
        code_label="Se o botão não abrir, use este código na página de ativação",
        steps=[
            "Confira a empresa e o seu e-mail.",
            "Informe o seu nome e crie a sua senha (se já usa o ExpoGo com este "
            "e-mail, entre com a senha atual).",
            f"Depois, entre sempre por {portal}/entrar." if portal else
            "Depois, entre sempre pelo Painel dos Expositores.",
        ],
        note="O convite vale por 7 dias, só para este e-mail, e pode ser usado uma "
             "única vez. Se você não esperava este convite, ignore esta mensagem.",
    )


def compose_html(message: OutgoingEmail, invite_base_url: str = "",
                 with_logo: bool = True) -> str:
    """O mesmo e-mail em HTML, na identidade do ExpoGo: cabeçalho azul-
    marinho com a logo, título, o código em destaque, botão (convite),
    passos numerados e rodapé. Só tabelas e estilos embutidos, o que os
    programas de e-mail aceitam. Todo dado variável é escapado."""
    v = _view(message, invite_base_url)
    e = html.escape
    font = "font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"
    logo = (
        f'<img src="cid:{_LOGO_CID}" width="213" height="71" alt="ExpoGo" '
        'style="display:block;border:0;outline:none;">'
        if with_logo else
        f'<span style="{font}font-size:30px;font-weight:600;color:#ffffff;">Expo</span>'
        f'<span style="{font}font-size:30px;font-weight:800;color:#9CC0FF;">Go</span>'
    )
    parts = [
        f'<p style="margin:0 0 14px;{font}font-size:16px;line-height:24px;color:#0E1726;">'
        f"{e(p)}</p>" for p in v.paragraphs
    ]
    if v.button:
        label, url = v.button
        parts.append(
            '<table role="presentation" cellpadding="0" cellspacing="0" style="margin:22px 0;">'
            f'<tr><td style="border-radius:12px;background:#1A66F0;">'
            f'<a href="{e(url)}" style="display:inline-block;padding:14px 26px;{font}'
            f'font-size:16px;font-weight:700;color:#ffffff;text-decoration:none;">'
            f"{e(label)}</a></td></tr></table>"
        )
    if v.code:
        parts.append(
            f'<p style="margin:18px 0 6px;{font}font-size:13px;color:#5A6478;">'
            f"{e(v.code_label)}</p>"
            '<div style="padding:16px;border-radius:12px;background:#E8EFFE;'
            'border:1px dashed #1A66F0;text-align:center;font-family:Consolas,'
            "'Courier New',monospace;font-size:20px;font-weight:700;letter-spacing:1px;"
            f'color:#0B2545;word-break:break-all;">{e(v.code)}</div>'
        )
    if v.steps:
        rows = "".join(
            '<tr><td valign="top" style="padding:6px 12px 6px 0;">'
            '<div style="width:26px;height:26px;border-radius:13px;background:#E8EFFE;'
            f'color:#1A66F0;{font}font-size:13px;font-weight:700;line-height:26px;'
            f'text-align:center;">{i}</div></td>'
            f'<td style="padding:8px 0;{font}font-size:15px;line-height:22px;color:#0E1726;">'
            f"{e(s)}</td></tr>"
            for i, s in enumerate(v.steps, 1)
        )
        parts.append(
            f'<p style="margin:24px 0 6px;{font}font-size:14px;font-weight:700;color:#0B2545;">'
            "Como fazer</p>"
            f'<table role="presentation" cellpadding="0" cellspacing="0">{rows}</table>'
        )
    if v.note:
        parts.append(
            '<div style="margin-top:24px;padding:12px 14px;border-radius:10px;'
            f'background:#F4F6FA;{font}font-size:13px;line-height:20px;color:#5A6478;">'
            f"{e(v.note)}</div>"
        )
    body = "".join(parts)
    return (
        '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        f"<title>{e(v.title)}</title></head>"
        '<body style="margin:0;padding:0;background:#F4F6FA;">'
        '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" '
        'style="background:#F4F6FA;"><tr><td align="center" style="padding:24px 12px;">'
        '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" '
        'style="max-width:560px;background:#ffffff;border-radius:16px;overflow:hidden;'
        'border:1px solid #E1E6EF;">'
        f'<tr><td style="background:#0B2545;padding:18px 24px;">{logo}</td></tr>'
        f'<tr><td style="padding:28px 28px 8px;">'
        f'<h1 style="margin:0 0 16px;{font}font-size:22px;line-height:28px;color:#0B2545;">'
        f"{e(v.title)}</h1>{body}</td></tr>"
        f'<tr><td style="padding:20px 28px 26px;border-top:1px solid #E1E6EF;{font}'
        'font-size:12px;line-height:18px;color:#5A6478;">'
        "<strong style=\"color:#0B2545;\">ExpoGo</strong> · Navegação indoor para feiras<br>"
        f"Mensagem automática enviada para {e(message.to)}. Não responda este e-mail."
        "</td></tr></table></td></tr></table></body></html>"
    )


class SmtpMailer:
    """Envia de verdade, por SMTP. Uma falha de envio responde 503 e
    desfaz a operação (nada fica gravado como enviado)."""

    available = True
    channel = DeliveryChannel.EMAIL

    def __init__(self, config: SmtpConfig, invite_base_url: str = "") -> None:
        self._config = config
        self._invite_base_url = invite_base_url

    def build(self, message: OutgoingEmail):
        from email.message import EmailMessage

        mail = EmailMessage()
        mail["Subject"] = _SUBJECTS[message.kind]
        mail["From"] = self._config.sender or self._config.user
        mail["To"] = message.to
        # Texto puro (para quem não abre HTML) + a versão bonita, com a
        # logo embutida na própria mensagem.
        mail.set_content(compose_text(message, self._invite_base_url))
        logo = EMAIL_LOGO.read_bytes() if EMAIL_LOGO.is_file() else None
        mail.add_alternative(
            compose_html(message, self._invite_base_url, with_logo=logo is not None),
            subtype="html",
        )
        if logo is not None:
            mail.get_payload()[1].add_related(
                logo, "image", "png", cid=f"<{_LOGO_CID}>", filename="expogo.png"
            )
        return mail

    def send(self, message: OutgoingEmail) -> None:
        import smtplib
        import ssl

        from .access_errors import AccessError

        mail = self.build(message)
        c = self._config
        context = ssl.create_default_context()
        try:
            if c.security == "ssl":
                server = smtplib.SMTP_SSL(c.host, c.port, timeout=c.timeout, context=context)
            else:
                server = smtplib.SMTP(c.host, c.port, timeout=c.timeout)
            with server:
                if c.security != "ssl":
                    server.starttls(context=context)
                if c.user:
                    server.login(c.user, c.password)
                server.send_message(mail)
        except (OSError, smtplib.SMTPException) as error:
            # Sem detalhes do provedor na resposta (nem credenciais).
            raise AccessError(
                503, "mail_failed",
                "Não foi possível enviar o e-mail agora. Tente novamente em instantes.",
            ) from error
