"""Expositores de uma revisão.

Mesmas regras de `app/revision_data.py`:

- **Isolamento:** um expositor só se vincula a estandes da **sua** revisão.
  Os estandes são informados pela identificação ("A-12") e resolvidos só
  dentro da revisão — a identificação de outra edição simplesmente não
  existe aqui.
- **Versionamento:** só revisões em rascunho (de edições em rascunho ou em
  teste) aceitam alterações.

**Preparação para a importação por planilha** (não implementada): toda
entrada passa por [ExhibitorInput] e [_validate], o mesmo caminho que a
importação vai usar; `external_code` é a chave estável de cada linha da
planilha, e `source` registra a origem do cadastro.
"""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import EditionRevision, Exhibitor, ExhibitorSource, Stand
from .revision_data import (
    RevisionDataError,
    _require_editable,
    _require_same_revision,
    normalize_stand_code,
)

MAX_NAME = 150
MAX_CATEGORY = 80
#: Código externo (da planilha): letras, números, ponto, hífen e sublinhado.
EXTERNAL_CODE_PATTERN = re.compile(r"^[A-Z0-9][A-Z0-9._\-]{0,31}$")


@dataclass(frozen=True)
class ExhibitorInput:
    """Dados de um expositor como chegam do formulário (ou, no futuro, de
    uma linha da planilha)."""

    name: str
    category: str | None = None
    external_code: str | None = None
    #: Identificações dos estandes, já separadas ("A-12", "B-07").
    stand_codes: tuple[str, ...] = ()


def parse_stand_codes(text: str) -> tuple[str, ...]:
    """ "a-12, B-07;  c 3" → ("A-12", "B-07", "C 3"), sem repetidos."""
    seen: dict[str, None] = {}
    for part in re.split(r"[,;\n]", text or ""):
        code = normalize_stand_code(part)
        if code:
            seen.setdefault(code, None)
    return tuple(seen)


def _validate(
    session: Session,
    revision: EditionRevision,
    data: ExhibitorInput,
    ignore_id: int | None,
) -> tuple[str, str | None, str | None, list[Stand]]:
    name = " ".join((data.name or "").split())
    if not name:
        raise RevisionDataError("Informe o nome do expositor.")
    if len(name) > MAX_NAME:
        raise RevisionDataError(f"O nome pode ter no máximo {MAX_NAME} caracteres.")

    category = " ".join((data.category or "").split()) or None
    if category and len(category) > MAX_CATEGORY:
        raise RevisionDataError(
            f"A categoria pode ter no máximo {MAX_CATEGORY} caracteres."
        )

    code = (data.external_code or "").strip().upper() or None
    if code is not None:
        if not EXTERNAL_CODE_PATTERN.fullmatch(code):
            raise RevisionDataError(
                "Código inválido: use letras, números, ponto, hífen ou "
                "sublinhado (ex.: EXP001), com até 32 caracteres."
            )
        existing = session.scalar(
            select(Exhibitor.id).where(
                Exhibitor.revision_id == revision.id,
                Exhibitor.external_code == code,
            )
        )
        if existing is not None and existing != ignore_id:
            raise RevisionDataError(f"O código {code} já é usado nesta revisão.")

    stands: list[Stand] = []
    if data.stand_codes:
        by_code = {
            s.code: s
            for s in session.scalars(
                select(Stand).where(
                    Stand.revision_id == revision.id,
                    Stand.code.in_(data.stand_codes),
                )
            )
        }
        missing = [c for c in data.stand_codes if c not in by_code]
        if missing:
            raise RevisionDataError(
                "Estande(s) não encontrado(s) nesta revisão: "
                + ", ".join(missing)
                + "."
            )
        stands = [by_code[c] for c in data.stand_codes]
    return name, category, code, stands


