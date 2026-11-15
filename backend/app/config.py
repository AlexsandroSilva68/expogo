"""Configuração do painel, lida só de variáveis de ambiente.

Não há valor padrão para o banco nem para o segredo da sessão: o painel se
recusa a subir sem eles, para que nunca rode com um segredo conhecido.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from urllib.parse import urlsplit

from .mailer import SmtpConfig

#: Tamanho mínimo do segredo que assina o cookie de sessão.
MIN_SECRET_LENGTH = 32


class ConfigError(RuntimeError):
    """Configuração ausente ou insegura."""


@dataclass(frozen=True)
class Settings:
    database_url: str
    secret_key: str
    #: Pasta das imagens das plantas (fora do repositório).
    storage_dir: str = ""
    #: Cookie só por HTTPS. Desligar apenas em desenvolvimento local.
    cookie_secure: bool = True
    #: Duração máxima da sessão do administrador, em segundos (8 h).
    session_max_age: int = 8 * 60 * 60
    #: Endereço base do link de convite (F6.2 / E2), opcional. O token vai
    #: no fragmento (`<base>/convite#t=<token>`), que o navegador não envia
    #: ao servidor. Sem ele, só o código do convite é mostrado.
    invite_base_url: str = ""
    #: Provedor de e-mail por SMTP (opcional). Sem ele, as operações que
    #: enviam e-mail respondem 503 (nunca simulam o envio).
    smtp: SmtpConfig | None = None
    #: Chave do Gemini para o assistente "Pergunte" do app (opcional). Sem
    #: ela, o assistente responde 503 (nunca simula uma resposta).
    gemini_api_key: str = ""
    #: Modelo do Gemini usado pelo assistente.
    gemini_model: str = "gemini-2.5-flash"

    def __post_init__(self) -> None:
        if not self.database_url:
            raise ConfigError("EXPOGO_ADMIN_DATABASE_URL não definido")
        if len(self.secret_key) < MIN_SECRET_LENGTH:
            raise ConfigError(
                f"EXPOGO_ADMIN_SECRET_KEY precisa de pelo menos "
                f"{MIN_SECRET_LENGTH} caracteres"
            )
        if not self.storage_dir:
            raise ConfigError("EXPOGO_ADMIN_STORAGE_DIR não definido")
        if self.invite_base_url:
            parts = urlsplit(self.invite_base_url)
            local = parts.hostname in ("localhost", "127.0.0.1")
            if (
                parts.scheme not in ("https", "http")
                or (parts.scheme == "http" and not local)
                or not parts.hostname
                or parts.query
                or parts.fragment
            ):
                raise ConfigError(
                    "EXPOGO_INVITE_BASE_URL precisa ser um endereço https "
                    "(http só em localhost), sem consulta nem fragmento"
                )
        if self.smtp is not None:
            if self.smtp.security not in ("starttls", "ssl"):
                raise ConfigError("EXPOGO_SMTP_SECURITY precisa ser starttls ou ssl")
            if not self.smtp.user or not self.smtp.password:
                raise ConfigError("EXPOGO_SMTP_USER e EXPOGO_SMTP_PASSWORD são obrigatórios")

    @classmethod
    def from_env(cls) -> Settings:
        return cls(
            database_url=os.environ.get("EXPOGO_ADMIN_DATABASE_URL", ""),
            secret_key=os.environ.get("EXPOGO_ADMIN_SECRET_KEY", ""),
            storage_dir=os.environ.get("EXPOGO_ADMIN_STORAGE_DIR", ""),
            cookie_secure=os.environ.get("EXPOGO_ADMIN_COOKIE_SECURE", "1")
            != "0",
            invite_base_url=os.environ.get("EXPOGO_INVITE_BASE_URL", ""),
            smtp=_smtp_from_env(),
            gemini_api_key=os.environ.get("EXPOGO_GEMINI_API_KEY", "").strip(),
            gemini_model=os.environ.get("EXPOGO_GEMINI_MODEL", "").strip()
            or "gemini-2.5-flash",
        )


def _smtp_from_env() -> SmtpConfig | None:
    """`EXPOGO_SMTP_HOST`, `_PORT` (587), `_USER`, `_PASSWORD`, `_FROM` e
    `_SECURITY` (`starttls` ou `ssl`). Sem `EXPOGO_SMTP_HOST`, sem SMTP."""
    host = os.environ.get("EXPOGO_SMTP_HOST", "").strip()
    if not host:
        return None
    try:
        port = int(os.environ.get("EXPOGO_SMTP_PORT", "587"))
    except ValueError as error:
        raise ConfigError("EXPOGO_SMTP_PORT inválida") from error
    return SmtpConfig(
        host=host,
        port=port,
        user=os.environ.get("EXPOGO_SMTP_USER", "").strip(),
        password=os.environ.get("EXPOGO_SMTP_PASSWORD", ""),
        sender=os.environ.get("EXPOGO_SMTP_FROM", "").strip(),
        security=os.environ.get("EXPOGO_SMTP_SECURITY", "starttls").strip().lower(),
    )
