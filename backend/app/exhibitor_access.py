"""Espaços dos expositores, vínculos, permissões e convites (F6.1).

**Identidade estável.** Um `ExhibitorSpace` por expositor em cada edição.
O cadastro `Exhibitor` pertence a uma revisão e muda de id quando ela é
copiada; a autorização nunca usa `Exhibitor.id`, só o espaço. A
associação espaço ↔ `Exhibitor` de uma revisão é explícita (feita pelo
administrador), nunca inferida por nome ou código, e é copiada junto com a
revisão para o expositor copiado correspondente, só dentro da mesma edição.

**Papéis.**

- `responsavel`: o acesso administrativo principal da empresa, no Portal do
  Expositor. Um só ativo por espaço. Recebe todas as permissões pelo papel.
  O administrador do ExpoGo habilita o espaço e convida esse acesso; a
  empresa decide quem o usa.
- `funcionario`: a conta **pessoal** de um funcionário autorizado pelo
  responsável. Não acessa o portal; publica pelo app quando tem a
  permissão `publicacoes.publicar`.

**Convites e decisões sobre o vínculo.** Toda decisão de gestão sobre um
vínculo (alterar permissões, suspender, reativar, revogar, revogar o
acesso principal) fecha, na mesma transação e com a linha do vínculo
travada, os convites pendentes daquele e-mail naquele espaço. A decisão
mais recente prevalece sobre qualquer convite anterior. O aceite trava a
mesma linha antes de consumir o convite, e a emissão de um convite trava
o vínculo do destinatário (se existir) antes de criá-lo. Ordem das
travas, em todos os caminhos: **vínculo → convite** (sem ciclos). Assim,
um convite antigo nunca devolve uma permissão retirada nem um acesso
suspenso ou revogado: ou o aceite vem antes (e a decisão, depois,
prevalece), ou vem depois e encontra o convite fechado. Uma nova concessão
exige um convite emitido depois da decisão. Como defesa adicional (não
como mecanismo principal), um convite emitido antes da última decisão de
gestão registrada no histórico é recusado. O histórico fica em
`exhibitor_membership_events`; as datas do vínculo não são apagadas.

Fora do alcance desta regra, de propósito: suspender o **espaço** (ação do
administrador) não fecha convites; enquanto o espaço estiver suspenso
nenhum convite é aceito, e ao ser reabilitado os convites ainda válidos
voltam a valer, porque nenhuma decisão sobre o vínculo os contradiz.

**Ações do administrador (F6.2 / E1).** Toda ação sobre um espaço trava
a linha do espaço **antes** de qualquer outra (`_lock_space`), recusa
edições arquivadas (só leitura) e registra o evento em
`exhibitor_space_events` na mesma transação, sempre com o administrador.
Ordem global das travas: **espaço → vínculo → convites → histórico**, e,
quando há sessões, **conta → sessões** depois. Associar e desassociar
cadastros exige revisão editável (`revision_data.is_editable`). Há no
máximo **um** convite de acesso principal pendente por espaço: emitir
outro revoga o anterior (de qualquer e-mail).

**Regras.** Ninguém altera o próprio vínculo nem concede o que não tem; o
funcionário só pode receber as permissões de [STAFF_GRANTABLE]; o espaço só
é habilitado ou suspenso pelo administrador (não há rota para isso).
"""

from __future__ import annotations

import enum
import secrets
from collections.abc import Iterable
from datetime import timedelta

from sqlalchemy import case, func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .access_errors import AccessError
from .identity import as_utc, clean_email, new_secret, require_mailer, secret_hash
from .mailer import Mailer, MailKind, OutgoingEmail
from .models import (
    AdminUser,
    AppUser,
    Edition,
    EditionRevision,
    EditionStatus,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    ExhibitorSpaceLink,
    InvitationPermission,
    MembershipEvent,
    MembershipEventKind,
    MembershipPermission,
    MembershipRole,
    MembershipStatus,
    SpaceEventKind,
    SpaceStatus,
    utcnow,
)

INVITATION_TTL = timedelta(days=7)


class Permission(enum.StrEnum):
    EQUIPE_GERIR = "equipe.gerir"
    PUBLICACOES_PUBLICAR = "publicacoes.publicar"
    PUBLICACOES_GERIR = "publicacoes.gerir"
    ESTATISTICAS_VER = "estatisticas.ver"


#: Permissões que vêm do papel. O funcionário só tem as concedidas.
ROLE_PERMISSIONS: dict[MembershipRole, frozenset[str]] = {
    MembershipRole.RESPONSAVEL: frozenset(p.value for p in Permission),
    MembershipRole.FUNCIONARIO: frozenset(),
}

#: O que o responsável pode conceder a um funcionário nesta fase.
#: Gerir a equipe, gerir publicações e ver estatísticas são do portal, que
#: o funcionário não acessa.
STAFF_GRANTABLE: frozenset[str] = frozenset({Permission.PUBLICACOES_PUBLICAR.value})


def effective_permissions(membership: ExhibitorMembership) -> frozenset[str]:
    """Permissões em vigor do vínculo (sem olhar o estado dele nem o do
    espaço: isso é com `app/authz.py`)."""
    if membership.role == MembershipRole.RESPONSAVEL:
        return ROLE_PERMISSIONS[MembershipRole.RESPONSAVEL]
    granted = {row.permission for row in membership.permission_rows}
    return frozenset(granted & STAFF_GRANTABLE)


def parse_permissions(values: Iterable[str]) -> frozenset[str]:
    known = {p.value for p in Permission}
    result = set()
    for value in values:
        if value not in known:
            raise AccessError(
                422, "unknown_permission", f"Permissão desconhecida: {value}."
            )
        result.add(value)
    return frozenset(result)


