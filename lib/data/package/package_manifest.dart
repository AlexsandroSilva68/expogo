import 'dart:convert';
import 'dart:io' show ZLibDecoder;

import 'package:crypto/crypto.dart' show sha256;

import '../base_espacial/base_espacial_loader.dart';
import '../base_espacial/base_espacial_types.dart';

/// Manifesto do pacote espacial de uma revisão (ADR-F53-001, decisão D8).
///
/// **Fase 1 (só o contrato).** Este arquivo descreve e confere o pacote
/// embutido no APK; nada no app o lê em tempo de execução ainda. O boot, o
/// fingerprint do dataset, o registro da revisão ativa e a planta das telas
/// continuam como estavam (Fases 2 a 4 do plano).
///
/// Duas etapas, separadas de propósito:
///
/// - [PackageManifest.parse]: **estrutura**. JSON estrito: chaves
///   desconhecidas, tipos errados, valores fora do formato e duplicidades
///   reprovam. Não olha arquivo nenhum.
/// - [verifyPackage]: **conteúdo**. Confere o manifesto contra os bytes dos
///   arquivos do pacote, a planta, a compatibilidade e a própria base
///   (`maxImageY` derivado, nós dentro do quadro, ids e regras locais).
///
/// Os nomes das chaves seguem a D8 (português, como o restante do contrato
/// do pacote).

/// Versão do formato do manifesto (`formatoPacote`).
const int kPackageFormat = 1;

/// Nome do manifesto, ao lado dos CSVs.
const String kManifestFileName = 'manifest.json';

/// Caminho do manifesto no pacote embutido.
const String kManifestPath = 'assets/base_espacial/$kManifestFileName';

/// Os 6 CSVs do pacote, exatamente (caminhos dos assets do app).
const Set<String> kPackageCsvPaths = {
  BaseEspacialLoader.nodesAssetPath,
  BaseEspacialLoader.edgesAssetPath,
  BaseEspacialLoader.edgeGeometryAssetPath,
  BaseEspacialLoader.expositoresAssetPath,
  BaseEspacialLoader.poisAssetPath,
  BaseEspacialLoader.referenciasAssetPath,
};

/// Convenção espacial declarada (D8 e `CLAUDE.md` §7.4). Valores fixos: o
/// manifesto **declara** a convenção que os dados já seguem; outro valor
/// reprova.
const String kEixoYImagem = 'imagem_y_para_baixo';
const String kUnidadePlanta = 'unidade_da_planta';
const String kTransformacao = 'yApp = maxImageY - yCsv';

final RegExp _editionId = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
final RegExp _sha256 = RegExp(r'^[0-9a-f]{64}$');
final RegExp _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// `idLocal` de um lugar (D2): `EXP094`, `POI002`, `WC001`.
final RegExp _placeId = RegExp(r'^(EXP|POI|WC)[0-9]+$');

/// Id de ponto de aproximação do grafo (`P|PA0668`).
final RegExp _approachNodeId = RegExp(r'^P\|PA[0-9]+$');

class PackageManifestException implements Exception {
  const PackageManifestException(this.problems);

  final List<String> problems;

  @override
  String toString() =>
      'Manifesto do pacote inválido:\n${problems.map((p) => '- $p').join('\n')}';
}

class PackageFileEntry {
  const PackageFileEntry({required this.caminho, required this.bytes, required this.sha256Hex});

  final String caminho;
  final int bytes;
  final String sha256Hex;
}

class PackagePlan {
  const PackagePlan({
    required this.arquivo,
    required this.largura,
    required this.altura,
    required this.bytes,
    required this.sha256Hex,
  });

  final String arquivo;

  /// Dimensões em unidades da planta (os pixels da imagem oficial).
  final int largura;
  final int altura;
  final int bytes;
  final String sha256Hex;
}

class ReactivatedId {
  const ReactivatedId({required this.id, required this.justificativa});

  final String id;
  final String justificativa;
}

