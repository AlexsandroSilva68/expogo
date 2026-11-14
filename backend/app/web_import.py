"""Rotas das importações por planilha: expositores
(`app/exhibitor_import.py`) e estandes (`app/stand_import.py`).

As duas seguem o mesmo fluxo e as mesmas rotas, cada uma sob o seu trecho
do endereço (`/expositores/...` ou `/estandes/...`). Uma importação só é
encontrada pelo endereço do seu tipo, da sua revisão e da sua edição.
"""

from __future__ import annotations

from dataclasses import dataclass
from types import ModuleType
from typing import Annotated

from fastapi import APIRouter, File, HTTPException, Request, UploadFile
from fastapi.responses import HTMLResponse, Response
from sqlalchemy.orm import Session

from . import exhibitor_import, stand_import
from . import revision_data as data
from .models import (
    EditionRevision,
    ImportKind,
    ImportStatus,
    SpreadsheetImport,
    utcnow,
)
from .spreadsheet import (
    MAX_IMPORT_BYTES,
    ImportApplyError,
    ImportFileError,
    read_table,
)
from .web import Admin, CsrfField, Db, _check_csrf, _redirect, _render
from .web_revision import _base, _revision_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")


@dataclass(frozen=True)
class _Kind:
    kind: ImportKind
    #: Serviço com FIELDS, FIELD_LABELS, REQUIRED_FIELD, suggest_mapping,
    #: mapping_from_params, build_plan, apply_plan e error_report_csv.
    service: ModuleType
    title: str  # "expositores"
    noun: str  # "expositor(es)"

    @property
    def segment(self) -> str:
        return self.kind.value


KINDS = (
    _Kind(ImportKind.EXPOSITORES, exhibitor_import, "expositores", "expositor(es)"),
    _Kind(ImportKind.ESTANDES, stand_import, "estandes", "estande(s)"),
)


def _import_or_404(
    db: Session, revision: EditionRevision, kind: _Kind, import_id: int
) -> SpreadsheetImport:
    item = db.get(SpreadsheetImport, import_id)
    if item is None or item.revision_id != revision.id or item.kind != kind.kind:
        raise HTTPException(status_code=404, detail="Importação não encontrada.")
    return item


def _upload_page(request, revision, admin, kind, *, error=None, status_code=200):
    return _render(
        request,
        "import_upload.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "kind": kind,
            "editable": data.is_editable(revision),
            "error": error,
            "max_mb": MAX_IMPORT_BYTES // (1024 * 1024),
        },
        status_code=status_code,
        admin=admin,
    )


def _review_page(
    request: Request,
    db: Session,
    revision: EditionRevision,
    kind: _Kind,
    item: SpreadsheetImport,
    admin,
    *,
    params: dict[str, str],
    error: str | None = None,
    status_code: int = 200,
) -> HTMLResponse:
    service = kind.service
    mapping = service.mapping_from_params(params)
    chosen = mapping or service.suggest_mapping(item.headers)
    problems = chosen.problems(len(item.headers)) if mapping else []
    plan = None
    if (
        mapping is not None
        and not problems
        and item.status == ImportStatus.PENDENTE
    ):
        plan = service.build_plan(db, revision, item.rows, mapping)
    return _render(
        request,
        "import_review.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "kind": kind,
            "item": item,
            "editable": data.is_editable(revision),
            "fields": service.FIELDS,
            "labels": service.FIELD_LABELS,
            "required": service.REQUIRED_FIELD,
            "chosen": chosen,
            "problems": problems,
            "plan": plan,
            "query": "&".join(
                f"col_{f}={'' if getattr(chosen, f) is None else getattr(chosen, f)}"
                for f in service.FIELDS
            ),
            "error": error,
            "preview_limit": 500,
        },
        status_code=status_code,
        admin=admin,
    )


def _accepted(service: ModuleType, params: dict[str, str]) -> dict:
    """Linhas cujas sugestões o administrador aceitou na prévia
    (`aceitar_<linha>`); só a importação de expositores tem sugestões."""
    if not hasattr(service, "Suggestion"):
        return {}
    lines = set()
    for key, value in params.items():
        if key.startswith("aceitar_") and value == "1" and key[8:].isdigit():
            lines.add(int(key[8:]))
    return {"accepted": lines}


