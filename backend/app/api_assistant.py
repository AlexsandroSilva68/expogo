"""API do assistente "Pergunte" do app (`/api/v1`).

- ``POST /assistente/{edicao}`` com ``{"pergunta": "..."}``: resposta em
  texto curto e os lugares da base (expositores e pontos de interesse) que
  a respondem, já conferidos contra a base publicada da edição.

Não exige conta: quem usa o app sem conta também pergunta. O limite por IP
contém abuso e custo. Sem chave do provedor configurada
(`EXPOGO_GEMINI_API_KEY`), responde 503 — nunca simula uma resposta.
"""

# Sem `from __future__ import annotations` (ver app/api_common.py).
import logging
from datetime import timedelta

from fastapi import APIRouter, Request
from pydantic import Field

from . import account_throttle as throttle
from . import assistant
from .access_errors import AccessError
from .api_common import API_PREFIX, ApiDb, Body, client_ip
from .api_packages import _published
from .models import Edition
from .package_export import FOLDER, PackageError, load_files

router = APIRouter(prefix=API_PREFIX)
log = logging.getLogger("expogo.assistente")

ASK_IP = throttle.Rule("assistente_ip", 30, timedelta(hours=1))

#: Base já lida, por pacote publicado (o pacote é imutável).
_catalogs: dict[str, assistant.Catalog] = {}


class AskBody(Body):
    pergunta: str = Field(min_length=1, max_length=assistant.MAX_QUESTION)


def load_catalog(request: Request, db, slug: str) -> assistant.Catalog:
    """A base do pacote publicado da edição [slug]."""
    revision, export = _published(db, slug)
    cached = _catalogs.get(export.package_hash)
    if cached is not None:
        return cached
    wanted = {f"{FOLDER}/expositores.csv", f"{FOLDER}/pois.csv"}
    inventory = {p: info for p, info in export.files.items() if p in wanted}
    if f"{FOLDER}/expositores.csv" not in inventory:
        raise AccessError(404, "not_found", "Base da feira não encontrada.")
    try:
        files = load_files(request.app.state.plan_storage, inventory)
    except PackageError:
        raise AccessError(404, "not_found", "Base da feira não encontrada.") from None
    edition = db.get(Edition, revision.edition_id)
    catalog = assistant.build_catalog(
        edition.name if edition else slug,
        files[f"{FOLDER}/expositores.csv"],
        files.get(f"{FOLDER}/pois.csv"),
    )
    _catalogs[export.package_hash] = catalog
    return catalog


@router.post("/assistente/{slug}")
def ask(slug: str, body: AskBody, request: Request, db: ApiDb) -> dict[str, object]:
    model = request.app.state.assistant_model
    if model is None:
        raise AccessError(
            503, "assistant_unavailable",
            "O assistente ainda não está disponível nesta instalação.")
    question = " ".join(body.pergunta.split())
    if not question:
        raise AccessError(422, "invalid_question", "Escreva uma pergunta.")
    ip = client_ip(request)
    if throttle.is_blocked(db, (ASK_IP, ip)):
        raise AccessError(
            429, "too_many_requests",
            "Muitas perguntas seguidas. Tente de novo daqui a pouco.", persist=True)
    throttle.record(db, (ASK_IP, ip))
    catalog = request.app.state.assistant_catalog(request, db, slug)
    try:
        return assistant.answer(model, catalog, question)
    except assistant.AssistantError as error:
        # Só o motivo (modelo e tipo do erro): nunca a chave nem a pergunta.
        log.warning("assistente falhou: %s", error)
        raise AccessError(
            502, "assistant_failed",
            "O assistente não respondeu agora. Tente de novo em instantes.",
            persist=True) from None
