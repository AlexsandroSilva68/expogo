"""Pacote espacial de uma revisão: origem e exportação (ADR-F53-001, Fase 6).

**Origem.** Cada revisão guarda um pacote **certificado completo** (o
`manifest.json`, os 6 CSVs e a planta, ver [register_package_source]),
byte a byte, no armazenamento endereçado pelo conteúdo. É a única fonte dos
dados espaciais exportados: nada é reconstruído a partir da cópia do grafo
(que só guarda o necessário para visualização e alinhamento) nem
aproximado. Registrar a origem também regrava a cópia do grafo a partir
dos mesmos arquivos, para que as duas não divirjam. A duplicação de uma
revisão leva a origem junto ([copy_package_source]).

**Exportação** ([export_package]): os arquivos de origem + as alterações
autorizadas no painel, montados e certificados pela ferramenta da Fase 5
(`tool/package/montar_pacote.py`), o mesmo contrato que o app lê. A única
alteração autorizada nesta fase é o **cadastro de expositores**
(`expositores.csv`: `nome` e `categoria`), casado pelo código oficial
(`external_code` = `id_expositor`):

- uma categoria vazia no painel não apaga a da origem;
- só as linhas alteradas são reescritas; as demais, e os outros 5 CSVs,
  saem com os bytes da origem;
- um expositor **incompleto** (sem estande: ainda não vai para o app) não
  precisa de código e não entra na exportação;
- um expositor com estande e sem código, com código repetido, retirado ou
  ausente da base espacial (o painel nunca cria nós) bloqueia a exportação;
- um expositor da origem sem cadastro no painel sai como estava.

**Versão.** Exportar a revisão com o mesmo `packageVersion` da origem só é
possível sem alterações: o resultado é o próprio pacote de origem, byte a
byte (a revisão 1 da ABCasa 2026 = o pacote embutido no APK). Com
alterações, a revisão precisa de um `packageVersion` maior, e a ferramenta
aplica as regras D3 contra a origem, com o histórico de ids acumulado. O
nome de um expositor alterado no painel conta como renome confirmado.

O pacote exportado é guardado ([PackageExport]) para uso posterior pela
publicação, que não existe nesta fase. Nenhuma mensagem expõe caminhos
internos ou arquivos temporários.
"""

from __future__ import annotations

import csv
import hashlib
import io
import json
import re
import sys
import tempfile
from collections import Counter
from datetime import date, datetime, timezone
from pathlib import Path, PurePosixPath

from sqlalchemy import select
from sqlalchemy.orm import Session

from .graph_copy import GraphFileError, graph_of, parse_graph, save_graph_copy
from .models import (
    AdminUser,
    EditionRevision,
    IdChangeKind,
    PackageExport,
    PackageSource,
    RevisionIdChange,
)
from .revision_data import RevisionDataError, _require_editable
from .storage import PlanStorage

#: Raiz do projeto Flutter: a ferramenta da Fase 5 lê dela o esquema da base
#: e a versão do app (compatibilidade do manifesto).
APP_ROOT = Path(__file__).resolve().parents[2]
_TOOL_DIR = APP_ROOT / "tool" / "package"

FOLDER = "assets/base_espacial"
MANIFEST = f"{FOLDER}/manifest.json"
CSVS = (
    "arestas.csv",
    "arestas_geometria.csv",
    "expositores.csv",
    "nos.csv",
    "pois.csv",
    "referencias_ponto.csv",
)
#: Caminho da planta no pacote: `assets/map/<nome>.png`.
_PLAN_PATH = re.compile(r"^assets/map/[A-Za-z0-9][A-Za-z0-9._-]{0,99}\.png$")
#: Limite por arquivo do pacote (o da planta).
MAX_PACKAGE_FILE_BYTES = 30 * 1024 * 1024
_MAX_LISTED = 20


