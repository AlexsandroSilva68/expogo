"""Importação de estandes por planilha (CSV ou XLSX).

Mesmo fluxo da importação de expositores (`app/exhibitor_import.py`), numa
revisão **editável**: envio → mapeamento → pré-visualização → confirmação
tudo ou nada.

- A **identificação oficial** do estande é a chave: dentro da revisão, um
  código já cadastrado **atualiza** o estande (descrição e planta); um
  código novo cria o estande.
- O estande atualizado é o **mesmo registro**: os vínculos com expositores
  continuam valendo.
- **Nunca há exclusão automática:** estandes fora da planilha ficam como
  estão.
- A planta é indicada pelo **nome**, entre as plantas da revisão; um nome
  que não existe é erro (a importação não cria plantas). Célula vazia
  mantém a planta atual; tirar o estande da planta exige escrever
  `SEM PLANTA` na célula.

Toda linha passa pelas mesmas regras do formulário (`app/revision_data.py`).
Nada aqui mexe em posição na planta ou nos grafos.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import EditionRevision, FloorPlan, Stand
from .revision_data import (
    RevisionDataError,
    _clean_label,
    _clean_stand_code,
    add_stand,
    normalize_stand_code,
    update_stand,
)
from .spreadsheet import (
    ImportApplyError,
    column_problems,
    columns_from_params,
    csv_report,
    fold,
    suggest_columns,
)

#: Campos que uma coluna da planilha pode preencher.
FIELDS = ("code", "label", "floor_plan")
FIELD_LABELS = {
    "code": "Identificação oficial",
    "label": "Descrição",
    "floor_plan": "Planta",
}
REQUIRED_FIELD = "code"
#: Valor da coluna de planta que tira o estande da planta. Uma célula vazia
#: nunca faz isso: mantém a planta atual.
REMOVE_PLAN = "SEM PLANTA"
#: Cabeçalhos reconhecidos na sugestão automática (sem acento, minúsculos).
_HINTS = {
    "code": ("estande", "identificacao", "stand", "codigo", "numero", "id"),
    "label": ("descricao", "observacao", "localizacao", "referencia"),
    "floor_plan": ("planta", "pavilhao", "mapa"),
}


@dataclass(frozen=True)
class Mapping:
    """Índice da coluna de cada campo (`None` = campo não importado)."""

    code: int | None = None
    label: int | None = None
    floor_plan: int | None = None

    def problems(self, width: int) -> list[str]:
        out = []
        if self.code is None:
            out.append("Escolha a coluna com a identificação oficial do estande.")
        return out + column_problems({f: getattr(self, f) for f in FIELDS}, width)


def suggest_mapping(headers: list[str]) -> Mapping:
    return Mapping(**suggest_columns(headers, FIELDS, _HINTS))


def mapping_from_params(params: dict[str, str]) -> Mapping | None:
    values = columns_from_params(params, FIELDS)
    return None if values is None else Mapping(**values)


# ---------------------------------------------------------------- plano


@dataclass
class RowPlan:
    line: int  # linha na planilha (o cabeçalho é a 1)
    action: str  # "novo" | "atualizar" | "sem_alteracao" | "erro"
    code: str
    label: str | None
    plan_name: str | None
    errors: list[str] = field(default_factory=list)
    existing_id: int | None = None
    plan_id: int | None = None
    #: Expositores vinculados ao estande existente (os vínculos ficam).
    exhibitors: int = 0
    #: A linha pede, explicitamente, para tirar o estande da planta atual.
    removes_plan: bool = False
    #: A planta muda e a posição atual do estande, relativa a ela, é
    #: descartada.
    drops_position: bool = False


@dataclass
class ImportPlan:
    rows: list[RowPlan]
    #: Estandes da revisão que não estão na planilha (mantidos).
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
        s.code: s
        for s in session.scalars(select(Stand).where(Stand.revision_id == revision.id))
    }
    plans_by_name: dict[str, list[FloorPlan]] = {}
    for p in session.scalars(
        select(FloorPlan).where(FloorPlan.revision_id == revision.id)
    ):
        plans_by_name.setdefault(fold(p.name), []).append(p)
    # Identificações repetidas **no arquivo** ("a-12" e "A-12" são a mesma):
    # todas as linhas envolvidas são erro.
    seen: dict[str, int] = {}
    for row in rows:
        code = normalize_stand_code(_get(row, mapping.code))
        if code:
            seen[code] = seen.get(code, 0) + 1

    out: list[RowPlan] = []
    matched: set[int] = set()
    for offset, row in enumerate(rows):
        code = normalize_stand_code(_get(row, mapping.code))
        current = existing.get(code)
        plan = RowPlan(
            line=offset + 2,
            action="erro",
            code=code,
            label=None,
            plan_name=None,
        )
        if not code:
            plan.errors.append("Identificação do estande ausente.")
        else:
            try:
                _clean_stand_code(code)
            except RevisionDataError as e:
                plan.errors.append(str(e))
            if seen.get(code, 0) > 1:
                plan.errors.append(
                    f"O estande {code} aparece mais de uma vez na planilha."
                )

        # Campo não mapeado numa atualização: mantém o valor atual.
        if mapping.label is not None:
            try:
                plan.label = _clean_label(_get(row, mapping.label))
            except RevisionDataError as e:
                plan.errors.append(str(e))
        elif current is not None:
            plan.label = current.label

        if mapping.floor_plan is not None:
            name = " ".join(_get(row, mapping.floor_plan).split())
            if fold(name) == fold(REMOVE_PLAN):
                # Remoção explícita da planta.
                if plans_by_name.get(fold(name)):
                    plan.errors.append(
                        f"Existe uma planta chamada {name}; renomeie-a para "
                        f"usar {REMOVE_PLAN} como remoção."
                    )
                plan.removes_plan = current is not None and (
                    current.floor_plan_id is not None
                )
            elif name:
                plan.plan_name = name
                found = plans_by_name.get(fold(name), [])
                if not found:
                    plan.errors.append(f"A planta {name} não existe nesta revisão.")
                elif len(found) > 1:
                    plan.errors.append(
                        f"O nome {name} corresponde a mais de uma planta desta "
                        "revisão; renomeie as plantas para diferenciá-las."
                    )
                else:
                    plan.plan_id = found[0].id
                    plan.plan_name = found[0].name
            elif current is not None:
                # Célula vazia nunca remove a planta atual.
                plan.plan_id = current.floor_plan_id
                plan.plan_name = (
                    current.floor_plan.name if current.floor_plan else None
                )
        elif current is not None:
            plan.plan_id = current.floor_plan_id
            plan.plan_name = current.floor_plan.name if current.floor_plan else None

        if not plan.errors:
            if current is None:
                plan.action = "novo"
            else:
                plan.existing_id = current.id
                plan.exhibitors = len(current.exhibitors)
                plan.drops_position = (
                    current.pos_x is not None
                    and current.floor_plan_id != plan.plan_id
                )
                matched.add(current.id)
                same = (
                    current.label == plan.label
                    and current.floor_plan_id == plan.plan_id
                )
                plan.action = "sem_alteracao" if same else "atualizar"
        out.append(plan)
    untouched = sum(1 for s in existing.values() if s.id not in matched)
    return ImportPlan(rows=out, untouched=untouched)


def apply_plan(
    session: Session, revision: EditionRevision, plan: ImportPlan
) -> dict[str, int]:
    """Grava os estandes novos e as atualizações. Só aceita um plano **sem
    erros**; qualquer falha no meio sobe como [ImportApplyError], e quem
    chama faz o rollback — nunca há gravação parcial."""
    if plan.errors:
        raise ImportApplyError("A planilha tem erros; nada foi gravado.")
    created = updated = 0
    for row in plan.rows:
        try:
            if row.action == "novo":
                add_stand(
                    session, revision,
                    code=row.code, label=row.label, plan_id=row.plan_id,
                )
                created += 1
            elif row.action == "atualizar":
                stand = session.get(Stand, row.existing_id)
                if stand is None:
                    raise RevisionDataError("o estande foi removido.")
                # Mesmo registro, mesmo código: os vínculos com expositores
                # continuam valendo.
                update_stand(
                    session, revision, stand,
                    code=stand.code, label=row.label, plan_id=row.plan_id,
                )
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


def error_report_csv(plan: ImportPlan) -> str:
    return csv_report(
        ["linha", "estande", "descricao", "planta", "erro"],
        [
            [row.line, row.code, row.label or "", row.plan_name or "", error]
            for row in plan.errors
            for error in row.errors
        ],
    )