def _not_found() -> AccessError:
    return AccessError(404, "not_found", "Registro não encontrado.")


def _invalid_invitation() -> AccessError:
    return AccessError(400, "invalid_invitation", "Convite inválido ou expirado.")


def _lock_membership(session: Session, *conditions) -> ExhibitorMembership | None:
    """O vínculo, com a linha travada e os valores relidos do banco.

    `FOR NO KEY UPDATE` (PostgreSQL), como a trava da conta: serializa as
    decisões e os aceites sobre o vínculo sem conflitar com o `FOR KEY
    SHARE` das chaves estrangeiras que apontam para ele (eventos e
    permissões)."""
    return session.scalar(
        select(ExhibitorMembership)
        .where(*conditions)
        .with_for_update(key_share=True)
        .execution_options(populate_existing=True)
    )


def _close_pending_invitations(session: Session, space_id: int, email: str) -> int:
    """Revoga os convites pendentes de [email] no espaço. Chamado com o
    vínculo já travado, na mesma transação da suspensão ou revogação."""
    result = session.execute(
        update(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.space_id == space_id,
            ExhibitorInvitation.email == email,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
        )
        .values(revoked_at=utcnow())
        .execution_options(synchronize_session=False)
    )
    return result.rowcount


#: Decisões de gestão: um convite emitido antes da última delas não vale.
_MANAGEMENT_EVENTS = (
    MembershipEventKind.PERMISSOES,
    MembershipEventKind.SUSPENSO,
    MembershipEventKind.REATIVADO,
    MembershipEventKind.REVOGADO,
)


def _last_decision_at(session: Session, membership: ExhibitorMembership):
    return session.scalar(
        select(func.max(MembershipEvent.created_at)).where(
            MembershipEvent.membership_id == membership.id,
            MembershipEvent.kind.in_(_MANAGEMENT_EVENTS),
        )
    )


def _record(
    session: Session,
    membership: ExhibitorMembership,
    kind: MembershipEventKind,
    *,
    actor_user_id: int | None = None,
    actor_admin_id: int | None = None,
    invitation_id: int | None = None,
) -> None:
    session.add(
        MembershipEvent(
            membership_id=membership.id,
            kind=kind,
            permissions=",".join(sorted(effective_permissions(membership))),
            actor_user_id=actor_user_id,
            actor_admin_id=actor_admin_id,
            invitation_id=invitation_id,
        )
    )


# ============================================================ administrador


def _lock_space(session: Session, space_id: int) -> ExhibitorSpace:
    """O espaço, com a linha travada e os valores relidos do banco.

    Primeira trava de toda ação administrativa sobre o espaço (`FOR NO KEY
    UPDATE`, como a conta e o vínculo): duas ações simultâneas, de dois
    administradores, ficam em série.
    """
    space = session.scalar(
        select(ExhibitorSpace)
        .where(ExhibitorSpace.id == space_id)
        .with_for_update(key_share=True)
        .execution_options(populate_existing=True)
    )
    if space is None:
        raise _not_found()
    return space


def _require_open_edition(session: Session, space: ExhibitorSpace) -> None:
    """Edição arquivada: só leitura, para o administrador e para o
    expositor (decisão D5 e revisão da E1).

    Lê o estado com `FOR SHARE` na linha da edição: um arquivamento
    simultâneo (que grava a edição) espera esta transação terminar, ou
    esta espera o arquivamento e então vê a edição arquivada. Nunca há
    alteração depois de a edição ficar arquivada. A edição é travada
    depois do espaço (ações do administrador) e antes de vínculos e
    convites (ações do expositor); o arquivamento só trava a edição.
    """
    _lock_open_edition(session, space.edition_id)


def _lock_open_edition(session: Session, edition_id: int) -> None:
    """Trava a edição com `FOR SHARE` e recusa a edição arquivada (ver
    [_require_open_edition])."""
    status = session.scalar(
        select(Edition.status)
        .where(Edition.id == edition_id)
        .with_for_update(read=True)
    )
    if status is None or status == EditionStatus.ARQUIVADA:
        raise AccessError(
            409, "edition_archived",
            "A edição está arquivada: os expositores dela são só para consulta.",
        )


def _revoke_portal_without_active_space(session: Session, user_id: int) -> None:
    """Encerra as sessões de portal da conta se ela não for mais o acesso
    principal de nenhum espaço **ativo** (a mesma regra do login no portal,
    D6). As sessões pessoais do app não são tocadas.

    A conta é travada **antes** da conferência, sempre (e não só quando a
    decisão é encerrar). Duas suspensões ou revogações simultâneas dos
    últimos espaços ativos da mesma conta ficam em série aqui: a segunda
    só confere depois de a primeira confirmar e, em `READ COMMITTED` (o
    isolamento do backend), a consulta feita depois da espera já vê o
    espaço que a primeira suspendeu. Sem isso, cada uma via o outro espaço
    ainda ativo e nenhuma encerrava o portal. O login no portal confere
    sob a mesma trava (`open_portal_session`). Depois da conta nenhum
    espaço é travado: a conferência só lê. Ordem: espaço → edição → … →
    conta → sessões.
    """
    from .identity import lock_account, revoke_all_sessions
    from .models import SessionPurpose

    lock_account(session, user_id)
    still_owner = session.scalar(
        select(ExhibitorMembership.id)
        .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorMembership.space_id)
        .where(
            ExhibitorMembership.user_id == user_id,
            ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
            ExhibitorMembership.status == MembershipStatus.ATIVO,
            ExhibitorSpace.status == SpaceStatus.ATIVO,
        )
        .limit(1)
    )
    if still_owner is None:
        revoke_all_sessions(
            session, user_id, "sem_espaco_ativo", SessionPurpose.PORTAL
        )


