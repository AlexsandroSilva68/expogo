"""Regras de negócio das edições: criação, duplicação e ciclo de vida.

Ficam fora das rotas para serem testadas sem HTTP. Nada aqui apaga dados:
uma edição sai de uso por **arquivamento**, nunca por exclusão.
"""

from __future__ import annotations

import re

from sqlalchemy import func, inspect, select
from sqlalchemy.orm import Session, object_session, selectinload

from .issues import Issue, revision_base

from .models import (
    AdminUser,
    Edition,
    EditionRevision,
    EditionStatus,
    Exhibitor,
    RevisionStatus,
    Stand,
)
from .revision_data import copy_revision_data

#: Formato do `editionId` (ADR-F53-001, D1).
SLUG_PATTERN = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
MAX_SLUG_LENGTH = 64
MAX_NAME_LENGTH = 120


class EditionError(ValueError):
    """Operação recusada; a mensagem é mostrada ao administrador."""


#: Transições manuais permitidas pelo painel. A edição passa a publicada
#: pela publicação de uma revisão (`app/publication.py`, Fase 7), nunca por
#: aqui.
TRANSITIONS: dict[EditionStatus, set[EditionStatus]] = {
    EditionStatus.RASCUNHO: {EditionStatus.EM_TESTE, EditionStatus.ARQUIVADA},
    EditionStatus.EM_TESTE: {EditionStatus.RASCUNHO, EditionStatus.ARQUIVADA},
    EditionStatus.PUBLICADA: {EditionStatus.ARQUIVADA},
    EditionStatus.ARQUIVADA: set(),
}


def _clean_name(name: str) -> str:
    name = (name or "").strip()
    if not name:
        raise EditionError("Informe o nome da edição.")
    if len(name) > MAX_NAME_LENGTH:
        raise EditionError(
            f"O nome pode ter no máximo {MAX_NAME_LENGTH} caracteres."
        )
    return name


def _clean_slug(session: Session, slug: str) -> str:
    slug = (slug or "").strip()
    if not SLUG_PATTERN.fullmatch(slug) or len(slug) > MAX_SLUG_LENGTH:
        raise EditionError(
            "Identificador inválido: use letras minúsculas, números e "
            "hífens (ex.: abcasa-2027)."
        )
    if session.scalar(select(Edition.id).where(Edition.slug == slug)):
        raise EditionError(f"Já existe uma edição com o identificador {slug}.")
    return slug


def create_edition(
    session: Session, *, slug: str, name: str, created_by: AdminUser | None
) -> Edition:
    """Edição nova em rascunho, já com a revisão 1 (vazia)."""
    edition = Edition(
        slug=_clean_slug(session, slug),
        name=_clean_name(name),
        status=EditionStatus.RASCUNHO,
        created_by_id=created_by.id if created_by else None,
    )
    edition.revisions.append(EditionRevision(package_version=1))
    session.add(edition)
    session.flush()
    return edition


def rename_edition(session: Session, edition: Edition, name: str) -> None:
    """Só o nome muda; o identificador é imutável (ADR D1)."""
    if edition.status == EditionStatus.ARQUIVADA:
        raise EditionError("Uma edição arquivada não pode ser alterada.")
    edition.name = _clean_name(name)
    session.flush()


def set_fair_dates(session: Session, edition: Edition, starts_on, ends_on) -> bool:
    """Primeiro e último dia da feira (datas locais). As duas juntas e
    coerentes (fim >= início). Não altera a validade dos acessos já
    definidos: o novo fim só vale como padrão das próximas habilitações e
    do botão "usar o padrão" de cada acesso. Devolve `False` se nada mudou."""
    if edition.status == EditionStatus.ARQUIVADA:
        raise EditionError("Uma edição arquivada não pode ser alterada.")
    if starts_on is None or ends_on is None:
        raise EditionError("Informe o primeiro e o último dia da feira.")
    if ends_on < starts_on:
        raise EditionError("O último dia da feira não pode ser antes do primeiro.")
    if (edition.fair_starts_on, edition.fair_ends_on) == (starts_on, ends_on):
        return False
    edition.fair_starts_on, edition.fair_ends_on = starts_on, ends_on
    session.flush()
    return True


def latest_revision(edition: Edition) -> EditionRevision | None:
    return edition.revisions[-1] if edition.revisions else None


