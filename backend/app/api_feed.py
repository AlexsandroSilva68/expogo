"""API do feed do comprador e do recebimento de métricas (`/api/v1`).

Contrato para o app Flutter, que ainda **não** consome estas rotas (o app
será instrumentado numa etapa posterior):

- ``GET  /feed/{edicao}``: publicações publicadas de expositores ativos da
  edição, da mais recente para a mais antiga (`limit`, `before`). **Só com
  a sessão do app** (sem ela, 401): o feed é para quem tem conta.
- ``GET  /feed/{edicao}/publicacoes/{id}``: detalhe (sessão obrigatória).
- ``GET  /feed/imagens/{image_id}``: imagem de uma publicação visível
  (sessão obrigatória; o id é sequencial, então não é público).
- ``POST/DELETE /feed/publicacoes/{id}/curtida``: curtir e desfazer
  (sessão do app obrigatória).
- ``GET  /feed/publicacoes/{id}/comentarios``: comentários (públicos, sem
  e-mail: só o nome público, ou "Visitante").
- ``POST /feed/publicacoes/{id}/comentarios`` e ``DELETE
  .../comentarios/{comment_id}``: comentar e apagar o próprio comentário
  (sessão do app obrigatória).
- ``POST /metricas/{edicao}/eventos``: lote de eventos de navegação e
  interação ([app/metrics.py]), com a sessão do app (sem ela, 401).

**Identidade do comprador.** Curtir e comentar exigem a sessão do app
(`Authorization: Bearer`, finalidade `mobile`) de uma conta verificada,
o mesmo mecanismo das contas externas (F6.1). Não se aceita e-mail nem
identificador informado pelo cliente como prova de identidade. O envio de
métricas também exige essa sessão, mas os eventos gravados não
identificam o visitante.

Cada item traz o necessário para a ação "Como chegar": o código do
expositor no pacote (`exhibitor.code`, o mesmo id do catálogo do app) e
os estandes, com o nó de chegada quando definido.
"""

# Sem `from __future__ import annotations` (ver app/api_common.py).
from datetime import timedelta
from typing import Annotated

from fastapi import APIRouter, Query, Request
from fastapi.responses import FileResponse, Response
from pydantic import Field
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from . import account_throttle as throttle
from . import metrics
from . import publications as pubs
from .access_errors import AccessError
from .api_auth import _iso
from .api_common import API_PREFIX, ApiDb, Body, MobileSession, client_ip
from .authz import Principal, authenticate_bearer
from .exhibitor_access import linked_exhibitor
from .models import (
    Edition,
    EditionRevision,
    ExhibitorSpace,
    Publication,
    PublicationComment,
    PublicationImage,
    PublicationLike,
    PublicationSave,
    PublicationStatus,
    RevisionStatus,
    SessionPurpose,
    SpaceStatus,
    utcnow,
)

router = APIRouter(prefix=API_PREFIX)

COMMENT_MAX = 500
#: Reações da feira, na ordem da barra do app. A primeira é a do toque curto.
REACTIONS = ("curtir", "amei", "quero_ver", "parabens", "uau")
COMMENT_USER = throttle.Rule("comentario_conta", 20, timedelta(minutes=10))
FEED_MAX = 50


# ------------------------------------------------------------- consultas


def _edition(db: Session, slug: str) -> Edition:
    edition = db.scalar(select(Edition).where(Edition.slug == slug))
    if edition is None:
        raise AccessError(404, "edition_not_found", "Edição não encontrada.")
    return edition


def _visible():
    """Condições de uma publicação visível no feed: publicada, não
    excluída, de um expositor **ativo** (habilitado e não suspenso)."""
    return (
        Publication.status == PublicationStatus.PUBLICADA,
        Publication.deleted_at.is_(None),
        ExhibitorSpace.status == SpaceStatus.ATIVO,
    )


def _visible_publication(db: Session, public_id: str) -> Publication:
    publication = db.scalar(
        select(Publication)
        .join(ExhibitorSpace, ExhibitorSpace.id == Publication.space_id)
        .where(Publication.public_id == public_id, *_visible())
    )
    if publication is None:
        raise AccessError(404, "not_found", "Publicação não encontrada.")
    return publication


def reference_revision(db: Session, edition_id: int) -> EditionRevision | None:
    """A revisão publicada da edição (a do pacote que o app usa); sem ela,
    a mais recente."""
    published = db.scalar(select(EditionRevision).where(
        EditionRevision.edition_id == edition_id,
        EditionRevision.status == RevisionStatus.PUBLICADA))
    return published or db.scalar(
        select(EditionRevision).where(EditionRevision.edition_id == edition_id)
        .order_by(EditionRevision.package_version.desc()).limit(1))