def _require_editable_revision(revision: EditionRevision) -> None:
    from .revision_data import is_editable

    if not is_editable(revision):
        raise AccessError(
            409, "revision_not_editable",
            "Esta revisão não pode ser alterada: só revisões em rascunho, de "
            "edições em rascunho ou em teste, são editáveis.",
        )


def _space_event(
    session: Session,
    space: ExhibitorSpace,
    kind: SpaceEventKind,
    admin: AdminUser,
    *,
    revision_id: int | None = None,
    exhibitor: Exhibitor | None = None,
    invitation_id: int | None = None,
    membership_id: int | None = None,
    email: str | None = None,
    delivery: str | None = None,
) -> None:
    """Registra a ação no histórico do espaço (mesma transação). Nunca
    recebe tokens nem segredos."""
    session.add(
        ExhibitorSpaceEvent(
            space_id=space.id,
            kind=kind,
            admin_id=admin.id,
            revision_id=revision_id,
            exhibitor_id=exhibitor.id if exhibitor else None,
            exhibitor_name=exhibitor.name if exhibitor else None,
            exhibitor_code=exhibitor.external_code if exhibitor else None,
            invitation_id=invitation_id,
            membership_id=membership_id,
            email=email,
            delivery=delivery,
        )
    )
    session.flush()


def create_space(
    session: Session, edition: Edition, display_name: str, admin: AdminUser
) -> ExhibitorSpace:
    """Espaço novo, pendente: só opera depois de habilitado.

    Trava a edição (`FOR SHARE`) antes de criar, com o estado relido do
    banco: um arquivamento simultâneo espera esta criação terminar, ou esta
    espera o arquivamento e então a recusa. Só a chave estrangeira do
    espaço não bastaria: ela leva `FOR KEY SHARE`, que não conflita com a
    gravação do estado da edição. Ainda não há espaço para travar; a ordem
    global (espaço → edição → cadastro) continua valendo para quem associa
    um cadastro ao espaço novo na mesma transação, porque ninguém mais vê
    esse espaço antes do commit.
    """
    _lock_open_edition(session, edition.id)
    name = " ".join((display_name or "").split())
    if not name or len(name) > 150:
        raise AccessError(422, "invalid_name", "Informe o nome do expositor.")
    space = ExhibitorSpace(
        public_id=secrets.token_hex(16),
        edition_id=edition.id,
        display_name=name,
        status=SpaceStatus.PENDENTE,
        created_by_admin_id=admin.id,
    )
    session.add(space)
    session.flush()
    _space_event(session, space, SpaceEventKind.CRIADO, admin)
    return space


def enable_space(session: Session, space: ExhibitorSpace, admin: AdminUser) -> bool:
    """Habilita (pendente) ou reabilita (suspenso). Já ativo: nada muda e
    nada é registrado (devolve `False`)."""
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    if space.status == SpaceStatus.ATIVO:
        return False
    kind = (
        SpaceEventKind.REABILITADO
        if space.status == SpaceStatus.SUSPENSO
        else SpaceEventKind.HABILITADO
    )
    space.status = SpaceStatus.ATIVO
    space.enabled_by_admin_id = admin.id
    space.enabled_at = utcnow()
    space.suspended_at = None
    session.flush()
    _space_event(session, space, kind, admin)
    return True


def suspend_space(session: Session, space: ExhibitorSpace, admin: AdminUser) -> bool:
    """Bloqueia todas as operações protegidas do espaço; os vínculos ficam
    como estão e voltam a valer se o espaço for habilitado de novo. Já
    suspenso: nada muda e nada é registrado (devolve `False`)."""
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    if space.status == SpaceStatus.SUSPENSO:
        return False
    space.status = SpaceStatus.SUSPENSO
    space.suspended_at = utcnow()
    session.flush()
    _space_event(session, space, SpaceEventKind.SUSPENSO, admin)
    # O acesso principal deste espaço perde o portal se não tiver outro
    # espaço ativo (ordem: espaço → edição → conta → sessões).
    owner = active_owner(session, space)
    if owner is not None:
        _revoke_portal_without_active_space(session, owner.user_id)
    return True


def link_exhibitor(
    session: Session,
    space: ExhibitorSpace,
    exhibitor: Exhibitor,
    admin: AdminUser,
) -> ExhibitorSpaceLink:
    """Associa o espaço ao cadastro do expositor numa revisão editável da
    mesma edição. Uma associação por espaço em cada revisão, e um espaço por
    cadastro. Nunca por semelhança de nome: o cadastro é sempre indicado."""
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    # Trava o cadastro (espaço → cadastro): duas associações do mesmo
    # cadastro, ou a associação e a remoção dele, ficam em série.
    exhibitor = session.scalar(
        select(Exhibitor)
        .where(Exhibitor.id == exhibitor.id)
        .with_for_update(key_share=True)
        .execution_options(populate_existing=True)
    )
    if exhibitor is None:
        raise AccessError(
            409, "exhibitor_missing", "O cadastro do expositor não existe mais."
        )
    revision = session.get(EditionRevision, exhibitor.revision_id)
    if revision is None or revision.edition_id != space.edition_id:
        raise AccessError(
            422, "edition_mismatch",
            "O expositor pertence a outra edição.",
        )
    _require_editable_revision(revision)
    if session.scalar(
        select(ExhibitorSpaceLink.id).where(
            ExhibitorSpaceLink.exhibitor_id == exhibitor.id
        )
    ):
        raise AccessError(
            409, "exhibitor_already_linked",
            "Este cadastro já está associado a um espaço.",
        )
    if session.scalar(
        select(ExhibitorSpaceLink.id).where(
            ExhibitorSpaceLink.space_id == space.id,
            ExhibitorSpaceLink.revision_id == revision.id,
        )
    ):
        raise AccessError(
            409, "space_already_linked",
            "O espaço já tem um cadastro associado nesta revisão.",
        )
    link = ExhibitorSpaceLink(
        space_id=space.id,
        revision_id=revision.id,
        exhibitor_id=exhibitor.id,
        created_by_admin_id=admin.id,
    )
    try:
        with session.begin_nested():
            session.add(link)
            session.flush()
    except IntegrityError as error:
        # Última defesa (restrições do banco): conflito concorrente que as
        # travas não cobrem. A transação externa é desfeita pelo chamador.
        raise _link_conflict(error) from None
    _space_event(
        session, space, SpaceEventKind.ASSOCIADO, admin,
        revision_id=revision.id, exhibitor=exhibitor,
    )
    return link


