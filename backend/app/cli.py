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
    python -m app.cli space-invite-owner --space <id> --email e@empresa --admin a@x --manual
    python -m app.cli space-revoke-owner --space <id> --admin a@x
    python -m app.cli space-suspend --space <id> --admin a@x
    python -m app.cli space-unlink --space <id> --revision 1 --admin a@x
    python -m app.cli space-revoke-invite --space <id> --invitation 7 --admin a@x
    python -m app.cli space-list --edition abcasa-2026
    python -m app.cli space-show --edition abcasa-2026 --space <id>
    python -m app.cli user-deactivate --email c@x --admin a@x

Pacote espacial de uma revisão (ADR-F53-001, Fase 6; ver
`app/package_export.py`)::

    python -m app.cli package-source --edition abcasa-2026 --revision 1 --dir <pacote> --admin a@x
    python -m app.cli package-export --edition abcasa-2026 --revision 1 --admin a@x [--saida <pasta>]

``package-source`` registra o pacote certificado de origem (a estrutura da
saída de ``tool/package/montar_pacote.py``); ``package-export`` monta,
certifica e guarda o pacote da revisão e, com ``--saida``, grava-o numa
pasta nova, na estrutura que o app lê.

Não há tela no painel para isso nesta fase. O convite depende de um
provedor de e-mail: sem ele, o comando falha (não simula o envio).

