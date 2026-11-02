"""Acesso dos expositores no painel (F6.2 / E3): só consulta.

Duas páginas no nível da edição (os espaços pertencem à edição, não à
revisão):

- ``GET /admin/edicoes/{edition_id}/acessos``: lista, com busca, filtro
  por situação e contadores;
- ``GET /admin/edicoes/{edition_id}/acessos/{public_id}``: detalhe de um
  espaço.

Só para o administrador global logado (`Admin`). Nenhuma rota altera dados
(as ações ficam para a E4). Um espaço de outra edição dá 404. As respostas
têm `Cache-Control: no-store` (trazem e-mails). Nada daqui mostra tokens
ou hashes: as consultas (`app/space_overview.py`) nem os carregam.
"""

from __future__ import annotations

from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import HTMLResponse, Response

from . import space_overview as overview
from .access_errors import AccessError
from .models import EditionStatus, SpaceStatus
from .web import Admin, Db, _edition_or_404, _render

router = APIRouter(prefix="/admin/edicoes/{edition_id}/acessos")

STATUS_LABELS = {
    SpaceStatus.ATIVO: "Ativo",
    SpaceStatus.PENDENTE: "Pendente",
    SpaceStatus.SUSPENSO: "Suspenso",
}
INVITATION_LABELS = {
    "pendente": "Pendente",
    "expirado": "Expirado",
    "revogado": "Revogado",
    "aceito": "Aceito",
}
ROLE_LABELS = {"responsavel": "Acesso principal", "funcionario": "Funcionário"}
MEMBER_LABELS = {"ativo": "Ativo", "suspenso": "Suspenso", "revogado": "Revogado"}
PERMISSION_LABELS = {
    "equipe.gerir": "Gerir equipe",
    "publicacoes.publicar": "Publicar",
    "publicacoes.gerir": "Gerir publicações",
    "estatisticas.ver": "Ver estatísticas",
}
EVENT_LABELS = {
    "criado": "Espaço criado",
    "associado": "Cadastro associado",
    "desassociado": "Associação desfeita",
    "habilitado": "Habilitado",
    "suspenso": "Suspenso",
    "reabilitado": "Reabilitado",
    "convite_emitido": "Convite de acesso principal emitido",
    "convite_reemitido": "Convite de acesso principal reemitido",
    "convite_revogado": "Convite de acesso principal revogado",
    "acesso_revogado": "Acesso principal revogado",
}
DELIVERY_LABELS = {"manual": "entrega manual", "email": "e-mail"}

_LABELS = {
    "status_labels": STATUS_LABELS,
    "invitation_labels": INVITATION_LABELS,
    "role_labels": ROLE_LABELS,
    "member_labels": MEMBER_LABELS,
    "permission_labels": PERMISSION_LABELS,
    "event_labels": EVENT_LABELS,
    "delivery_labels": DELIVERY_LABELS,
}


def _no_store(response: Response) -> Response:
    response.headers["Cache-Control"] = "no-store"
    return response


@router.get("", response_class=HTMLResponse)
def spaces_list(
    request: Request,
    edition_id: int,
    db: Db,
    admin: Admin,
    q: str = "",
    situacao: str = "",
) -> Response:
    edition = _edition_or_404(db, edition_id)
    status = SpaceStatus(situacao) if situacao in {s.value for s in SpaceStatus} else None
    query = " ".join(q.split())[:100]
    data = overview.access_overview(db, edition, query=query, status=status)
    return _no_store(_render(
        request,
        "spaces_list.html",
        {
            "edition": edition,
            "data": data,
            "query": query,
            "situacao": status.value if status else "",
            "archived": edition.status == EditionStatus.ARQUIVADA,
            "statuses": list(SpaceStatus),
            **_LABELS,
        },
        admin=admin,
    ))


@router.get("/{public_id}", response_class=HTMLResponse)
def space_detail(
    request: Request,
    edition_id: int,
    public_id: str,
    db: Db,
    admin: Admin,
) -> Response:
    edition = _edition_or_404(db, edition_id)
    try:
        detail = overview.space_detail(db, edition, public_id[:64])
    except AccessError:
        raise HTTPException(
            status_code=404, detail="Expositor não encontrado nesta edição."
        ) from None
    return _no_store(_render(
        request,
        "space_detail.html",
        {
            "edition": edition,
            "detail": detail,
            "archived": edition.status == EditionStatus.ARQUIVADA,
            **_LABELS,
        },
        admin=admin,
    ))
