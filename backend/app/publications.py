"""Publicações dos expositores para o feed do comprador.

**Quem pode o quê** (sempre conferido aqui, a partir do vínculo em vigor
que `app/authz.py` já validou):

- `publicacoes.gerir`: cria e gerencia **todas** as publicações da empresa;
- `publicacoes.publicar`: cria e gerencia **só as próprias** (as que criou);
- sem nenhuma das duas: só consulta, se puder entrar no portal.

O responsável tem as duas pelo papel.

**Ciclo de vida:** rascunho → publicada → retirada (e de volta a publicada).
A exclusão é lógica e irreversível: a publicação some de todas as
listagens, as imagens são apagadas e o histórico continua.

**Imagens:** PNG ou JPEG, conferidos pelo conteúdo (nunca pela extensão ou
pelo tipo informado pelo navegador), com limite de tamanho, de dimensões e
de quantidade. Os arquivos ficam fora do banco, endereçados pelo SHA-256
(`PlanStorage`), numa pasta própria.
"""

from __future__ import annotations

import secrets
from collections.abc import Sequence
from dataclasses import dataclass

from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from .access_errors import AccessError
from .authz import ExhibitorContext
from .exhibitor_access import Permission
from .models import (
    ExhibitorMembership,
    Publication,
    PublicationComment,
    PublicationEvent,
    PublicationEventKind,
    PublicationImage,
    PublicationLike,
    PublicationStatus,
    utcnow,
)
from .storage import ImageError, ImageInfo, PlanStorage, _jpeg_info, _png_info

TITLE_MIN = 3
TITLE_MAX = 120
BODY_MAX = 2000
MAX_IMAGES = 6
MAX_IMAGE_BYTES = 5 * 1024 * 1024
MAX_IMAGE_SIDE = 6000

STATUS_LABELS = {
    PublicationStatus.RASCUNHO: "Rascunho",
    PublicationStatus.PUBLICADA: "Publicada",
    PublicationStatus.RETIRADA: "Retirada",
}
EVENT_LABELS = {
    PublicationEventKind.CRIADA: "Criada",
    PublicationEventKind.EDITADA: "Editada",
    PublicationEventKind.PUBLICADA: "Publicada",
    PublicationEventKind.RETIRADA: "Retirada de circulação",
    PublicationEventKind.EXCLUIDA: "Excluída",
}


def image_storage(root) -> PlanStorage:
    """Armazenamento das imagens das publicações (pasta própria)."""
    from pathlib import Path

    return PlanStorage(Path(root) / "publicacoes")


# ----------------------------------------------------------- permissões


def can_create(ctx: ExhibitorContext) -> bool:
    return ctx.has(Permission.PUBLICACOES_GERIR) or ctx.has(
        Permission.PUBLICACOES_PUBLICAR
    )


def can_manage(ctx: ExhibitorContext, publication: Publication) -> bool:
    if ctx.has(Permission.PUBLICACOES_GERIR):
        return True
    return (
        ctx.has(Permission.PUBLICACOES_PUBLICAR)
        and publication.author_membership_id == ctx.membership.id
    )


def _forbidden() -> AccessError:
    return AccessError(403, "forbidden", "Sem permissão para esta publicação.")


def _require_create(ctx: ExhibitorContext) -> None:
    if not can_create(ctx):
        raise AccessError(403, "forbidden", "Sem permissão para criar publicações.")


# ------------------------------------------------------------ validação


def clean_title(value: str | None) -> str:
    title = " ".join((value or "").split())
    if len(title) < TITLE_MIN:
        raise AccessError(422, "invalid_title",
                          f"O título precisa ter pelo menos {TITLE_MIN} caracteres.")
    if len(title) > TITLE_MAX:
        raise AccessError(422, "invalid_title",
                          f"O título pode ter no máximo {TITLE_MAX} caracteres.")
    return title


def clean_body(value: str | None) -> str:
    body = (value or "").replace("\r\n", "\n").strip()
    # Sem caracteres de controle (exceto quebra de linha e tabulação).
    body = "".join(ch for ch in body if ch in "\n\t" or ch >= " ")
    if len(body) > BODY_MAX:
        raise AccessError(422, "invalid_body",
                          f"A descrição pode ter no máximo {BODY_MAX} caracteres.")
    return body


