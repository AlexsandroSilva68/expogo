"""Linha de comando do painel.

Criar o primeiro administrador (não existe usuário padrão)::

    python -m app.cli create-admin --email admin@exemplo.com

A senha é pedida no terminal, sem eco, e nunca aparece em argumentos.
"""

from __future__ import annotations

import argparse
import getpass
import sys

from .admins import create_admin
from .config import Settings
from .db import make_engine, make_session_factory, session_scope


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="python -m app.cli")
    sub = parser.add_subparsers(dest="command", required=True)
    create = sub.add_parser("create-admin", help="cria um administrador")
    create.add_argument("--email", required=True)
    args = parser.parse_args(argv)

    if args.command == "create-admin":
        password = getpass.getpass("Senha: ")
        if password != getpass.getpass("Repita a senha: "):
            print("As senhas não conferem.", file=sys.stderr)
            return 1
        settings = Settings.from_env()
        factory = make_session_factory(make_engine(settings.database_url))
        try:
            for session in session_scope(factory):
                admin = create_admin(session, args.email, password)
                print(f"Administrador criado: {admin.email}")
        except ValueError as e:
            print(f"Não foi possível criar: {e}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
