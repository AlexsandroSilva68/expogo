"""Gera (ou confere) o manifesto do pacote espacial (ADR-F53-001, D8).

O manifesto descreve os arquivos **como estão**: lê os 6 CSVs de
`assets/base_espacial/` e a planta de `assets/map/`, sem alterar nenhum
byte, e deriva do próprio projeto o que não é declarado à mão:

- bytes e SHA-256 de cada CSV e da planta;
- dimensões da planta, lidas do cabeçalho `IHDR` do PNG;
- `maxImageY`, o maior `y` de imagem de `nos.csv`;
- `schemaBase`, de `AppDatabase.schemaVersion` (`lib/data/db/app_database.dart`);
- `appMinimo`, o `versionCode` do `pubspec.yaml` (`version: x.y.z+N`).

O que é declarado vem dos argumentos (identificação e nomes), com os valores
da revisão 1 de `abcasa-2026` como padrão. As `regrasLocais` são dado do
pacote desde a Fase 2 (o app as lê do manifesto, não de constante no código):
o gerador **preserva** as do manifesto existente; sem manifesto, usa as da
revisão 1.

Saída determinística: mesmas entradas, mesmos bytes (ordem fixa das chaves,
listas ordenadas, UTF-8, LF, indentação de 2 espaços e quebra de linha
final). Sem data/hora do momento da geração.

Uso:
    python tool/package/gerar_manifesto.py            # grava o manifesto
    python tool/package/gerar_manifesto.py --verificar  # 0 = igual; 1 = difere

Planta ausente é erro (2): o manifesto oficial exige a planta (D8).
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import re
import struct
import sys
import zlib
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[2]
PASTA = "assets/base_espacial"
CSVS = (
    "arestas.csv",
    "arestas_geometria.csv",
    "expositores.csv",
    "nos.csv",
    "pois.csv",
    "referencias_ponto.csv",
)
PLANTA = "assets/map/planta_abcasa_2026.png"
MANIFESTO = f"{PASTA}/manifest.json"

PADRAO = {
    "edition_id": "abcasa-2026",
    "package_version": 1,
    # Revisão 1 = base da F5.1C.2, certificada no APK integrado em
    # 2026-10-20 (log de desenvolvimento). Valor declarado, não do relógio.
    "publicado_em": "2026-10-20",
    "evento": "ABCasa Fair",
    "edicao": "ABCasa 2026",
}

#: Regras locais da revisão 1 (até a Fase 2, `kStandSideUnverifiedNodeIds`
#: em `lib/domain/instructions/stand_side.dart`).
REGRAS_REVISAO_1 = {
    "pontosLadoNaoConfirmado": ["P|PA0029", "P|PA0309", "P|PA0391", "P|PA0668", "P|PA0790"],
}


class ErroGeracao(Exception):
    pass


def _sha256(dados: bytes) -> str:
    return hashlib.sha256(dados).hexdigest()


#: Limites da planta: o maior lado aceito pelo painel (`storage.py`) e um
#: teto de pixels, para que a descompactação tenha um limite conhecido.
MAX_LADO_PLANTA = 20000
MAX_PIXELS_PLANTA = 100_000_000
#: Canais por tipo de cor do PNG e profundidades válidas de cada um.
_CANAIS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
_PROFUNDIDADES = {0: {1, 2, 4, 8, 16}, 2: {8, 16}, 3: {1, 2, 4, 8}, 4: {8, 16}, 6: {8, 16}}
#: Passadas do entrelaçamento Adam7: (x inicial, y inicial, passo x, passo y).
_ADAM7 = ((0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2))
_CRITICOS = {b"IHDR", b"PLTE", b"IDAT", b"IEND"}


def _segmentos(largura: int, altura: int, bits_por_pixel: int, entrelacado: bool) -> list[tuple[int, int]]:
    """As linhas dos dados descompactados, em ordem: (tamanho da linha com o
    byte de filtro, quantidade de linhas), uma entrada por passada."""
    def linha(colunas: int) -> int:
        return 1 + (colunas * bits_por_pixel + 7) // 8
    if not entrelacado:
        return [(linha(largura), altura)]
    segmentos = []
    for x, y, px, py in _ADAM7:
        colunas = -(-(largura - x) // px) if largura > x else 0
        quantidade = -(-(altura - y) // py) if altura > y else 0
        if colunas and quantidade:
            segmentos.append((linha(colunas), quantidade))
    return segmentos


class _Filtros:
    """Confere, no fluxo descompactado, o byte de filtro de cada linha
    (0 a 4), sem guardar os dados."""

    def __init__(self, segmentos: list[tuple[int, int]]):
        self.linhas = [t for t, q in segmentos for _ in range(q)]
        self.i = 0
        self.resto = 0

    def receber(self, parte: bytes) -> None:
        pos = 0
        while pos < len(parte):
            if self.resto == 0:
                if self.i >= len(self.linhas):
                    raise ErroGeracao("planta: dados da imagem maiores que as dimensões")
                if parte[pos] > 4:
                    raise ErroGeracao(f"planta: filtro de linha inválido ({parte[pos]})")
                self.resto = self.linhas[self.i]
                self.i += 1
            passo = min(self.resto, len(parte) - pos)
            self.resto -= passo
            pos += passo


def dimensoes_png(dados: bytes) -> tuple[int, int]:
    """Largura e altura de um PNG **íntegro**, ou [ErroGeracao].

    Não basta o cabeçalho: os blocos são percorridos até o `IEND` (sem
    nada depois), com o CRC de cada um conferido; `IDAT` consecutivos,
    blocos críticos conhecidos; paleta (`PLTE`) única, antes dos dados, com
    entradas RGB inteiras, ao menos uma e no máximo as que a profundidade
    endereça, e só nos tipos de cor que a admitem; e os dados da imagem são
    descompactados (sem guardar) até o tamanho exato que as dimensões
    exigem, nem um byte a mais, com o filtro de cada linha (0 a 4) válido. Um PNG truncado ou corrompido é recusado
    mesmo que o manifesto declare o tamanho e o hash dele.
    """
    if len(dados) < 33 or dados[:8] != b"\x89PNG\r\n\x1a\n":
        raise ErroGeracao("a planta não é um PNG legível")
    pos, primeiro, ihdr, paleta, fim = 8, True, None, False, False
    idat_aberto = idat_fechado = False
    descompactador = zlib.decompressobj()
    produzido = esperado = 0
    filtros = None
    while pos < len(dados):
        if fim:
            raise ErroGeracao("planta: dados depois do IEND")
        if pos + 12 > len(dados):
            raise ErroGeracao("planta: bloco PNG truncado")
        (tamanho,) = struct.unpack(">I", dados[pos:pos + 4])
        tipo = dados[pos + 4:pos + 8]
        if tamanho > 0x7FFFFFFF or pos + 12 + tamanho > len(dados):
            raise ErroGeracao("planta: bloco PNG truncado")
        corpo = dados[pos + 8:pos + 8 + tamanho]
        (crc,) = struct.unpack(">I", dados[pos + 8 + tamanho:pos + 12 + tamanho])
        if zlib.crc32(tipo + corpo) & 0xFFFFFFFF != crc:
            raise ErroGeracao(f"planta: CRC inválido no bloco {tipo!r}")
        if primeiro != (tipo == b"IHDR"):
            raise ErroGeracao("planta: o IHDR precisa ser o primeiro bloco, e único")
        if tipo[:1].isupper() and tipo not in _CRITICOS:
            raise ErroGeracao(f"planta: bloco crítico desconhecido {tipo!r}")
        if tipo == b"IHDR":
            if tamanho != 13:
                raise ErroGeracao("planta: IHDR inválido")
            largura, altura, profundidade, cor, compressao, filtro, entrelace = struct.unpack(">IIBBBBB", corpo)
            if not (0 < largura <= MAX_LADO_PLANTA and 0 < altura <= MAX_LADO_PLANTA) \
                    or largura * altura > MAX_PIXELS_PLANTA:
                raise ErroGeracao(f"planta: dimensões {largura} × {altura} fora dos limites")
            if cor not in _CANAIS or profundidade not in _PROFUNDIDADES[cor] \
                    or compressao != 0 or filtro != 0 or entrelace not in (0, 1):
                raise ErroGeracao("planta: parâmetros do IHDR inválidos")
            ihdr = (largura, altura)
            segmentos = _segmentos(largura, altura, _CANAIS[cor] * profundidade, entrelace == 1)
            esperado = sum(t * q for t, q in segmentos)
            filtros = _Filtros(segmentos)
            exige_paleta = cor == 3
        elif tipo == b"PLTE":
            # Uma paleta só, antes dos dados, proibida em cinza (com ou sem
            # alfa); entradas RGB de 3 bytes, ao menos uma e no máximo 2^bits
            # (indexado) ou 256.
            if paleta or idat_aberto:
                raise ErroGeracao("planta: PLTE repetido ou depois do IDAT")
            if cor in (0, 4):
                raise ErroGeracao("planta: PLTE não é permitido neste tipo de cor")
            entradas, sobra = divmod(tamanho, 3)
            limite = 2 ** profundidade if cor == 3 else 256
            if entradas == 0 or sobra or entradas > limite:
                raise ErroGeracao(f"planta: paleta inválida ({tamanho} bytes)")
            paleta = True
        elif tipo == b"IDAT":
            if idat_fechado:
                raise ErroGeracao("planta: blocos IDAT não consecutivos")
            if exige_paleta and not paleta:
                raise ErroGeracao("planta: PNG de paleta sem PLTE antes do IDAT")
            idat_aberto = True
            try:
                parte = descompactador.decompress(corpo, esperado - produzido + 1)
            except zlib.error:
                raise ErroGeracao("planta: dados da imagem corrompidos") from None
            produzido += len(parte)
            if produzido > esperado or descompactador.unconsumed_tail:
                raise ErroGeracao("planta: dados da imagem maiores que as dimensões")
            filtros.receber(parte)
        elif tipo == b"IEND":
            if tamanho != 0:
                raise ErroGeracao("planta: IEND inválido")
            fim = True
        if idat_aberto and tipo != b"IDAT":
            idat_fechado = True
        primeiro = False
        pos += 12 + tamanho
    if ihdr is None or not fim or not idat_aberto:
        raise ErroGeracao("planta: PNG incompleto (sem IHDR, IDAT ou IEND)")
    if exige_paleta and not paleta:
        raise ErroGeracao("planta: PNG de paleta sem PLTE")
    if not descompactador.eof or descompactador.unused_data or produzido != esperado:
        raise ErroGeracao("planta: dados da imagem incompletos")
    return ihdr


def max_image_y(nos_csv: bytes) -> int | float:
    leitor = csv.DictReader(io.StringIO(nos_csv.decode("utf-8")))
    ys = [float(linha["y"]) for linha in leitor]
    if not ys:
        raise ErroGeracao("nos.csv sem nós")
    maior = max(ys)
    return int(maior) if maior.is_integer() else maior


def schema_base(raiz: Path) -> int:
    texto = (raiz / "lib/data/db/app_database.dart").read_text(encoding="utf-8")
    achado = re.search(r"static const int schemaVersion = (\d+);", texto)
    if not achado:
        raise ErroGeracao("schemaVersion não encontrado em app_database.dart")
    return int(achado.group(1))


def app_minimo(raiz: Path) -> int:
    texto = (raiz / "pubspec.yaml").read_text(encoding="utf-8")
    achado = re.search(r"^version:\s*\S+\+(\d+)\s*$", texto, re.MULTILINE)
    if not achado:
        raise ErroGeracao("versionCode (version: x.y.z+N) não encontrado no pubspec.yaml")
    return int(achado.group(1))


def regras_locais(raiz: Path) -> dict:
    """As regras locais do manifesto existente (preservadas, com as listas
    ordenadas), ou as da revisão 1 quando ainda não há manifesto."""
    atual = raiz / MANIFESTO
    if not atual.is_file():
        return {k: sorted(v) for k, v in REGRAS_REVISAO_1.items()}
    try:
        regras = json.loads(atual.read_text(encoding="utf-8"))["regrasLocais"]
    except (ValueError, KeyError) as erro:
        raise ErroGeracao(f"regrasLocais ilegíveis no manifesto atual: {erro}") from None
    if set(regras) != set(REGRAS_REVISAO_1):
        raise ErroGeracao(f"regrasLocais com chaves inesperadas: {sorted(regras)}")
    return {k: sorted(regras[k]) for k in REGRAS_REVISAO_1}


def construir_manifesto(
    csvs: dict[str, bytes],
    planta: bytes,
    *,
    planta_caminho: str,
    declarados: dict,
    schema: int,
    app_min: int,
    regras: dict,
    ids_retirados: list[str] | None = None,
    ids_reativados: list[dict] | None = None,
) -> bytes:
    """Os bytes do manifesto D8 (determinísticos) para [csvs] (nome →
    bytes, os 6 de [CSVS]) e [planta]. Compartilhado por este gerador e pela
    montagem de pacotes (`montar_pacote.py`): mesmos dados, mesmos bytes."""
    valores = {**PADRAO, **{k: v for k, v in declarados.items() if v is not None}}
    arquivos = []
    for nome in CSVS:
        if nome not in csvs:
            raise ErroGeracao(f"arquivo ausente: {PASTA}/{nome}")
        dados = csvs[nome]
        arquivos.append({"caminho": f"{PASTA}/{nome}", "bytes": len(dados), "sha256": _sha256(dados)})
    largura, altura = dimensoes_png(planta)
    manifesto = {
        "formatoPacote": 1,
        "editionId": valores["edition_id"],
        "packageVersion": valores["package_version"],
        "publicadoEm": valores["publicado_em"],
        "nomes": {"evento": valores["evento"], "edicao": valores["edicao"]},
        "compatibilidade": {"schemaBase": schema, "appMinimo": app_min},
        "arquivos": arquivos,
        "planta": {
            "arquivo": planta_caminho,
            "largura": largura,
            "altura": altura,
            "bytes": len(planta),
            "sha256": _sha256(planta),
        },
        "convencaoEspacial": {
            "eixoY": "imagem_y_para_baixo",
            "unidade": "unidade_da_planta",
            "transformacao": "yApp = maxImageY - yCsv",
            "maxImageY": max_image_y(csvs["nos.csv"]),
        },
        "idsRetirados": sorted(ids_retirados or []),
        "idsReativados": sorted(ids_reativados or [], key=lambda r: r["id"]),
        "regrasLocais": {k: sorted(v) for k, v in regras.items()},
    }
    texto = json.dumps(manifesto, ensure_ascii=False, indent=2) + "\n"
    return texto.encode("utf-8")


def gerar(raiz: Path = RAIZ, **declarados) -> bytes:
    csvs = {}
    for nome in CSVS:
        caminho = raiz / PASTA / nome
        if not caminho.is_file():
            raise ErroGeracao(f"arquivo ausente: {PASTA}/{nome}")
        csvs[nome] = caminho.read_bytes()
    planta_caminho = raiz / PLANTA
    if not planta_caminho.is_file():
        raise ErroGeracao(f"planta ausente: {PLANTA} (obrigatória no manifesto oficial)")
    return construir_manifesto(
        csvs,
        planta_caminho.read_bytes(),
        planta_caminho=PLANTA,
        declarados=declarados,
        schema=schema_base(raiz),
        app_min=app_minimo(raiz),
        regras=regras_locais(raiz),
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--verificar", action="store_true",
                        help="só confere se o manifesto gravado é o que seria gerado")
    parser.add_argument("--raiz", type=Path, default=RAIZ)
    parser.add_argument("--edition-id")
    parser.add_argument("--package-version", type=int)
    parser.add_argument("--publicado-em")
    parser.add_argument("--evento")
    parser.add_argument("--edicao")
    args = parser.parse_args(argv)
    try:
        novo = gerar(args.raiz, edition_id=args.edition_id, package_version=args.package_version,
                     publicado_em=args.publicado_em, evento=args.evento, edicao=args.edicao)
    except ErroGeracao as erro:
        print(f"ERRO: {erro}", file=sys.stderr)
        return 2
    destino = args.raiz / MANIFESTO
    if args.verificar:
        atual = destino.read_bytes() if destino.is_file() else None
        if atual == novo:
            print(f"OK: {MANIFESTO} corresponde aos arquivos atuais")
            return 0
        print(f"DIVERGENTE: {MANIFESTO} não corresponde aos arquivos atuais", file=sys.stderr)
        return 1
    destino.write_bytes(novo)
    print(f"gravado {MANIFESTO} ({len(novo)} bytes, SHA-256 {_sha256(novo)})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