def exhibitor_card(db: Session, space: ExhibitorSpace,
                   revision: EditionRevision | None, *,
                   fallback: EditionRevision | None = None,
                   app_codes: set[str] | None = None) -> dict[str, object]:
    """O expositor da publicação, pela associação da revisão publicada.

    [fallback]: a revisão em preparação. Sem associação na publicada (ex.:
    os cadastros entraram depois da publicação), usa a dela, **só** se o
    código existir no pacote que o app já usa ([app_codes]): assim o "Como
    chegar" acha o expositor no catálogo do aparelho, e nunca aponta para
    um código que o app não conhece."""
    exhibitor = linked_exhibitor(db, space, revision) if revision else None
    if exhibitor is None and fallback is not None and app_codes:
        candidate = linked_exhibitor(db, space, fallback)
        if candidate is not None and candidate.external_code in app_codes:
            exhibitor = candidate
    stands = sorted(exhibitor.stands, key=lambda s: s.code) if exhibitor else []
    return {
        "space_id": space.public_id,
        "name": exhibitor.name if exhibitor else space.display_name,
        "category": exhibitor.category if exhibitor else None,
        # Id do expositor no catálogo do app ("Como chegar").
        "code": exhibitor.external_code if exhibitor else None,
        "stands": [
            {"code": s.code, "label": s.label, "arrival_node_id": s.arrival_node_id}
            for s in stands
        ],
    }


def _image_payload(image: PublicationImage) -> dict[str, object]:
    return {
        "id": image.id,
        "url": f"{API_PREFIX}/feed/imagens/{image.id}",
        "width": image.width,
        "height": image.height,
        "content_type": image.content_type,
    }


def _item(db: Session, publication: Publication, revision, engagement,
          liked: bool | None, reactions: dict | None = None,
          mine: str | None = None, *, ctx: "_FeedContext | None" = None) -> dict[str, object]:
    counts = engagement.get(publication.id, pubs.Engagement(0, 0))
    ctx = ctx or _FeedContext()
    return {
        "id": publication.public_id,
        "title": publication.title,
        "body": publication.body,
        "published_at": _iso(publication.published_at),
        "images": [_image_payload(i) for i in publication.images],
        "exhibitor": exhibitor_card(db, publication.space, revision,
                                    fallback=ctx.fallback, app_codes=ctx.app_codes),
        "likes": counts.likes,
        "comments": counts.comments,
        "liked_by_me": liked,
        # Reações por tipo (só as que têm registro) e a da conta (ou
        # `null`; sem sessão, também `null`).
        "reactions": (reactions or {}).get(publication.id, {}),
        "my_reaction": mine,
        # Sem sessão: `null`.
        "saved_by_me": None if ctx.user_id is None else publication.id in ctx.saved,
        # Publicação escrita por esta conta (o app mostra editar/excluir;
        # o servidor confere de novo em cada operação).
        "mine": None if ctx.user_id is None else publication.id in ctx.authored,
    }


class _FeedContext:
    """O que vale para a página inteira do feed: a revisão em preparação e
    os códigos do pacote do app (para o "Como chegar"), e o que a conta
    salvou e escreveu."""

    def __init__(self, fallback=None, app_codes=None, user_id=None,
                 saved=frozenset(), authored=frozenset()):
        self.fallback, self.app_codes = fallback, app_codes
        self.user_id, self.saved, self.authored = user_id, saved, authored


def _feed_context(request: Request, db: Session, edition: Edition,
                  principal: Principal | None, ids: list[int]) -> _FeedContext:
    from . import dashboard_insights
    from .editions import latest_revision
    from .models import ExhibitorMembership

    _rev, _exp, counts = dashboard_insights._published(
        db, getattr(request.app.state, "plan_storage", None), edition)
    codes = {code for code, _n, _c in counts["catalog"]} if counts else None
    latest = latest_revision(edition)
    saved = authored = frozenset()
    user_id = principal.user.id if principal else None
    if user_id is not None and ids:
        saved = frozenset(db.scalars(select(PublicationSave.publication_id).where(
            PublicationSave.user_id == user_id, PublicationSave.publication_id.in_(ids))))
        authored = frozenset(db.scalars(
            select(Publication.id)
            .join(ExhibitorMembership,
                  ExhibitorMembership.id == Publication.author_membership_id)
            .where(Publication.id.in_(ids), ExhibitorMembership.user_id == user_id)))
    return _FeedContext(latest, codes, user_id, saved, authored)