def _register(kind: _Kind) -> None:
    seg = kind.segment
    service = kind.service

    @router.get(f"/{seg}/importar", response_class=HTMLResponse,
                name=f"importar_{seg}")
    def upload_page(
        request: Request, edition_id: int, revision_id: int, db: Db, admin: Admin
    ) -> Response:
        return _upload_page(
            request, _revision_or_404(db, edition_id, revision_id), admin, kind
        )

    @router.post(f"/{seg}/importar", response_class=HTMLResponse,
                 name=f"enviar_{seg}")
    async def upload(
        request: Request,
        edition_id: int,
        revision_id: int,
        db: Db,
        admin: Admin,
        csrf: CsrfField,
        arquivo: Annotated[UploadFile, File()],
    ) -> Response:
        _check_csrf(request, csrf)
        revision = _revision_or_404(db, edition_id, revision_id)
        if not data.is_editable(revision):
            return _upload_page(
                request, revision, admin, kind,
                error="Esta revisão não está em edição: a importação não é permitida.",
                status_code=400,
            )
        content = await arquivo.read(MAX_IMPORT_BYTES + 1)
        try:
            fmt, headers, rows = read_table(arquivo.filename or "", content)
        except ImportFileError as e:
            return _upload_page(
                request, revision, admin, kind, error=str(e), status_code=400
            )
        item = SpreadsheetImport(
            revision_id=revision.id,
            kind=kind.kind,
            created_by_id=admin.id,
            filename=(arquivo.filename or "planilha")[:255],
            file_format=fmt,
            headers=headers,
            rows=rows,
        )
        db.add(item)
        db.flush()
        return _redirect(f"{_base(revision)}/{seg}/importacoes/{item.id}")

    @router.get(f"/{seg}/importacoes/{{import_id:int}}",
                response_class=HTMLResponse, name=f"revisar_{seg}")
    def review(
        request: Request,
        edition_id: int,
        revision_id: int,
        import_id: int,
        db: Db,
        admin: Admin,
    ) -> Response:
        revision = _revision_or_404(db, edition_id, revision_id)
        item = _import_or_404(db, revision, kind, import_id)
        return _review_page(
            request, db, revision, kind, item, admin,
            params=dict(request.query_params),
        )

    @router.get(f"/{seg}/importacoes/{{import_id:int}}/erros.csv",
                name=f"erros_{seg}")
    def error_report(
        request: Request,
        edition_id: int,
        revision_id: int,
        import_id: int,
        db: Db,
        admin: Admin,
    ) -> Response:
        revision = _revision_or_404(db, edition_id, revision_id)
        item = _import_or_404(db, revision, kind, import_id)
        mapping = service.mapping_from_params(dict(request.query_params))
        if mapping is None or mapping.problems(len(item.headers)):
            raise HTTPException(status_code=400, detail="Mapeamento inválido.")
        plan = service.build_plan(db, revision, item.rows, mapping)
        return Response(
            # BOM: o Excel abre o CSV em UTF-8 com os acentos certos.
            content="\ufeff" + service.error_report_csv(plan),
            media_type="text/csv; charset=utf-8",
            headers={
                "Content-Disposition":
                    f'attachment; filename="erros-importacao-{item.id}.csv"'
            },
        )

    @router.post(f"/{seg}/importacoes/{{import_id:int}}/confirmar",
                 response_class=HTMLResponse, name=f"confirmar_{seg}")
    async def confirm(
        request: Request,
        edition_id: int,
        revision_id: int,
        import_id: int,
        db: Db,
        admin: Admin,
        csrf: CsrfField,
    ) -> Response:
        _check_csrf(request, csrf)
        params = {k: str(v) for k, v in (await request.form()).items()}
        revision = _revision_or_404(db, edition_id, revision_id)
        item = _import_or_404(db, revision, kind, import_id)

        def refuse(message: str) -> HTMLResponse:
            return _review_page(
                request, db, revision, kind, item, admin,
                params=params, error=message, status_code=400,
            )

        if item.status != ImportStatus.PENDENTE:
            return refuse("Esta importação já foi aplicada.")
        if not data.is_editable(revision):
            return refuse("Esta revisão não está em edição: nada foi gravado.")
        mapping = service.mapping_from_params(params)
        if mapping is None or mapping.problems(len(item.headers)):
            return refuse("Revise o mapeamento das colunas.")

        # O plano é recalculado na confirmação: o que vale é o estado de agora.
        plan = service.build_plan(db, revision, item.rows, mapping,
                                  **_accepted(service, params))
        if plan.errors:
            return refuse(
                f"A planilha tem {len(plan.errors)} linha(s) com erro. Corrija e "
                "envie de novo; nada foi gravado."
            )
        if not plan.can_apply:
            return refuse("Nada a importar: nenhuma linha nova nem atualização.")
        try:
            summary = service.apply_plan(db, revision, plan)
        except ImportApplyError as e:
            # Tudo ou nada: a transação inteira é desfeita.
            db.rollback()
            revision = _revision_or_404(db, edition_id, revision_id)
            item = _import_or_404(db, revision, kind, import_id)
            return _review_page(
                request, db, revision, kind, item, admin,
                params=params, error=f"{e} Nenhuma alteração foi gravada.",
                status_code=400,
            )
        item.status = ImportStatus.APLICADA
        item.summary = summary
        item.applied_at = utcnow()
        db.flush()
        return _redirect(
            f"{_base(revision)}/{seg}",
            f"Importação concluída: {summary['novos']} novo(s), "
            f"{summary['atualizados']} atualizado(s), "
            f"{summary['sem_alteracao']} sem alteração. "
            f"{summary['mantidos']} {kind.noun} fora da planilha foram mantidos.",
            request,
        )


for _kind in KINDS:
    _register(_kind)
