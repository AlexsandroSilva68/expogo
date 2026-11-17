"""Montagem da aplicação do painel.

Execução local: ``uvicorn --factory app.main:create_app`` (dentro de
``backend/``), com as variáveis de ambiente de [Settings].
"""

from __future__ import annotations

from pathlib import Path

from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles
from starlette.middleware.sessions import SessionMiddleware

from . import (
    api_assistant,
    api_auth,
    api_exhibitors,
    api_feed,
    api_packages,
    api_publications,
    portal_web,
    web,
    web_graph,
    web_package,
    web_import,
    web_positions,
    web_revision,
    web_routes,
    web_admin,
    web_access_bulk,
    web_spaces,
)
from .api_common import install_error_handler
from .assistant import AssistantModel, GeminiModel
from .config import Settings
from .db import make_engine, make_session_factory
from .mailer import Mailer, SmtpMailer, UnconfiguredMailer
from .storage import PlanStorage


def create_app(
    settings: Settings | None = None,
    *,
    mailer: Mailer | None = None,
    assistant_model: AssistantModel | None = None,
) -> FastAPI:
    """[mailer]: entrega dos e-mails das contas externas. Sem ele, nenhum
    provedor está configurado e as operações que enviam e-mail respondem
    503 (nunca simulam o envio). Os testes passam um `MemoryMailer`."""
    settings = settings or Settings.from_env()
    engine = make_engine(settings.database_url)

    # Sem documentação automática; os contratos da API das contas externas
    # (F6.1) estão em docs/ExpoGo_F61_Identidade.md.
    app = FastAPI(
        title="ExpoGo — Painel administrativo",
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
    )
    app.state.settings = settings
    app.state.engine = engine
    app.state.session_factory = make_session_factory(engine)
    storage_root = Path(settings.storage_dir)
    storage_root.mkdir(parents=True, exist_ok=True)
    app.state.plan_storage = PlanStorage(storage_root)
    if mailer is None and settings.smtp is not None:
        # Provedor real (EXPOGO_SMTP_*). Os testes passam o próprio carteiro.
        mailer = SmtpMailer(settings.smtp, settings.invite_base_url)
    app.state.mailer = mailer or UnconfiguredMailer()
    # Assistente "Pergunte" (Gemini), opcional. Os testes passam um modelo
    # falso; sem chave, o assistente responde 503.
    if assistant_model is None and settings.gemini_api_key:
        assistant_model = GeminiModel(settings.gemini_api_key, settings.gemini_model)
    app.state.assistant_model = assistant_model
    app.state.assistant_catalog = api_assistant.load_catalog

    app.add_middleware(
        SessionMiddleware,
        secret_key=settings.secret_key,
        session_cookie="expogo_admin",
        max_age=settings.session_max_age,
        same_site="lax",
        https_only=settings.cookie_secure,
    )
    app.mount(
        "/admin/static",
        StaticFiles(directory=Path(__file__).parent / "static"),
        name="static",
    )
    app.include_router(web.router)
    app.include_router(web_revision.router)
    app.include_router(web_import.router)
    app.include_router(web_positions.router)
    app.include_router(web_graph.router)
    app.include_router(web_package.router)
    app.include_router(web_package.edition_router)
    # Consulta pública do pacote publicado (Fase 7), somente leitura.
    app.include_router(api_packages.router)
    app.include_router(web_routes.router)
    app.include_router(web_access_bulk.router)
    app.include_router(web_access_bulk.hub_router)
    app.include_router(web_spaces.router)
    # Painel Administrativo: edição padrão, revisões, indicadores, moderação.
    app.include_router(web_admin.router)
    # API JSON das contas externas (F6.1), separada do painel.
    app.include_router(api_auth.router)
    app.include_router(api_exhibitors.router)
    # Feed do comprador e recebimento de métricas (Painel dos Expositores).
    app.include_router(api_feed.router)
    # Publicações do vendedor pelo aplicativo (mesmas regras do portal).
    app.include_router(api_publications.router)
    # Assistente "Pergunte" do app, sobre a base publicada da edição.
    app.include_router(api_assistant.router)
    # Portal do Expositor (HTML), com sessão de portal em cookie e CSRF.
    app.include_router(portal_web.router)
    portal_web.install(app)
    install_error_handler(app)

    @app.get("/health", include_in_schema=False)
    def health() -> dict[str, str]:
        return {"status": "ok"}

    return app
