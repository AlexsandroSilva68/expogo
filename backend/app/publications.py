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

import io
import secrets
from collections.abc import Sequence
from dataclasses import dataclass

from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from . import access_validity as validity
from .access_errors import AccessError
from .authz import ExhibitorContext
from .exhibitor_access import Permission, effective_permissions
from .models import (
    Edition,
    EditionStatus,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipStatus,
    SpaceStatus,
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


_DECODE_ERROR = "A imagem está corrompida ou incompleta: envie outro arquivo."


def _decode_fully(data: bytes, info: ImageInfo) -> None:
    """Decodifica a imagem inteira (auditoria do painel, P2): um arquivo
    só com o cabeçalho válido, truncado ou com dados corrompidos é
    recusado. As dimensões já foram limitadas pelo cabeçalho antes daqui,
    então a decodificação não aloca mais que 6000 × 6000 pixels."""
    from PIL import Image, UnidentifiedImageError

    expected = {"image/png": "PNG", "image/jpeg": "JPEG"}[info.content_type]
    try:
        # `verify` confere a estrutura (no PNG, os CRCs dos blocos); a
        # imagem é reaberta para a decodificação completa (`load`).
        with Image.open(io.BytesIO(data)) as img:
            if img.format != expected or img.size != (info.width, info.height):
                raise ImageError(_DECODE_ERROR)
            img.verify()
        with Image.open(io.BytesIO(data)) as img:
            img.load()
    except ImageError:
        raise
    except (OSError, SyntaxError, ValueError, EOFError, UnidentifiedImageError,
            Image.DecompressionBombError) as error:
        raise ImageError(_DECODE_ERROR) from error


def inspect_publication_image(data: bytes) -> ImageInfo:
    """Tipo e dimensões de uma imagem de publicação, ou [ImageError]. A
    imagem é decodificada por inteiro antes de ser aceita."""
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
    _decode_fully(data, info)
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


def lock_writer(session: Session, ctx: ExhibitorContext) -> ExhibitorContext:
    """Revalida, **no momento da escrita**, a empresa, a edição, o vínculo
    e as permissões de quem escreve, com as linhas travadas (auditoria do
    painel, P1).

    O contexto da requisição foi conferido antes; uma revogação, suspensão
    ou retirada de permissão confirmada depois disso não pode deixar a
    escrita passar. Travas compartilhadas (`FOR SHARE`), relidas do banco,
    na ordem global das ações de acesso: **espaço → edição → vínculo**;
    a publicação vem depois, e a conta só no fim da requisição
    (reconferência da sessão). Toda decisão sobre o espaço ou o vínculo
    trava o espaço com `FOR NO KEY UPDATE` antes, o que conflita com esta
    trava: ou a decisão termina antes (e é vista aqui), ou espera esta
    escrita confirmar. Sem ciclos, porque a ordem é a mesma.

    Devolve um contexto novo, com as permissões relidas."""
    space = session.scalar(
        select(ExhibitorSpace).where(ExhibitorSpace.id == ctx.space.id)
        .with_for_update(read=True).execution_options(populate_existing=True))
    edition = session.scalar(
        select(Edition).where(Edition.id == space.edition_id)
        .with_for_update(read=True).execution_options(populate_existing=True)
    ) if space is not None else None
    membership = session.scalar(
        select(ExhibitorMembership).where(ExhibitorMembership.id == ctx.membership.id)
        .with_for_update(read=True).execution_options(populate_existing=True))
    if membership is not None:
        session.expire(membership, ["permission_rows"])
    if (space is None or membership is None
            or membership.status == MembershipStatus.REVOGADO
            or membership.user_id != ctx.principal.user.id):
        raise AccessError(404, "not_found", "Expositor não encontrado.")
    if space.status != SpaceStatus.ATIVO:
        raise AccessError(403, "space_unavailable", "Este expositor está indisponível.")
    # O prazo pode ter vencido entre a conferência da requisição e a escrita.
    validity.require_open(space)
    if membership.status != MembershipStatus.ATIVO:
        raise AccessError(403, "membership_suspended",
                          "O seu vínculo com este expositor está suspenso.")
    if edition is None or edition.status == EditionStatus.ARQUIVADA:
        raise AccessError(409, "edition_archived",
                          "A edição está arquivada: os expositores dela são só para consulta.")
    return ExhibitorContext(ctx.principal, space, membership,
                            effective_permissions(membership))


def _record(session: Session, publication: Publication, kind: PublicationEventKind,
            ctx: ExhibitorContext) -> None:
    session.add(PublicationEvent(publication_id=publication.id, kind=kind,
                                 actor_user_id=ctx.principal.user.id))


def create(session: Session, ctx: ExhibitorContext, title: str, body: str) -> Publication:
    ctx = lock_writer(session, ctx)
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
    ctx = lock_writer(session, ctx)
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
    if publication.moderated_at is not None:
        # Retirada pela moderação: só o administrador libera (Painel
        # Administrativo); o expositor não a devolve ao feed.
        raise AccessError(409, "moderated",
                          "Esta publicação foi retirada pela organização do evento e só "
                          "pode voltar ao feed depois de liberada por ela.")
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


def delete(session: Session, ctx: ExhibitorContext, public_id: str) -> None:
    """Exclusão lógica. As referências às imagens são apagadas; os
    **arquivos** ficam (ver [remove_image])."""
    publication = _managed(session, ctx, public_id)
    now = utcnow()
    publication.deleted_at = now
    publication.updated_at = now
    publication.images.clear()
    _record(session, publication, PublicationEventKind.EXCLUIDA, ctx)
    session.flush()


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
                 image_id: int) -> None:
    """Remove a imagem da publicação: só a referência no banco.

    O arquivo físico **não** é apagado (auditoria do painel, P1). Os
    arquivos são endereçados pelo conteúdo e compartilhados: conferir "sem
    uso" e depois apagar deixa uma janela em que outra publicação reutiliza
    o mesmo conteúdo (o envio encontra o arquivo pronto e só grava a
    referência), e o arquivo dela seria perdido. Entre um arquivo órfão e
    uma perda de dados, fica o órfão: ele nunca é servido, porque as rotas
    de imagem só servem uma referência válida de publicação visível."""
    publication = _managed(session, ctx, public_id)
    image = next((i for i in publication.images if i.id == image_id), None)
    if image is None:
        raise AccessError(404, "not_found", "Imagem não encontrada.")
    publication.images.remove(image)
    publication.updated_at = utcnow()
    _record(session, publication, PublicationEventKind.EDITADA, ctx)
    session.flush()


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
