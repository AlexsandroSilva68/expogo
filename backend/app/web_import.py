"""Rotas da importação de expositores por planilha (ver
`app/exhibitor_import.py`)."""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, File, HTTPException, Request, UploadFile
from fastapi.responses import HTMLResponse, Response
from sqlalchemy.orm import Session

from . import revision_data as data
from .exhibitor_import import (
    FIELD_LABELS,
    FIELDS,
    MAX_IMPORT_BYTES,
    ImportApplyError,
    ImportFileError,
    apply_plan,
    build_plan,
    error_report_csv,
    mapping_from_params,
    read_table,
    suggest_mapping,
)
from .models import EditionRevision, ExhibitorImport, ImportStatus, utcnow
from .web import Admin, CsrfField, Db, _check_csrf, _redirect, _render
from .web_revision import _base, _revision_or_404

router = APIRouter(prefix="/admin/edicoes/{edition_id}/revisoes/{revision_id}")


def _import_or_404(
    db: Session, revision: EditionRevision, import_id: int
) -> ExhibitorImport:
    item = db.get(ExhibitorImport, import_id)
    if item is None or item.revision_id != revision.id:
        raise HTTPException(status_code=404, detail="Importação não encontrada.")
    return item


def _upload_page(request, revision, admin, *, error=None, status_code=200):
    return _render(
        request,
        "import_upload.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "editable": data.is_editable(revision),
            "error": error,
            "max_mb": MAX_IMPORT_BYTES // (1024 * 1024),
        },
        status_code=status_code,
        admin=admin,
    )


@router.get("/expositores/importar", response_class=HTMLResponse)
def upload_page(
    request: Request, edition_id: int, revision_id: int, db: Db, admin: Admin
) -> Response:
    return _upload_page(request, _revision_or_404(db, edition_id, revision_id), admin)


@router.post("/expositores/importar", response_class=HTMLResponse)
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
            request, revision, admin,
            error="Esta revisão não está em edição: a importação não é permitida.",
            status_code=400,
        )
    content = await arquivo.read(MAX_IMPORT_BYTES + 1)
    try:
        fmt, headers, rows = read_table(arquivo.filename or "", content)
    except ImportFileError as e:
        return _upload_page(request, revision, admin, error=str(e), status_code=400)
    item = ExhibitorImport(
        revision_id=revision.id,
        created_by_id=admin.id,
        filename=(arquivo.filename or "planilha")[:255],
        file_format=fmt,
        headers=headers,
        rows=rows,
    )
    db.add(item)
    db.flush()
    return _redirect(f"{_base(revision)}/expositores/importacoes/{item.id}")


def _review_page(
    request: Request,
    db: Session,
    revision: EditionRevision,
    item: ExhibitorImport,
    admin,
    *,
    params: dict[str, str],
    error: str | None = None,
    status_code: int = 200,
) -> HTMLResponse:
    mapping = mapping_from_params(params)
    chosen = mapping or suggest_mapping(item.headers)
    problems = chosen.problems(len(item.headers)) if mapping else []
    plan = None
    if (
        mapping is not None
        and not problems
        and item.status == ImportStatus.PENDENTE
    ):
        plan = build_plan(db, revision, item.rows, mapping)
    return _render(
        request,
        "import_review.html",
        {
            "edition": revision.edition,
            "revision": revision,
            "base": _base(revision),
            "item": item,
            "editable": data.is_editable(revision),
            "fields": FIELDS,
            "labels": FIELD_LABELS,
            "chosen": chosen,
            "problems": problems,
            "plan": plan,
            "query": "&".join(
                f"col_{f}={'' if getattr(chosen, f) is None else getattr(chosen, f)}"
                for f in FIELDS
            ),
            "error": error,
            "preview_limit": 500,
        },
        status_code=status_code,
        admin=admin,
    )


@router.get("/expositores/importacoes/{import_id:int}", response_class=HTMLResponse)
def review(
    request: Request,
    edition_id: int,
    revision_id: int,
    import_id: int,
    db: Db,
    admin: Admin,
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    item = _import_or_404(db, revision, import_id)
    return _review_page(
        request, db, revision, item, admin, params=dict(request.query_params)
    )


@router.get("/expositores/importacoes/{import_id:int}/erros.csv")
def error_report(
    request: Request,
    edition_id: int,
    revision_id: int,
    import_id: int,
    db: Db,
    admin: Admin,
) -> Response:
    revision = _revision_or_404(db, edition_id, revision_id)
    item = _import_or_404(db, revision, import_id)
    mapping = mapping_from_params(dict(request.query_params))
    if mapping is None or mapping.problems(len(item.headers)):
        raise HTTPException(status_code=400, detail="Mapeamento inválido.")
    plan = build_plan(db, revision, item.rows, mapping)
    return Response(
        # BOM: o Excel abre o CSV em UTF-8 com os acentos certos.
        content="﻿" + error_report_csv(plan),
        media_type="text/csv; charset=utf-8",
        headers={
            "Content-Disposition": f'attachment; filename="erros-importacao-{item.id}.csv"'
        },
    )


@router.post(
    "/expositores/importacoes/{import_id:int}/confirmar",
    response_class=HTMLResponse,
)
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
    item = _import_or_404(db, revision, import_id)

    def refuse(message: str) -> HTMLResponse:
        return _review_page(
            request, db, revision, item, admin,
            params=params, error=message, status_code=400,
        )

    if item.status != ImportStatus.PENDENTE:
        return refuse("Esta importação já foi aplicada.")
    if not data.is_editable(revision):
        return refuse("Esta revisão não está em edição: nada foi gravado.")
    mapping = mapping_from_params(params)
    if mapping is None or mapping.problems(len(item.headers)):
        return refuse("Revise o mapeamento das colunas.")

    # O plano é recalculado na confirmação: o que vale é o estado de agora.
    plan = build_plan(db, revision, item.rows, mapping)
    if plan.errors:
        return refuse(
            f"A planilha tem {len(plan.errors)} linha(s) com erro. Corrija e "
            "envie de novo; nada foi gravado."
        )
    if not plan.can_apply:
        return refuse("Nada a importar: nenhuma linha nova nem atualização.")
    try:
        summary = apply_plan(db, revision, plan)
    except ImportApplyError as e:
        # Tudo ou nada: a transação inteira é desfeita.
        db.rollback()
        revision = _revision_or_404(db, edition_id, revision_id)
        item = _import_or_404(db, revision, import_id)
        return _review_page(
            request, db, revision, item, admin,
            params=params, error=f"{e} Nenhuma alteração foi gravada.",
            status_code=400,
        )
    item.status = ImportStatus.APLICADA
    item.summary = summary
    item.applied_at = utcnow()
    db.flush()
    return _redirect(
        f"{_base(revision)}/expositores",
        f"Importação concluída: {summary['novos']} novo(s), "
        f"{summary['atualizados']} atualizado(s), "
        f"{summary['sem_alteracao']} sem alteração. "
        f"{summary['mantidos']} expositor(es) fora da planilha foram mantidos.",
        request,
    )