**Entrega manual (F6.2 / E2):** com ``--manual``, o convite de acesso
principal é **gerado e mostrado uma única vez** nesta saída, ao
administrador autenticado, que o repassa por um canal seguro; nada é
enviado. A saída traz o código do convite e, se ``EXPOGO_INVITE_BASE_URL``
estiver definida, o link com o token no fragmento (``#t=``). O token não
fica no banco (só o hash), no histórico (que registra o canal ``manual``)
nem em logs; se o código se perder, emite-se outro (o anterior deixa de
valer). Só para o convite de acesso principal.

Os comandos usam os mesmos serviços que o painel usará (F6.2): as mesmas
regras, travas e o mesmo histórico administrativo, sempre com o
administrador de ``--admin`` como autor.

**Autenticação:** todo comando que altera dados pede a senha do
administrador de ``--admin`` no terminal, sem eco (nunca em argumentos), e
a confere como o login do painel: mesmo Argon2id, mesmo limite de
tentativas (`login_attempts`). Sem a senha certa, nada é feito e nada é
registrado. As consultas (``space-list``, ``space-show``) não pedem senha,
como antes.
"""

from __future__ import annotations

import argparse
import getpass
import sys
from collections.abc import Callable

from sqlalchemy import select
from sqlalchemy.orm import Session

from . import exhibitor_access as access
from . import identity
from . import space_overview as overview
from . import throttle
from .access_errors import AccessError
from .admins import authenticate, create_admin, normalize_email
from .config import Settings
from .db import make_engine, make_session_factory, session_scope
from .mailer import (
    ManualDelivery,
    Mailer,
    OutgoingEmail,
    UnconfiguredMailer,
    manual_invitation_link,
)
from .models import AdminUser, Edition, EditionRevision, Exhibitor, ExhibitorSpace
from .storage import PlanStorage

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
    c.add_argument(
        "--manual", action="store_true",
        help="gera o convite e o mostra uma única vez, sem enviar (entrega manual)",
    )
    c = admin_command("space-unlink", "desfaz a associação numa revisão editável")
    c.add_argument("--space", required=True)
    c.add_argument("--revision", required=True, type=int,
                   help="número da revisão (package_version) na edição do espaço")
    c = admin_command("space-revoke-invite",
                      "revoga o convite de acesso principal pendente")
    c.add_argument("--space", required=True)
    c.add_argument("--invitation", required=True, type=int)
    c = admin_command("user-deactivate", "desativa uma conta externa")
    c.add_argument("--email", required=True)
    for name, help_text in (
        ("package-source", "registra o pacote de origem de uma revisão"),
        ("package-export", "exporta e certifica o pacote de uma revisão"),
    ):
        c = admin_command(name, help_text)
        c.add_argument("--edition", required=True, help="slug da edição")
        c.add_argument("--revision", required=True, type=int,
                       help="número da revisão (package_version)")
    c.add_argument("--saida", help="pasta nova onde gravar o pacote exportado")
    sub.choices["package-source"].add_argument(
        "--dir", required=True, help="pasta do pacote certificado de origem")
    c = sub.add_parser("space-list", help="lista os espaços de uma edição")
    c.add_argument("--edition", required=True)
    c = sub.add_parser("space-show", help="detalhe e histórico de um espaço")
    c.add_argument("--edition", required=True)
    c.add_argument("--space", required=True)
    return parser


#: Comandos só de consulta: não pedem senha (como antes da F6.2 / E1).
_READ_ONLY = {"space-list", "space-show"}
#: "Endereço" das tentativas da linha de comando no limite do painel.
_CLI_ORIGIN = "cli"


def _authenticate_admin(factory, email: str, read_password: Callable[[str], str]) -> None:
    """Confere a senha do administrador antes do comando, como o login do
    painel. Uma falha conta para o limite de tentativas (e fica gravada
    mesmo com o comando recusado); a senha nunca é impressa."""
    password = read_password(f"Senha do administrador {email}: ")
    session = factory()
    try:
        if throttle.is_blocked(session, email, _CLI_ORIGIN):
            raise ValueError("muitas tentativas; aguarde alguns minutos")
        if authenticate(session, email, password) is None:
            throttle.record_failure(session, email, _CLI_ORIGIN)
            session.commit()
            raise ValueError("administrador ou senha incorretos")
        throttle.clear_failures(session, email)
        session.commit()
    finally:
        session.close()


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


def _manual_invitation_text(
    invitation, message: OutgoingEmail, base_url: str
) -> str:
    """A saída da entrega manual: diz o que aconteceu (gerado, não
    enviado), a validade e o código; o link só com a URL base."""
    from .identity import as_utc

    lines = [
        f"Convite de acesso principal GERADO para {invitation.email}.",
        "Não foi enviado: entrega manual. Repasse-o por um canal seguro.",
        f"Validade: até {as_utc(invitation.expires_at):%Y-%m-%d %H:%M} UTC. "
        "Uso único; só a conta verificada com este e-mail pode aceitar.",
        f"Código do convite: {message.token}",
    ]
    if base_url:
        lines.append(f"Link: {manual_invitation_link(base_url, message.token)}")
    else:
        lines.append("Link: não disponível (EXPOGO_INVITE_BASE_URL não definida).")
    lines.append(
        "Este código não será mostrado de novo. Se ele se perder, emita outro "
        "convite: o anterior deixa de valer."
    )
    return "\n".join(lines)


def _package(session: Session, args, admin: AdminUser, settings: Settings | None) -> str:
    from pathlib import Path

    from . import package_export as pkg

    if settings is None or not settings.storage_dir:
        raise ValueError("EXPOGO_ADMIN_STORAGE_DIR não definido")
    storage = PlanStorage(Path(settings.storage_dir))
    revision = session.scalar(
        select(EditionRevision).where(
            EditionRevision.edition_id == _edition(session, args.edition).id,
            EditionRevision.package_version == args.revision,
        )
    )
    if revision is None:
        raise ValueError(f"revisão {args.revision} não encontrada na edição")
    if args.command == "package-source":
        files = pkg.read_package_dir(Path(args.dir))
        source = pkg.register_package_source(
            session, storage, revision, files, created_by=admin
        )
        return (f"Pacote de origem registrado: {source.edition_slug} revisão "
                f"{source.package_version}, hash {source.package_hash}")
    export = pkg.export_package(session, storage, revision, created_by=admin)
    if args.saida:
        pkg.write_package(storage, export, Path(args.saida))
    return (f"Pacote exportado e certificado: revisão {export.package_version}, "
            f"hash {export.package_hash}")


def _run(
    session: Session,
    args: argparse.Namespace,
    mailer: Mailer,
    settings: Settings | None = None,
) -> str:
    if args.command == "space-list":
        edition = _edition(session, args.edition)
        return "\n".join(
            f"{s.public_id}  {s.status.value:<9} {s.name}"
            f"  acesso={s.owner_email or '-'}"
            f"  convite={s.pending_invitation.email if s.pending_invitation else '-'}"
            for s in overview.list_spaces(session, edition)
        ) or "Nenhum espaço."
    if args.command == "space-show":
        detail = overview.space_detail(
            session, _edition(session, args.edition), args.space
        )
        lines = [f"{detail.summary.name} ({detail.summary.status.value})"]
        lines += [
            f"  revisão {link.package_version}: {link.exhibitor_name}"
            f" [{link.exhibitor_code or 'sem código'}]"
            for link in detail.links
        ]
        lines += [
            f"  {e.created_at:%Y-%m-%d %H:%M} {e.kind.value} por {e.admin_email}"
            + (f" ({e.email})" if e.email else "")
            + (f" ({e.exhibitor_name})" if e.exhibitor_name else "")
            for e in detail.events
        ]
        return "\n".join(lines)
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
    if args.command in ("package-source", "package-export"):
        return _package(session, args, admin, settings)
    space = _space(session, args.space)
    if args.command == "space-link":
        exhibitor = session.get(Exhibitor, args.exhibitor)
        if exhibitor is None:
            raise ValueError(f"cadastro {args.exhibitor} não encontrado")
        access.link_exhibitor(session, space, exhibitor, admin)
        return f"Associado: {space.display_name} ↔ {exhibitor.name} (#{exhibitor.id})"
    if args.command == "space-unlink":
        revision = session.scalar(
            select(EditionRevision).where(
                EditionRevision.edition_id == space.edition_id,
                EditionRevision.package_version == args.revision,
            )
        )
        if revision is None:
            raise ValueError(f"revisão {args.revision} não encontrada na edição")
        exhibitor = access.unlink_exhibitor(session, space, revision, admin)
        return f"Associação desfeita: {space.display_name} ↔ {exhibitor.name}"
    if args.command == "space-revoke-invite":
        done = access.revoke_owner_invitation(session, space, args.invitation, admin)
        return "Convite revogado." if done else "O convite já estava revogado."
    if args.command == "space-enable":
        changed = access.enable_space(session, space, admin)
        return (f"Espaço habilitado: {space.display_name}" if changed
                else f"O espaço já estava ativo: {space.display_name}")
    if args.command == "space-suspend":
        changed = access.suspend_space(session, space, admin)
        return (f"Espaço suspenso: {space.display_name}" if changed
                else f"O espaço já estava suspenso: {space.display_name}")
    if args.command == "space-invite-owner":
        if args.manual:
            delivery = ManualDelivery()
            invitation = access.invite_owner(session, delivery, space, args.email, admin)
            return _manual_invitation_text(
                invitation, delivery.take(),
                settings.invite_base_url if settings else "",
            )
        invitation = access.invite_owner(session, mailer, space, args.email, admin)
        return f"Convite gerado e enviado por e-mail para {invitation.email}."
    if args.command == "space-revoke-owner":
        owner = access.revoke_owner(session, space, admin)
        return "Acesso principal revogado." if owner else "Não havia acesso principal ativo."
    raise ValueError(f"comando desconhecido: {args.command}")


def main(
    argv: list[str] | None = None,
    *,
    settings: Settings | None = None,
    mailer: Mailer | None = None,
    read_password: Callable[[str], str] = getpass.getpass,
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
        if args.command not in _READ_ONLY:
            _authenticate_admin(factory, args.admin, read_password)
        output = None
        for session in session_scope(factory):
            output = _run(session, args, mailer or UnconfiguredMailer(), settings)
        # Só depois da confirmação: nada é anunciado (nem um código de
        # convite é mostrado) para uma operação desfeita.
        print(output)
    except (ValueError, AccessError) as e:
        message = e.message if isinstance(e, AccessError) else str(e)
        print(f"Não foi possível concluir: {message}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