class PackageManifest {
  const PackageManifest({
    required this.editionId,
    required this.packageVersion,
    required this.publicadoEm,
    required this.nomeEvento,
    required this.nomeEdicao,
    required this.schemaBase,
    required this.appMinimo,
    required this.arquivos,
    required this.planta,
    required this.maxImageY,
    required this.idsRetirados,
    required this.idsReativados,
    required this.pontosLadoNaoConfirmado,
  });

  final String editionId;

  /// `packageVersion`: inteiro crescente dentro da edição (D4).
  final int packageVersion;

  /// `publicadoEm`: data da revisão (`AAAA-MM-DD`).
  final String publicadoEm;
  final String nomeEvento;
  final String nomeEdicao;

  /// `AppDatabase.schemaVersion` com que o pacote é compatível.
  final int schemaBase;

  /// `versionCode` mínimo do app.
  final int appMinimo;
  final List<PackageFileEntry> arquivos;
  final PackagePlan planta;

  /// Eixo de reflexão declarado; precisa ser igual ao derivado dos nós.
  final num maxImageY;
  final List<String> idsRetirados;
  final List<ReactivatedId> idsReativados;

  /// `regrasLocais.pontosLadoNaoConfirmado`: pontos cujo lado do stand não
  /// é afirmado (até a Fase 2, a constante `kStandSideUnverifiedNodeIds`).
  final List<String> pontosLadoNaoConfirmado;

