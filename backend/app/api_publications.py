"""Publicações do vendedor pelo aplicativo (`/api/v1/exhibitors/{space_id}/publicacoes`).

Mesmas regras do Painel dos Expositores, sem nenhuma repetida aqui:

- **Quem:** só a sessão do app (`mobile`), que exige conta com e-mail
  verificado, e só com vínculo **ativo** com a empresa, numa empresa ativa
  (`app/authz.py`).
- **O quê:** as permissões do vínculo, conferidas em `app/publications.py`
  no momento da escrita (`publicacoes.publicar` para as próprias,
  `publicacoes.gerir` para todas). Edição arquivada é só leitura.
- **Imagens:** as mesmas validações do portal (PNG/JPEG conferidos pelo
  conteúdo, decodificados por inteiro, 5 MB, 6000 px, até 6).

A criação grava a publicação, as imagens e, se pedido, a publicação no
feed numa **única transação**: qualquer erro desfaz tudo.
"""

# Sem `from __future__ import annotations`: o FastAPI resolve as anotações.
from typing import Annotated

from fastapi import APIRouter, Depends, File, Form, Path, Request, UploadFile

from . import publications as pubs
from .access_errors import AccessError
from .api_auth import _iso
from .api_common import API_PREFIX, ApiDb, require_exhibitor
from .authz import ExhibitorContext
from .models import Publication, SessionPurpose

router = APIRouter(prefix=API_PREFIX)

#: Consulta: qualquer vínculo ativo pelo app.
AppContext = Annotated[
    ExhibitorContext, Depends(require_exhibitor(SessionPurpose.MOBILE))
]
#: Escrita: bloqueada em edição arquivada (as permissões finas são
#: conferidas por `publications`, com as linhas travadas).
AppWriter = Annotated[
    ExhibitorContext,
    Depends(require_exhibitor(SessionPurpose.MOBILE, writable=True)),
]
PubId = Annotated[str, Path(max_length=32)]


def _payload(ctx: ExhibitorContext, p: Publication, engagement) -> dict[str, object]:
    counts = engagement.get(p.id, pubs.Engagement(0, 0))
    return {
        "id": p.public_id,
        "title": p.title,
        "body": p.body,
        "status": p.status.value,
        "moderated": p.moderated_at is not None,
        "published_at": _iso(p.published_at),
        "updated_at": _iso(p.updated_at),
        "images": len(p.images),
        "image_ids": [i.id for i in p.images],
        "mine": p.author_membership_id == ctx.membership.id,
        "can_manage": pubs.can_manage(ctx, p),
        "likes": counts.likes,
        "comments": counts.comments,
    }


@router.get("/exhibitors/{space_id}/publicacoes")
def list_publications(ctx: AppContext, db: ApiDb):
    """Quem gerencia todas vê todas; quem publica, as próprias."""
    mine = not ctx.has(pubs.Permission.PUBLICACOES_GERIR)
    items = pubs.list_for(db, ctx, mine=mine)
    engagement = pubs.engagement(db, [p.id for p in items])
    return {
        "space_id": ctx.space.public_id,
        "exhibitor_name": ctx.space.display_name,
        "edition": ctx.space.edition.slug,
        "can_create": pubs.can_create(ctx),
        "limits": {
            "title_max": pubs.TITLE_MAX, "body_max": pubs.BODY_MAX,
            "images": pubs.MAX_IMAGES, "image_bytes": pubs.MAX_IMAGE_BYTES,
        },
        "items": [_payload(ctx, p, engagement) for p in items],
    }


@router.post("/exhibitors/{space_id}/publicacoes", status_code=201)
async def create_publication(
    request: Request,
    ctx: AppWriter,
    db: ApiDb,
    titulo: Annotated[str, Form(max_length=pubs.TITLE_MAX * 2)],
    texto: Annotated[str, Form(max_length=pubs.BODY_MAX * 2)] = "",
    publicar: Annotated[bool, Form()] = False,
    imagens: Annotated[list[UploadFile] | None, File()] = None,
):
    files = imagens or []
    if len(files) > pubs.MAX_IMAGES:
        raise AccessError(422, "too_many_images",
                          f"Cada publicação pode ter no máximo {pubs.MAX_IMAGES} imagens.")
    datas: list[bytes] = []
    for upload in files:
        # Lê no máximo 1 byte além do limite: o excesso é recusado adiante.
        datas.append(await upload.read(pubs.MAX_IMAGE_BYTES + 1))
        await upload.close()
    publication = pubs.create(db, ctx, titulo, texto)
    storage = pubs.image_storage(request.app.state.settings.storage_dir)
    for data in datas:
        pubs.add_image(db, ctx, publication.public_id, data, storage)
    if publicar:
        pubs.publish(db, ctx, publication.public_id)
    db.flush()
    return _payload(ctx, publication, pubs.engagement(db, [publication.id]))


def _action(db, ctx: ExhibitorContext, pub_id: str, fn) -> dict[str, object]:
    publication = fn(db, ctx, pub_id)
    db.flush()
    return _payload(ctx, publication, pubs.engagement(db, [publication.id]))


@router.post("/exhibitors/{space_id}/publicacoes/{pub_id}/editar")
async def edit_publication(
    request: Request,
    ctx: AppWriter,
    db: ApiDb,
    pub_id: PubId,
    titulo: Annotated[str, Form(max_length=pubs.TITLE_MAX * 2)],
    texto: Annotated[str, Form(max_length=pubs.BODY_MAX * 2)] = "",
    remover: Annotated[list[int] | None, Form()] = None,
    imagens: Annotated[list[UploadFile] | None, File()] = None,
):
    """Edita pelo app: legenda (título e texto), fotos retiradas
    ([remover], ids) e fotos novas. Mesmas regras do painel: só quem pode
    gerir a publicação, e tudo numa transação."""
    datas: list[bytes] = []
    for upload in imagens or []:
        datas.append(await upload.read(pubs.MAX_IMAGE_BYTES + 1))
        await upload.close()
    publication = pubs.update(db, ctx, pub_id, titulo, texto)
    for image_id in remover or []:
        pubs.remove_image(db, ctx, pub_id, image_id)
    storage = pubs.image_storage(request.app.state.settings.storage_dir)
    for data in datas:
        pubs.add_image(db, ctx, pub_id, data, storage)
    db.flush()
    return _payload(ctx, publication, pubs.engagement(db, [publication.id]))


@router.post("/exhibitors/{space_id}/publicacoes/{pub_id}/publicar")
def publish_publication(ctx: AppWriter, db: ApiDb, pub_id: PubId):
    return _action(db, ctx, pub_id, pubs.publish)


@router.post("/exhibitors/{space_id}/publicacoes/{pub_id}/retirar")
def withdraw_publication(ctx: AppWriter, db: ApiDb, pub_id: PubId):
    return _action(db, ctx, pub_id, pubs.withdraw)


@router.delete("/exhibitors/{space_id}/publicacoes/{pub_id}", status_code=204)
def delete_publication(ctx: AppWriter, db: ApiDb, pub_id: PubId):
    pubs.delete(db, ctx, pub_id)

