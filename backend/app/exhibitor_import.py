"""Importação de expositores por planilha (CSV ou XLSX).

Fluxo, sempre numa revisão **editável**:

1. **Envio:** o arquivo é lido e as linhas ficam guardadas numa importação
   pendente (`spreadsheet_imports`), da revisão. Nada é gravado nos
   expositores.
2. **Mapeamento:** o administrador diz qual coluna é o nome, a categoria, o
   código oficial e os estandes (com sugestão automática pelos cabeçalhos).
3. **Pré-visualização** ([build_plan]): cada linha vira **novo**,
   **atualizar** (o código oficial já existe na revisão), **sem alteração**
   ou **erro**, com o motivo (nome ausente, código repetido no arquivo,
   estande inexistente...).
4. **Confirmação** ([apply_plan]): o plano é **recalculado** e só é
   aplicado se não houver nenhum erro; a aplicação é **tudo ou nada** — numa
   falha no meio, a transação inteira é desfeita.

Nunca há exclusão automática: expositores que não estão na planilha
continuam como estão. Toda linha passa pela mesma validação do formulário
(`app/exhibitors.py`).
"""

from __future__ import annotations

from dataclasses import dataclass, field

from sqlalchemy import select
from sqlalchemy.orm import Session

from .exhibitors import (
    ExhibitorInput,
    _validate,
    add_exhibitor,
    parse_stand_codes,
    update_exhibitor,
)
from .models import EditionRevision, Exhibitor, ExhibitorSource
from .revision_data import RevisionDataError
from .spreadsheet import (  # noqa: F401 - reexportados para quem já os usa
    MAX_IMPORT_BYTES,
    MAX_IMPORT_ROWS,
    ImportApplyError,
    ImportFileError,
    column_problems,
    columns_from_params,
    csv_report,
    read_table,
    suggest_columns,
)

#: Campos que uma coluna da planilha pode preencher.
FIELDS = ("name", "category", "external_code", "stand_codes")
FIELD_LABELS = {
    "name": "Nome do expositor",
    "category": "Categoria",
    "external_code": "Código oficial",
    "stand_codes": "Estandes",
}
REQUIRED_FIELD = "name"
#: Cabeçalhos reconhecidos na sugestão automática (sem acento, minúsculos).
_HINTS = {
    "name": ("nome", "expositor", "razao social", "empresa", "marca"),
    "category": ("categoria", "segmento", "setor"),
    "external_code": ("codigo", "cod", "id expositor", "id_expositor", "id"),
    "stand_codes": ("estande", "estandes", "stand", "stands"),
}


# ---------------------------------------------------------------- mapeamento


@dataclass(frozen=True)
class Mapping:
    """Índice da coluna de cada campo (`None` = campo não importado)."""

    name: int | None = None
    category: int | None = None
    external_code: int | None = None
    stand_codes: int | None = None

    def problems(self, width: int) -> list[str]:
        out = []
        if self.name is None:
            out.append("Escolha a coluna com o nome do expositor.")
        return out + column_problems({f: getattr(self, f) for f in FIELDS}, width)


def suggest_mapping(headers: list[str]) -> Mapping:
    """Primeira coluna cujo cabeçalho combina com cada campo."""
    return Mapping(**suggest_columns(headers, FIELDS, _HINTS))


# ---------------------------------------------------------------- plano


@dataclass
class RowPlan:
    line: int  # linha na planilha (o cabeçalho é a 1)
    action: str  # "novo" | "atualizar" | "sem_alteracao" | "erro"
    name: str
    code: str | None
    stands: tuple[str, ...] = ()
    errors: list[str] = field(default_factory=list)
    existing_id: int | None = None
    data: ExhibitorInput | None = None


@dataclass
class ImportPlan:
    rows: list[RowPlan]
    #: Expositores da revisão que não estão na planilha (mantidos).
    untouched: int

    def count(self, action: str) -> int:
        return sum(1 for r in self.rows if r.action == action)

    @property
    def errors(self) -> list[RowPlan]:
        return [r for r in self.rows if r.action == "erro"]

    @property
    def can_apply(self) -> bool:
        return not self.errors and any(
            r.action in ("novo", "atualizar") for r in self.rows
        )