  /// Lê o manifesto, estritamente. Lança [PackageManifestException] com
  /// todos os problemas de estrutura encontrados.
  static PackageManifest parse(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (e) {
      throw PackageManifestException(['JSON inválido: ${e.message}']);
    }
    final r = _Reader();
    final root = r.object(decoded, 'manifesto', const {
      'formatoPacote', 'editionId', 'packageVersion', 'publicadoEm', 'nomes',
      'compatibilidade', 'arquivos', 'planta', 'convencaoEspacial',
      'idsRetirados', 'idsReativados', 'regrasLocais',
    });
    if (root == null) throw PackageManifestException(r.problems);

    final formato = r.integer(root, 'formatoPacote', 'manifesto');
    if (formato != null && formato != kPackageFormat) {
      r.fail('formatoPacote $formato não suportado (esperado $kPackageFormat)');
    }
    final editionId = r.string(root, 'editionId', 'manifesto');
    if (editionId != null && !_editionId.hasMatch(editionId)) {
      r.fail('editionId "$editionId" fora do formato [a-z0-9]+(-[a-z0-9]+)*');
    }
    final packageVersion = r.integer(root, 'packageVersion', 'manifesto');
    if (packageVersion != null && packageVersion < 1) {
      r.fail('packageVersion precisa ser um inteiro ≥ 1');
    }
    final publicadoEm = r.string(root, 'publicadoEm', 'manifesto');
    if (publicadoEm != null && !_isDate(publicadoEm)) {
      r.fail('publicadoEm "$publicadoEm" não é uma data AAAA-MM-DD válida');
    }

    final nomes = r.object(root['nomes'], 'nomes', const {'evento', 'edicao'});
    final evento = nomes == null ? null : r.text(nomes, 'evento', 'nomes');
    final edicao = nomes == null ? null : r.text(nomes, 'edicao', 'nomes');

    final compat = r.object(root['compatibilidade'], 'compatibilidade',
        const {'schemaBase', 'appMinimo'});
    final schemaBase = compat == null ? null : r.integer(compat, 'schemaBase', 'compatibilidade');
    final appMinimo = compat == null ? null : r.integer(compat, 'appMinimo', 'compatibilidade');
    if (schemaBase != null && schemaBase < 1) r.fail('schemaBase precisa ser ≥ 1');
    if (appMinimo != null && appMinimo < 1) r.fail('appMinimo precisa ser ≥ 1');

    final arquivos = <PackageFileEntry>[];
    final lista = r.list(root, 'arquivos', 'manifesto');
    final vistos = <String>{};
    for (final (i, item) in (lista ?? const []).indexed) {
      final where = 'arquivos[$i]';
      final o = r.object(item, where, const {'caminho', 'bytes', 'sha256'});
      if (o == null) continue;
      final caminho = r.string(o, 'caminho', where);
      final bytes = r.integer(o, 'bytes', where);
      final hash = r.hash(o, 'sha256', where);
      if (caminho != null && !vistos.add(caminho)) r.fail('$where: caminho "$caminho" repetido');
      if (bytes != null && bytes < 0) r.fail('$where: bytes negativo');
      if (caminho != null && bytes != null && hash != null) {
        arquivos.add(PackageFileEntry(caminho: caminho, bytes: bytes, sha256Hex: hash));
      }
    }

    final p = r.object(root['planta'], 'planta',
        const {'arquivo', 'largura', 'altura', 'bytes', 'sha256'});
    PackagePlan? planta;
    if (p != null) {
      final arquivo = r.string(p, 'arquivo', 'planta');
      final largura = r.integer(p, 'largura', 'planta');
      final altura = r.integer(p, 'altura', 'planta');
      final bytes = r.integer(p, 'bytes', 'planta');
      final hash = r.hash(p, 'sha256', 'planta');
      if (arquivo != null && !kPlanPathPattern.hasMatch(arquivo)) {
        r.fail('planta.arquivo "$arquivo" precisa ser assets/map/<nome>.png');
      }
      if (largura != null && largura <= 0) r.fail('planta: largura precisa ser > 0');
      if (altura != null && altura <= 0) r.fail('planta: altura precisa ser > 0');
      if (bytes != null && bytes <= 0) r.fail('planta: bytes precisa ser > 0');
      if (arquivo != null && largura != null && altura != null && bytes != null && hash != null) {
        planta = PackagePlan(arquivo: arquivo, largura: largura, altura: altura,
            bytes: bytes, sha256Hex: hash);
      }
    }

    final conv = r.object(root['convencaoEspacial'], 'convencaoEspacial',
        const {'eixoY', 'unidade', 'transformacao', 'maxImageY'});
    num? maxImageY;
    if (conv != null) {
      r.constant(conv, 'eixoY', kEixoYImagem, 'convencaoEspacial');
      r.constant(conv, 'unidade', kUnidadePlanta, 'convencaoEspacial');
      r.constant(conv, 'transformacao', kTransformacao, 'convencaoEspacial');
      final v = conv['maxImageY'];
      if (v is num && v is! bool && v.isFinite && v > 0) {
        maxImageY = v;
      } else {
        r.fail('convencaoEspacial.maxImageY precisa ser um número > 0');
      }
    }

    final retirados = <String>[];
    for (final (i, id) in (r.list(root, 'idsRetirados', 'manifesto') ?? const []).indexed) {
      if (id is! String || !_placeId.hasMatch(id)) {
        r.fail('idsRetirados[$i]: "$id" não é um id de lugar (EXP…, POI…, WC…)');
      } else if (retirados.contains(id)) {
        r.fail('idsRetirados[$i]: "$id" repetido');
      } else {
        retirados.add(id);
      }
    }
    final reativados = <ReactivatedId>[];
    for (final (i, item) in (r.list(root, 'idsReativados', 'manifesto') ?? const []).indexed) {
      final where = 'idsReativados[$i]';
      final o = r.object(item, where, const {'id', 'justificativa'});
      if (o == null) continue;
      final id = r.string(o, 'id', where);
      final justificativa = r.text(o, 'justificativa', where);
      if (id != null && !_placeId.hasMatch(id)) {
        r.fail('$where: "$id" não é um id de lugar (EXP…, POI…, WC…)');
      } else if (id != null && reativados.any((x) => x.id == id)) {
        r.fail('$where: "$id" repetido');
      } else if (id != null && !retirados.contains(id)) {
        r.fail('$where: "$id" não está em idsRetirados (só um id retirado volta)');
      } else if (id != null && justificativa != null) {
        reativados.add(ReactivatedId(id: id, justificativa: justificativa));
      }
    }

    final regras = r.object(root['regrasLocais'], 'regrasLocais', const {'pontosLadoNaoConfirmado'});
    final pontos = <String>[];
    if (regras != null) {
      for (final (i, id) in (r.list(regras, 'pontosLadoNaoConfirmado', 'regrasLocais') ?? const []).indexed) {
        if (id is! String || !_approachNodeId.hasMatch(id)) {
          r.fail('regrasLocais.pontosLadoNaoConfirmado[$i]: "$id" não é um ponto de aproximação (P|PA…)');
        } else if (pontos.contains(id)) {
          r.fail('regrasLocais.pontosLadoNaoConfirmado[$i]: "$id" repetido');
        } else {
          pontos.add(id);
        }
      }
    }

    if (r.problems.isNotEmpty) throw PackageManifestException(r.problems);
    return PackageManifest(
      editionId: editionId!,
      packageVersion: packageVersion!,
      publicadoEm: publicadoEm!,
      nomeEvento: evento!,
      nomeEdicao: edicao!,
      schemaBase: schemaBase!,
      appMinimo: appMinimo!,
      arquivos: List.unmodifiable(arquivos),
      planta: planta!,
      maxImageY: maxImageY!,
      idsRetirados: List.unmodifiable(retirados),
      idsReativados: List.unmodifiable(reativados),
      pontosLadoNaoConfirmado: List.unmodifiable(pontos),
    );
  }