def _reaction_counts(db: Session, ids: list[int]) -> dict[int, dict[str, int]]:
    out: dict[int, dict[str, int]] = {}
    if not ids:
        return out
    for pid, kind, n in db.execute(
        select(PublicationLike.publication_id, PublicationLike.kind, func.count())
        .where(PublicationLike.publication_id.in_(ids))
        .group_by(PublicationLike.publication_id, PublicationLike.kind)
    ).all():
        out.setdefault(pid, {})[kind] = n
    return out


def _my_reactions(db: Session, principal: Principal | None, ids: list[int]) -> dict[int, str]:
    if principal is None or not ids:
        return {}
    return dict(db.execute(select(PublicationLike.publication_id, PublicationLike.kind).where(
        PublicationLike.user_id == principal.user.id,
        PublicationLike.publication_id.in_(ids))).all())


def _optional_principal(request: Request, db: Session) -> Principal | None:
    """Sessão do app, se enviada e válida. Uma sessão inválida não impede a
    leitura pública; só deixa `liked_by_me` vazio."""
    header = request.headers.get("authorization")
    if not header:
        return None
    try:
        return authenticate_bearer(db, header, (SessionPurpose.MOBILE,))
    except AccessError:
        return None


def _liked_set(db: Session, principal: Principal | None, ids: list[int]) -> set[int] | None:
    if principal is None:
        return None
    if not ids:
        return set()
    return set(db.scalars(select(PublicationLike.publication_id).where(
        PublicationLike.user_id == principal.user.id,
        PublicationLike.publication_id.in_(ids))))


# ---------------------------------------------------------------- rotas


@router.get("/feed/{edition_slug}")
def feed(
    edition_slug: str, request: Request, principal: MobileSession, db: ApiDb,
    limit: Annotated[int, Query(ge=1, le=FEED_MAX)] = 20,
    before: Annotated[str | None, Query(max_length=32)] = None,
):
    edition = _edition(db, edition_slug)
    query = (
        select(Publication)
        .join(ExhibitorSpace, ExhibitorSpace.id == Publication.space_id)
        .where(Publication.edition_id == edition.id, *_visible())
    )
    if before:
        anchor = db.scalar(select(Publication).where(
            Publication.public_id == before, Publication.edition_id == edition.id))
        if anchor is None or anchor.published_at is None:
            raise AccessError(422, "invalid_cursor", "Cursor inválido.")
        query = query.where(
            (Publication.published_at < anchor.published_at)
            | ((Publication.published_at == anchor.published_at)
               & (Publication.id < anchor.id)))
    rows = list(db.scalars(
        query.order_by(Publication.published_at.desc(), Publication.id.desc())
        .limit(limit + 1)))
    page, more = rows[:limit], len(rows) > limit
    revision = reference_revision(db, edition.id)
    ids = [p.id for p in page]
    engagement = pubs.engagement(db, ids)
    liked = _liked_set(db, principal, ids)
    reactions, mine = _reaction_counts(db, ids), _my_reactions(db, principal, ids)
    ctx = _feed_context(request, db, edition, principal, ids)
    return {
        "edition": edition.slug,
        "items": [_item(db, p, revision, engagement,
                        None if liked is None else p.id in liked,
                        reactions, mine.get(p.id), ctx=ctx) for p in page],
        "next_before": page[-1].public_id if more and page else None,
    }


@router.get("/feed/{edition_slug}/publicacoes/{publication_id}")
def feed_detail(edition_slug: str, publication_id: str, request: Request,
                principal: MobileSession, db: ApiDb):
    edition = _edition(db, edition_slug)
    publication = _visible_publication(db, publication_id)
    if publication.edition_id != edition.id:
        raise AccessError(404, "not_found", "Publicação não encontrada.")
    engagement = pubs.engagement(db, [publication.id])
    liked = _liked_set(db, principal, [publication.id])
    return _item(db, publication, reference_revision(db, edition.id), engagement,
                 None if liked is None else publication.id in liked,
                 _reaction_counts(db, [publication.id]),
                 _my_reactions(db, principal, [publication.id]).get(publication.id),
                 ctx=_feed_context(request, db, edition, principal, [publication.id]))


