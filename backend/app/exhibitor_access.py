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
  responsável. Publica pelo app quando tem a permissão
  `publicacoes.publicar`.
- **Delegado** (F6.2/E5): o funcionário a quem o responsável delegou a
  administração do painel (permissão `equipe.gerir`). Acessa o portal e
  gere a equipe e os recursos que lhe foram concedidos, mas continua
  `funcionario`: a titularidade do acesso principal não muda. Conceder,
  alterar ou retirar a delegação, e alterar vínculos ou convites de
  outros delegados, é exclusivo do responsável ([grantable_by]). O
  delegado concede só o que ele mesmo tem, sem a delegação.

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

**Escritas da equipe (F6.2/E5).** Emitir e revogar convites, alterar
permissões e o estado de funcionários seguem a mesma ordem das ações do
administrador, a partir do espaço ([_lock_team]): **espaço** (`FOR NO KEY
UPDATE`) → **edição** (`FOR SHARE`) → **vínculos** do ator e do alvo (em
ordem crescente de id) → convites → histórico → **contas** (em ordem
crescente de id) → sessões. O ator vindo da rota é relido e revalidado
depois das travas; uma decisão confirmada enquanto a requisição esperava
(suspensão do espaço, revogação ou retirada da delegação do ator) a
recusa. O aceite de convites trava o espaço em modo compartilhado e fica
em série com todas elas.

**Regras.** Ninguém altera o próprio vínculo nem concede o que não tem; o
funcionário só pode receber as permissões de [STAFF_GRANTABLE]; o espaço só
é habilitado ou suspenso pelo administrador (não há rota para isso).
"""

from __future__ import annotations

import enum
import secrets
from collections.abc import Iterable
from datetime import datetime, timedelta

from sqlalchemy import case, exists, func, or_, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, object_session

from . import access_validity as validity
from .access_errors import AccessError
from .identity import (
    as_utc,
    clean_email,
    lock_accounts,
    new_secret,
    require_mailer,
    secret_hash,
)
from .mailer import DeliveryChannel, Mailer, MailKind, OutgoingEmail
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

#: O que um funcionário pode receber (F6.2/E5: administração delegada).
#: Todas as permissões, mas o papel continua `funcionario`: a delegação
#: nunca transfere a titularidade do acesso principal.
STAFF_GRANTABLE: frozenset[str] = frozenset(p.value for p in Permission)

#: A delegação da administração do painel: gerir a equipe. Dá acesso ao
#: portal. **Só o responsável** a concede, retira ou altera num vínculo.
DELEGATION: str = Permission.EQUIPE_GERIR.value

#: Permissões que dão acesso ao Portal do Expositor (Painel dos
#: Expositores, 2026-11-14): a administração delegada da equipe, as de
#: publicação e a de estatísticas. Cada página confere a própria permissão;
#: entrar no portal não concede nada além do que o vínculo já tem.
PORTAL_PERMISSIONS: frozenset[str] = frozenset(p.value for p in Permission)


def effective_permissions(membership: ExhibitorMembership) -> frozenset[str]:
    """Permissões em vigor do vínculo (sem olhar o estado dele nem o do
    espaço: isso é com `app/authz.py`)."""
    if membership.role == MembershipRole.RESPONSAVEL:
        return ROLE_PERMISSIONS[MembershipRole.RESPONSAVEL]
    granted = {row.permission for row in membership.permission_rows}
    return frozenset(granted & STAFF_GRANTABLE)


def is_delegate(membership: ExhibitorMembership) -> bool:
    """Funcionário com a administração delegada (gerir a equipe)."""
    return (
        membership.role == MembershipRole.FUNCIONARIO
        and DELEGATION in effective_permissions(membership)
    )


def portal_capable(membership: ExhibitorMembership) -> bool:
    """O vínculo dá acesso ao portal ([_portal_capable], em Python; sem
    olhar o estado dele nem o do espaço)."""
    return membership.role == MembershipRole.RESPONSAVEL or bool(
        effective_permissions(membership) & PORTAL_PERMISSIONS
    )


def grantable_by(actor: ExhibitorMembership) -> frozenset[str]:
    """O que [actor] pode conceder a um funcionário (e, por isso, também o
    limite dos vínculos e convites que ele pode alterar):

    - o responsável: tudo o que um funcionário pode ter, inclusive a
      delegação;
    - o delegado: só as permissões que ele mesmo tem, **sem** a delegação
      (não há cadeia de delegados nem autoelevação de terceiros);
    - quem não gere a equipe: nada.
    """
    own = effective_permissions(actor)
    if DELEGATION not in own:
        return frozenset()
    if actor.role == MembershipRole.RESPONSAVEL:
        return STAFF_GRANTABLE
    return frozenset(own - {DELEGATION})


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


def _portal_capable():
    """Condição SQL do vínculo que dá acesso ao portal: o acesso principal
    ou um funcionário com ao menos uma permissão de [PORTAL_PERMISSIONS]
    (a administração delegada, publicar, gerir publicações ou ver
    estatísticas). Funcionário sem nenhuma permissão não entra."""
    return or_(
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
        exists().where(
            MembershipPermission.membership_id == ExhibitorMembership.id,
            MembershipPermission.permission.in_(sorted(PORTAL_PERMISSIONS)),
        ),
    )


def portal_eligible(session: Session, user_id: int) -> bool:
    """A conta administra o painel de algum espaço **ativo**: é o acesso
    principal ativo ou um delegado ativo dele (regra D6, estendida pela
    administração delegada da E5). Só lê; quem decide sobre sessões trava
    a conta antes ([_revoke_portal_if_not_eligible], `open_portal_session`).
    """
    return session.scalar(
        select(ExhibitorMembership.id)
        .join(ExhibitorSpace, ExhibitorSpace.id == ExhibitorMembership.space_id)
        .where(
            ExhibitorMembership.user_id == user_id,
            ExhibitorMembership.status == MembershipStatus.ATIVO,
            ExhibitorSpace.status == SpaceStatus.ATIVO,
            # Acesso expirado não abre o portal (validade por edição).
            or_(
                ExhibitorSpace.access_ends_at.is_(None),
                ExhibitorSpace.access_ends_at > utcnow(),
            ),
            _portal_capable(),
        )
        .limit(1)
    ) is not None


def _revoke_portal_if_not_eligible(session: Session, user_id: int) -> None:
    """Encerra as sessões de portal da conta se ela não administrar mais o
    painel de nenhum espaço **ativo** ([portal_eligible], a mesma regra do
    login no portal, D6). As sessões pessoais do app não são tocadas.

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
    if not portal_eligible(session, user_id):
        revoke_all_sessions(
            session, user_id, "sem_espaco_ativo", SessionPurpose.PORTAL
        )