  static bool _isDate(String value) {
    if (!_date.hasMatch(value)) return false;
    final parsed = DateTime.tryParse(value);
    return parsed != null &&
        '${parsed.year.toString().padLeft(4, '0')}-'
                '${parsed.month.toString().padLeft(2, '0')}-'
                '${parsed.day.toString().padLeft(2, '0')}' ==
            value;
  }
}

/// Leitura estrita, acumulando os problemas (um manifesto ruim mostra tudo
/// de uma vez).
class _Reader {
  final List<String> problems = [];

  void fail(String message) => problems.add(message);

  Map<String, Object?>? object(Object? value, String where, Set<String> keys) {
    if (value is! Map<String, Object?>) {
      fail('$where precisa ser um objeto');
      return null;
    }
    for (final key in value.keys) {
      if (!keys.contains(key)) fail('$where: chave desconhecida "$key"');
    }
    for (final key in keys) {
      if (!value.containsKey(key)) fail('$where: falta a chave "$key"');
    }
    return value;
  }

  String? string(Map<String, Object?> o, String key, String where) {
    final v = o[key];
    if (!o.containsKey(key)) return null;
    if (v is! String || v.isEmpty) {
      fail('$where.$key precisa ser um texto não vazio');
      return null;
    }
    return v;
  }

  String? text(Map<String, Object?> o, String key, String where) {
    final v = string(o, key, where);
    if (v != null && v.trim() != v) {
      fail('$where.$key tem espaços nas pontas');
      return null;
    }
    return v;
  }

  int? integer(Map<String, Object?> o, String key, String where) {
    if (!o.containsKey(key)) return null;
    final v = o[key];
    if (v is! int) {
      fail('$where.$key precisa ser um inteiro');
      return null;
    }
    return v;
  }

  String? hash(Map<String, Object?> o, String key, String where) {
    final v = string(o, key, where);
    if (v != null && !_sha256.hasMatch(v)) {
      fail('$where.$key não é um SHA-256 em hexadecimal minúsculo');
      return null;
    }
    return v;
  }

  List<Object?>? list(Map<String, Object?> o, String key, String where) {
    if (!o.containsKey(key)) return null;
    final v = o[key];
    if (v is! List) {
      fail('$where.$key precisa ser uma lista');
      return null;
    }
    return v;
  }

