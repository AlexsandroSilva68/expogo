"""Linha de comando do painel.

Criar o primeiro administrador (não existe usuário padrão)::

    python -m app.cli create-admin --email admin@exemplo.com

A senha é pedida no terminal, sem eco, e nunca aparece em argumentos.

Espaços dos expositores e contas externas (F6.1), sempre em nome de um
administrador ativo (``--admin``), que fica registrado::

    python -m app.cli space-create --edition abcasa-2026 --name "Loja X" --admin a@x
    python -m app.cli space-link --space <id> --exhibitor 42 --admin a@x
    python -m app.cli space-enable --space <id> --admin a@x
    python -m app.cli space-invite-owner --space <id> --email e@empresa --admin a@x
    python -m app.cli space-revoke-owner --space <id> --admin a@x
    python -m app.cli space-suspend --space <id> --admin a@x
    python -m app.cli space-list --edition abcasa-2026
    python -m app.cli user-deactivate --email c@x --admin a@x

Não há tela no painel para isso nesta fase. O convite depende de um
provedor de e-mail: sem ele, o comando falha (não simula o envio).
"""

from __future__ import annotations

import argparse
import getpass
import sys

from sqlalchemy import select
from sqlalchemy.orm import Session

from . import exhibitor_access as access
from . import identity
from .access_errors import AccessError
from .admins import create_admin, normalize_email
from .config import Settings
from .db import make_engine, make_session_factory, session_scope
from .mailer import Mailer, UnconfiguredMailer
from .models import AdminUser, Edition, Exhibitor, ExhibitorSpace

def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python -m app.cli")
    sub = parser.add_subparsers(dest="command", required=True)
    create = sub.add_parser("create-admin", help="cria um administrador")
    create.add_argument("--email", required=True)

    def admin_command(name: str, help_text: str) -> argparse.ArgumentParser:
        command = sub.add_parser(name, help=help_text)
        command.add_argument("--admin", required=True, help="e-mail do administrador")
        return command

    c = admin_command("space-create", "cria o espaço (pendente) de um expositor")
    c.add_argument("--edition", required=True, help="slug da edição")
    c.add_argument("--name", required=True)
    c = admin_command("space-link", "associa o espaço ao cadastro de uma revisão")
    c.add_argument("--space", required=True)
    c.add_argument("--exhibitor", required=True, type=int, help="id do cadastro")
    for name, help_text in (
        ("space-enable", "habilita o espaço"),
        ("space-suspend", "suspende o espaço"),
        ("space-revoke-owner", "revoga o acesso principal ativo"),
    ):
        admin_command(name, help_text).add_argument("--space", required=True)
    c = admin_command("space-invite-owner", "convida o acesso principal da empresa")
    c.add_argument("--space", required=True)
    c.add_argument("--email", required=True)
    c = admin_command("user-deactivate", "desativa uma conta externa")
    c.add_argument("--email", required=True)
    c = sub.add_parser("space-list", help="lista os espaços de uma edição")
    c.add_argument("--edition", required=True)
    return parser


def _admin(session: Session, email: str) -> AdminUser:
    admin = session.scalar(
        select(AdminUser).where(AdminUser.email == normalize_email(email))
    )
    if admin is None or not admin.is_active:
        raise ValueError("administrador não encontrado ou inativo")
    return admin


def _edition(session: Session, slug: str) -> Edition:
    edition = session.scalar(select(Edition).where(Edition.slug == slug))
    if edition is None:
        raise ValueError(f"edição {slug!r} não encontrada")
    return edition


def _space(session: Session, public_id: str) -> ExhibitorSpace:
    space = session.scalar(
        select(ExhibitorSpace).where(ExhibitorSpace.public_id == public_id)
    )
    if space is None:
        raise ValueError(f"espaço {public_id!r} não encontrado")
    return space


def _run(session: Session, args: argparse.Namespace, mailer: Mailer) -> str:
    if args.command == "space-list":
        edition = _edition(session, args.edition)
        spaces = session.scalars(
            select(ExhibitorSpace)
            .where(ExhibitorSpace.edition_id == edition.id)
            .order_by(ExhibitorSpace.display_name)
        ).all()
        return "\n".join(
            f"{s.public_id}  {s.status.value:<9} {s.display_name}" for s in spaces
        ) or "Nenhum espaço."
    admin = _admin(session, args.admin)
    if args.command == "space-create":
        space = access.create_space(
            session, _edition(session, args.edition), args.name, admin
        )
        return f"Espaço criado (pendente): {space.public_id}"
    if args.command == "user-deactivate":
        user = identity.find_user(session, args.email)
        if user is None:
            raise ValueError("conta não encontrada")
        identity.deactivate_user(session, user)
        return f"Conta desativada: {user.email}"
    space = _space(session, args.space)
    if args.command == "space-link":
        exhibitor = session.get(Exhibitor, args.exhibitor)
        if exhibitor is None:
            raise ValueError(f"cadastro {args.exhibitor} não encontrado")
        access.link_exhibitor(session, space, exhibitor, admin)
        return f"Associado: {space.display_name} ↔ {exhibitor.name} (#{exhibitor.id})"
    if args.command == "space-enable":
        access.enable_space(session, space, admin)
        return f"Espaço habilitado: {space.display_name}"
    if args.command == "space-suspend":
        access.suspend_space(session, space, admin)
        return f"Espaço suspenso: {space.display_name}"
    if args.command == "space-invite-owner":
        invitation = access.invite_owner(session, mailer, space, args.email, admin)
        return f"Convite enviado para {invitation.email}"
    if args.command == "space-revoke-owner":
        owner = access.revoke_owner(session, space, admin)
        return "Acesso principal revogado." if owner else "Não havia acesso principal ativo."
    raise ValueError(f"comando desconhecido: {args.command}")


def main(
    argv: list[str] | None = None,
    *,
    settings: Settings | None = None,
    mailer: Mailer | None = None,
) -> int:
    args = _parser().parse_args(argv)

    if args.command == "create-admin":
        password = getpass.getpass("Senha: ")
        if password != getpass.getpass("Repita a senha: "):
            print("As senhas não conferem.", file=sys.stderr)
            return 1
        settings = settings or Settings.from_env()
        factory = make_session_factory(make_engine(settings.database_url))
        try:
            for session in session_scope(factory):
                admin = create_admin(session, args.email, password)
                print(f"Administrador criado: {admin.email}")
        except ValueError as e:
            print(f"Não foi possível criar: {e}", file=sys.stderr)
            return 1
        return 0

    settings = settings or Settings.from_env()
    factory = make_session_factory(make_engine(settings.database_url))
    try:
        for session in session_scope(factory):
            print(_run(session, args, mailer or UnconfiguredMailer()))
    except (ValueError, AccessError) as e:
        message = e.message if isinstance(e, AccessError) else str(e)
        print(f"Não foi possível concluir: {message}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
