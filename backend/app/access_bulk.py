"""Convites e acessos em lote (painel do administrador).

Tudo aqui reaproveita os serviços de `app/exhibitor_access.py`; nada
contorna as regras deles (associação obrigatória, edição aberta, um convite
de acesso principal pendente por espaço, código só no e-mail).

- **E-mail de contato** (`ExhibitorSpace.contact_email`): para onde vai o
  convite. Informado à mão, no detalhe do acesso, ou pela **planilha de
  contatos** (código oficial + e-mail). Nunca deduzido.
- **Preparar acessos:** cria um acesso (pendente) para cada cadastro da
  revisão atual que ainda não tem, já associado a ele. A associação é
  sempre pelo próprio cadastro, nunca por semelhança de nome.
- **Planilha de contatos:** o plano é calculado linha a linha (novo,
  atualizar, sem alteração, sem e-mail, erro) e só é aplicado se não houver
  nenhum erro, numa transação só. Nada é apagado.
- **Ações em lote:** cada acesso selecionado é tratado na sua **própria**
  transação (quem chama confirma ou desfaz um por um), para que um e-mail
  recusado não desfaça os convites já enviados aos outros. O resultado de
  cada um volta para o relatório.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from . import access_validity as validity
from . import exhibitor_access as access
from . import space_overview as overview
from .access_errors import AccessError
from .editions import latest_revision
from .identity import clean_email
from .mailer import MailKind, OutgoingEmail, _SUBJECTS, compose_text
from .models import (
    AdminUser,
    Edition,
    Exhibitor,
    ExhibitorSpace,
    ExhibitorSpaceLink,
    SpaceStatus,
)
from .revision_data import is_editable
from .spreadsheet import ImportFileError, csv_report, fold, read_table

#: Mais convites por envio: cada um é um e-mail de verdade (SMTP), e o
#: provedor limita o volume diário.
MAX_SEND = 30

#: Cabeçalhos aceitos na planilha de contatos (comparados sem acento).
_CODE_HEADERS = ("codigo", "cod", "codigo oficial", "id expositor", "id", "id_expositor")
_EMAIL_HEADERS = ("email", "e-mail", "e mail", "email de contato", "contato")
TEMPLATE_HEADER = ["codigo", "expositor", "email"]


class Skipped(Exception):
    """O acesso não se aplica a esta ação (não é erro): fica de fora e o
    motivo vai para o relatório."""


# ============================================================== contato


def set_contact(
    session: Session, space: ExhibitorSpace, raw: str, admin: AdminUser
) -> bool:
    """Define (ou retira, com texto vazio) o e-mail de contato. Devolve
    `False` se nada mudou."""
    value = clean_email(raw) if (raw or "").strip() else None
    space = access._lock_space(session, space.id)
    access._require_open_edition(session, space)
    if space.contact_email == value:
        return False
    space.contact_email = value
    session.flush()
    return True


# ===================================================== preparar acessos


def _editable_revision(edition: Edition):
    revision = latest_revision(edition)
    if revision is None or not is_editable(revision):
        raise AccessError(
            409, "revision_not_editable",
            "A revisão atual não está em edição: os acessos novos não podem ser "
            "associados aos cadastros agora.",
        )
    return revision


def prepare_spaces(session: Session, edition: Edition, admin: AdminUser) -> int:
    """Cria e associa um acesso pendente para cada cadastro da revisão
    atual que ainda não tem. Devolve quantos foram criados."""
    revision = _editable_revision(edition)
    created = 0
    for exhibitor in overview.unlinked_exhibitors(session, revision):
        space = access.create_space(session, edition, exhibitor.name, admin)
        access.link_exhibitor(session, space, exhibitor, admin)
        created += 1
    return created


# =================================================== planilha de contatos


@dataclass(frozen=True)
class ContactRow:
    line: int
    code: str
    name: str
    email: str
    #: `novo` (cria o acesso), `atualizar`, `sem_alteracao`, `sem_email`
    #: ou `erro`.
    outcome: str
    message: str = ""
    exhibitor_id: int | None = None
    space_id: int | None = None


@dataclass(frozen=True)
class ContactPlan:
    rows: tuple[ContactRow, ...]

    def count(self, outcome: str) -> int:
        return sum(1 for r in self.rows if r.outcome == outcome)

    @property
    def errors(self) -> int:
        return self.count("erro")


def _column(headers: list[str], names: tuple[str, ...]) -> int | None:
    folded = [fold(h) for h in headers]
    for name in names:
        if fold(name) in folded:
            return folded.index(fold(name))
    return None


def _space_by_exhibitor(session: Session, revision_id: int) -> dict[int, ExhibitorSpace]:
    return {
        link.exhibitor_id: space
        for link, space in session.execute(
            select(ExhibitorSpaceLink, ExhibitorSpace)
            .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorSpaceLink.space_id)
            .where(ExhibitorSpaceLink.revision_id == revision_id)
        ).all()
    }


def plan_contacts(
    session: Session, edition: Edition, filename: str, data: bytes
) -> ContactPlan:
    """Lê a planilha (CSV ou XLSX) e diz o que cada linha faria. Não grava
    nada."""
    _fmt, headers, rows = read_table(filename, data)
    code_col = _column(headers, _CODE_HEADERS)
    email_col = _column(headers, _EMAIL_HEADERS)
    if code_col is None or email_col is None:
        raise ImportFileError(
            "A planilha precisa das colunas \"codigo\" e \"email\". Baixe o modelo "
            "para ver o formato."
        )
    name_col = _column(headers, ("expositor", "nome", "empresa"))
    revision = latest_revision(edition)
    if revision is None:
        raise ImportFileError("A edição ainda não tem revisão com expositores.")
    exhibitors = {
        e.external_code.strip().casefold(): e
        for e in revision.exhibitors if e.external_code
    }
    spaces = _space_by_exhibitor(session, revision.id)
    editable = is_editable(revision)
    seen: set[str] = set()
    out: list[ContactRow] = []
    for index, row in enumerate(rows, start=2):
        code = row[code_col].strip()
        email = row[email_col].strip()
        name = row[name_col].strip() if name_col is not None else ""
        if not code and not email:
            continue

        def result(outcome: str, message: str = "", exhibitor=None, space=None):
            out.append(ContactRow(
                index, code, exhibitor.name if exhibitor else name, email, outcome,
                message, exhibitor.id if exhibitor else None,
                space.id if space else None,
            ))

        if not code:
            result("erro", "Linha sem código do expositor.")
            continue
        key = code.casefold()
        if key in seen:
            result("erro", "Código repetido na planilha.")
            continue
        seen.add(key)
        exhibitor = exhibitors.get(key)
        if exhibitor is None:
            result("erro", "Código não cadastrado na revisão atual.")
            continue
        space = spaces.get(exhibitor.id)
        if not email:
            result("sem_email", "Sem e-mail: nada muda.", exhibitor, space)
            continue
        try:
            email = clean_email(email)
        except AccessError:
            result("erro", "E-mail inválido.", exhibitor, space)
            continue
        if space is None:
            if not editable:
                result("erro", "Sem acesso criado e a revisão atual não está em edição.",
                       exhibitor)
            else:
                result("novo", "Cria o acesso (pendente) e grava o contato.", exhibitor)
        elif space.contact_email == email:
            result("sem_alteracao", "", exhibitor, space)
        else:
            message = (f"Troca {space.contact_email}." if space.contact_email
                       else "Grava o contato.")
            result("atualizar", message, exhibitor, space)
    if not out:
        raise ImportFileError("A planilha não tem nenhuma linha com código.")
    return ContactPlan(tuple(out))


def apply_contacts(
    session: Session, edition: Edition, plan: ContactPlan, admin: AdminUser
) -> int:
    """Aplica um plano **sem erros** (quem chama confirma tudo de uma vez ou
    desfaz tudo). Devolve quantos contatos foram gravados."""
    if plan.errors:
        raise AccessError(422, "plan_has_errors", "Corrija os erros da planilha antes.")
    written = 0
    for row in plan.rows:
        if row.outcome == "novo":
            exhibitor = session.get(Exhibitor, row.exhibitor_id)
            space = access.create_space(session, edition, exhibitor.name, admin)
            access.link_exhibitor(session, space, exhibitor, admin)
        elif row.outcome == "atualizar":
            space = session.get(ExhibitorSpace, row.space_id)
        else:
            continue
        set_contact(session, space, row.email, admin)
        written += 1
    return written


def contacts_template(session: Session, edition: Edition) -> str:
    """O modelo da planilha de contatos, já com os expositores da revisão
    atual (código, nome e o contato que já existir). CSV com `;`, com BOM
    para o Excel abrir com acentos."""
    revision = latest_revision(edition)
    rows: list[list[object]] = []
    if revision is not None:
        spaces = _space_by_exhibitor(session, revision.id)
        for e in sorted(revision.exhibitors, key=lambda e: (e.name.casefold(), e.id)):
            space = spaces.get(e.id)
            rows.append([e.external_code or "", e.name,
                         (space.contact_email if space else None) or ""])
    return "﻿" + csv_report(TEMPLATE_HEADER, rows)


# ========================================================== ações em lote


def send_invite(
    session: Session,
    mailer,
    space: ExhibitorSpace,
    admin: AdminUser,
    *,
    reissue: bool = False,
    ends_at: datetime | None = None,
) -> str:
    """Libera o acesso e envia o convite de acesso principal para o
    e-mail de contato. Um acesso pendente é habilitado (com a validade
    padrão, se a edição tiver datas); [ends_at] define outra validade.

    Fica de fora ([Skipped]): sem contato, suspenso, já com acesso
    principal, ou com convite pendente válido sem [reissue]."""
    if not space.contact_email:
        raise Skipped("Sem e-mail de contato.")
    if space.status == SpaceStatus.SUSPENSO:
        raise Skipped("Acesso suspenso: reabilite antes.")
    if access.active_owner(session, space) is not None:
        raise Skipped("Já tem acesso principal ativo.")
    pending = overview.pending_owner_invitation(session, space)
    if pending is not None and not pending.expired and not reissue:
        raise Skipped("Já tem convite pendente (marque \"reenviar\" para reemitir).")
    access.enable_space(session, space, admin)
    if ends_at is not None:
        access.set_access_end(session, space, ends_at, admin)
    access.invite_owner(session, mailer, space, space.contact_email, admin)
    return ("Convite reenviado para " if pending else "Convite enviado para ") + space.contact_email


def set_validity(
    session: Session, space: ExhibitorSpace, ends_at: datetime, admin: AdminUser
) -> str:
    if not access.set_access_end(session, space, ends_at, admin):
        raise Skipped("A validade já era essa.")
    return f"Válido até {validity.format_end(ends_at)}."


# ============================================================ prévia


def invitation_preview(edition: Edition, invite_base_url: str, name: str, email: str) -> tuple[str, str]:
    """(assunto, texto) do e-mail de convite, com um código de exemplo no
    lugar do código de verdade (que só existe no envio)."""
    message = OutgoingEmail(
        MailKind.INVITATION, email or "contato@empresa.com.br", "CODIGO-DE-EXEMPLO",
        {"exhibitor": name, "role": "responsavel", "edition": edition.name},
    )
    return _SUBJECTS[MailKind.INVITATION], compose_text(message, invite_base_url)



# ================================================= criar e excluir


def create_with_access(
    session: Session,
    edition: Edition,
    admin: AdminUser,
    *,
    name: str,
    code: str = "",
    category: str = "",
    email: str = "",
) -> ExhibitorSpace:
    """Expositor novo, de uma vez: o cadastro na revisão em preparação, o
    acesso (pendente) associado a ele e, se informado, o e-mail de
    contato. Tudo na mesma transação de quem chama."""
    from .exhibitors import ExhibitorInput, add_exhibitor
    from .revision_data import RevisionDataError

    revision = _editable_revision(edition)
    try:
        exhibitor = add_exhibitor(session, revision, ExhibitorInput(
            name=name, category=category or None, external_code=code or None))
    except RevisionDataError as error:
        raise AccessError(422, "invalid_exhibitor", str(error)) from None
    space = access.create_space(session, edition, exhibitor.name, admin)
    access.link_exhibitor(session, space, exhibitor, admin)
    if email.strip():
        set_contact(session, space, email, admin)
    return space


def deletable(session: Session, space: ExhibitorSpace) -> bool:
    """Só se exclui um acesso que nunca foi usado: pendente, sem convite,
    sem ninguém vinculado, sem publicação e sem métrica. Os demais se
    suspendem (o histórico fica)."""
    from .models import ExhibitorInvitation, ExhibitorMembership, MetricEvent, Publication

    if space.status != SpaceStatus.PENDENTE:
        return False
    for model in (ExhibitorInvitation, ExhibitorMembership, Publication, MetricEvent):
        if session.scalar(select(model.id).where(model.space_id == space.id).limit(1)):
            return False
    return True


def delete_space(session: Session, space: ExhibitorSpace, admin: AdminUser) -> str:
    """Exclui o acesso nunca usado (o cadastro do expositor continua na
    revisão; "Criar os acessos" o recria). Devolve o nome."""
    from sqlalchemy import delete

    from .models import ExhibitorSpaceEvent

    space = access._lock_space(session, space.id)
    access._require_open_edition(session, space)
    if not deletable(session, space):
        raise AccessError(
            409, "space_in_use",
            "Este acesso já foi usado (convite, equipe, publicação ou métrica): "
            "suspenda em vez de excluir.",
        )
    name = space.display_name
    session.execute(delete(ExhibitorSpaceEvent).where(ExhibitorSpaceEvent.space_id == space.id))
    session.execute(delete(ExhibitorSpaceLink).where(ExhibitorSpaceLink.space_id == space.id))
    session.delete(space)
    session.flush()
    return name