def _link_conflict(error: IntegrityError) -> AccessError:
    text_ = str(error.orig)
    if "uq_space_link_revision" in text_:
        return AccessError(
            409, "space_already_linked",
            "O espaço já tem um cadastro associado nesta revisão.",
        )
    if "uq_space_link_exhibitor" in text_:
        return AccessError(
            409, "exhibitor_already_linked",
            "Este cadastro já está associado a um espaço.",
        )
    return AccessError(
        409, "concurrent_change",
        "Outra operação alterou este cadastro ao mesmo tempo. Tente novamente.",
    )


def unlink_exhibitor(
    session: Session,
    space: ExhibitorSpace,
    revision: EditionRevision,
    admin: AdminUser,
) -> Exhibitor:
    """Desfaz a associação do espaço naquela revisão (para corrigir um
    cadastro associado por engano). Exige revisão editável.

    Não remove o espaço, os vínculos, os convites nem o cadastro. Recusa
    uma associação que já foi copiada para outra revisão (a cópia aponta
    para ela). Devolve o cadastro que estava associado.
    """
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    if revision.edition_id != space.edition_id:
        raise _not_found()
    _require_editable_revision(revision)
    # `FOR UPDATE` (e não `NO KEY UPDATE`): a linha vai ser apagada, e uma
    # cópia simultânea que passe a apontar para ela (`copied_from_id`)
    # espera esta transação em vez de passar pela verificação abaixo.
    link = session.scalar(
        select(ExhibitorSpaceLink)
        .where(
            ExhibitorSpaceLink.space_id == space.id,
            ExhibitorSpaceLink.revision_id == revision.id,
        )
        .with_for_update()
    )
    if link is None:
        raise AccessError(
            404, "not_linked", "O espaço não tem cadastro associado nesta revisão."
        )
    if session.scalar(
        select(ExhibitorSpaceLink.id).where(
            ExhibitorSpaceLink.copied_from_id == link.id
        )
    ):
        raise AccessError(
            409, "link_copied",
            "Esta associação já foi copiada para outra revisão e não pode ser "
            "desfeita aqui.",
        )
    exhibitor = session.get(Exhibitor, link.exhibitor_id)
    try:
        with session.begin_nested():
            session.delete(link)
            session.flush()
    except IntegrityError:
        raise AccessError(
            409, "link_copied",
            "Esta associação já foi copiada para outra revisão e não pode ser "
            "desfeita aqui.",
        ) from None
    _space_event(
        session, space, SpaceEventKind.DESASSOCIADO, admin,
        revision_id=revision.id, exhibitor=exhibitor,
    )
    return exhibitor


def copy_space_links(
    session: Session,
    source: EditionRevision,
    target: EditionRevision,
    exhibitor_ids: dict[int, int],
) -> int:
    """Copia as associações de [source] para [target] pela correspondência
    **explícita** da cópia ([exhibitor_ids]: expositor de origem → cópia),
    na mesma transação. Nada é procurado por nome ou código.

    Só dentro da mesma edição: o espaço é de uma edição, e não há
    identidade entre edições diferentes. Uma associação sem cópia
    correspondente interrompe a cópia inteira (o chamador desfaz tudo).
    """
    if source.edition_id != target.edition_id:
        return 0
    links = session.scalars(
        select(ExhibitorSpaceLink)
        .where(ExhibitorSpaceLink.revision_id == source.id)
        .order_by(ExhibitorSpaceLink.id)
    ).all()
    for link in links:
        copied = exhibitor_ids.get(link.exhibitor_id)
        if copied is None:
            raise RuntimeError(
                f"associação {link.id}: expositor {link.exhibitor_id} sem cópia"
            )
        session.add(
            ExhibitorSpaceLink(
                space_id=link.space_id,
                revision_id=target.id,
                exhibitor_id=copied,
                copied_from_id=link.id,
            )
        )
    session.flush()
    return len(links)


def linked_exhibitor(
    session: Session, space: ExhibitorSpace, revision: EditionRevision
) -> Exhibitor | None:
    """O cadastro do espaço naquela revisão, se houver associação."""
    return session.scalar(
        select(Exhibitor)
        .join(ExhibitorSpaceLink, ExhibitorSpaceLink.exhibitor_id == Exhibitor.id)
        .where(
            ExhibitorSpaceLink.space_id == space.id,
            ExhibitorSpaceLink.revision_id == revision.id,
        )
    )


def active_owner(session: Session, space: ExhibitorSpace) -> ExhibitorMembership | None:
    return session.scalar(
        select(ExhibitorMembership).where(
            ExhibitorMembership.space_id == space.id,
            ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
            ExhibitorMembership.status == MembershipStatus.ATIVO,
        )
    )