def add_exhibitor(
    session: Session,
    revision: EditionRevision,
    data: ExhibitorInput,
    *,
    source: ExhibitorSource = ExhibitorSource.MANUAL,
) -> Exhibitor:
    _require_editable(revision)
    name, category, code, stands = _validate(session, revision, data, None)
    exhibitor = Exhibitor(
        revision_id=revision.id,
        name=name,
        category=category,
        external_code=code,
        source=source,
    )
    exhibitor.stands = stands
    session.add(exhibitor)
    session.flush()
    return exhibitor


def update_exhibitor(
    session: Session,
    revision: EditionRevision,
    exhibitor: Exhibitor,
    data: ExhibitorInput,
) -> None:
    _require_editable(revision)
    _require_same_revision(revision, exhibitor)
    name, category, code, stands = _validate(
        session, revision, data, exhibitor.id
    )
    exhibitor.name = name
    exhibitor.category = category
    exhibitor.external_code = code
    exhibitor.stands = stands
    session.flush()


def remove_exhibitor(
    session: Session, revision: EditionRevision, exhibitor: Exhibitor
) -> None:
    """Remove o expositor e os vínculos dele; os estandes continuam.

    Recusada se o cadastro está associado ao espaço de um expositor (F6.1):
    o cadastro e a associação ficam como estão, e o painel mostra a
    mensagem, sem erro de banco.
    """
    from sqlalchemy.exc import IntegrityError

    from .models import ExhibitorSpaceLink

    _require_editable(revision)
    _require_same_revision(revision, exhibitor)
    linked = RevisionDataError(
        "Este expositor está associado ao espaço de acesso de um "
        "expositor. Desfaça a associação antes de removê-lo."
    )
    # Trava o cadastro antes de conferir a associação: uma associação
    # simultânea (que também trava o cadastro) fica em série com a remoção.
    session.scalar(
        select(Exhibitor.id).where(Exhibitor.id == exhibitor.id).with_for_update()
    )
    if session.scalar(
        select(ExhibitorSpaceLink.id).where(
            ExhibitorSpaceLink.exhibitor_id == exhibitor.id
        )
    ):
        raise linked
    exhibitor.stands = []
    try:
        with session.begin_nested():
            session.delete(exhibitor)
            session.flush()
    except IntegrityError:
        raise linked from None


# ---------------------------------------------------------------- pesquisa


def _fold(text: str | None) -> str:
    """Minúsculas e sem acentos: "Decoração" → "decoracao"."""
    decomposed = unicodedata.normalize("NFKD", text or "")
    return "".join(c for c in decomposed if not unicodedata.combining(c)).lower()


def search_exhibitors(revision: EditionRevision, query: str) -> list[Exhibitor]:
    """Expositores da revisão cujo nome, categoria, código ou estande
    contém [query] (sem diferenciar maiúsculas nem acentos)."""
    needle = _fold(" ".join((query or "").split()))
    if not needle:
        return list(revision.exhibitors)
    return [
        e
        for e in revision.exhibitors
        if any(
            needle in _fold(field)
            for field in (
                e.name,
                e.category,
                e.external_code,
                *(s.code for s in e.stands),
            )
        )
    ]


# ---------------------------------------------------------------- cópia


def copy_exhibitors(
    session: Session,
    source: EditionRevision,
    target: EditionRevision,
    stand_ids: dict[int, int],
) -> dict[int, int]:
    """Copia os expositores de [source] para [target] como linhas novas,
    com os vínculos remapeados para os estandes copiados ([stand_ids]:
    estande de origem → estande novo).

    Devolve a correspondência explícita expositor de origem → cópia, usada
    para copiar as associações com os espaços dos expositores (F6.1)."""
    copies: list[tuple[int, Exhibitor]] = []
    for exhibitor in source.exhibitors:
        copy = Exhibitor(
            revision_id=target.id,
            name=exhibitor.name,
            category=exhibitor.category,
            external_code=exhibitor.external_code,
            source=exhibitor.source,
        )
        copy.stands = [
            session.get(Stand, stand_ids[s.id]) for s in exhibitor.stands
        ]
        session.add(copy)
        copies.append((exhibitor.id, copy))
    session.flush()
    return {origin: copy.id for origin, copy in copies}