class PackageError(ValueError):
    """Pacote recusado; `problems` traz cada motivo, para o administrador."""

    def __init__(self, problems: list[str]):
        self.problems = problems
        listed = problems[:_MAX_LISTED]
        text = " ".join(listed)
        if len(problems) > len(listed):
            text += f" (e mais {len(problems) - len(listed)} problema(s))"
        super().__init__(text)


def _tool():
    """`montar_pacote` da Fase 5 (o mesmo contrato que o app lê)."""
    folder = str(_TOOL_DIR)
    if folder not in sys.path:
        sys.path.insert(0, folder)
    import montar_pacote

    return montar_pacote


def _sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _manifest_of(files: dict[str, bytes]) -> dict:
    data = files.get(MANIFEST)
    if data is None:
        raise PackageError([f"manifesto ausente: {MANIFEST}"])
    try:
        manifest = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        raise PackageError(["manifesto ilegível (JSON UTF-8 inválido)"]) from None
    if not isinstance(manifest, dict):
        raise PackageError(["manifesto ilegível (não é um objeto JSON)"])
    return manifest


def _plan_path(manifest: dict) -> str:
    path = (manifest.get("planta") or {}).get("arquivo") or ""
    if not _PLAN_PATH.fullmatch(path):
        raise PackageError([f"planta: caminho inválido no manifesto ({path!r})"])
    return path


def _check_inventory(files: dict[str, bytes], manifest: dict) -> None:
    """Só os caminhos do contrato, sem `..` nem caminhos absolutos: o que é
    gravado numa pasta temporária nunca sai dela."""
    expected = {MANIFEST, _plan_path(manifest)} | {f"{FOLDER}/{n}" for n in CSVS}
    problems = []
    for path, data in files.items():
        if path not in expected or PurePosixPath(path).is_absolute() or ".." in path:
            problems.append(f"arquivo a mais, fora do contrato do pacote: {path}")
        elif len(data) > MAX_PACKAGE_FILE_BYTES:
            problems.append(f"{path}: maior que {MAX_PACKAGE_FILE_BYTES // (1024 * 1024)} MB")
    problems += [f"arquivo ausente: {p}" for p in sorted(expected - set(files))]
    if problems:
        raise PackageError(problems)


def _write(root: Path, files: dict[str, bytes]) -> None:
    for path, data in files.items():
        target = root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)


def _read(root: Path) -> dict[str, bytes]:
    return {
        p.relative_to(root).as_posix(): p.read_bytes()
        for p in sorted(root.rglob("*"))
        if p.is_file()
    }


def _clean(problems: list[str], tmp: str) -> list[str]:
    return [p.replace(tmp, "<pacote>") for p in problems]


def certify(
    files: dict[str, bytes],
    *,
    previous: dict[str, bytes] | None = None,
    confirmed_renames: frozenset[str] = frozenset(),
) -> dict:
    """Certifica [files] com a ferramenta da Fase 5 (e as regras D3 contra
    [previous], se houver). Devolve o manifesto; lança [PackageError]."""
    tool = _tool()
    with tempfile.TemporaryDirectory(prefix="expogo_pacote_") as tmp:
        root = Path(tmp) / "pacote"
        _write(root, files)
        before = None
        if previous is not None:
            before = Path(tmp) / "anterior"
            _write(before, previous)
        try:
            return tool.certificar(
                root,
                app_raiz=APP_ROOT,
                anterior=before,
                renomes_confirmados=confirmed_renames,
            )
        except tool.Reprovado as e:
            raise PackageError(_clean(e.problemas, tmp)) from None


# ------------------------------------------------------------------ origem


def source_of(session: Session, revision: EditionRevision) -> PackageSource | None:
    return session.scalar(
        select(PackageSource).where(PackageSource.revision_id == revision.id)
    )


def _inventory(files: dict[str, bytes]) -> dict[str, dict]:
    return {p: {"sha256": _sha256(d), "bytes": len(d)} for p, d in sorted(files.items())}


def _store(storage: PlanStorage, files: dict[str, bytes]) -> dict[str, dict]:
    for data in files.values():
        storage.save(data)
    return _inventory(files)