def _close_pending_owner_invitations(session: Session, space_id: int) -> int:
    """Revoga os convites de acesso principal pendentes do espaço, de
    qualquer e-mail (decisão D3: no máximo um pendente por espaço)."""
    result = session.execute(
        update(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.space_id == space_id,
            ExhibitorInvitation.role == MembershipRole.RESPONSAVEL,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
        )
        .values(revoked_at=utcnow())
        .execution_options(synchronize_session=False)
    )
    return result.rowcount


def last_owner_invitation_id(session: Session, space_id: int) -> int:
    """Id do convite de acesso principal mais recente do espaço, em
    qualquer situação (0 se nunca houve). Os ids só crescem e só uma
    emissão nova muda este valor: é a "versão" dos convites do espaço."""
    return session.scalar(
        select(func.max(ExhibitorInvitation.id)).where(
            ExhibitorInvitation.space_id == space_id,
            ExhibitorInvitation.role == MembershipRole.RESPONSAVEL,
        )
    ) or 0


def invite_owner(
    session: Session,
    mailer: Mailer,
    space: ExhibitorSpace,
    email: str,
    admin: AdminUser,
    *,
    expected_last: int | None = None,
) -> ExhibitorInvitation:
    """Convite do acesso administrativo principal da empresa, para o
    e-mail indicado por ela. Só o administrador do ExpoGo emite.

    No máximo um convite de acesso principal pendente por espaço: emitir
    revoga o anterior (reemissão), de qualquer e-mail. Ordem das travas:
    espaço → vínculo do destinatário → convites. A verificação de acesso
    principal ativo é feita **depois** das travas e do fechamento dos
    pendentes, com o estado confirmado: um aceite concorrente ou termina
    antes (e esta emissão é recusada) ou encontra o convite já revogado.

    [expected_last] (painel, F6.2/E4.3): a versão dos convites
    ([last_owner_invitation_id]) que o formulário mostrava. Conferida com o
    espaço **já travado**: duas requisições com o mesmo formulário (envio
    duplo, atualização da página, dois administradores) ficam em série
    na trava, e a segunda encontra a versão mudada pela primeira e é
    recusada (409 `stale_form`), sem revogar o convite que a primeira
    gerou. A linha de comando não usa (`None`).
    """
    email = clean_email(email)
    require_mailer(mailer)
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    if space.status == SpaceStatus.SUSPENSO:
        raise AccessError(409, "space_suspended", "O expositor está suspenso.")
    if (
        expected_last is not None
        and last_owner_invitation_id(session, space.id) != expected_last
    ):
        raise AccessError(
            409, "stale_form",
            "Este formulário já foi usado ou os convites deste expositor "
            "mudaram. Nenhum convite foi gerado; confira a situação abaixo.",
        )
    recipient = session.scalar(select(AppUser.id).where(AppUser.email == email))
    if recipient is not None:
        _lock_membership(
            session,
            ExhibitorMembership.user_id == recipient,
            ExhibitorMembership.space_id == space.id,
        )
    reissued = _close_pending_owner_invitations(session, space.id) > 0
    if active_owner(session, space) is not None:
        raise AccessError(
            409, "owner_exists",
            "O expositor já tem um acesso principal ativo. Revogue-o antes.",
        )
    invitation = _create_invitation(
        session, mailer, space, email, MembershipRole.RESPONSAVEL, frozenset(),
        issued_by_admin=admin,
    )
    _space_event(
        session, space,
        SpaceEventKind.CONVITE_REEMITIDO if reissued else SpaceEventKind.CONVITE_EMITIDO,
        admin, invitation_id=invitation.id, email=email,
        delivery=str(getattr(mailer, "channel", "email")),
    )
    return invitation


def revoke_owner_invitation(
    session: Session, space: ExhibitorSpace, invitation_id: int, admin: AdminUser
) -> bool:
    """O administrador revoga o convite de acesso principal pendente.

    - de outro espaço, de funcionário ou inexistente: 404;
    - já aceito: 409 `invitation_closed` (para tirar o acesso, revogue o
      acesso principal);
    - já revogado: nada muda e nada é registrado (devolve `False`);
    - pendente (mesmo expirado): revogado e registrado (devolve `True`).

    O consumo é condicional: um aceite simultâneo ou vence (e aqui é 409)
    ou encontra o convite revogado.
    """
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    invitation = session.get(ExhibitorInvitation, invitation_id)
    if (
        invitation is None
        or invitation.space_id != space.id
        or invitation.role != MembershipRole.RESPONSAVEL
    ):
        raise _not_found()
    result = session.execute(
        update(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.id == invitation.id,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
        )
        .values(revoked_at=utcnow())
        .execution_options(synchronize_session=False)
    )
    session.refresh(invitation)
    if result.rowcount != 1:
        if invitation.accepted_at is not None:
            raise AccessError(
                409, "invitation_closed",
                "O convite já foi aceito. Para retirar o acesso, revogue o "
                "acesso principal.",
            )
        return False
    _space_event(
        session, space, SpaceEventKind.CONVITE_REVOGADO, admin,
        invitation_id=invitation.id, email=invitation.email,
    )
    return True


def owner_grant(membership: ExhibitorMembership) -> str:
    """Identifica **uma concessão** de acesso principal: o vínculo e o
    convite cujo aceite a concedeu (`"<vínculo>:<convite>"`).

    O papel de acesso principal só é concedido pelo aceite de um convite
    (`accept_invitation`, que grava `invitation_id`), e cada convite é de
    uso único. Assim, duas concessões sucessivas têm convites diferentes,
    mesmo quando a mesma conta reaproveita a mesma linha de vínculo; só o
    id do vínculo, ou só a conta, não as distinguiria."""
    return grant_of(membership.id, membership.invitation_id)


