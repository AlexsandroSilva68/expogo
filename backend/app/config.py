"""Configuração do painel, lida só de variáveis de ambiente.

Não há valor padrão para o banco nem para o segredo da sessão: o painel se
recusa a subir sem eles, para que nunca rode com um segredo conhecido.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from urllib.parse import urlsplit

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

    @classmethod
    def from_env(cls) -> Settings:
        return cls(
            database_url=os.environ.get("EXPOGO_ADMIN_DATABASE_URL", ""),
            secret_key=os.environ.get("EXPOGO_ADMIN_SECRET_KEY", ""),
            storage_dir=os.environ.get("EXPOGO_ADMIN_STORAGE_DIR", ""),
            cookie_secure=os.environ.get("EXPOGO_ADMIN_COOKIE_SECURE", "1")
            != "0",
            invite_base_url=os.environ.get("EXPOGO_INVITE_BASE_URL", ""),
        )
