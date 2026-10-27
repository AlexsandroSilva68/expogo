"""Configuração do painel, lida só de variáveis de ambiente.

Não há valor padrão para o banco nem para o segredo da sessão: o painel se
recusa a subir sem eles, para que nunca rode com um segredo conhecido.
"""

from __future__ import annotations

import os
from dataclasses import dataclass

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

    @classmethod
    def from_env(cls) -> Settings:
        return cls(
            database_url=os.environ.get("EXPOGO_ADMIN_DATABASE_URL", ""),
            secret_key=os.environ.get("EXPOGO_ADMIN_SECRET_KEY", ""),
            storage_dir=os.environ.get("EXPOGO_ADMIN_STORAGE_DIR", ""),
            cookie_secure=os.environ.get("EXPOGO_ADMIN_COOKIE_SECURE", "1")
            != "0",
        )