def load_files(storage: PlanStorage, inventory: dict[str, dict]) -> dict[str, bytes]:
    """Os bytes de um inventário, conferidos contra o hash registrado."""
    files, problems = {}, []
    for path, info in inventory.items():
        target = storage.path_for(info["sha256"])
        data = target.read_bytes() if target.is_file() else None
        if data is None:
            problems.append(f"{path}: arquivo ausente no armazenamento")
        elif len(data) != info["bytes"] or _sha256(data) != info["sha256"]:
            problems.append(f"{path}: conteúdo divergente do registrado")
        else:
            files[path] = data
    if problems:
        raise PackageError(problems)
    return files


def register_package_source(
    session: Session,
    storage: PlanStorage,
    revision: EditionRevision,
    files: dict[str, bytes],
    *,
    created_by: AdminUser | None,
) -> PackageSource:
    """Registra (ou substitui) o pacote de origem da revisão.

    O pacote precisa estar completo e passar na certificação da Fase 5, ser
    da edição desta revisão e não ter `packageVersion` maior que a dela. A
    cópia do grafo é regravada com os mesmos arquivos (com as travas de
    `save_graph_copy`: alinhamento e nós de chegada não são desfeitos por
    omissão).
    """
    _require_editable(revision)
    manifest = _manifest_of(files)
    _check_inventory(files, manifest)
    certify(files)
    slug = revision.edition.slug
    if manifest.get("editionId") != slug:
        raise PackageError([
            f"o pacote é da edição {manifest.get('editionId')}, não de {slug}"
        ])
    version = manifest["packageVersion"]
    if version > revision.package_version:
        raise PackageError([
            f"o pacote é a revisão {version}, posterior a esta "
            f"({revision.package_version})"
        ])
    try:
        parsed = parse_graph(
            files[f"{FOLDER}/nos.csv"],
            files[f"{FOLDER}/arestas.csv"],
            files[f"{FOLDER}/arestas_geometria.csv"],
        )
        save_graph_copy(session, revision, parsed, created_by=created_by)
    except (GraphFileError, RevisionDataError) as e:
        raise PackageError([str(e)]) from None

    source = source_of(session, revision)
    if source is None:
        source = PackageSource(revision_id=revision.id)
        session.add(source)
    source.created_by_id = created_by.id if created_by else None
    source.edition_slug = slug
    source.package_version = version
    source.package_hash = _sha256(files[MANIFEST])
    source.files = _store(storage, files)
    source.created_at = datetime.now(timezone.utc)
    session.flush()
    return source


def copy_package_source(
    session: Session, source: EditionRevision, target: EditionRevision
) -> None:
    """Duplicação: a revisão de destino herda a origem (os mesmos bytes,
    que são imutáveis; só o inventário é copiado)."""
    origin = source_of(session, source)
    if origin is not None:
        session.add(
            PackageSource(
                revision_id=target.id,
                created_by_id=origin.created_by_id,
                edition_slug=origin.edition_slug,
                package_version=origin.package_version,
                package_hash=origin.package_hash,
                files=dict(origin.files),
            )
        )
        session.flush()


def read_package_dir(root: Path) -> dict[str, bytes]:
    """Os arquivos de um pacote montado (`--saida` da ferramenta ou de
    [write_package]), pelos caminhos publicados."""
    if not root.is_dir():
        raise PackageError(["pasta do pacote não encontrada"])
    return _read(root)


# -------------------------------------------------------------- expositores


def _same(a: str, b: str) -> bool:
    return " ".join((a or "").split()) == " ".join((b or "").split())


def _csv_line(fields: list[str]) -> bytes:
    out = io.StringIO()
    csv.writer(out, lineterminator="").writerow(fields)
    return out.getvalue().encode("utf-8")