def _get(row: list[str], index: int | None) -> str:
    return row[index] if index is not None else ""


def build_plan(
    session: Session,
    revision: EditionRevision,
    rows: list[list[str]],
    mapping: Mapping,
) -> ImportPlan:
    """Classifica cada linha sem gravar nada."""
    existing = {
        e.external_code: e
        for e in session.scalars(
            select(Exhibitor).where(Exhibitor.revision_id == revision.id)
        )
        if e.external_code
    }
    # Códigos repetidos **no arquivo**: todas as linhas envolvidas são erro.
    seen: dict[str, int] = {}
    for row in rows:
        code = _get(row, mapping.external_code).strip().upper()
        if code:
            seen[code] = seen.get(code, 0) + 1

    plans: list[RowPlan] = []
    matched: set[int] = set()
    for offset, row in enumerate(rows):
        line = offset + 2
        code = _get(row, mapping.external_code).strip().upper() or None
        current = existing.get(code) if code else None
        # Campo não mapeado numa atualização: mantém o valor atual.
        category = (
            _get(row, mapping.category)
            if mapping.category is not None
            else (current.category if current else None)
        )
        stand_codes = (
            parse_stand_codes(_get(row, mapping.stand_codes))
            if mapping.stand_codes is not None
            else (tuple(s.code for s in current.stands) if current else ())
        )
        data = ExhibitorInput(
            name=_get(row, mapping.name),
            category=category,
            external_code=code,
            stand_codes=stand_codes,
        )
        plan = RowPlan(
            line=line,
            action="erro",
            name=" ".join(data.name.split()),
            code=code,
            stands=stand_codes,
            data=data,
        )
        if code and seen.get(code, 0) > 1:
            plan.errors.append(f"O código {code} aparece mais de uma vez na planilha.")
        try:
            name, cat, _, stands = _validate(
                session, revision, data, current.id if current else None
            )
        except RevisionDataError as e:
            plan.errors.append(str(e))
        if not plan.errors:
            if current is None:
                plan.action = "novo"
            else:
                plan.existing_id = current.id
                matched.add(current.id)
                same = (
                    current.name == name
                    and current.category == cat
                    and sorted(s.id for s in current.stands)
                    == sorted(s.id for s in stands)
                )
                plan.action = "sem_alteracao" if same else "atualizar"
        plans.append(plan)
    untouched = sum(1 for e in revision.exhibitors if e.id not in matched)
    return ImportPlan(rows=plans, untouched=untouched)


def apply_plan(
    session: Session, revision: EditionRevision, plan: ImportPlan
) -> dict[str, int]:
    """Grava as linhas novas e as atualizações. Só aceita um plano **sem
    erros**; qualquer falha no meio sobe como [ImportApplyError], e quem
    chama faz o rollback — nunca há gravação parcial."""
    if plan.errors:
        raise ImportApplyError("A planilha tem erros; nada foi gravado.")
    created = updated = 0
    for row in plan.rows:
        try:
            if row.action == "novo":
                add_exhibitor(
                    session, revision, row.data, source=ExhibitorSource.PLANILHA
                )
                created += 1
            elif row.action == "atualizar":
                exhibitor = session.get(Exhibitor, row.existing_id)
                update_exhibitor(session, revision, exhibitor, row.data)
                exhibitor.source = ExhibitorSource.PLANILHA
                updated += 1
        except RevisionDataError as e:
            raise ImportApplyError(f"Linha {row.line}: {e}") from e
    session.flush()
    return {
        "novos": created,
        "atualizados": updated,
        "sem_alteracao": plan.count("sem_alteracao"),
        "mantidos": plan.untouched,
    }


# ---------------------------------------------------------------- relatório


def error_report_csv(plan: ImportPlan) -> str:
    return csv_report(
        ["linha", "codigo", "nome", "erro"],
        [
            [row.line, row.code or "", row.name, error]
            for row in plan.errors
            for error in row.errors
        ],
    )


def mapping_from_params(params: dict[str, str]) -> Mapping | None:
    """Mapeamento vindo do formulário (`col_<campo>` = índice ou vazio);
    `None` se nenhum campo foi enviado."""
    values = columns_from_params(params, FIELDS)
    return None if values is None else Mapping(**values)