def inspect_publication_image(data: bytes) -> ImageInfo:
    """Tipo e dimensões de uma imagem de publicação, ou [ImageError]."""
    if not data:
        raise ImageError("Escolha um arquivo de imagem.")
    if len(data) > MAX_IMAGE_BYTES:
        raise ImageError("Cada imagem pode ter no máximo 5 MB.")
    info = _png_info(data) or _jpeg_info(data)
    if info is None:
        raise ImageError("Formato não suportado: envie PNG ou JPEG.")
    if not (0 < info.width <= MAX_IMAGE_SIDE and 0 < info.height <= MAX_IMAGE_SIDE):
        raise ImageError(
            f"Dimensões inválidas: cada lado pode ter até {MAX_IMAGE_SIDE} pixels."
        )
    return info


# -------------------------------------------------------------- consulta


def _base_query(space_id: int):
    return select(Publication).where(
        Publication.space_id == space_id, Publication.deleted_at.is_(None)
    )


def get(session: Session, ctx: ExhibitorContext, public_id: str, *,
        lock: bool = False) -> Publication:
    """A publicação da empresa do contexto. De outra empresa, ou excluída,
    responde 404 (não revela nada)."""
    query = _base_query(ctx.space.id).where(Publication.public_id == public_id)
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    publication = session.scalar(query)
    if publication is None:
        raise AccessError(404, "not_found", "Publicação não encontrada.")
    return publication


def list_for(
    session: Session, ctx: ExhibitorContext, *,
    status: str | None = None, q: str | None = None, mine: bool = False,
) -> list[Publication]:
    query = _base_query(ctx.space.id)
    if status:
        try:
            query = query.where(Publication.status == PublicationStatus(status))
        except ValueError:
            pass
    if q and q.strip():
        term = f"%{q.strip().lower()}%"
        query = query.where(or_(func.lower(Publication.title).like(term),
                                func.lower(Publication.body).like(term)))
    if mine:
        query = query.where(Publication.author_membership_id == ctx.membership.id)
    return list(session.scalars(
        query.order_by(Publication.updated_at.desc(), Publication.id.desc())
    ))


def status_counts(session: Session, space_id: int) -> dict[str, int]:
    rows = session.execute(
        select(Publication.status, func.count())
        .where(Publication.space_id == space_id, Publication.deleted_at.is_(None))
        .group_by(Publication.status)
    ).all()
    counts = {s.value: 0 for s in PublicationStatus}
    for status, n in rows:
        counts[status.value] = n
    return counts


def history(session: Session, publication: Publication) -> list[PublicationEvent]:
    return list(session.scalars(
        select(PublicationEvent)
        .where(PublicationEvent.publication_id == publication.id)
        .order_by(PublicationEvent.id.desc())
    ))


@dataclass(frozen=True)
class Engagement:
    likes: int
    comments: int


def engagement(session: Session, publication_ids: Sequence[int]) -> dict[int, Engagement]:
    """Curtidas e comentários (não excluídos) por publicação."""
    if not publication_ids:
        return {}
    likes = dict(session.execute(
        select(PublicationLike.publication_id, func.count())
        .where(PublicationLike.publication_id.in_(publication_ids))
        .group_by(PublicationLike.publication_id)
    ).all())
    comments = dict(session.execute(
        select(PublicationComment.publication_id, func.count())
        .where(PublicationComment.publication_id.in_(publication_ids),
               PublicationComment.deleted_at.is_(None))
        .group_by(PublicationComment.publication_id)
    ).all())
    return {
        pid: Engagement(likes.get(pid, 0), comments.get(pid, 0))
        for pid in publication_ids
    }


# -------------------------------------------------------------- escritas


def _record(session: Session, publication: Publication, kind: PublicationEventKind,
            ctx: ExhibitorContext) -> None:
    session.add(PublicationEvent(publication_id=publication.id, kind=kind,
                                 actor_user_id=ctx.principal.user.id))


def create(session: Session, ctx: ExhibitorContext, title: str, body: str) -> Publication:
    _require_create(ctx)
    now = utcnow()
    publication = Publication(
        public_id=secrets.token_urlsafe(12),
        space_id=ctx.space.id,
        edition_id=ctx.space.edition_id,
        title=clean_title(title),
        body=clean_body(body),
        status=PublicationStatus.RASCUNHO,
        author_membership_id=ctx.membership.id,
        created_at=now,
        updated_at=now,
    )
    session.add(publication)
    session.flush()
    _record(session, publication, PublicationEventKind.CRIADA, ctx)
    return publication


def _managed(session: Session, ctx: ExhibitorContext, public_id: str) -> Publication:
    publication = get(session, ctx, public_id, lock=True)
    if not can_manage(ctx, publication):
        raise _forbidden()
    return publication