def _require_editable_revision(revision: EditionRevision) -> None:
    """Chamado com a edição já travada (`_require_open_edition`): relê o
    estado da revisão, que uma publicação pode ter mudado durante a espera."""
    from .revision_data import is_editable

    session = object_session(revision)
    if session is not None:
        session.refresh(revision, ["status"])
    if not is_editable(revision):
        raise AccessError(
            409, "revision_not_editable",
            "Esta revisão não pode ser alterada: só revisões em preparação, de "
            "edições não arquivadas, são editáveis.",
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
    access_ends_at: datetime | None = None,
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
            access_ends_at=access_ends_at,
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
    # Só com associação explícita a um cadastro da edição (fluxo de
    # acessos): nunca um acesso empresarial sem expositor validado.
    validity.require_linked(session, space)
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
    # Primeira habilitação: validade padrão (fim do último dia da feira),
    # se a edição tiver datas. Sem datas, fica sem validade (pendência no
    # painel), nunca uma data inventada. A reabilitação mantém o prazo.
    if kind == SpaceEventKind.HABILITADO and space.access_ends_at is None:
        default = validity.default_access_end(space.edition)
        if default is not None:
            space.access_ends_at = default
            session.flush()
            _space_event(session, space, SpaceEventKind.VALIDADE_DEFINIDA, admin,
                         access_ends_at=default)
    return True


def set_access_end(
    session: Session, space: ExhibitorSpace, ends_at: datetime | None, admin: AdminUser
) -> bool:
    """Define (ou retira, com `None`) a validade do acesso empresarial
    deste espaço, registrada no histórico. Vale para o espaço inteiro: o
    acesso principal e os vendedores. Não mexe no estado (pendente, ativo,
    suspenso). Devolve `False` se nada mudou.

    A conferência do intervalo permitido é de quem chama
    (`access_validity.validate_new_end`)."""
    space = _lock_space(session, space.id)
    _require_open_edition(session, space)
    current = as_utc(space.access_ends_at) if space.access_ends_at else None
    new = as_utc(ends_at) if ends_at else None
    if current == new:
        return False
    space.access_ends_at = new
    session.flush()
    _space_event(session, space, SpaceEventKind.VALIDADE_DEFINIDA, admin,
                 access_ends_at=new)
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
    # O acesso principal e os delegados deste espaço perdem o portal se não
    # administrarem outro espaço ativo (ordem: espaço → edição → contas,
    # em ordem crescente de id → sessões).
    for user_id in _portal_members(session, space.id):
        _revoke_portal_if_not_eligible(session, user_id)
    return True


def _portal_members(session: Session, space_id: int) -> list[int]:
    """Contas com vínculo ativo que dá acesso ao portal neste espaço, em
    ordem crescente (a ordem das travas de conta, sem ciclos)."""
    return list(
        session.scalars(
            select(ExhibitorMembership.user_id)
            .where(
                ExhibitorMembership.space_id == space_id,
                ExhibitorMembership.status == MembershipStatus.ATIVO,
                _portal_capable(),
            )
            .order_by(ExhibitorMembership.user_id)
        )
    )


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
    validity.require_linked(session, space)
    validity.require_open(space)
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
    _revoke_portal_if_not_eligible(session, owner.user_id)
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
    preregister: bool = False,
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
        expires_at=_preregister_end(space, now) if preregister else now + INVITATION_TTL,
        issued_by_admin_id=issued_by_admin.id if issued_by_admin else None,
        issued_by_user_id=issued_by_user.id if issued_by_user else None,
        # O canal de quem entrega (provedor de e-mail ou repasse manual):
        # decide se o aceite confirma o e-mail da conta.
        delivery=(DeliveryChannel.APP.value if preregister
                  else str(getattr(mailer, "channel", "")) or None),
    )
    invitation.permission_rows = [
        InvitationPermission(permission=p) for p in sorted(permissions)
    ]
    try:
        with session.begin_nested():
            session.add(invitation)
            session.flush()
    except IntegrityError as error:
        # Última defesa (`uq_convite_pendente`): uma emissão simultânea que
        # escapou da trava do espaço. A transação é desfeita pelo chamador.
        if "uq_convite_pendente" in str(error.orig):
            raise AccessError(
                409, "concurrent_change",
                "Outro convite para este e-mail foi emitido ao mesmo tempo. "
                "Confira os convites e tente novamente.",
            ) from None
        raise
    if not preregister:
        mailer.send(
            OutgoingEmail(
                MailKind.INVITATION,
                email,
                raw,
                {"exhibitor": space.display_name, "role": role.value,
                 "edition": space.edition.name},
            )
        )
    return invitation