  void constant(Map<String, Object?> o, String key, String expected, String where) {
    if (o.containsKey(key) && o[key] != expected) {
      fail('$where.$key precisa ser "$expected"');
    }
  }
}

/// Dimensões de um PNG, lidas do cabeçalho `IHDR`, ou `null` se os bytes
/// não forem um PNG.
(int, int)? pngDimensions(List<int> bytes) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length < 24) return null;
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != signature[i]) return null;
  }
  if (String.fromCharCodes(bytes.sublist(12, 16)) != 'IHDR') return null;
  int be32(int o) => (bytes[o] << 24) | (bytes[o + 1] << 16) | (bytes[o + 2] << 8) | bytes[o + 3];
  return (be32(16), be32(20));
}

/// Limites da planta (os mesmos de `tool/package/gerar_manifesto.py`): o
/// maior lado aceito pelo painel e um teto de pixels, que limita a
/// descompactação.
const int kMaxPlanSide = 20000;
const int kMaxPlanPixels = 100000000;

/// Caminho da planta no pacote: só `assets/map/<nome>.png`.
final RegExp kPlanPathPattern = RegExp(r'^assets/map/[A-Za-z0-9][A-Za-z0-9._-]{0,99}\.png$');

const _pngChannels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4};
const _pngDepths = {
  0: {1, 2, 4, 8, 16}, 2: {8, 16}, 3: {1, 2, 4, 8}, 4: {8, 16}, 6: {8, 16},
};
const _adam7 = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)];
const _criticalChunks = {'IHDR', 'PLTE', 'IDAT', 'IEND'};

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> bytes, int start, int end) {
  var c = 0xFFFFFFFF;
  for (var i = start; i < end; i++) {
    c = _crcTable[(c ^ bytes[i]) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// Tamanho de cada linha dos dados descompactados (com o byte de filtro),
/// em ordem, passada a passada no entrelaçamento.
List<int> _rowLengths(int width, int height, int bitsPerPixel, bool interlaced) {
  int row(int columns) => 1 + (columns * bitsPerPixel + 7) ~/ 8;
  if (!interlaced) return List.filled(height, row(width));
  final rows = <int>[];
  for (final (x, y, dx, dy) in _adam7) {
    final columns = width > x ? (width - x + dx - 1) ~/ dx : 0;
    final count = height > y ? (height - y + dy - 1) ~/ dy : 0;
    if (columns > 0 && count > 0) rows.addAll(List.filled(count, row(columns)));
  }
  return rows;
}

/// O problema de integridade da planta PNG [bytes], ou `null` se ela é
/// íntegra (a mesma regra de `dimensoes_png` na ferramenta Python).
///
/// Percorre os blocos até o `IEND` (sem nada depois) conferindo o CRC de
/// cada um, a ordem (IHDR primeiro, IDAT consecutivos), os blocos críticos,
/// os limites de dimensão e a paleta (`PLTE` única, antes dos dados, com
/// entradas RGB inteiras, ao menos uma e no máximo as que a profundidade
/// endereça, só nos tipos de cor que a admitem). Com [inflate], descompacta
/// também os dados da imagem (sem guardá-los), confere o filtro de cada
/// linha e exige o tamanho exato que as dimensões pedem:
/// uma planta truncada ou corrompida reprova mesmo com tamanho e hash
/// iguais aos do manifesto. Sem [inflate] (o boot, que já confere o
/// SHA-256 contra bytes certificados), só a estrutura.
String? pngIntegrityProblem(List<int> bytes, {bool inflate = true}) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length < 33) return 'não é um PNG legível';
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != signature[i]) return 'não é um PNG legível';
  }
  int be32(int o) => (bytes[o] << 24) | (bytes[o + 1] << 16) | (bytes[o + 2] << 8) | bytes[o + 3];
  var pos = 8;
  var first = true, ended = false, palette = false, needsPalette = false;
  var idatOpen = false, idatClosed = false, header = false;
  var expected = 0, produced = 0, color = -1, depth = 0;
  final counter = _CountingSink();
  final ByteConversionSink? decoder =
      inflate ? ZLibDecoder().startChunkedConversion(counter) : null;
  try {
    while (pos < bytes.length) {
      if (ended) return 'dados depois do IEND';
      if (pos + 12 > bytes.length) return 'bloco PNG truncado';
      final length = be32(pos);
      final type = String.fromCharCodes(bytes.sublist(pos + 4, pos + 8));
      if (length > 0x7FFFFFFF || pos + 12 + length > bytes.length) return 'bloco PNG truncado';
      if (_crc32(bytes, pos + 4, pos + 8 + length) != be32(pos + 8 + length)) {
        return 'CRC inválido no bloco $type';
      }
      if (first != (type == 'IHDR')) return 'o IHDR precisa ser o primeiro bloco, e único';
      final critical = type.codeUnitAt(0) >= 0x41 && type.codeUnitAt(0) <= 0x5A;
      if (critical && !_criticalChunks.contains(type)) return 'bloco crítico desconhecido $type';
      final body = pos + 8;
      switch (type) {
        case 'IHDR':
          if (length != 13) return 'IHDR inválido';
          final width = be32(body), height = be32(body + 4);
          depth = bytes[body + 8];
          color = bytes[body + 9];
          if (width <= 0 || height <= 0 || width > kMaxPlanSide || height > kMaxPlanSide ||
              width * height > kMaxPlanPixels) {
            return 'dimensões $width × $height fora dos limites';
          }
          if (!_pngChannels.containsKey(color) || !_pngDepths[color]!.contains(depth) ||
              bytes[body + 10] != 0 || bytes[body + 11] != 0 || bytes[body + 12] > 1) {
            return 'parâmetros do IHDR inválidos';
          }
          header = true;
          needsPalette = color == 3;
          counter.rows = _rowLengths(width, height, _pngChannels[color]! * depth, bytes[body + 12] == 1);
          expected = counter.rows.fold(0, (a, b) => a + b);
          counter.limit = expected;
        case 'PLTE':
          // Uma paleta só, antes dos dados, proibida em cinza (com ou sem
          // alfa); entradas RGB de 3 bytes, ao menos uma e no máximo 2^bits
          // (indexado) ou 256.
          if (palette || idatOpen) return 'PLTE repetido ou depois do IDAT';
          if (color == 0 || color == 4) return 'PLTE não é permitido neste tipo de cor';
          final entries = length ~/ 3;
          final limit = color == 3 ? 1 << depth : 256;
          if (entries == 0 || length % 3 != 0 || entries > limit) {
            return 'paleta inválida ($length bytes)';
          }
          palette = true;
        case 'IDAT':
          if (idatClosed) return 'blocos IDAT não consecutivos';
          if (needsPalette && !palette) return 'PNG de paleta sem PLTE antes do IDAT';
          idatOpen = true;
          decoder?.add(bytes.sublist(body, body + length));
          if (counter.problem != null) return counter.problem;
          if (counter.exceeded) return 'dados da imagem maiores que as dimensões';
        case 'IEND':
          if (length != 0) return 'IEND inválido';
          ended = true;
      }
      if (idatOpen && type != 'IDAT') idatClosed = true;
      first = false;
      pos += 12 + length;
    }
    if (!header || !ended || !idatOpen) return 'PNG incompleto (sem IHDR, IDAT ou IEND)';
    if (needsPalette && !palette) return 'PNG de paleta sem PLTE';
    if (decoder != null) {
      decoder.close();
      produced = counter.count;
      if (counter.problem != null) return counter.problem;
      if (counter.exceeded) return 'dados da imagem maiores que as dimensões';
      if (produced != expected) return 'dados da imagem incompletos';
    }
    return null;
  } on Exception {
    return 'dados da imagem corrompidos';
  }
}

