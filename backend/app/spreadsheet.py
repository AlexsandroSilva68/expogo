"""Leitura de planilhas (CSV ou XLSX) e utilitários comuns às importações.

Usado pela importação de expositores (`app/exhibitor_import.py`) e de
estandes (`app/stand_import.py`), que seguem o mesmo fluxo: envio →
mapeamento de colunas → pré-visualização → confirmação tudo ou nada.
"""

from __future__ import annotations

import csv
import io
import re
import unicodedata

MAX_IMPORT_BYTES = 5 * 1024 * 1024
MAX_IMPORT_ROWS = 5000


class ImportFileError(ValueError):
    """Arquivo recusado; a mensagem é mostrada ao administrador."""


class ImportApplyError(RuntimeError):
    """A aplicação falhou; quem chama desfaz a transação inteira."""


def fold(text: str) -> str:
    """Sem acento, minúsculo e com espaços simples: compara cabeçalhos e
    nomes digitados de jeitos diferentes."""
    decomposed = unicodedata.normalize("NFKD", text or "")
    plain = "".join(c for c in decomposed if not unicodedata.combining(c))
    return " ".join(plain.lower().replace("_", " ").split())


def _cell(value: object) -> str:
    """Valor de célula como texto: 12.0 → "12", None → ""."""
    if value is None:
        return ""
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value).strip()


def _read_csv(data: bytes) -> list[list[str]]:
    for encoding in ("utf-8-sig", "cp1252"):
        try:
            text = data.decode(encoding)
            break
        except UnicodeDecodeError:
            continue
    else:  # pragma: no cover - cp1252 decodifica quase tudo
        raise ImportFileError("Não foi possível ler o CSV (codificação).")
    try:
        dialect = csv.Sniffer().sniff(text[:4096], delimiters=";,\t")
    except csv.Error:
        dialect = csv.excel
    return [[_cell(c) for c in row] for row in csv.reader(io.StringIO(text), dialect)]


def _read_xlsx(data: bytes) -> list[list[str]]:
    from openpyxl import load_workbook  # só quando há XLSX

    try:
        workbook = load_workbook(io.BytesIO(data), read_only=True, data_only=True)
    except Exception as e:  # arquivo corrompido ou não-XLSX
        raise ImportFileError("Não foi possível ler a planilha XLSX.") from e
    try:
        sheet = workbook.worksheets[0]
        return [[_cell(c) for c in row] for row in sheet.iter_rows(values_only=True)]
    finally:
        workbook.close()


def read_table(filename: str, data: bytes) -> tuple[str, list[str], list[list[str]]]:
    """(formato, cabeçalhos, linhas) de um CSV ou XLSX.

    O cabeçalho é a primeira linha não vazia; linhas totalmente vazias são
    ignoradas. Cada linha é ajustada ao número de colunas do cabeçalho.
    """
    if not data:
        raise ImportFileError("Envie a planilha.")
    if len(data) > MAX_IMPORT_BYTES:
        raise ImportFileError("A planilha pode ter no máximo 5 MB.")
    name = (filename or "").lower()
    if name.endswith(".xlsx") or data.startswith(b"PK\x03\x04"):
        fmt, table = "xlsx", _read_xlsx(data)
    elif name.endswith(".csv") or name.endswith(".txt"):
        fmt, table = "csv", _read_csv(data)
    else:
        raise ImportFileError("Formato não suportado: envie CSV ou XLSX.")

    table = [row for row in table if any(c for c in row)]
    if not table:
        raise ImportFileError("A planilha está vazia.")
    headers = [h or f"Coluna {i + 1}" for i, h in enumerate(table[0])]
    width = len(headers)
    rows = [(row + [""] * width)[:width] for row in table[1:]]
    if not rows:
        raise ImportFileError("A planilha não tem linhas de dados.")
    if len(rows) > MAX_IMPORT_ROWS:
        raise ImportFileError(
            f"A planilha pode ter no máximo {MAX_IMPORT_ROWS} linhas de dados."
        )
    return fmt, headers, rows


# ---------------------------------------------------------------- mapeamento


def column_problems(values: dict[str, int | None], width: int) -> list[str]:
    """Colunas fora da planilha ou repetidas entre campos."""
    out = []
    used = [v for v in values.values() if v is not None]
    if any(not 0 <= v < width for v in used):
        out.append("Coluna inexistente no mapeamento.")
    if len(used) != len(set(used)):
        out.append("Uma mesma coluna foi escolhida para dois campos.")
    return out


def suggest_columns(
    headers: list[str], fields: tuple[str, ...], hints: dict[str, tuple[str, ...]]
) -> dict[str, int]:
    """Primeira coluna cujo cabeçalho combina com cada campo."""
    folded = [fold(h) for h in headers]
    chosen: dict[str, int] = {}
    for field_name in fields:
        for hint in hints[field_name]:
            for i, h in enumerate(folded):
                if i in chosen.values():
                    continue
                if h == hint or h.startswith(hint + " "):
                    chosen.setdefault(field_name, i)
            if field_name in chosen:
                break
    return chosen


def columns_from_params(
    params: dict[str, str], fields: tuple[str, ...]
) -> dict[str, int | None] | None:
    """Mapeamento vindo do formulário (`col_<campo>` = índice ou vazio);
    `None` se nenhum campo foi enviado."""
    if not any(f"col_{f}" in params for f in fields):
        return None
    values: dict[str, int | None] = {}
    for f in fields:
        raw = (params.get(f"col_{f}") or "").strip()
        values[f] = int(raw) if re.fullmatch(r"\d{1,4}", raw) else None
    return values


# ---------------------------------------------------------------- relatório


def safe_csv_cell(value: str) -> str:
    """Evita que o Excel interprete o texto como fórmula."""
    return "'" + value if value[:1] in ("=", "+", "-", "@") else value


def csv_report(header: list[str], rows: list[list[object]]) -> str:
    out = io.StringIO()
    writer = csv.writer(out, delimiter=";")
    writer.writerow(header)
    for row in rows:
        writer.writerow(
            [safe_csv_cell(v) if isinstance(v, str) else v for v in row]
        )
    return out.getvalue()