#: Validade do pré-cadastro sem prazo de acesso definido na empresa.
PREREGISTER_TTL = timedelta(days=120)


def _preregister_end(space: ExhibitorSpace, now):
    """O pré-cadastro vale até o fim do acesso da empresa (ou 120 dias, sem
    prazo): não vence em 7 dias como o convite com código."""
    end = as_utc(space.access_ends_at) if space.access_ends_at else None
    return end if end is not None and end > now else now + PREREGISTER_TTL


def preregister_staff(
    session: Session,
    actor: ExhibitorMembership,
    email: str,
    permissions: Iterable[str],
) -> ExhibitorInvitation:
    """Cadastra o e-mail de um vendedor **sem convite com código**.

    Mesmas regras e travas de [invite_staff] (quem pode conceder o quê,
    convite pendente substituído). Nada é entregue: o vínculo nasce quando
    a conta desse e-mail estiver **verificada** ([claim_preregistrations]),
    porque confirmar o e-mail prova o controle do endereço, como o código
    do convite. O aviso por e-mail (sem código) é de quem chama."""
    space, actor, _ = _lock_team(session, actor)
    email = clean_email(email)
    granted = _grantable(actor, parse_permissions(permissions))
    if email == actor.user.email:
        raise AccessError(
            422, "self_invitation", "Não é possível cadastrar o próprio acesso."
        )
    _check_issuance(session, actor, space, email)
    return _create_invitation(
        session, None, space, email, MembershipRole.FUNCIONARIO, granted,
        issued_by_user=actor.user, preregister=True,
    )


