"""Montagem da aplicação do painel.

Execução local: ``uvicorn --factory app.main:create_app`` (dentro de
``backend/``), com as variáveis de ambiente de [Settings].
"""

from __future__ import annotations

from pathlib import Path

from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles
from starlette.middleware.sessions import SessionMiddleware

from . import web, web_graph, web_import, web_positions, web_revision, web_routes
from .config import Settings
from .db import make_engine, make_session_factory
from .storage import PlanStorage


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    engine = make_engine(settings.database_url)

    # Sem documentação automática: o painel não expõe API pública.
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
    app.include_router(web_routes.router)

    @app.get("/health", include_in_schema=False)
    def health() -> dict[str, str]:
        return {"status": "ok"}

    return app
