"""Monta e certifica um pacote espacial da ABCasa (ADR-F53-001, Fase 5).

## Entrada

- `--entrada DIR`: os 6 CSVs (`arestas.csv`, `arestas_geometria.csv`,
  `expositores.csv`, `nos.csv`, `pois.csv`, `referencias_ponto.csv`), em
  **CRLF** (o formato canônico do pacote; um arquivo em LF é recusado, nunca
  convertido);
- `--planta ARQ`: a planta PNG (obrigatória);
- declarações: `--edition-id`, `--package-version`, `--publicado-em`,
  `--evento`, `--edicao`;
- `--regras ARQ.json`: `regrasLocais` (`{"pontosLadoNaoConfirmado": [...]}`).
  Sem ela, herda as da `--anterior`; sem nenhuma das duas, é erro;
- `--historico ARQ.json` (opcional): `{"idsRetirados": [...],
  "idsReativados": [{"id", "justificativa"}]}`;
- `--anterior DIR` (opcional): o pacote da revisão anterior (a mesma
  estrutura da saída), para a comparação D3. A revisão 1 não tem anterior:
  sem `--anterior`, o histórico precisa ser vazio (nada é inventado);
- `--confirmar-renome ID` (repetível): confirma uma mudança de nome de um id
  em relação à revisão anterior.

`schemaBase` e `appMinimo` vêm do projeto (`app_database.dart`,
`pubspec.yaml`), como no gerador do manifesto.

## Saída

`--saida DIR` (não pode existir): a estrutura dos assets do app, a mesma que
`FilePackageSource`/`PackageStore.prepare` leem:

```
DIR/assets/base_espacial/{6 CSVs, manifest.json}
DIR/assets/map/<nome da planta>
```

Os arquivos de entrada são copiados **byte a byte**; o manifesto é o do
gerador (`gerar_manifesto.construir_manifesto`). Mesmas entradas, mesmos
bytes. A saída só aparece se a certificação passar (montada numa pasta
temporária e renomeada).

## Certificação

`--certificar DIR` confere um pacote já montado. Na montagem, ela roda sempre.
Recusa: arquivo ausente ou a mais; hash ou tamanho divergente; CSV fora de
CRLF; planta inválida ou com dimensões diferentes; `maxImageY` divergente;
nó fora do quadro; id duplicado; aresta, geometria ou referência apontando
para nó ou aresta inexistente; id retirado reutilizado sem reativação;
esquema ou versão mínima incompatível com o app. Com `--anterior`, também as
regras D3 (abaixo).

A conferência definitiva no app continua sendo a do `PackageStore.prepare`
(o mesmo validador do boot, com a base reprocessada pelo carregador do app);
esta ferramenta reprova antes, com mensagens de quem monta o pacote.

## Comparação com a revisão anterior (D3)

- mesma edição e `packageVersion` maior;
- um id de lugar (`EXP…`, `POI…`, `WC…`) que existia e sumiu precisa estar
  em `idsRetirados`; os retirados antes continuam retirados (cumulativo);
- um id retirado só volta com `idsReativados` (com justificativa), e só se
  ele foi retirado numa revisão anterior;
- o mesmo id com outro nome (além de acento, caixa e espaços) exige
  `--confirmar-renome`.

Uso:
    python tool/package/montar_pacote.py --entrada DIR --planta ARQ --saida DIR [...]
    python tool/package/montar_pacote.py --certificar DIR [--anterior DIR]

Saída 0 = certificado; 1 = reprovado (lista os problemas); 2 = erro de uso.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import os
import re
import shutil
import sys
import tempfile
import unicodedata
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gerar_manifesto as g  # noqa: E402

PASTA = g.PASTA
MANIFESTO = g.MANIFESTO
LUGAR = ("EXP", "POI", "WC")


class Reprovado(Exception):
    def __init__(self, problemas: list[str]):
        super().__init__("\n".join(problemas))
        self.problemas = problemas


def _linhas(dados: bytes) -> list[dict]:
    return list(csv.DictReader(io.StringIO(dados.decode("utf-8"), newline="")))


def _crlf(dados: bytes) -> bool:
    return (dados.endswith(b"\r\n") and dados.count(b"\n") == dados.count(b"\r\n")
            and dados.count(b"\r") == dados.count(b"\r\n"))


def _normal(nome: str) -> str:
    sem_acento = "".join(c for c in unicodedata.normalize("NFD", nome) if not unicodedata.combining(c))
    return " ".join(sem_acento.casefold().split())


def _lugares(csvs: dict[str, bytes]) -> dict[str, str]:
    """id de lugar → nome, de `expositores.csv` e `pois.csv`."""
    out = {}
    for linha in _linhas(csvs["expositores.csv"]):
        out[linha["id_expositor"]] = linha["nome"]
    for linha in _linhas(csvs["pois.csv"]):
        out[linha["id_poi"]] = linha["nome"]
    return out


_HASH = re.compile(r"^[0-9a-f]{64}$")
_EDICAO = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
_DATA = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")
_ID_LUGAR = re.compile(r"^(EXP|POI|WC)[0-9]+$")
_PONTO = re.compile(r"^P\|PA[0-9]+$")
#: Caminho da planta no pacote: só `assets/map/<nome>.png` (o mesmo de
#: `isPackagePath` no app e de `package_export._PLAN_PATH` no backend).
CAMINHO_PLANTA = re.compile(r"^assets/map/[A-Za-z0-9][A-Za-z0-9._-]{0,99}\.png$")
_RAIZ_CHAVES = {"formatoPacote", "editionId", "packageVersion", "publicadoEm", "nomes",
                "compatibilidade", "arquivos", "planta", "convencaoEspacial",
                "idsRetirados", "idsReativados", "regrasLocais"}


def _inteiro(v) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def _texto(v) -> bool:
    return isinstance(v, str) and v != ""


def _data_valida(v) -> bool:
    """`AAAA-MM-DD` de uma data que existe no calendário (proléptico
    gregoriano, anos 0000 a 9999), como `PackageManifest._isDate` no app:
    `2026-02-31` não existe; `2024-02-29` existe."""
    if not _texto(v) or not _DATA.fullmatch(v):
        return False
    ano, mes, dia = int(v[:4]), int(v[5:7]), int(v[8:10])
    bissexto = ano % 4 == 0 and (ano % 100 != 0 or ano % 400 == 0)
    dias = (31, 29 if bissexto else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
    return 1 <= mes <= 12 and 1 <= dia <= dias[mes - 1]


def validar_estrutura(m) -> list[str]:
    """Problemas de **estrutura** do manifesto, com as mesmas regras do
    parser do app (`PackageManifest.parse`): objetos com exatamente as
    chaves do formato, tipos estritos (booleano não é inteiro), hashes em
    hexadecimal minúsculo, `arquivos` sem caminho repetido e só com os 6
    CSVs, planta só em `assets/map/*.png`. Roda antes de qualquer leitura
    de arquivo: um caminho do manifesto nunca sai do pacote."""
    p: list[str] = []

    def objeto(v, onde: str, chaves: set[str]) -> dict | None:
        if not isinstance(v, dict):
            p.append(f"{onde} precisa ser um objeto")
            return None
        p.extend(f"{onde}: chave desconhecida {k!r}" for k in sorted(set(v) - chaves))
        p.extend(f"{onde}: falta a chave {k!r}" for k in sorted(chaves - set(v)))
        return v

    def lista(o: dict, chave: str, onde: str) -> list:
        v = o.get(chave)
        if chave in o and not isinstance(v, list):
            p.append(f"{onde}.{chave} precisa ser uma lista")
            return []
        return v or []

    def exige(cond: bool, msg: str) -> None:
        if not cond:
            p.append(msg)

    raiz = objeto(m, "manifesto", _RAIZ_CHAVES)
    if raiz is None:
        return p
    exige(raiz.get("formatoPacote") == 1 and _inteiro(raiz.get("formatoPacote")),
          "formatoPacote precisa ser 1")
    exige(_texto(raiz.get("editionId")) and bool(_EDICAO.match(raiz["editionId"])),
          "editionId fora do formato")
    exige(_inteiro(raiz.get("packageVersion")) and raiz["packageVersion"] >= 1,
          "packageVersion precisa ser um inteiro ≥ 1")
    exige(_data_valida(raiz.get("publicadoEm")),
          "publicadoEm precisa ser uma data AAAA-MM-DD existente")
    nomes = objeto(raiz.get("nomes"), "nomes", {"evento", "edicao"})
    if nomes is not None:
        for k in ("evento", "edicao"):
            exige(_texto(nomes.get(k)) and nomes[k].strip() == nomes[k], f"nomes.{k} inválido")
    compat = objeto(raiz.get("compatibilidade"), "compatibilidade", {"schemaBase", "appMinimo"})
    if compat is not None:
        for k in ("schemaBase", "appMinimo"):
            exige(_inteiro(compat.get(k)) and compat[k] >= 1, f"compatibilidade.{k} precisa ser um inteiro ≥ 1")
    vistos = set()
    esperados = {f"{PASTA}/{n}" for n in g.CSVS}
    for i, item in enumerate(lista(raiz, "arquivos", "manifesto")):
        onde = f"arquivos[{i}]"
        o = objeto(item, onde, {"caminho", "bytes", "sha256"})
        if o is None:
            continue
        caminho = o.get("caminho")
        if not _texto(caminho):
            p.append(f"{onde}.caminho precisa ser um texto não vazio")
        elif caminho in vistos:
            p.append(f"{onde}: caminho {caminho!r} repetido")
        elif caminho not in esperados:
            p.append(f"{onde}: caminho {caminho!r} fora do pacote")
        else:
            vistos.add(caminho)
        exige(_inteiro(o.get("bytes")) and o["bytes"] >= 0, f"{onde}.bytes precisa ser um inteiro ≥ 0")
        exige(_texto(o.get("sha256")) and bool(_HASH.match(o["sha256"])), f"{onde}.sha256 inválido")
    planta = objeto(raiz.get("planta"), "planta", {"arquivo", "largura", "altura", "bytes", "sha256"})
    if planta is not None:
        exige(_texto(planta.get("arquivo")) and bool(CAMINHO_PLANTA.match(planta["arquivo"])),
              "planta.arquivo precisa ser assets/map/<nome>.png")
        for k in ("largura", "altura", "bytes"):
            exige(_inteiro(planta.get(k)) and planta[k] > 0, f"planta.{k} precisa ser um inteiro > 0")
        exige(_texto(planta.get("sha256")) and bool(_HASH.match(planta["sha256"])), "planta.sha256 inválido")
    conv = objeto(raiz.get("convencaoEspacial"), "convencaoEspacial",
                  {"eixoY", "unidade", "transformacao", "maxImageY"})
    if conv is not None:
        for chave, valor in (("eixoY", "imagem_y_para_baixo"), ("unidade", "unidade_da_planta"),
                             ("transformacao", "yApp = maxImageY - yCsv")):
            exige(conv.get(chave) == valor, f"convencaoEspacial.{chave} precisa ser {valor!r}")
        v = conv.get("maxImageY")
        exige(isinstance(v, (int, float)) and not isinstance(v, bool) and v > 0 and v == v and v != float("inf"),
              "convencaoEspacial.maxImageY precisa ser um número > 0")
    retirados = []
    for i, ident in enumerate(lista(raiz, "idsRetirados", "manifesto")):
        if not isinstance(ident, str) or not _ID_LUGAR.match(ident) or ident in retirados:
            p.append(f"idsRetirados[{i}] inválido ou repetido")
        else:
            retirados.append(ident)
    reativados = set()
    for i, item in enumerate(lista(raiz, "idsReativados", "manifesto")):
        o = objeto(item, f"idsReativados[{i}]", {"id", "justificativa"})
        if o is None:
            continue
        ident, just = o.get("id"), o.get("justificativa")
        exige(isinstance(ident, str) and bool(_ID_LUGAR.match(ident)) and ident not in reativados
              and ident in retirados, f"idsReativados[{i}].id inválido, repetido ou não retirado")
        exige(_texto(just) and just.strip() == just, f"idsReativados[{i}].justificativa inválida")
        reativados.add(ident)
    regras = objeto(raiz.get("regrasLocais"), "regrasLocais", {"pontosLadoNaoConfirmado"})
    if regras is not None:
        pontos = []
        for i, ident in enumerate(lista(regras, "pontosLadoNaoConfirmado", "regrasLocais")):
            if not isinstance(ident, str) or not _PONTO.match(ident) or ident in pontos:
                p.append(f"regrasLocais.pontosLadoNaoConfirmado[{i}] inválido ou repetido")
            else:
                pontos.append(ident)
    return p


def ler_pacote(raiz: Path) -> tuple[dict, dict[str, bytes], bytes | None, list[str]]:
    """Manifesto, CSVs, planta e arquivos a mais de um pacote montado. Um
    manifesto ilegível ou de estrutura inválida reprova antes de qualquer
    outro arquivo ser lido."""
    mpath = raiz / MANIFESTO
    if not mpath.is_file():
        raise Reprovado([f"manifesto ausente: {MANIFESTO}"])
    try:
        manifesto = json.loads(mpath.read_bytes().decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        raise Reprovado(["manifesto ilegível (JSON UTF-8 inválido)"]) from None
    estrutura = validar_estrutura(manifesto)
    if estrutura:
        raise Reprovado([f"manifesto: {e}" for e in estrutura])
    csvs = {}
    for nome in g.CSVS:
        f = raiz / PASTA / nome
        if f.is_file():
            csvs[nome] = f.read_bytes()
    planta_rel = manifesto.get("planta", {}).get("arquivo", "")
    planta_f = raiz / planta_rel
    planta = planta_f.read_bytes() if planta_rel and planta_f.is_file() else None
    esperados = {MANIFESTO, planta_rel} | {f"{PASTA}/{n}" for n in g.CSVS}
    a_mais = sorted(
        p.relative_to(raiz).as_posix()
        for p in raiz.rglob("*")
        if p.is_file() and p.relative_to(raiz).as_posix() not in esperados
    )
    return manifesto, csvs, planta, a_mais


def certificar(raiz: Path, *, app_raiz: Path = g.RAIZ, anterior: Path | None = None,
               renomes_confirmados: frozenset[str] = frozenset()) -> dict:
    """Confere o pacote em [raiz]. Devolve o manifesto; lança [Reprovado]."""
    manifesto, csvs, planta, a_mais = ler_pacote(raiz)
    problemas = [f"arquivo a mais, não listado: {p}" for p in a_mais]

    # Inventário, bytes e hashes, contra o manifesto.
    declarados = {a["caminho"]: a for a in manifesto.get("arquivos", [])}
    for nome in g.CSVS:
        rel = f"{PASTA}/{nome}"
        if nome not in csvs:
            problemas.append(f"arquivo ausente: {rel}")
            continue
        dados = csvs[nome]
        if not _crlf(dados):
            problemas.append(f"{rel}: fim de linha diferente de CRLF (formato canônico do pacote)")
        info = declarados.get(rel)
        if info is None:
            problemas.append(f"manifesto não lista {rel}")
            continue
        if info["bytes"] != len(dados):
            problemas.append(f"{rel}: {len(dados)} bytes, manifesto declara {info['bytes']}")
        if info["sha256"] != hashlib.sha256(dados).hexdigest():
            problemas.append(f"{rel}: SHA-256 divergente do manifesto")
    for rel in set(declarados) - {f"{PASTA}/{n}" for n in g.CSVS}:
        problemas.append(f"manifesto lista {rel}, que não faz parte do pacote")

    # Planta.
    plano = manifesto.get("planta", {})
    if planta is None:
        problemas.append(f"planta ausente: {plano.get('arquivo')}")
    else:
        if plano.get("bytes") != len(planta) or plano.get("sha256") != hashlib.sha256(planta).hexdigest():
            problemas.append("planta: bytes ou SHA-256 divergente do manifesto")
        try:
            dims = g.dimensoes_png(planta)
            if dims != (plano.get("largura"), plano.get("altura")):
                problemas.append(f"planta: imagem {dims[0]} × {dims[1]}, manifesto declara "
                                 f"{plano.get('largura')} × {plano.get('altura')}")
        except g.ErroGeracao as e:
            problemas.append(f"planta: {e}")

    # Compatibilidade com o app.
    compat = manifesto.get("compatibilidade", {})
    if compat.get("schemaBase") != g.schema_base(app_raiz):
        problemas.append(f"schemaBase {compat.get('schemaBase')} incompatível com o app "
                         f"({g.schema_base(app_raiz)})")
    if not isinstance(compat.get("appMinimo"), int) or compat["appMinimo"] > g.app_minimo(app_raiz):
        problemas.append(f"appMinimo {compat.get('appMinimo')} acima do versionCode do app "
                         f"({g.app_minimo(app_raiz)})")

    if len(csvs) == len(g.CSVS) and all(_crlf(d) for d in csvs.values()):
        problemas += _conferir_base(manifesto, csvs)
        if anterior is not None:
            problemas += _comparar(manifesto, csvs, anterior, renomes_confirmados)
        elif manifesto.get("idsRetirados") or manifesto.get("idsReativados"):
            problemas.append("histórico de ids sem revisão anterior (--anterior): nada é inventado")

    if problemas:
        raise Reprovado(problemas)
    return manifesto


def _conferir_base(manifesto: dict, csvs: dict[str, bytes]) -> list[str]:
    problemas = []
    nos = _linhas(csvs["nos.csv"])
    arestas = _linhas(csvs["arestas.csv"])
    for nome, linhas, chave in (("nos.csv", nos, "id"), ("arestas.csv", arestas, "id"),
                                ("expositores.csv", _linhas(csvs["expositores.csv"]), "id_expositor"),
                                ("pois.csv", _linhas(csvs["pois.csv"]), "id_poi")):
        ids = [l[chave] for l in linhas]
        repetidos = sorted({i for i in ids if ids.count(i) > 1})
        if repetidos:
            problemas.append(f"{nome}: ids duplicados {repetidos[:5]}")
    no_ids = {n["id"] for n in nos}
    aresta_ids = {a["id"] for a in arestas}
    soltas = [a["id"] for a in arestas if a["origem"] not in no_ids or a["destino"] not in no_ids]
    if soltas:
        problemas.append(f"arestas.csv: {len(soltas)} aresta(s) com nó inexistente: {soltas[:5]}")
    geo = {l["id_aresta"] for l in _linhas(csvs["arestas_geometria.csv"])} - aresta_ids
    if geo:
        problemas.append(f"arestas_geometria.csv: aresta(s) inexistente(s) {sorted(geo)[:5]}")
    refs = {l["id_no"] for l in _linhas(csvs["referencias_ponto.csv"])} - no_ids
    if refs:
        problemas.append(f"referencias_ponto.csv: nó(s) inexistente(s) {sorted(refs)[:5]}")
    # Expositor ↔ nó, como no carregador do app (expositoresSemNo /
    # expositoresForaDoCatalogo).
    no_exp = {n["id_expositor"] for n in nos if n["id_expositor"]}
    cat_exp = {l["id_expositor"] for l in _linhas(csvs["expositores.csv"])}
    if cat_exp - no_exp:
        problemas.append(f"expositor(es) do catálogo sem nó: {sorted(cat_exp - no_exp)[:5]}")
    if no_exp - cat_exp:
        problemas.append(f"id_expositor em nós, ausente do catálogo: {sorted(no_exp - cat_exp)[:5]}")
    plano = manifesto.get("planta", {})
    w, h = plano.get("largura", 0), plano.get("altura", 0)
    fora = [n["id"] for n in nos if not (0 <= float(n["x"]) <= w and 0 <= float(n["y"]) <= h)]
    if fora:
        problemas.append(f"{len(fora)} nó(s) fora do quadro {w} × {h}: {fora[:5]}")
    derivado = g.max_image_y(csvs["nos.csv"])
    if manifesto.get("convencaoEspacial", {}).get("maxImageY") != derivado:
        problemas.append(f"maxImageY declarado {manifesto.get('convencaoEspacial', {}).get('maxImageY')}, "
                         f"derivado dos nós {derivado}")
    lugares = _lugares(csvs)
    retirados = set(manifesto.get("idsRetirados", []))
    reativados = {r["id"] for r in manifesto.get("idsReativados", [])}
    for i in sorted((retirados & set(lugares)) - reativados):
        problemas.append(f"id retirado {i} reutilizado sem idsReativados")
    for i in sorted(reativados - retirados):
        problemas.append(f"id reativado {i} não está em idsRetirados")
    for i in sorted(reativados - set(lugares)):
        problemas.append(f"id reativado {i} não está no catálogo")
    aproximacao = {n["id"] for n in nos if n["tipo"] == "APROXIMACAO"}
    for i in manifesto.get("regrasLocais", {}).get("pontosLadoNaoConfirmado", []):
        if i not in aproximacao:
            problemas.append(f"regrasLocais: {i} não é ponto de aproximação da base")
    return problemas


def _comparar(manifesto: dict, csvs: dict[str, bytes], anterior: Path,
              renomes_confirmados: frozenset[str]) -> list[str]:
    try:
        ant_manifesto, ant_csvs, _, _ = ler_pacote(anterior)
    except Reprovado as e:
        return [f"revisão anterior ilegível: {p}" for p in e.problemas]
    if len(ant_csvs) != len(g.CSVS):
        return ["revisão anterior incompleta"]
    problemas = []
    if manifesto.get("editionId") != ant_manifesto.get("editionId"):
        problemas.append(f"edição {manifesto.get('editionId')} diferente da anterior "
                         f"{ant_manifesto.get('editionId')}")
    if not manifesto.get("packageVersion", 0) > ant_manifesto.get("packageVersion", 0):
        problemas.append(f"packageVersion {manifesto.get('packageVersion')} não é maior que a anterior "
                         f"({ant_manifesto.get('packageVersion')})")
    atuais, antes = _lugares(csvs), _lugares(ant_csvs)
    retirados = set(manifesto.get("idsRetirados", []))
    reativados = {r["id"] for r in manifesto.get("idsReativados", [])}
    ant_retirados = set(ant_manifesto.get("idsRetirados", []))
    for i in sorted(set(antes) - set(atuais) - retirados):
        problemas.append(f"id {i} saiu do catálogo sem constar em idsRetirados")
    for i in sorted(ant_retirados - retirados):
        problemas.append(f"id {i} retirado antes não consta mais em idsRetirados (o histórico é cumulativo)")
    for i in sorted(reativados - ant_retirados):
        problemas.append(f"id {i} reativado sem ter sido retirado numa revisão anterior")
    for i in sorted(set(atuais) & set(antes)):
        if _normal(atuais[i]) != _normal(antes[i]) and i not in renomes_confirmados:
            problemas.append(f"id {i} mudou de nome ({antes[i]!r} → {atuais[i]!r}): confirme com "
                             f"--confirmar-renome {i}")
    return problemas


def montar(entrada: Path, planta: Path, saida: Path, *, declarados: dict, regras: dict | None = None,
           historico: dict | None = None, anterior: Path | None = None,
           renomes_confirmados: frozenset[str] = frozenset(), app_raiz: Path = g.RAIZ) -> dict:
    if saida.exists():
        raise Reprovado([f"saída já existe: {saida}"])
    csvs = {}
    for nome in g.CSVS:
        f = entrada / nome
        if not f.is_file():
            raise Reprovado([f"arquivo ausente na entrada: {nome}"])
        csvs[nome] = f.read_bytes()
    nao_crlf = [n for n, d in csvs.items() if not _crlf(d)]
    if nao_crlf:
        raise Reprovado([f"{n}: fim de linha diferente de CRLF (formato canônico; nada é convertido)"
                         for n in nao_crlf])
    if not planta.is_file():
        raise Reprovado([f"planta ausente: {planta}"])
    if regras is None:
        if anterior is None:
            raise Reprovado(["regrasLocais: informe --regras (ou --anterior para herdar)"])
        regras = json.loads((anterior / MANIFESTO).read_text(encoding="utf-8"))["regrasLocais"]
    historico = historico or {}
    planta_rel = f"assets/map/{planta.name}"
    try:
        manifesto = g.construir_manifesto(
            csvs, planta.read_bytes(), planta_caminho=planta_rel, declarados=declarados,
            schema=g.schema_base(app_raiz), app_min=g.app_minimo(app_raiz), regras=regras,
            ids_retirados=historico.get("idsRetirados"), ids_reativados=historico.get("idsReativados"),
        )
    except g.ErroGeracao as e:
        raise Reprovado([str(e)]) from None
    saida.parent.mkdir(parents=True, exist_ok=True)
    trabalho = Path(tempfile.mkdtemp(prefix=".montagem_", dir=saida.parent))
    try:
        for nome, dados in csvs.items():
            destino = trabalho / PASTA / nome
            destino.parent.mkdir(parents=True, exist_ok=True)
            destino.write_bytes(dados)
        (trabalho / MANIFESTO).write_bytes(manifesto)
        (trabalho / planta_rel).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(planta, trabalho / planta_rel)
        resultado = certificar(trabalho, app_raiz=app_raiz, anterior=anterior,
                               renomes_confirmados=renomes_confirmados)
        os.replace(trabalho, saida)
        return resultado
    finally:
        if trabalho.exists():
            shutil.rmtree(trabalho)


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if stream.encoding and stream.encoding.lower() != "utf-8":
            stream.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--entrada", type=Path)
    ap.add_argument("--planta", type=Path)
    ap.add_argument("--saida", type=Path)
    ap.add_argument("--certificar", type=Path)
    ap.add_argument("--anterior", type=Path)
    ap.add_argument("--regras", type=Path)
    ap.add_argument("--historico", type=Path)
    ap.add_argument("--confirmar-renome", action="append", default=[])
    ap.add_argument("--edition-id")
    ap.add_argument("--package-version", type=int)
    ap.add_argument("--publicado-em")
    ap.add_argument("--evento")
    ap.add_argument("--edicao")
    args = ap.parse_args(argv)
    renomes = frozenset(args.confirmar_renome)
    try:
        if args.certificar:
            m = certificar(args.certificar, anterior=args.anterior, renomes_confirmados=renomes)
        elif args.entrada and args.planta and args.saida:
            m = montar(
                args.entrada, args.planta, args.saida,
                declarados={"edition_id": args.edition_id, "package_version": args.package_version,
                            "publicado_em": args.publicado_em, "evento": args.evento, "edicao": args.edicao},
                regras=json.loads(args.regras.read_text(encoding="utf-8")) if args.regras else None,
                historico=json.loads(args.historico.read_text(encoding="utf-8")) if args.historico else None,
                anterior=args.anterior, renomes_confirmados=renomes,
            )
        else:
            ap.print_usage(sys.stderr)
            return 2
    except Reprovado as e:
        print("REPROVADO:", file=sys.stderr)
        for p in e.problemas:
            print(f"  - {p}", file=sys.stderr)
        return 1
    print(f"CERTIFICADO: {m['editionId']} versão {m['packageVersion']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