def claim_preregistrations(session: Session, user: AppUser) -> list[str]:
    """Liga a conta **verificada** aos pré-cadastros de vendedor do e-mail
    dela (de qualquer empresa). Cada um passa pelo mesmo aceite do convite
    ([_accept]); um que não valha mais (empresa suspensa, quem cadastrou
    perdeu a permissão...) fica de fora sem afetar os outros. Devolve os
    nomes das empresas em que a conta passou a ser vendedora.

    **Confirma a transação:** a atual antes (o login ou a confirmação do
    e-mail já travou a conta, e o aceite trava também a de quem cadastrou,
    em ordem crescente) e cada ligação depois, numa transação própria.
    Assim nenhuma trava de conta fica fora de ordem, e uma empresa recusada
    não desfaz as outras. Sem pré-cadastro pendente, nada é confirmado."""
    if user.email_verified_at is None:
        return []
    user_id, email = user.id, user.email
    ids = session.scalars(
        select(ExhibitorInvitation.id).where(
            ExhibitorInvitation.email == email,
            ExhibitorInvitation.delivery == DeliveryChannel.APP.value,
            ExhibitorInvitation.role == MembershipRole.FUNCIONARIO,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
            ExhibitorInvitation.expires_at > utcnow(),
        ).order_by(ExhibitorInvitation.id)
    ).all()
    if not ids:
        return []
    session.commit()
    joined: list[str] = []
    for invitation_id in ids:
        try:
            account = session.get(AppUser, user_id)
            invitation = session.get(ExhibitorInvitation, invitation_id)
            membership = _accept(session, account, invitation)
            name = membership.space.display_name
            session.commit()
        except AccessError:
            session.rollback()
            continue
        joined.append(name)
    return joined


def leave_team(session: Session, user: AppUser, space_public_id: str) -> bool:
    """O próprio vendedor sai da equipe de uma empresa (o vínculo fica
    revogado, no histórico). O acesso principal não sai por aqui."""
    space_id = session.scalar(
        select(ExhibitorSpace.id).where(ExhibitorSpace.public_id == space_public_id))
    if space_id is None:
        raise _not_found()
    _lock_space(session, space_id)
    membership = _lock_membership(
        session,
        ExhibitorMembership.user_id == user.id,
        ExhibitorMembership.space_id == space_id,
    )
    if membership is None or membership.status == MembershipStatus.REVOGADO:
        return False
    if membership.role != MembershipRole.FUNCIONARIO:
        raise AccessError(409, "owner_cannot_leave",
                          "O acesso principal é retirado pela organização do evento.")
    was_delegate = portal_capable(membership)
    membership.status = MembershipStatus.REVOGADO
    membership.revoked_at = utcnow()
    _close_pending_invitations(session, space_id, user.email)
    session.flush()
    _record(session, membership, MembershipEventKind.REVOGADO, actor_user_id=user.id)
    session.flush()
    if was_delegate:
        _revoke_portal_if_not_eligible(session, user.id)
    return True


def invite_staff(
    session: Session,
    mailer: Mailer,
    actor: ExhibitorMembership,
    email: str,
    permissions: Iterable[str],
) -> ExhibitorInvitation:
    """Quem gere a equipe (o responsável ou um delegado) autoriza o e-mail de
    um funcionário. O vínculo só existe quando a conta pessoal verificada
    desse e-mail aceitar.

    Com o espaço travado ([_lock_team]): duas emissões para o mesmo e-mail,
    mesmo sem conta ou vínculo do destinatário, ficam em série, e a segunda
    revoga o convite da primeira. O papel é sempre `funcionario`; a
    delegação só é concedida pelo responsável ([grantable_by]).

    A emissão substitui o convite pendente do mesmo e-mail e, no aceite,
    redefine o vínculo existente do destinatário. Por isso ela também é uma
    decisão sobre os dois, conferida antes ([_check_issuance]): o ator só
    emite se pudesse revogar o convite substituído e alterar o vínculo
    existente diretamente.
    """
    space, actor, _ = _lock_team(session, actor)
    email = clean_email(email)
    granted = _grantable(actor, parse_permissions(permissions))
    if email == actor.user.email:
        raise AccessError(
            422, "self_invitation", "Não é possível convidar o próprio acesso."
        )
    require_mailer(mailer)
    _check_issuance(session, actor, space, email)
    return _create_invitation(
        session, mailer, space, email, MembershipRole.FUNCIONARIO, granted,
        issued_by_user=actor.user,
    )