/// Conta os bytes descompactados sem guardá-los, marca o excesso e confere
/// o byte de filtro (0 a 4) no início de cada linha.
class _CountingSink implements Sink<List<int>> {
  int count = 0;
  int limit = 0;
  List<int> rows = const [];
  String? problem;
  int _row = 0;
  int _rest = 0;
  bool get exceeded => count > limit;

  @override
  void add(List<int> data) {
    count += data.length;
    var pos = 0;
    while (problem == null && pos < data.length) {
      if (_rest == 0) {
        if (_row >= rows.length) {
          problem = 'dados da imagem maiores que as dimensões';
          return;
        }
        if (data[pos] > 4) {
          problem = 'filtro de linha inválido (${data[pos]})';
          return;
        }
        _rest = rows[_row++];
      }
      final step = _rest < data.length - pos ? _rest : data.length - pos;
      _rest -= step;
      pos += step;
    }
  }

  @override
  void close() {}
}

/// Resultado da conferência de um pacote: vazio = conforme.
class PackageVerification {
  const PackageVerification(this.problems);

  final List<String> problems;

  bool get isValid => problems.isEmpty;

  @override
  String toString() => isValid
      ? 'Pacote conforme ao manifesto.'
      : 'Pacote divergente do manifesto:\n${problems.map((p) => '- $p').join('\n')}';
}

