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

import difflib
import re
import unicodedata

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


@dataclass(frozen=True)
class Suggestion:
    """Correspondência sugerida para uma linha **nova** (sem código que
    bata), com o nível de confiança. Nunca é aplicada sozinha: só quando o
    administrador a aceita na prévia (Painel Administrativo)."""

    kind: str  # "mesmo_cadastro" (desta revisão) | "codigo_anterior" (edição de origem)
    target_id: int
    label: str
    code: str | None
    confidence: int  # 0–100


#: Confiança mínima para mostrar uma sugestão (abaixo disso, nada).
SUGGEST_MIN = 0.78

_LEGAL = re.compile(
    r"\b(LTDA|ME|EPP|EIRELI|SA|S\s*A|S/A|INDUSTRIA|INDUSTRIAL|COMERCIO|IMPORTADORA|"
    r"IMPORTACAO|E|DE|DA|DO|DAS|DOS)\b")


def _norm(name: str) -> str:
    """Nome comparável: sem acentos, pontuação, caixa e termos societários."""
    text = unicodedata.normalize("NFKD", name or "")
    text = "".join(c for c in text if not unicodedata.combining(c)).upper()
    text = re.sub(r"[^A-Z0-9 ]+", " ", text)
    text = _LEGAL.sub(" ", text)
    return " ".join(text.split())


def similarity(a: str, b: str) -> float:
    na, nb = _norm(a), _norm(b)
    if not na or not nb:
        return 0.0
    if na == nb:
        return 1.0
    return difflib.SequenceMatcher(None, na, nb).ratio()


def _best(name: str, candidates) -> tuple[object, float] | None:
    best = max(((c, similarity(name, c.name)) for c in candidates),
               key=lambda pair: pair[1], default=None)
    return best if best and best[1] >= SUGGEST_MIN else None


def _stand_hint(message: str, codes: list[str]) -> str:
    """Acrescenta "você quis dizer…" a estandes inexistentes, quando um
    código da revisão é igual ignorando hífens, espaços e caixa."""
    def key(code: str) -> str:
        return re.sub(r"[^A-Z0-9]", "", code.upper())

    known = {key(c): c for c in codes}
    hints = []
    for word in re.findall(r"[A-Za-z0-9][A-Za-z0-9 ._/-]*[A-Za-z0-9]|[A-Za-z0-9]", message):
        match = known.get(key(word))
        if match and match != word:
            hints.append(f"{word} → {match}")
    return message + (f" Você quis dizer: {', '.join(hints)}?" if hints else "")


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
    suggestion: Suggestion | None = None
    #: A sugestão foi aceita pelo administrador nesta prévia/confirmação.
    accepted: bool = False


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


def _previous_exhibitors(session: Session, revision: EditionRevision) -> list[Exhibitor]:
    """Expositores da revisão mais recente da edição de origem (a edição
    anterior, quando esta foi preparada a partir dela), com código."""
    source = revision.edition.source_edition
    if source is None or not source.revisions:
        return []
    return [e for e in source.revisions[-1].exhibitors if e.external_code]


def build_plan(
    session: Session,
    revision: EditionRevision,
    rows: list[list[str]],
    mapping: Mapping,
    accepted: set[int] | None = None,
) -> ImportPlan:
    """Classifica cada linha sem gravar nada.

    Linhas novas ganham uma **sugestão** de correspondência, com confiança,
    quando o nome é parecido com um expositor desta revisão (o mesmo
    cadastro, com outro código ou sem código) ou da edição de origem (o
    código usado lá). [accepted]: as linhas cujas sugestões o administrador
    aceitou; só elas mudam de "novo" para atualização do cadastro sugerido
    ou recebem o código sugerido. Sem aceite, nada muda."""
    accepted = accepted or set()
    all_current = list(session.scalars(
        select(Exhibitor).where(Exhibitor.revision_id == revision.id)))
    existing = {e.external_code: e for e in all_current if e.external_code}
    file_codes = {
        _get(row, mapping.external_code).strip().upper()
        for row in rows if _get(row, mapping.external_code).strip()
    }
    # Candidatos a "mesmo cadastro": os desta revisão que nenhuma linha
    # alcança pelo código.
    unmatched = [e for e in all_current if not e.external_code
                 or e.external_code not in file_codes]
    previous = _previous_exhibitors(session, revision)
    stand_codes_known = [s.code for s in revision.stands]
    claimed: dict[int, int] = {}
    # Códigos repetidos **no arquivo**: todas as linhas envolvidas são erro.
    seen: dict[str, int] = {}
    for row in rows:
        code = _get(row, mapping.external_code).strip().upper()
        if code:
            seen[code] = seen.get(code, 0) + 1

    plans: list[RowPlan] = []
    matched: set[int] = set()
    def line_of(offset: int) -> int:
        return offset + 2

    for offset, row in enumerate(rows):
        line = line_of(offset)
        code = _get(row, mapping.external_code).strip().upper() or None
        current = existing.get(code) if code else None
        raw_name = _get(row, mapping.name)
        suggestion = None
        if current is None and raw_name.strip():
            best = _best(raw_name, unmatched)
            if best is not None:
                target, score = best
                suggestion = Suggestion("mesmo_cadastro", target.id, target.name,
                                        target.external_code, round(score * 100))
            elif code is None:
                prev = _best(raw_name, previous)
                if prev is not None and prev[0].external_code not in existing:
                    target, score = prev
                    suggestion = Suggestion("codigo_anterior", target.id, target.name,
                                            target.external_code, round(score * 100))
        take = suggestion is not None and line_of(offset) in accepted
        if take and suggestion.kind == "mesmo_cadastro":
            current = session.get(Exhibitor, suggestion.target_id)
            code = code or current.external_code
        elif take and suggestion.kind == "codigo_anterior":
            code = suggestion.code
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
            suggestion=suggestion,
            accepted=take,
        )
        if code and seen.get(code, 0) > 1:
            plan.errors.append(f"O código {code} aparece mais de uma vez na planilha.")
        if take and suggestion.kind == "mesmo_cadastro":
            if suggestion.target_id in claimed:
                plan.errors.append(
                    f"A linha {claimed[suggestion.target_id]} também foi associada a "
                    f"{suggestion.label}: aceite a sugestão em uma só linha.")
            claimed.setdefault(suggestion.target_id, line)
        try:
            name, cat, _, stands = _validate(
                session, revision, data, current.id if current else None
            )
        except RevisionDataError as e:
            plan.errors.append(_stand_hint(str(e), stand_codes_known))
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