def _check_issuance(
    session: Session, actor: ExhibitorMembership, space: ExhibitorSpace, email: str
) -> None:
    """Recusa a emissão que contornaria as regras de quem altera quem
    (F6.2/E5), com o espaço já travado por [_lock_team]:

    - **vínculo existente** do destinatário (travado aqui, relido): o acesso
      principal nunca é reconvidado; um vínculo não revogado com permissões
      que o ator não pode conceder (outro delegado, para um delegado) só é
      reconvidado pelo responsável (`owner_only`). É a mesma regra da
      alteração direta ([_staff_target]);
    - **convite pendente** que a emissão substituiria: um convite de acesso
      principal (do administrador) nunca é substituído pela equipe; um
      convite com permissões que o ator não pode conceder só é substituído
      pelo responsável (`owner_only`). É a mesma regra da revogação
      ([revoke_invitation]).

    Nada é alterado aqui: a recusa deixa o convite e o vínculo como estavam.
    Ordem: espaço → edição → vínculos (ator; destinatário) → contas (ator) →
    convites. Sob a trava exclusiva do espaço, nenhum outro escritor nem
    aceite tem vínculos deste espaço travados, e as duas travas de vínculo
    não formam ciclo.
    """
    allowed = grantable_by(actor)
    recipient = session.scalar(select(AppUser.id).where(AppUser.email == email))
    if recipient is not None:
        existing = _lock_membership(
            session,
            ExhibitorMembership.user_id == recipient,
            ExhibitorMembership.space_id == space.id,
        )
        if existing is not None and existing.status != MembershipStatus.REVOGADO:
            session.expire(existing, ["permission_rows"])
            if existing.role == MembershipRole.RESPONSAVEL:
                raise AccessError(
                    403, "forbidden",
                    "Esta conta é o acesso principal deste expositor.",
                )
            if not effective_permissions(existing) <= allowed:
                raise _owner_only()
    _check_pending_closable(session, actor, space.id, email)


def _check_pending_closable(
    session: Session, actor: ExhibitorMembership, space_id: int, email: str
) -> None:
    """Os convites pendentes de [email] no espaço que uma decisão de [actor]
    fecharia (emissão que os substitui, alteração do vínculo do
    destinatário): um convite de acesso principal nunca é fechado pela
    equipe; um convite com permissões que o ator não pode conceder só é
    fechado pelo responsável (`owner_only`). Lidos com os valores do banco;
    chamado com o espaço já travado."""
    allowed = grantable_by(actor)
    pending = session.scalars(
        select(ExhibitorInvitation)
        .where(
            ExhibitorInvitation.space_id == space_id,
            ExhibitorInvitation.email == email,
            ExhibitorInvitation.accepted_at.is_(None),
            ExhibitorInvitation.revoked_at.is_(None),
        )
        .execution_options(populate_existing=True)
    ).all()
    for invitation in pending:
        if invitation.role == MembershipRole.RESPONSAVEL:
            raise AccessError(
                409, "owner_invitation_pending",
                "Há um convite de acesso principal pendente para este e-mail; "
                "só o administrador do ExpoGo pode substituí-lo.",
            )
        if not {row.permission for row in invitation.permission_rows} <= allowed:
            raise _owner_only()


def accept_invitation(
    session: Session, user: AppUser, raw: str, *, allow_unverified: bool = False
) -> ExhibitorMembership:
    """Aceita o convite com a conta logada.

    Só a conta **verificada** com o e-mail do convite aceita. Exceção:
    [allow_unverified], usada só pelo Portal do Expositor, aceita a conta
    provisória (e-mail não verificado) do e-mail do convite. O aceite dá o
    acesso empresarial, mas **não** verifica o e-mail. O consumo é
    atômico: dois aceites simultâneos do mesmo convite, só um vence. Um
    vínculo anterior do mesmo usuário no espaço é reaproveitado (a linha é
    única por usuário e espaço), com o papel e as permissões do convite.
    """
    digest = secret_hash(raw or "")
    invitation = session.scalar(
        select(ExhibitorInvitation).where(ExhibitorInvitation.token_hash == digest)
    )
    if invitation is not None and invitation.delivery == DeliveryChannel.APP.value:
        # Pré-cadastro: o código nunca saiu do servidor; só vale pela conta.
        raise _invalid_invitation()
    return _accept(session, user, invitation, allow_unverified=allow_unverified)