def apply_exhibitors(
    revision: EditionRevision, data: bytes, retired: set[str]
) -> tuple[bytes, set[str]]:
    """`expositores.csv` da origem com os cadastros do painel aplicados.
    Devolve os bytes e os códigos renomeados; lança [PackageError]."""
    from .editions import load_stand_links  # evita import circular

    lines = data.split(b"\r\n")
    header = next(csv.reader([lines[0].decode("utf-8-sig")]))
    i_code, i_name, i_category = (
        header.index(c) for c in ("id_expositor", "nome", "categoria")
    )
    rows = [next(csv.reader([line.decode("utf-8")])) for line in lines[1:-1]]
    if rows != list(csv.reader(io.StringIO(data.decode("utf-8-sig"), newline="")))[1:]:
        raise PackageError(["expositores.csv: linha com quebra dentro de um campo"])
    source_codes = {r[i_code] for r in rows}

    load_stand_links(revision)
    problems: list[str] = []
    codes = Counter(
        (e.external_code or "").strip().upper()
        for e in revision.exhibitors
        if (e.external_code or "").strip()
    )
    for code in sorted(c for c, n in codes.items() if n > 1):
        problems.append(f"código {code} usado por mais de um expositor")
    by_code = {}
    for e in sorted(revision.exhibitors, key=lambda e: e.id):
        code = (e.external_code or "").strip().upper()
        if not code:
            if e.stands:
                problems.append(
                    f"expositor {e.name!r} tem estande, mas não tem código "
                    "oficial (o id do expositor no app)"
                )
            continue  # incompleto: ainda não vai para o app
        if codes[code] > 1:
            continue
        if code in retired:
            problems.append(f"código {code} ({e.name}) foi retirado; só volta com reativação")
        elif code not in source_codes:
            if e.stands:
                problems.append(
                    f"código {code} ({e.name}) não existe na base espacial: o "
                    "painel não cria nós de aproximação"
                )
        else:
            by_code[code] = e
    if problems:
        raise PackageError(problems)

    renamed = set()
    out = [lines[0]]
    for raw, row in zip(lines[1:-1], rows):
        e = by_code.get(row[i_code])
        if e is None:
            out.append(raw)
            continue
        new = list(row)
        if not _same(row[i_name], e.name):
            new[i_name] = e.name
            renamed.add(row[i_code])
        # Categoria vazia no painel = não informada: fica a da origem.
        if e.category and not _same(row[i_category], e.category):
            new[i_category] = e.category
        out.append(raw if new == row else _csv_line(new))
    return b"\r\n".join(out + [b""]), renamed


# ---------------------------------------------------------------- exportação


def exports_of(session: Session, revision: EditionRevision) -> list[PackageExport]:
    return list(
        session.scalars(
            select(PackageExport)
            .where(
                PackageExport.revision_id == revision.id,
                PackageExport.published_at.is_(None),
            )
            .order_by(PackageExport.id.desc())
        )
    )