@router.get("/feed/{edition_slug}/salvos")
def saved_feed(edition_slug: str, request: Request, principal: MobileSession, db: ApiDb):
    """As publicações que a conta salvou, nesta edição (ainda visíveis),
    das salvas mais recentemente para as mais antigas."""
    edition = _edition(db, edition_slug)
    rows = list(db.scalars(
        select(Publication)
        .join(PublicationSave, PublicationSave.publication_id == Publication.id)
        .join(ExhibitorSpace, ExhibitorSpace.id == Publication.space_id)
        .where(PublicationSave.user_id == principal.user.id,
               Publication.edition_id == edition.id, *_visible())
        .order_by(PublicationSave.created_at.desc()).limit(FEED_MAX)))
    ids = [p.id for p in rows]
    liked = _liked_set(db, principal, ids)
    reactions, mine = _reaction_counts(db, ids), _my_reactions(db, principal, ids)
    ctx = _feed_context(request, db, edition, principal, ids)
    revision = reference_revision(db, edition.id)
    engagement = pubs.engagement(db, ids)
    return {"edition": edition.slug, "next_before": None,
            "items": [_item(db, p, revision, engagement, p.id in liked, reactions,
                            mine.get(p.id), ctx=ctx) for p in rows]}


@router.post("/feed/publicacoes/{publication_id}/salvar")
def save_publication(publication_id: str, principal: MobileSession, db: ApiDb):
    publication = _visible_publication(db, publication_id)
    if db.get(PublicationSave, (publication.id, principal.user.id)) is None:
        try:
            with db.begin_nested():
                db.add(PublicationSave(publication_id=publication.id,
                                       user_id=principal.user.id, created_at=utcnow()))
                db.flush()
        except IntegrityError:
            pass  # salva ao mesmo tempo por outra requisição da mesma conta
    return {"saved": True}


@router.delete("/feed/publicacoes/{publication_id}/salvar")
def unsave_publication(publication_id: str, principal: MobileSession, db: ApiDb):
    publication = _visible_publication(db, publication_id)
    row = db.get(PublicationSave, (publication.id, principal.user.id))
    if row is not None:
        db.delete(row)
        db.flush()
    return {"saved": False}


def image_response(request: Request, image: PublicationImage, *, public: bool) -> Response:
    storage = pubs.image_storage(request.app.state.settings.storage_dir)
    path = storage.path_for(image.sha256)
    if not path.exists():
        raise AccessError(404, "not_found", "Imagem não encontrada.")
    return FileResponse(
        path, media_type=image.content_type,
        headers={
            "X-Content-Type-Options": "nosniff",
            "Content-Security-Policy": "default-src 'none'; sandbox",
            "Content-Disposition": "inline",
            "Cache-Control": "public, max-age=3600" if public else "private, no-store",
        },
    )


@router.get("/feed/imagens/{image_id}")
def feed_image(image_id: int, request: Request, principal: MobileSession, db: ApiDb):
    # Só com a conta (o id da imagem é sequencial): sem cache público.
    image = db.get(PublicationImage, image_id)
    if image is None:
        raise AccessError(404, "not_found", "Imagem não encontrada.")
    _visible_publication(db, image.publication.public_id)
    return image_response(request, image, public=False)


class ReactionBody(Body):
    reacao: str = Field(default="curtir", max_length=20)


@router.post("/feed/publicacoes/{publication_id}/curtida")
def like(publication_id: str, principal: MobileSession, db: ApiDb,
         body: ReactionBody | None = None):
    """Reage à publicação (sem corpo: `curtir`). Reagir de novo com outro
    tipo troca a reação; continua uma por conta e publicação."""
    kind = (body.reacao if body else "curtir")
    if kind not in REACTIONS:
        raise AccessError(422, "invalid_reaction", "Reação desconhecida.")
    publication = _visible_publication(db, publication_id)
    existing = db.get(PublicationLike, (publication.id, principal.user.id))
    if existing is not None:
        existing.kind = kind
        db.flush()
    if not _liked(db, publication.id, principal.user.id):
        try:
            with db.begin_nested():
                db.add(PublicationLike(publication_id=publication.id,
                                       user_id=principal.user.id, kind=kind))
                db.flush()
        except IntegrityError:
            # Só a duplicidade esperada (curtida simultânea da mesma conta)
            # é tolerada; confirmada abaixo. Outra falha do banco não é
            # capturada aqui e vira erro (auditoria do painel, P2).
            pass
        if not _liked(db, publication.id, principal.user.id):
            raise AccessError(
                409, "concurrent_change",
                "Não foi possível registrar a curtida. Tente novamente.",
            )
    return {"liked": True, "likes": _likes(db, publication.id), "reaction": kind,
            "reactions": _reaction_counts(db, [publication.id]).get(publication.id, {})}