/// Confere [manifest] contra o conteúdo do pacote.
///
/// - [files]: **todos** os arquivos da pasta do pacote, por caminho de
///   asset (sem o próprio manifesto). Um arquivo a mais, não listado,
///   reprova.
/// - [planBytes]: a planta; obrigatória quando [requirePlan] (certificação).
/// - [appVersionCode] e [supportedSchema]: o app que vai usar o pacote.
///
/// Com [deep] (padrão: certificação e testes), confere também a base pelo
/// mesmo carregador do app: CSVs válidos, `maxImageY` declarado = derivado,
/// nós dentro do quadro da planta, ids retirados ausentes do catálogo (salvo
/// reativados), reativados presentes, e regras locais apontando para pontos
/// de aproximação existentes. Sem [deep] (o boot do app), só a integridade:
/// inventário, bytes, SHA-256, planta e compatibilidade. Os bytes conferidos
/// são os mesmos que a certificação aprovou, então a base não é reprocessada
/// a cada abertura.
PackageVerification verifyPackage(
  PackageManifest manifest, {
  required Map<String, List<int>> files,
  required List<int>? planBytes,
  required int appVersionCode,
  required int supportedSchema,
  bool requirePlan = true,
  bool deep = true,
  BaseEspacialLoader loader = const BaseEspacialLoader(),
}) {
  final problems = <String>[];

  if (manifest.schemaBase != supportedSchema) {
    problems.add('schemaBase ${manifest.schemaBase} incompatível com o app '
        '(schemaVersion $supportedSchema)');
  }
  if (appVersionCode < manifest.appMinimo) {
    problems.add('app versionCode $appVersionCode abaixo do mínimo '
        '${manifest.appMinimo}');
  }

  // Inventário: exatamente os 6 CSVs, todos listados e presentes.
  final declared = {for (final f in manifest.arquivos) f.caminho: f};
  for (final path in kPackageCsvPaths.difference(declared.keys.toSet())) {
    problems.add('manifesto não lista $path');
  }
  for (final path in declared.keys.toSet().difference(kPackageCsvPaths)) {
    problems.add('manifesto lista $path, que não faz parte do pacote');
  }
  for (final path in files.keys.where((k) => !declared.containsKey(k))) {
    problems.add('arquivo a mais no pacote, não listado: $path');
  }
  for (final entry in declared.values) {
    final bytes = files[entry.caminho];
    if (bytes == null) {
      problems.add('arquivo ausente: ${entry.caminho}');
      continue;
    }
    if (bytes.length != entry.bytes) {
      problems.add('${entry.caminho}: ${bytes.length} bytes, manifesto declara ${entry.bytes}');
    }
    final hash = sha256.convert(bytes).toString();
    if (hash != entry.sha256Hex) {
      problems.add('${entry.caminho}: SHA-256 $hash, manifesto declara ${entry.sha256Hex}');
    }
  }

  // Planta.
  final plan = manifest.planta;
  if (planBytes == null) {
    if (requirePlan) problems.add('planta ausente: ${plan.arquivo}');
  } else {
    if (planBytes.length != plan.bytes) {
      problems.add('planta: ${planBytes.length} bytes, manifesto declara ${plan.bytes}');
    }
    final hash = sha256.convert(planBytes).toString();
    if (hash != plan.sha256Hex) {
      problems.add('planta: SHA-256 $hash, manifesto declara ${plan.sha256Hex}');
    }
    final dims = pngDimensions(planBytes);
    final integrity = pngIntegrityProblem(planBytes, inflate: deep);
    if (dims == null) {
      problems.add('planta: não é um PNG legível');
    } else if (integrity != null) {
      problems.add('planta: $integrity');
    } else if (dims != (plan.largura, plan.altura)) {
      problems.add('planta: imagem ${dims.$1} × ${dims.$2}, manifesto declara '
          '${plan.largura} × ${plan.altura}');
    }
  }

  if (!deep) return PackageVerification(List.unmodifiable(problems));

  // Base espacial, pelo carregador do app (só se os CSVs estão presentes).
  String? text(String path) {
    final b = files[path];
    if (b == null) return null;
    try {
      return utf8.decode(b);
    } on FormatException {
      problems.add('$path não é UTF-8 válido');
      return null;
    }
  }

  final nodesCsv = text(BaseEspacialLoader.nodesAssetPath);
  final edgesCsv = text(BaseEspacialLoader.edgesAssetPath);
  if (nodesCsv != null && edgesCsv != null) {
    final load = loader.loadFromContents(
      nodesCsv: nodesCsv,
      edgesCsv: edgesCsv,
      expositoresCsv: text(BaseEspacialLoader.expositoresAssetPath),
      poisCsv: text(BaseEspacialLoader.poisAssetPath),
      referenciasCsv: text(BaseEspacialLoader.referenciasAssetPath),
      edgeGeometryCsv: text(BaseEspacialLoader.edgeGeometryAssetPath),
    );
    if (!load.isValid) {
      problems.add('base espacial reprovada na validação do app');
    }
    if (load.nodes.isNotEmpty) {
      final derived = load.transform.maxImageY;
      if (derived != manifest.maxImageY) {
        problems.add('maxImageY declarado ${manifest.maxImageY}, derivado dos nós $derived');
      }
      final fora = load.nodes
          .where((n) => n.x < 0 || n.x > plan.largura || n.imageY < 0 || n.imageY > plan.altura)
          .map((n) => n.id)
          .toList();
      if (fora.isNotEmpty) {
        problems.add('${fora.length} nó(s) fora do quadro ${plan.largura} × '
            '${plan.altura}: ${fora.take(5).join(", ")}');
      }
    }
    final placeIds = {
      for (final e in load.expositores) e.idExpositor,
      for (final p in load.pois) p.idPoi,
    };
    final reativados = {for (final r in manifest.idsReativados) r.id};
    for (final id in manifest.idsRetirados) {
      if (placeIds.contains(id) && !reativados.contains(id)) {
        problems.add('id retirado $id reaparece no catálogo sem confirmação em idsReativados');
      }
    }
    for (final id in reativados) {
      if (!placeIds.contains(id)) {
        problems.add('id reativado $id não está no catálogo desta revisão');
      }
    }
    final approach = {
      for (final n in load.nodes)
        if (n.tipo == BaseEspacialNodeType.aproximacao) n.id,
    };
    for (final id in manifest.pontosLadoNaoConfirmado) {
      if (!approach.contains(id)) {
        problems.add('regrasLocais: $id não é um ponto de aproximação da base');
      }
    }
  }

  return PackageVerification(List.unmodifiable(problems));
}