def _accept(
    session: Session, user: AppUser, invitation: ExhibitorInvitation | None,
    *, allow_unverified: bool = False,
) -> ExhibitorMembership:
    """O aceite em si (de [accept_invitation] e dos pré-cadastros)."""
    now = utcnow()
    if (
        invitation is None
        or invitation.accepted_at is not None
        or invitation.revoked_at is not None
        or as_utc(invitation.expires_at) <= now
    ):
        raise AccessError(400, "invalid_invitation", "Convite inválido ou expirado.")
    if user.email_verified_at is None and not allow_unverified:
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
    validity.require_open(space)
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
    # 1b. O convite de funcionário só vale enquanto quem o emitiu ainda
    #     puder concedê-lo (F6.2/E5): um delegado que perdeu a delegação, ou
    #     um acesso principal revogado, não autoriza mais ninguém. A
    #     situação do emissor fica estável sob a trava compartilhada do
    #     espaço: toda mudança de vínculo trava o espaço com exclusividade.
    #     O mesmo vale para o vínculo existente que o aceite vai redefinir:
    #     o emissor precisa poder alterá-lo diretamente (um delegado não
    #     redefine outro delegado por reconvite).
    was_delegate = False
    if membership is not None:
        session.expire(membership, ["permission_rows"])
        was_delegate = (
            membership.status == MembershipStatus.ATIVO and portal_capable(membership)
        )
    # 1c. Contas (ordem: vínculos → contas, crescentes): o emissor
    #     empresarial e o destinatário precisam continuar ativos. A
    #     desativação trava a conta antes de gravar: ou terminou antes (e é
    #     vista aqui), ou espera este aceite. O convite do administrador
    #     global não tem emissor-conta e segue a regra dele.
    issuer_id = invitation.issued_by_user_id
    accounts = lock_accounts(
        session, [user.id] + ([issuer_id] if issuer_id is not None else [])
    )
    recipient = accounts.get(user.id)
    if recipient is None or not recipient[1]:
        raise AccessError(401, "not_authenticated", "Sessão inválida ou expirada.")
    if issuer_id is not None:
        issuer = accounts.get(issuer_id)
        if issuer is None or not issuer[1]:
            raise _invalid_invitation()
    if issuer_id is not None and not _issuer_still_grants(
        session, invitation, space.id, membership
    ):
        raise _invalid_invitation()
    # 2. Consome o convite de forma atômica: se a revogação já fechou os
    #    convites pendentes, nada é consumido. O instante é o de agora,
    #    depois da espera pelas travas (E5-C): um convite que venceu
    #    durante a espera não é aceito.
    now = utcnow()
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
    # Convite entregue **por e-mail** e aceito pelo próprio destinatário
    # (mesmo e-mail, token válido e consumido agora, uma única vez): quem o
    # usou recebeu a mensagem naquele endereço, o que confirma o e-mail da
    # conta. Convites repassados manualmente (ou antigos, sem canal) não
    # confirmam nada.
    if (
        invitation.delivery == DeliveryChannel.EMAIL
        and invitation.email == user.email
        and user.email_verified_at is None
    ):
        user.email_verified_at = now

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
    # 4. A retirada legítima da delegação pelo reconvite (do responsável)
    #    encerra o portal, como a alteração direta. Só a conta de quem
    #    aceita é travada (a mesma da sessão da requisição); as sessões
    #    pessoais do app não são tocadas.
    if was_delegate and not portal_capable(membership):
        _revoke_portal_if_not_eligible(session, user.id)
    return membership


def _issuer_still_grants(
    session: Session,
    invitation: ExhibitorInvitation,
    space_id: int,
    existing: ExhibitorMembership | None = None,
) -> bool:
    """Quem emitiu [invitation] ainda gere a equipe do espaço, com vínculo
    ativo, e ainda pode conceder as permissões dela ([grantable_by]). Com
    [existing] (o vínculo que o aceite vai redefinir, se não revogado), o
    emissor também precisa poder alterá-lo diretamente."""
    issuer = session.scalar(
        select(ExhibitorMembership)
        .where(
            ExhibitorMembership.user_id == invitation.issued_by_user_id,
            ExhibitorMembership.space_id == space_id,
        )
        .execution_options(populate_existing=True)
    )
    if issuer is None or issuer.status != MembershipStatus.ATIVO:
        return False
    session.expire(issuer, ["permission_rows"])
    allowed = grantable_by(issuer)
    requested = {row.permission for row in invitation.permission_rows}
    if DELEGATION not in effective_permissions(issuer) or not requested <= allowed:
        return False
    if existing is not None and existing.status != MembershipStatus.REVOGADO:
        return (
            existing.role == MembershipRole.FUNCIONARIO
            and effective_permissions(existing) <= allowed
        )
    return True


