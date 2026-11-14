"""Moderação administrativa do feed (Painel Administrativo).

Reaproveita as publicações dos expositores (`app/publications.py`), sem
outro sistema de conteúdo:

- [moderate]: o administrador retira a publicação do feed, com
  justificativa. Ela fica `retirada` e **moderada** (`moderated_at`):
  o expositor continua vendo e editando, mas não consegue publicar de novo
  (`publications.publish` recusa).
- [release]: só o administrador libera, com justificativa. A publicação
  continua retirada; o expositor decide se publica de novo.

Cada ação grava o histórico (`publication_moderations`) e a trilha
administrativa, na mesma transação, com a publicação travada.
"""

from __future__ import annotations

from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from .edition_admin import audit
from .models import (
    AdminUser,
    Edition,
    ExhibitorSpace,
    Publication,
    PublicationModeration,
    PublicationStatus,
    utcnow,
)

REASON_MIN = 5
REASON_MAX = 1000


class ModerationError(ValueError):
    """Operação recusada; a mensagem é mostrada ao administrador."""


def _reason(value: str | None) -> str:
    reason = " ".join((value or "").split())
    if len(reason) < REASON_MIN:
        raise ModerationError("Escreva a justificativa (pelo menos 5 caracteres).")
    if len(reason) > REASON_MAX:
        raise ModerationError("A justificativa pode ter no máximo 1000 caracteres.")
    return reason


def search(
    session: Session, *, edition_id: int | None = None, space_id: int | None = None,
    status: str | None = None, moderated: str | None = None, q: str | None = None,
    limit: int = 200,
) -> list[Publication]:
    query = select(Publication).where(Publication.deleted_at.is_(None))
    if edition_id:
        query = query.where(Publication.edition_id == edition_id)
    if space_id:
        query = query.where(Publication.space_id == space_id)
    if status in {s.value for s in PublicationStatus}:
        query = query.where(Publication.status == PublicationStatus(status))
    if moderated == "sim":
        query = query.where(Publication.moderated_at.is_not(None))
    elif moderated == "nao":
        query = query.where(Publication.moderated_at.is_(None))
    if q and q.strip():
        term = f"%{q.strip().lower()[:100]}%"
        query = query.join(ExhibitorSpace, ExhibitorSpace.id == Publication.space_id).where(
            or_(func.lower(Publication.title).like(term),
                func.lower(Publication.body).like(term),
                func.lower(ExhibitorSpace.display_name).like(term)))
    return list(session.scalars(
        query.order_by(Publication.updated_at.desc(), Publication.id.desc()).limit(limit)))


def get(session: Session, public_id: str, *, lock: bool = False) -> Publication | None:
    query = select(Publication).where(Publication.public_id == public_id[:32],
                                      Publication.deleted_at.is_(None))
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    return session.scalar(query)


def history(session: Session, publication: Publication) -> list[PublicationModeration]:
    return list(session.scalars(
        select(PublicationModeration)
        .where(PublicationModeration.publication_id == publication.id)
        .order_by(PublicationModeration.id.desc())))


def _locked(session: Session, publication: Publication) -> Publication:
    locked = get(session, publication.public_id, lock=True)
    if locked is None:
        raise ModerationError("A publicação foi excluída pelo expositor.")
    return locked


def moderate(session: Session, publication: Publication, admin: AdminUser,
             reason: str) -> Publication:
    reason = _reason(reason)
    publication = _locked(session, publication)
    if publication.moderated_at is not None:
        raise ModerationError("A publicação já está retirada pela moderação.")
    now = utcnow()
    was_published = publication.status == PublicationStatus.PUBLICADA
    publication.status = PublicationStatus.RETIRADA
    if was_published:
        publication.withdrawn_at = now
    publication.moderated_at = now
    publication.moderation_reason = reason
    publication.updated_at = now
    session.add(PublicationModeration(publication_id=publication.id, action="retirada",
                                      reason=reason, admin_id=admin.id, created_at=now))
    edition = session.get(Edition, publication.edition_id)
    audit(session, admin, "publicacao_moderada",
          f"\"{publication.title}\" ({publication.space.display_name}) retirada do feed: "
          f"{reason}", edition=edition, details={"publicacao": publication.public_id})
    return publication


def release(session: Session, publication: Publication, admin: AdminUser,
            reason: str) -> Publication:
    reason = _reason(reason)
    publication = _locked(session, publication)
    if publication.moderated_at is None:
        raise ModerationError("A publicação não está retirada pela moderação.")
    now = utcnow()
    publication.moderated_at = None
    publication.moderation_reason = None
    publication.updated_at = now
    session.add(PublicationModeration(publication_id=publication.id, action="liberada",
                                      reason=reason, admin_id=admin.id, created_at=now))
    edition = session.get(Edition, publication.edition_id)
    audit(session, admin, "publicacao_liberada",
          f"\"{publication.title}\" ({publication.space.display_name}) liberada: {reason}",
          edition=edition, details={"publicacao": publication.public_id})
    return publication