def duplicate_edition(
    session: Session,
    source: Edition,
    *,
    slug: str,
    name: str,
    created_by: AdminUser | None,
) -> Edition:
    """Nova edição em rascunho a partir de [source].

    A revisão 1 da nova edição registra de qual revisão veio
    (`source_revision_id`) e recebe uma **cópia** dos dados dela (plantas,
    estandes, expositores, cópia do grafo e alinhamento, ver
    `copy_revision_data`): linhas novas, independentes. A edição de origem
    nunca é alterada.
    """
    edition = Edition(
        slug=_clean_slug(session, slug),
        name=_clean_name(name),
        status=EditionStatus.RASCUNHO,
        source_edition_id=source.id,
        created_by_id=created_by.id if created_by else None,
    )
    origin = latest_revision(source)
    edition.revisions.append(
        EditionRevision(
            package_version=1,
            source_revision_id=origin.id if origin else None,
        )
    )
    session.add(edition)
    session.flush()
    if origin is not None:
        copy_revision_data(session, origin, edition.revisions[0])
    return edition


def load_stand_links(revision: EditionRevision) -> None:
    """Carrega de uma vez os vínculos expositor ↔ estande da revisão
    (`Exhibitor.stands` e `Stand.exhibitors`), para que percorrê-los não
    custe uma consulta por cadastro e por estande. Não muda nenhum
    resultado: coleções já carregadas (inclusive com alterações ainda não
    gravadas) são mantidas como estão."""
    session = object_session(revision)
    if session is None:
        return
    # As coleções da revisão mantêm os objetos vivos: o mapa de identidades
    # só guarda referências fracas, e sem isso os vínculos carregados abaixo
    # seriam descartados antes do uso.
    exhibitors, stands = revision.exhibitors, revision.stands
    if all("stands" not in inspect(e).unloaded for e in exhibitors) and all(
        "exhibitors" not in inspect(s).unloaded for s in stands
    ):
        return  # já carregados nesta sessão
    session.scalars(
        select(Exhibitor)
        .where(Exhibitor.revision_id == revision.id)
        .options(selectinload(Exhibitor.stands))
    ).all()
    session.scalars(
        select(Stand)
        .where(Stand.revision_id == revision.id)
        .options(selectinload(Stand.exhibitors))
    ).all()


def publication_issues(edition: Edition) -> list[Issue]:
    """Pendências da revisão mais recente (ver [revision_issues])."""
    revision = latest_revision(edition)
    if revision is None:
        return []
    return revision_issues(object_session(edition), revision)


def revision_issues(session: Session, revision: EditionRevision) -> list[Issue]:
    """Pendências de publicação de [revision], com o endereço de cada tela
    que as resolve: expositores sem estande; estandes com expositores
    (destinos de rota) sem posição na planta, sem nó de chegada ou numa
    planta sem alinhamento válido com o grafo."""
    issues: list[Issue] = []
    load_stand_links(revision)
    base = revision_base(revision)
    sem_estande = [e for e in revision.exhibitors if not e.stands]
    if sem_estande:
        issues.append(Issue(
            f"{len(sem_estande)} expositor(es) sem estande vinculado.",
            f"{base}/expositores",
        ))
    # Estande com expositor é destino de rota: precisa estar na planta.
    sem_posicao = [
        s for s in revision.stands
        if s.exhibitors and (s.pos_x is None or s.pos_y is None)
    ]
    if sem_posicao:
        plan_ids = sorted({s.floor_plan_id for s in sem_posicao if s.floor_plan_id})
        issues.append(Issue(
            f"{len(sem_posicao)} estande(s) com expositores ainda sem "
            "posição na planta.",
            f"{base}/plantas/{plan_ids[0]}/posicionar?mostrar=sem"
            if plan_ids else f"{base}/plantas",
        ))
    from .arrival import navigation_blockers  # evita import circular

    issues.extend(navigation_blockers(session, revision))
    return issues


def publication_blockers(edition: Edition) -> list[str]:
    """Por que a revisão mais recente ainda não pode ser publicada (vazio =
    pode, sujeita à conferência do pacote na publicação; ver
    `publication.publication_problems`)."""
    from .publication import publication_problems  # evita import circular

    revision = latest_revision(edition)
    if revision is None:
        return ["A edição não tem revisões."]
    return publication_problems(object_session(edition), revision)


def change_status(
    session: Session, edition: Edition, target: EditionStatus
) -> None:
    if target not in TRANSITIONS[edition.status]:
        raise EditionError(
            f"Não é possível passar de {edition.status.value} para "
            f"{target.value}."
        )
    edition.status = target
    session.flush()


def count_editions(session: Session) -> int:
    return session.scalar(select(func.count(Edition.id))) or 0


def revision_status_label(status: RevisionStatus) -> str:
    return {
        RevisionStatus.RASCUNHO: "Rascunho",
        RevisionStatus.PUBLICADA: "Publicada",
        RevisionStatus.SUBSTITUIDA: "Substituída",
    }[status]


STATUS_LABELS = {
    EditionStatus.RASCUNHO: "Rascunho",
    EditionStatus.EM_TESTE: "Em teste",
    EditionStatus.PUBLICADA: "Publicada",
    EditionStatus.ARQUIVADA: "Arquivada",
}