def revoke_invitation(
    session: Session, actor: ExhibitorMembership, invitation_id: int
) -> None:
    """Revoga um convite de funcionário **pendente** (mesmo expirado).

    Com o espaço travado ([_lock_team]), que o aceite trava em modo
    compartilhado: os dois ficam em série. A transição é condicional
    (`UPDATE … WHERE` pendente) e o resultado é o estado gravado:

    - aceite confirmado antes: 409 `invitation_closed`, e o convite continua
      aceito (nunca aceito **e** revogado);
    - revogação antes: o aceite espera, encontra o convite revogado e é
      recusado;
    - já revogado: 409 `invitation_closed`.

    O delegado só revoga convites com permissões que ele pode conceder.
    """
    space, actor, _ = _lock_team(session, actor)
    invitation = session.scalar(
        select(ExhibitorInvitation)
        .where(ExhibitorInvitation.id == invitation_id)
        .execution_options(populate_existing=True)
    )
    if (
        invitation is None
        or invitation.space_id != space.id
        or invitation.role != MembershipRole.FUNCIONARIO
    ):
        raise _not_found()
    if not {row.permission for row in invitation.permission_rows} <= grantable_by(actor):
        raise _owner_only()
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
                "O convite já foi aceito. Para retirar o acesso, altere o "
                "vínculo do funcionário.",
            )
        raise AccessError(409, "invitation_closed", "O convite já foi encerrado.")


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


def _owner_only() -> AccessError:
    return AccessError(
        403, "owner_only",
        "Só o acesso principal pode alterar este vínculo ou convite.",
    )


def _lock_team(
    session: Session, actor: ExhibitorMembership, target_id: int | None = None
) -> tuple[ExhibitorSpace, ExhibitorMembership, ExhibitorMembership | None]:
    """Abre uma escrita da equipe com o estado **confirmado** (F6.2/E5).

    O [actor] chega da rota (`app/authz.py`), lido antes de qualquer trava:
    sozinho, ele pode estar desatualizado (o espaço suspenso, o vínculo
    revogado ou a delegação retirada por uma transação que confirmou
    enquanto esta esperava). Por isso, nesta ordem:

    1. **espaço** com `FOR NO KEY UPDATE` ([_lock_space]): toda escrita da
       equipe fica em série com as ações do administrador (que travam o
       espaço primeiro), com as outras escritas da equipe e com o aceite de
       convites (`FOR SHARE` no espaço);
    2. **edição** com `FOR SHARE` (arquivada: só leitura);
    3. **vínculos** do ator e do alvo, juntos e em ordem crescente de id,
       com os valores relidos do banco (inclusive as permissões);
    4. **contas** do ator e do alvo, juntas e em ordem crescente de id
       (`identity.lock_accounts`), travadas até o commit;
    5. revalidação do ator: espaço ativo, vínculo ativo, conta ativa (lida
       sob a trava) e a permissão de gerir a equipe.

    Depois vêm convites → histórico → sessões, e nenhuma conta nova é
    travada (só retravas). Devolve o espaço, o ator relido e o alvo relido
    (ou `None`, se não existir neste espaço).
    """
    space = _lock_space(session, actor.space_id)
    _require_open_edition(session, space)
    ids = {actor.id} | ({target_id} if target_id is not None else set())
    rows = session.scalars(
        select(ExhibitorMembership)
        .where(
            ExhibitorMembership.id.in_(sorted(ids)),
            ExhibitorMembership.space_id == space.id,
        )
        .order_by(ExhibitorMembership.id)
        .with_for_update(key_share=True)
        .execution_options(populate_existing=True)
    ).all()
    for row in rows:
        session.expire(row, ["permission_rows"])
    by_id = {row.id: row for row in rows}
    fresh = by_id.get(actor.id)
    target = by_id.get(target_id) if target_id is not None else None
    # Contas do ator e do alvo, juntas e em ordem crescente, travadas até o
    # commit: uma desativação da conta do ator confirmada antes é vista aqui
    # (e recusa); uma posterior espera esta escrita terminar. Toda trava de
    # conta seguinte nesta transação (portal do alvo, último uso da sessão
    # do ator) é uma retrava, sem espera.
    accounts = lock_accounts(
        session, {actor.user_id} | ({target.user_id} if target is not None else set())
    )
    if fresh is None or fresh.status == MembershipStatus.REVOGADO:
        raise AccessError(404, "not_found", "Expositor não encontrado.")
    if space.status != SpaceStatus.ATIVO:
        raise AccessError(403, "space_unavailable", "Este expositor está indisponível.")
    validity.require_open(space)
    state = accounts.get(actor.user_id)
    if state is None or not state[1]:
        raise AccessError(401, "not_authenticated", "Sessão inválida ou expirada.")
    if fresh.status != MembershipStatus.ATIVO:
        raise AccessError(
            403, "membership_suspended",
            "O seu vínculo com este expositor está suspenso.",
        )
    if DELEGATION not in effective_permissions(fresh):
        raise AccessError(403, "forbidden", "Sem permissão para esta operação.")
    return space, fresh, target