def _liked(db: Session, publication_id: int, user_id: int) -> bool:
    """Lido do banco (não da memória da sessão)."""
    return db.scalar(select(PublicationLike.user_id).where(
        PublicationLike.publication_id == publication_id,
        PublicationLike.user_id == user_id)) is not None


@router.delete("/feed/publicacoes/{publication_id}/curtida")
def unlike(publication_id: str, principal: MobileSession, db: ApiDb):
    publication = _visible_publication(db, publication_id)
    row = db.get(PublicationLike, (publication.id, principal.user.id))
    if row is not None:
        db.delete(row)
        db.flush()
    return {"liked": False, "likes": _likes(db, publication.id), "reaction": None,
            "reactions": _reaction_counts(db, [publication.id]).get(publication.id, {})}


def _likes(db: Session, publication_id: int) -> int:
    return db.scalar(select(func.count()).select_from(PublicationLike).where(
        PublicationLike.publication_id == publication_id)) or 0


def _comment_payload(comment: PublicationComment, me: Principal | None) -> dict[str, object]:
    return {
        "id": comment.id,
        # O nome público, se a pessoa escolheu um; senão, o nome da conta.
        "author": comment.user.public_name or comment.user.name or "Visitante",
        "body": comment.body,
        "created_at": _iso(comment.created_at),
        "mine": None if me is None else comment.user_id == me.user.id,
    }


@router.get("/feed/publicacoes/{publication_id}/comentarios")
def comments(
    publication_id: str, request: Request, db: ApiDb,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
):
    publication = _visible_publication(db, publication_id)
    me = _optional_principal(request, db)
    rows = db.scalars(
        select(PublicationComment)
        .where(PublicationComment.publication_id == publication.id,
               PublicationComment.deleted_at.is_(None))
        .order_by(PublicationComment.created_at.desc(), PublicationComment.id.desc())
        .limit(limit))
    return {"comments": [_comment_payload(c, me) for c in rows]}


class CommentBody(Body):
    body: str = Field(min_length=1, max_length=COMMENT_MAX)


@router.post("/feed/publicacoes/{publication_id}/comentarios", status_code=201)
def comment(publication_id: str, body: CommentBody, principal: MobileSession, db: ApiDb):
    publication = _visible_publication(db, publication_id)
    text = " ".join(body.body.split())
    if not text:
        raise AccessError(422, "invalid_comment", "Escreva o comentário.")
    key = str(principal.user.id)
    if throttle.is_blocked(db, (COMMENT_USER, key)):
        raise AccessError(429, "too_many_requests",
                          "Muitos comentários em pouco tempo. Tente mais tarde.")
    throttle.record(db, (COMMENT_USER, key))
    row = PublicationComment(publication_id=publication.id, user_id=principal.user.id,
                             body=text, created_at=utcnow())
    db.add(row)
    db.flush()
    return _comment_payload(row, principal)


@router.delete("/feed/publicacoes/{publication_id}/comentarios/{comment_id}",
               status_code=204)
def delete_comment(publication_id: str, comment_id: int, principal: MobileSession,
                   db: ApiDb):
    publication = _visible_publication(db, publication_id)
    row = db.get(PublicationComment, comment_id)
    if (row is None or row.publication_id != publication.id
            or row.deleted_at is not None):
        raise AccessError(404, "not_found", "Comentário não encontrado.")
    if row.user_id != principal.user.id:
        raise AccessError(403, "forbidden", "Só é possível apagar o próprio comentário.")
    row.deleted_at = utcnow()
    return Response(status_code=204)


class EventsBody(Body):
    events: list[dict] = Field(max_length=metrics.MAX_BATCH)


@router.post("/metricas/{edition_slug}/eventos")
def ingest_events(edition_slug: str, body: EventsBody, request: Request, db: ApiDb,
                  principal: MobileSession):
    """Exige a sessão do app (`Authorization: Bearer`, finalidade `mobile`,
    conta verificada). Sem ela, 401: nenhum evento anônimo é aceito como
    métrica. A conta não é gravada nos eventos."""
    result = metrics.ingest(db, edition_slug, body.events, client_ip(request),
                            principal.user.id)
    return result.payload()