def grant_of(membership_id: int, invitation_id: int | None) -> str:
    """[owner_grant] a partir dos ids (para quem os leu numa consulta)."""
    return f"{membership_id}:{invitation_id or 0}"


def revoke_owner(
    session: Session,
    space: ExhibitorSpace,
    admin: AdminUser,
    *,
    expected_grant: str | None = None,
) -> ExhibitorMembership | None:
    """Revoga o acesso principal ativo (para entregá-lo a outro e-mail).

    Ordem: espaço → vínculo → convites → histórico → conta → sessões.
    Encerra também as sessões de portal da conta, se ela não for
    responsável por nenhum outro espaço **ativo** (regra D6).

    [expected_grant] (painel, F6.2/E4.3): a concessão ([owner_grant]) que
    o formulário mostrava. Conferida com o espaço e o vínculo **já
    travados** e antes de qualquer alteração: se o acesso principal ativo
    não for mais essa concessão (revogado, substituído por outra pessoa ou
    reconcedido à mesma conta), a operação é recusada (409 `stale_form`)
    sem revogar nada, sem histórico e sem tocar em sessões. A linha de
    comando não usa (`None`): revoga o acesso ativo no momento.
    """
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    owner = _lock_membership(
        session,
        ExhibitorMembership.space_id == space.id,
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
        ExhibitorMembership.status == MembershipStatus.ATIVO,
    )
    if expected_grant is not None and (
        owner is None or owner_grant(owner) != expected_grant
    ):
        raise AccessError(
            409, "stale_form",
            "Este formulário está desatualizado: o acesso principal mudou "
            "desde que a página foi aberta. Nada foi revogado; confira a "
            "situação abaixo.",
        )
    if owner is None:
        return None
    owner.status = MembershipStatus.REVOGADO
    owner.revoked_at = utcnow()
    _close_pending_invitations(session, space.id, owner.user.email)
    session.flush()
    _record(session, owner, MembershipEventKind.REVOGADO, actor_admin_id=admin.id)
    _space_event(
        session, space, SpaceEventKind.ACESSO_REVOGADO, admin,
        membership_id=owner.id, email=owner.user.email,
    )
    _revoke_portal_without_active_space(session, owner.user_id)
    return owner


# ============================================================== convites


def _create_invitation(
    session: Session,
    mailer: Mailer,
    space: ExhibitorSpace,
    email: str,
    role: MembershipRole,
    permissions: frozenset[str],
    *,
    issued_by_admin: AdminUser | None = None,
    issued_by_user: AppUser | None = None,
) -> ExhibitorInvitation:
    # Trava o vínculo do destinatário, se existir: a emissão (de funcionário
    # ou de acesso principal) fica em série com as decisões sobre ele
    # (vínculo → convite, a mesma ordem de todos os caminhos).
    recipient = session.scalar(select(AppUser.id).where(AppUser.email == email))
    if recipient is not None:
        _lock_membership(
            session,
            ExhibitorMembership.user_id == recipient,
            ExhibitorMembership.space_id == space.id,
        )
    now = utcnow()
    # Um convite pendente por destinatário no espaço: o novo substitui.
    session.execute(
        update(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.space_id == space.id,
            ExhibitorInvitation.email == email,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
        )
        .values(revoked_at=now)
        .execution_options(synchronize_session=False)
    )
    raw, digest = new_secret()
    invitation = ExhibitorInvitation(
        space_id=space.id,
        email=email,
        role=role,
        token_hash=digest,
        created_at=now,
        expires_at=now + INVITATION_TTL,
        issued_by_admin_id=issued_by_admin.id if issued_by_admin else None,
        issued_by_user_id=issued_by_user.id if issued_by_user else None,
    )
    invitation.permission_rows = [
        InvitationPermission(permission=p) for p in sorted(permissions)
    ]
    session.add(invitation)
    session.flush()
    mailer.send(
        OutgoingEmail(
            MailKind.INVITATION,
            email,
            raw,
            {"exhibitor": space.display_name, "role": role.value},
        )
    )
    return invitation


def invite_staff(
    session: Session,
    mailer: Mailer,
    actor: ExhibitorMembership,
    email: str,
    permissions: Iterable[str],
) -> ExhibitorInvitation:
    """O responsável autoriza o e-mail de um funcionário. O vínculo só
    existe quando a conta pessoal verificada desse e-mail aceitar."""
    _require_team_manager(session, actor)
    email = clean_email(email)
    granted = _grantable(actor, parse_permissions(permissions))
    if email == actor.user.email:
        raise AccessError(
            422, "self_invitation", "Não é possível convidar o próprio acesso."
        )
    require_mailer(mailer)
    return _create_invitation(
        session, mailer, actor.space, email, MembershipRole.FUNCIONARIO, granted,
        issued_by_user=actor.user,
    )