def _grantable(actor: ExhibitorMembership, requested: frozenset[str]) -> frozenset[str]:
    """Só o que [actor] pode conceder a um funcionário ([grantable_by])."""
    if not requested <= grantable_by(actor):
        raise AccessError(
            403, "permission_not_grantable",
            "Você não pode conceder esta permissão a um funcionário.",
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
) -> tuple[ExhibitorMembership, ExhibitorMembership]:
    """O ator e o vínculo do funcionário, travados e relidos ([_lock_team]),
    depois das regras de quem altera quem:

    - ninguém altera o próprio vínculo nem o acesso principal;
    - o delegado só altera funcionários cujas permissões ele mesmo pode
      conceder: nunca outro delegado (403 `owner_only`);
    - a decisão fecha os convites pendentes do funcionário, então o ator
      também precisa poder fechá-los ([_check_pending_closable]).
    """
    _, actor, target = _lock_team(session, actor, membership_id)
    # Vínculo de outro espaço: "não encontrado", como se não existisse.
    if target is None:
        raise _not_found()
    if target.id == actor.id or target.user_id == actor.user_id:
        raise AccessError(
            403, "self_change", "Não é possível alterar o próprio vínculo."
        )
    if target.role != MembershipRole.FUNCIONARIO:
        raise AccessError(403, "forbidden", "Sem permissão para esta operação.")
    if not effective_permissions(target) <= grantable_by(actor):
        raise _owner_only()
    if target.status == MembershipStatus.REVOGADO:
        raise AccessError(
            409, "membership_revoked",
            "O vínculo foi revogado; envie um novo convite.",
        )
    # A decisão fecha os convites pendentes do funcionário: o ator precisa
    # poder fechá-los (um delegado não invalida, por aqui, um convite de
    # delegação emitido pelo responsável).
    _check_pending_closable(session, actor, target.space_id, target.user.email)
    return actor, target


def set_staff_permissions(
    session: Session,
    actor: ExhibitorMembership,
    membership_id: int,
    permissions: Iterable[str],
) -> ExhibitorMembership:
    """Troca as permissões do funcionário. Com o vínculo travado, fecha os
    convites pendentes dele no espaço: a decisão mais recente prevalece, e
    um convite anterior não devolve uma permissão retirada.

    Conceder ou retirar a delegação é do responsável ([grantable_by]).
    Quem perde a delegação perde o portal, se não administrar outro espaço
    ativo (contas → sessões, depois do histórico)."""
    actor, target = _staff_target(session, actor, membership_id)
    granted = _grantable(actor, parse_permissions(permissions))
    was_delegate = portal_capable(target)
    _set_permissions(target, granted)
    target.granted_by_user_id = actor.user_id
    _close_pending_invitations(session, target.space_id, target.user.email)
    session.flush()
    _record(session, target, MembershipEventKind.PERMISSOES,
            actor_user_id=actor.user_id)
    session.flush()
    if was_delegate and not portal_capable(target):
        _revoke_portal_if_not_eligible(session, target.user_id)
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
    actor, target = _staff_target(session, actor, membership_id)
    was_delegate = portal_capable(target)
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
    if was_delegate and status != MembershipStatus.ATIVO:
        _revoke_portal_if_not_eligible(session, target.user_id)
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