def build_package(
    session: Session,
    storage: PlanStorage,
    revision: EditionRevision,
    *,
    published_on: date | None = None,
) -> dict[str, bytes]:
    """Os arquivos do pacote certificado da revisão (sem gravar nada)."""
    source = source_of(session, revision)
    if source is None:
        raise PackageError([
            "esta revisão não tem pacote de origem registrado: os dados "
            "espaciais não são reconstruídos a partir da cópia do grafo"
        ])
    files = load_files(storage, source.files)
    origin = _manifest_of(files)
    plan_path = _plan_path(origin)
    graph = graph_of(session, revision)
    if graph is not None and any(
        (graph.source_files.get(name) or {}).get("sha256")
        != source.files[f"{FOLDER}/{name}"]["sha256"]
        for name in ("nos.csv", "arestas.csv")
    ):
        raise PackageError([
            "a cópia do grafo da revisão não é a do pacote de origem: "
            "registre a origem novamente"
        ])

    same_edition = origin.get("editionId") == revision.edition.slug
    version, origin_version = revision.package_version, origin["packageVersion"]
    if same_edition and version < origin_version:
        raise PackageError([
            f"a revisão {version} é anterior ao pacote de origem ({origin_version})"
        ])
    # Revisão anterior para D3: o pacote publicado da revisão de onde esta
    # veio; sem ele, a origem, se for uma versão anterior da mesma edição.
    previous = published_base(session, storage, revision)
    if previous is None and same_edition and version > origin_version:
        previous = files
    csvs = _csvs_of(files)
    tool = _tool()
    changes = id_changes_of(session, revision)
    if previous is None:
        if changes:
            raise PackageError([
                "esta revisão não tem revisão anterior publicada: não há "
                "histórico de ids a alterar"
            ])
        history = {}
    else:
        history = _history(
            _manifest_of(previous), changes,
            before=set(tool._lugares(_csvs_of(previous))),
            now=set(tool._lugares(csvs)),
        )
    retired = set(history.get("idsRetirados", [])) - {
        r["id"] for r in history.get("idsReativados", [])
    }
    csvs["expositores.csv"], renamed = apply_exhibitors(
        revision, csvs["expositores.csv"], retired
    )

    if previous is None and same_edition and version == origin_version:
        if csvs["expositores.csv"] != files[f"{FOLDER}/expositores.csv"]:
            raise PackageError([
                f"a revisão {version} é o próprio pacote de origem: as "
                "alterações do painel exigem uma revisão com packageVersion "
                f"maior que {origin_version}"
            ])
        certify(files)
        return files

    names = origin.get("nomes") or {}
    declared = {
        "edition_id": revision.edition.slug,
        "package_version": version,
        "publicado_em": (published_on or datetime.now(timezone.utc).date()).isoformat(),
        "evento": names.get("evento"),
        "edicao": revision.edition.name,
    }
    with tempfile.TemporaryDirectory(prefix="expogo_pacote_") as tmp:
        entry = Path(tmp) / "entrada"
        _write(entry, csvs)
        plan = Path(tmp) / "planta" / PurePosixPath(plan_path).name
        _write(plan.parent, {plan.name: files[plan_path]})
        before = None
        if previous is not None:
            before = Path(tmp) / "anterior"
            _write(before, previous)
        output = Path(tmp) / "saida"
        try:
            tool.montar(
                entry,
                plan,
                output,
                declarados=declared,
                regras=origin.get("regrasLocais"),
                historico=history,
                anterior=before,
                renomes_confirmados=frozenset(renamed),
                app_raiz=APP_ROOT,
            )
        except tool.Reprovado as e:
            raise PackageError(_clean(e.problemas, tmp)) from None
        return _read(output)


def _csvs_of(files: dict[str, bytes]) -> dict[str, bytes]:
    return {name: files[f"{FOLDER}/{name}"] for name in CSVS}


def _history(previous: dict, changes, *, before: set[str], now: set[str]) -> dict:
    """O histórico de ids desta revisão: o acumulado da anterior mais as
    mudanças registradas no painel, validadas (D3). Lança [PackageError]."""
    retired = set(previous.get("idsRetirados", []))
    reactivated = list(previous.get("idsReativados", []))
    already = {r["id"] for r in reactivated}
    problems = []
    for c in changes:
        i = c.place_id
        if c.kind == IdChangeKind.RETIRADO:
            if i in retired:
                problems.append(f"{i} já foi retirado numa revisão anterior")
            elif i not in before:
                problems.append(f"{i} não existe na revisão anterior")
            elif i in now:
                problems.append(
                    f"{i} ainda está na base espacial desta revisão: a retirada "
                    "exige uma origem espacial sem ele (o painel não remove nós)"
                )
            else:
                retired.add(i)
        else:
            if i not in retired:
                problems.append(f"{i} não foi retirado numa revisão publicada")
            elif i in already:
                problems.append(f"{i} já foi reativado")
            elif i not in now:
                problems.append(f"{i} não está na base espacial desta revisão")
            else:
                reactivated.append({"id": i, "justificativa": c.justification})
    if problems:
        raise PackageError(problems)
    return {"idsRetirados": sorted(retired), "idsReativados": reactivated}