def accept_invitation(session: Session, user: AppUser, raw: str) -> ExhibitorMembership:
    """Aceita o convite com a conta logada.

    Só a conta **verificada** com o e-mail do convite aceita. O consumo é
    atômico: dois aceites simultâneos do mesmo convite, só um vence. Um
    vínculo anterior do mesmo usuário no espaço é reaproveitado (a linha é
    única por usuário e espaço), com o papel e as permissões do convite.
    """
    digest = secret_hash(raw or "")
    invitation = session.scalar(
        select(ExhibitorInvitation).where(ExhibitorInvitation.token_hash == digest)
    )
    now = utcnow()
    if (
        invitation is None
        or invitation.accepted_at is not None
        or invitation.revoked_at is not None
        or as_utc(invitation.expires_at) <= now
    ):
        raise AccessError(400, "invalid_invitation", "Convite inválido ou expirado.")
    if user.email_verified_at is None:
        raise AccessError(403, "email_not_verified", "Confirme o seu e-mail antes.")
    if invitation.email != user.email:
        raise AccessError(
            403, "invitation_for_other_account",
            "Este convite foi enviado para outro e-mail.",
        )
    # 0. Trava o espaço em modo compartilhado (`FOR SHARE`) e relê a
    #    situação dele: a suspensão (e toda ação do administrador) trava o
    #    espaço primeiro, com `FOR NO KEY UPDATE`, que conflita com esta
    #    trava. Ou a suspensão termina antes (e o aceite a vê, recusando),
    #    ou espera o aceite confirmar e então encontra o acesso principal
    #    novo e encerra as sessões de portal dele. Sem esta trava, um aceite
    #    confirmado depois de a suspensão procurar o acesso principal, e
    #    antes de ela confirmar, deixava o login no portal escapar. Dois
    #    aceites no mesmo espaço não se bloqueiam (`FOR SHARE` é
    #    compatível). Ordem: espaço → edição → vínculo → convite.
    space = session.scalar(
        select(ExhibitorSpace)
        .where(ExhibitorSpace.id == invitation.space_id)
        .with_for_update(read=True)
        .execution_options(populate_existing=True)
    )
    if space is None:
        raise _invalid_invitation()
    if space.status == SpaceStatus.SUSPENSO:
        raise AccessError(409, "space_suspended", "O expositor está suspenso.")
    # Edição arquivada: só leitura também para o expositor (M1). Trava a
    # edição em modo compartilhado antes do vínculo (edição → vínculo).
    _require_open_edition(session, space)

    # 1. Trava o vínculo existente (a mesma ordem da suspensão/revogação:
    #    vínculo → convite). Uma revogação em andamento termina antes.
    membership = _lock_membership(
        session,
        ExhibitorMembership.user_id == user.id,
        ExhibitorMembership.space_id == space.id,
    )
    # 2. Consome o convite de forma atômica: se a revogação já fechou os
    #    convites pendentes, nada é consumido.
    result = session.execute(
        update(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.id == invitation.id,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
            ExhibitorInvitation.expires_at > now,
        )
        .values(accepted_at=now, accepted_by_user_id=user.id)
        .execution_options(synchronize_session=False)
    )
    if result.rowcount != 1:
        raise _invalid_invitation()
    session.refresh(invitation)

    if membership is not None:
        if (
            membership.role == MembershipRole.RESPONSAVEL
            and membership.status == MembershipStatus.ATIVO
            and invitation.role == MembershipRole.FUNCIONARIO
        ):
            raise AccessError(
                409, "already_owner",
                "Esta conta já é o acesso principal deste expositor.",
            )
        # 3. Defesa adicional: um convite emitido antes da última decisão de
        #    gestão (permissões, suspensão, reativação, revogação) não vale;
        #    só uma autorização posterior. O mecanismo principal é o
        #    fechamento dos convites sob a trava do vínculo.
        decided_at = _last_decision_at(session, membership)
        if decided_at is not None and as_utc(invitation.created_at) <= as_utc(decided_at):
            raise _invalid_invitation()
    else:
        membership = ExhibitorMembership(user_id=user.id, space_id=space.id)
        session.add(membership)
    membership.role = invitation.role
    membership.status = MembershipStatus.ATIVO
    membership.granted_by_user_id = invitation.issued_by_user_id
    membership.granted_by_admin_id = invitation.issued_by_admin_id
    membership.invitation_id = invitation.id
    _set_permissions(
        membership,
        {row.permission for row in invitation.permission_rows}
        if invitation.role == MembershipRole.FUNCIONARIO
        else set(),
    )
    try:
        with session.begin_nested():
            session.flush()
            _record(
                session, membership, MembershipEventKind.CONCEDIDO,
                actor_user_id=invitation.issued_by_user_id,
                actor_admin_id=invitation.issued_by_admin_id,
                invitation_id=invitation.id,
            )
            session.flush()
    except IntegrityError as error:
        if "uq_space_responsavel_ativo" in str(error.orig):
            raise AccessError(
                409, "owner_exists", "O expositor já tem um acesso principal ativo."
            ) from None
        raise AccessError(
            409, "concurrent_change",
            "Outra operação alterou este vínculo ao mesmo tempo. Tente novamente.",
        ) from None
    return membership


def revoke_invitation(
    session: Session, actor: ExhibitorMembership, invitation_id: int
) -> None:
    _require_team_manager(session, actor)
    invitation = session.get(ExhibitorInvitation, invitation_id)
    if invitation is None or invitation.space_id != actor.space_id:
        raise _not_found()
    if invitation.role != MembershipRole.FUNCIONARIO:
        raise _not_found()
    if invitation.accepted_at is not None or invitation.revoked_at is not None:
        raise AccessError(409, "invitation_closed", "O convite já foi encerrado.")
    invitation.revoked_at = utcnow()
    session.flush()


def list_invitations(
    session: Session, space: ExhibitorSpace
) -> list[ExhibitorInvitation]:
    return list(
        session.scalars(
            select(ExhibitorInvitation)
            .where(
                ExhibitorInvitation.space_id == space.id,
                ExhibitorInvitation.role == MembershipRole.FUNCIONARIO,
            )
            .order_by(ExhibitorInvitation.created_at.desc(), ExhibitorInvitation.id.desc())
        )
    )