def update(session: Session, ctx: ExhibitorContext, public_id: str,
           title: str, body: str) -> Publication:
    publication = _managed(session, ctx, public_id)
    new_title, new_body = clean_title(title), clean_body(body)
    if (new_title, new_body) != (publication.title, publication.body):
        publication.title, publication.body = new_title, new_body
        publication.updated_at = utcnow()
        _record(session, publication, PublicationEventKind.EDITADA, ctx)
    return publication


def publish(session: Session, ctx: ExhibitorContext, public_id: str) -> Publication:
    publication = _managed(session, ctx, public_id)
    if publication.status == PublicationStatus.PUBLICADA:
        return publication
    now = utcnow()
    publication.status = PublicationStatus.PUBLICADA
    publication.published_at = now
    publication.withdrawn_at = None
    publication.updated_at = now
    _record(session, publication, PublicationEventKind.PUBLICADA, ctx)
    return publication


def withdraw(session: Session, ctx: ExhibitorContext, public_id: str) -> Publication:
    publication = _managed(session, ctx, public_id)
    if publication.status != PublicationStatus.PUBLICADA:
        raise AccessError(409, "not_published", "A publicação não está publicada.")
    now = utcnow()
    publication.status = PublicationStatus.RETIRADA
    publication.withdrawn_at = now
    publication.updated_at = now
    _record(session, publication, PublicationEventKind.RETIRADA, ctx)
    return publication


def delete(session: Session, ctx: ExhibitorContext, public_id: str,
           storage: PlanStorage) -> list[str]:
    """Exclusão lógica. Devolve os hashes das imagens que ficaram sem uso,
    para quem chama apagar os arquivos **depois** do commit."""
    publication = _managed(session, ctx, public_id)
    now = utcnow()
    publication.deleted_at = now
    publication.updated_at = now
    hashes = [image.sha256 for image in publication.images]
    publication.images.clear()
    _record(session, publication, PublicationEventKind.EXCLUIDA, ctx)
    session.flush()
    return unused_hashes(session, hashes)


def unused_hashes(session: Session, hashes: Sequence[str]) -> list[str]:
    if not hashes:
        return []
    in_use = set(session.scalars(
        select(PublicationImage.sha256).where(PublicationImage.sha256.in_(hashes))
    ))
    return [h for h in set(hashes) if h not in in_use]


def remove_files(storage: PlanStorage, hashes: Sequence[str]) -> None:
    for sha256 in hashes:
        try:
            storage.path_for(sha256).unlink(missing_ok=True)
        except OSError:
            pass  # arquivo órfão não compromete nada; nunca é servido


def add_image(session: Session, ctx: ExhibitorContext, public_id: str,
              data: bytes, storage: PlanStorage) -> PublicationImage:
    publication = _managed(session, ctx, public_id)
    if len(publication.images) >= MAX_IMAGES:
        raise AccessError(422, "too_many_images",
                          f"Cada publicação pode ter no máximo {MAX_IMAGES} imagens.")
    try:
        info = inspect_publication_image(data)
    except ImageError as error:
        raise AccessError(422, "invalid_image", str(error)) from error
    sha256 = storage.save(data)
    image = PublicationImage(
        position=(max((i.position for i in publication.images), default=-1) + 1),
        sha256=sha256, content_type=info.content_type, byte_size=len(data),
        width=info.width, height=info.height,
    )
    publication.images.append(image)
    publication.updated_at = utcnow()
    _record(session, publication, PublicationEventKind.EDITADA, ctx)
    session.flush()
    return image


def remove_image(session: Session, ctx: ExhibitorContext, public_id: str,
                 image_id: int) -> list[str]:
    publication = _managed(session, ctx, public_id)
    image = next((i for i in publication.images if i.id == image_id), None)
    if image is None:
        raise AccessError(404, "not_found", "Imagem não encontrada.")
    publication.images.remove(image)
    publication.updated_at = utcnow()
    _record(session, publication, PublicationEventKind.EDITADA, ctx)
    session.flush()
    return unused_hashes(session, [image.sha256])


def move_image(session: Session, ctx: ExhibitorContext, public_id: str,
               image_id: int, offset: int) -> None:
    publication = _managed(session, ctx, public_id)
    images = list(publication.images)
    index = next((n for n, i in enumerate(images) if i.id == image_id), None)
    if index is None:
        raise AccessError(404, "not_found", "Imagem não encontrada.")
    target = index + offset
    if not 0 <= target < len(images):
        return
    images[index], images[target] = images[target], images[index]
    for position, image in enumerate(images):
        image.position = position
    publication.updated_at = utcnow()


def author_name(publication: Publication) -> str:
    member: ExhibitorMembership = publication.author
    return member.user.name if member and member.user else "—"