# ------------------------------------------------- histórico de ids (D3)

#: Ids de lugar do pacote: expositores, POIs e banheiros.
PLACE_ID_PATTERN = re.compile(r"^(EXP|POI|WC)[0-9]{1,6}$")
MAX_JUSTIFICATION = 500


def id_changes_of(session: Session, revision: EditionRevision) -> list[RevisionIdChange]:
    return list(
        session.scalars(
            select(RevisionIdChange)
            .where(RevisionIdChange.revision_id == revision.id)
            .order_by(RevisionIdChange.place_id)
        )
    )


def add_id_change(
    session: Session,
    revision: EditionRevision,
    *,
    place_id: str,
    kind: IdChangeKind,
    justification: str | None,
    created_by: AdminUser | None,
) -> RevisionIdChange:
    """Registra a retirada ou a reativação de um id nesta revisão. A
    validação contra a revisão anterior e a base espacial é feita na
    exportação (o mesmo caminho da certificação)."""
    _require_editable(revision)
    place_id = (place_id or "").strip().upper()
    if not PLACE_ID_PATTERN.fullmatch(place_id):
        raise PackageError(["id inválido: use um id de lugar (ex.: EXP001, POI001, WC001)"])
    justification = " ".join((justification or "").split()) or None
    if kind == IdChangeKind.REATIVADO and not justification:
        raise PackageError(["a reativação exige uma justificativa"])
    if justification and len(justification) > MAX_JUSTIFICATION:
        raise PackageError([f"a justificativa pode ter no máximo {MAX_JUSTIFICATION} caracteres"])
    if any(c.place_id == place_id for c in id_changes_of(session, revision)):
        raise PackageError([f"{place_id} já tem uma mudança registrada nesta revisão"])
    change = RevisionIdChange(
        revision_id=revision.id,
        place_id=place_id,
        kind=kind,
        justification=justification,
        created_by_id=created_by.id if created_by else None,
    )
    session.add(change)
    session.flush()
    return change


def remove_id_change(
    session: Session, revision: EditionRevision, change: RevisionIdChange
) -> None:
    _require_editable(revision)
    if change.revision_id != revision.id:
        raise PackageError(["mudança de outra revisão"])
    session.delete(change)
    session.flush()


# ---------------------------------------------------------- publicados


def published_export_of(
    session: Session, revision: EditionRevision
) -> PackageExport | None:
    return session.scalar(
        select(PackageExport).where(
            PackageExport.revision_id == revision.id,
            PackageExport.published_at.is_not(None),
        )
    )


def published_base(
    session: Session, storage: PlanStorage, revision: EditionRevision
) -> dict[str, bytes] | None:
    """O pacote publicado da revisão de onde [revision] veio, na mesma
    edição (a revisão anterior para D3), ou None."""
    if revision.source_revision_id is None:
        return None
    base = session.get(EditionRevision, revision.source_revision_id)
    if base is None or base.edition_id != revision.edition_id:
        return None
    export = published_export_of(session, base)
    return load_files(storage, export.files) if export is not None else None


def export_package(
    session: Session,
    storage: PlanStorage,
    revision: EditionRevision,
    *,
    created_by: AdminUser | None,
    published_on: date | None = None,
) -> PackageExport:
    """Monta, certifica e guarda o pacote da revisão (ver o módulo)."""
    files = build_package(session, storage, revision, published_on=published_on)
    export = PackageExport(
        revision_id=revision.id,
        created_by_id=created_by.id if created_by else None,
        package_version=revision.package_version,
        package_hash=_sha256(files[MANIFEST]),
        files=_store(storage, files),
    )
    session.add(export)
    session.flush()
    return export


def write_package(storage: PlanStorage, export: PackageExport, root: Path) -> None:
    """Grava o pacote exportado em [root] (que não pode existir), na
    estrutura que `FilePackageSource`/`PackageStore.prepare` leem."""
    if root.exists():
        raise PackageError(["a pasta de saída já existe"])
    _write(root, load_files(storage, export.files))