def invitation_state(invitation: ExhibitorInvitation) -> str:
    if invitation.accepted_at is not None:
        return "aceito"
    if invitation.revoked_at is not None:
        return "revogado"
    if as_utc(invitation.expires_at) <= utcnow():
        return "expirado"
    return "pendente"


# ========================================================= gestão da equipe


def _require_team_manager(session: Session, actor: ExhibitorMembership) -> None:
    """Defesa em profundidade: a rota já passou por `app/authz.py`. Inclui
    a edição arquivada (só leitura), conferida com a edição travada em modo
    compartilhado antes de qualquer vínculo ou convite."""
    _require_open_edition(session, actor.space)
    if (
        actor.status != MembershipStatus.ATIVO
        or actor.space.status != SpaceStatus.ATIVO
        or Permission.EQUIPE_GERIR not in effective_permissions(actor)
    ):
        raise AccessError(403, "forbidden", "Sem permissão para esta operação.")


def _grantable(actor: ExhibitorMembership, requested: frozenset[str]) -> frozenset[str]:
    """Só o que o funcionário pode receber **e** o próprio responsável tem."""
    if not requested <= STAFF_GRANTABLE or not requested <= effective_permissions(actor):
        raise AccessError(
            403, "permission_not_grantable",
            "Esta permissão não pode ser concedida a um funcionário.",
        )
    return requested


def _set_permissions(membership: ExhibitorMembership, permissions: set[str] | frozenset[str]) -> None:
    """Troca as permissões guardadas do vínculo, linha a linha (a chave é
    vínculo + permissão: remover e recriar a mesma linha conflitaria)."""
    keep = set(permissions)
    for row in list(membership.permission_rows):
        if row.permission not in keep:
            membership.permission_rows.remove(row)
    present = {row.permission for row in membership.permission_rows}
    for permission in sorted(keep - present):
        membership.permission_rows.append(MembershipPermission(permission=permission))


def _staff_target(
    session: Session, actor: ExhibitorMembership, membership_id: int
) -> ExhibitorMembership:
    _require_team_manager(session, actor)
    target = _lock_membership(session, ExhibitorMembership.id == membership_id)
    # Vínculo de outro espaço: "não encontrado", como se não existisse.
    if target is None or target.space_id != actor.space_id:
        raise _not_found()
    if target.id == actor.id or target.user_id == actor.user_id:
        raise AccessError(
            403, "self_change", "Não é possível alterar o próprio vínculo."
        )
    if target.role != MembershipRole.FUNCIONARIO:
        raise AccessError(403, "forbidden", "Sem permissão para esta operação.")
    if target.status == MembershipStatus.REVOGADO:
        raise AccessError(
            409, "membership_revoked",
            "O vínculo foi revogado; envie um novo convite.",
        )
    return target


def set_staff_permissions(
    session: Session,
    actor: ExhibitorMembership,
    membership_id: int,
    permissions: Iterable[str],
) -> ExhibitorMembership:
    """Troca as permissões do funcionário. Com o vínculo travado, fecha os
    convites pendentes dele no espaço: a decisão mais recente prevalece, e
    um convite anterior não devolve uma permissão retirada."""
    target = _staff_target(session, actor, membership_id)
    granted = _grantable(actor, parse_permissions(permissions))
    _set_permissions(target, granted)
    target.granted_by_user_id = actor.user_id
    _close_pending_invitations(session, target.space_id, target.user.email)
    session.flush()
    _record(session, target, MembershipEventKind.PERMISSOES,
            actor_user_id=actor.user_id)
    session.flush()
    return target


def set_staff_status(
    session: Session,
    actor: ExhibitorMembership,
    membership_id: int,
    status: MembershipStatus,
) -> ExhibitorMembership:
    """Suspende, reativa ou revoga o vínculo de um funcionário.

    Com a linha do vínculo travada: a decisão também fecha os convites
    pendentes desse funcionário no espaço, na mesma transação. O
    vínculo revogado continua no banco, e cada mudança fica no histórico.
    """
    target = _staff_target(session, actor, membership_id)
    now = utcnow()
    target.status = status
    if status == MembershipStatus.SUSPENSO:
        target.suspended_at = now
        kind = MembershipEventKind.SUSPENSO
    elif status == MembershipStatus.REVOGADO:
        target.revoked_at = now
        kind = MembershipEventKind.REVOGADO
    else:
        kind = MembershipEventKind.REATIVADO
    # Toda decisão (inclusive a reativação) fecha os convites pendentes.
    _close_pending_invitations(session, target.space_id, target.user.email)
    session.flush()
    _record(session, target, kind, actor_user_id=actor.user_id)
    session.flush()
    return target


def membership_history(
    session: Session, membership: ExhibitorMembership
) -> list[MembershipEvent]:
    return list(
        session.scalars(
            select(MembershipEvent)
            .where(MembershipEvent.membership_id == membership.id)
            .order_by(MembershipEvent.id)
        )
    )


def list_team(session: Session, space: ExhibitorSpace) -> list[ExhibitorMembership]:
    return list(
        session.scalars(
            select(ExhibitorMembership)
            .where(ExhibitorMembership.space_id == space.id)
            # O acesso principal primeiro; depois a equipe, por ordem de entrada.
            .order_by(
                case((ExhibitorMembership.role == MembershipRole.RESPONSAVEL, 0), else_=1),
                ExhibitorMembership.id,
            )
        )
    )


def memberships_of(session: Session, user: AppUser) -> list[ExhibitorMembership]:
    return list(
        session.scalars(
            select(ExhibitorMembership)
            .where(ExhibitorMembership.user_id == user.id)
            .order_by(ExhibitorMembership.id)
        )
    )
