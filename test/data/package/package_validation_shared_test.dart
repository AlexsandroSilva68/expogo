import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/core/app_constants.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/file_package_source.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/data/package/package_store.dart';
import 'package:expogo/data/package/spatial_package.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Auditorias consolidadas, INT-A e INT-C: o **mesmo** pacote inválido é
/// recusado pela certificação Python (`tool/package/montar_pacote.py
/// --certificar`) e pela preparação do app (`PackageStore.prepare`).
///
/// Cada cenário parte do pacote embutido e muda uma coisa, com o manifesto
/// coerente com os bytes (tamanho e hash corretos): a recusa vem da
/// validação real, não de uma divergência de hash.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final temPython = () {
    try {
      return Process.runSync('python', ['--version']).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }();
  final planPath = PackageManifest.parse(File(kManifestPath).readAsStringSync()).planta.arquivo;
  final pular = !temPython
      ? 'python indisponível'
      : !File(planPath).existsSync()
          ? 'planta local ausente (fora do git)'
          : null;

  Map<String, Uint8List> originais() => {
        for (final path in kPackageCsvPaths) path: File(path).readAsBytesSync(),
        planPath: File(planPath).readAsBytesSync(),
      };

  /// Manifesto refeito com os hashes de [files], depois alterado por [muda].
  Uint8List manifesto(Map<String, Uint8List> files, [void Function(Map<String, dynamic>)? muda]) {
    final m = jsonDecode(File(kManifestPath).readAsStringSync()) as Map<String, dynamic>;
    for (final entry in m['arquivos'] as List) {
      final f = entry as Map<String, dynamic>;
      f['bytes'] = files[f['caminho']]!.length;
      f['sha256'] = sha256.convert(files[f['caminho']]!).toString();
    }
    final planta = m['planta'] as Map<String, dynamic>;
    planta['bytes'] = files[planPath]!.length;
    planta['sha256'] = sha256.convert(files[planPath]!).toString();
    muda?.call(m);
    return utf8.encode('${const JsonEncoder.withIndent('  ').convert(m)}\n');
  }

  /// IDAT do meio com um byte trocado e o CRC refeito: estrutura válida,
  /// dados da imagem corrompidos.
  Uint8List idatCorrompido(Uint8List png) {
    final out = Uint8List.fromList(png);
    final bd = ByteData.sublistView(out);
    var pos = 8;
    final idats = <int>[];
    while (pos < out.length) {
      final len = bd.getUint32(pos);
      if (String.fromCharCodes(out.sublist(pos + 4, pos + 8)) == 'IDAT') idats.add(pos);
      pos += 12 + len;
    }
    final at = idats[idats.length ~/ 2];
    final len = bd.getUint32(at);
    out[at + 8 + len ~/ 2] ^= 0xFF;
    final crc = _crc(out.sublist(at + 4, at + 8 + len));
    bd.setUint32(at + 8 + len, crc);
    return out;
  }

  final cenarios = <String, (Map<String, Uint8List>, Uint8List)>{};
  if (pular == null) {
    final f = originais();
    final truncada = {...f, planPath: Uint8List.sublistView(f[planPath]!, 0, f[planPath]!.length ~/ 2)};
    cenarios['planta truncada, manifesto coerente'] = (truncada, manifesto(truncada));
    final corrompida = {...f, planPath: idatCorrompido(f[planPath]!)};
    cenarios['planta com dados corrompidos e CRC válido'] = (corrompida, manifesto(corrompida));
    cenarios['arquivos com caminho repetido'] =
        (f, manifesto(f, (m) => (m['arquivos'] as List).add((m['arquivos'] as List).first)));
    cenarios['arquivos[0].bytes booleano'] =
        (f, manifesto(f, (m) => ((m['arquivos'] as List).first as Map)['bytes'] = true));
    cenarios['arquivos[0] sem sha256'] =
        (f, manifesto(f, (m) => ((m['arquivos'] as List).first as Map).remove('sha256')));
    cenarios['arquivos[0] com chave a mais'] =
        (f, manifesto(f, (m) => ((m['arquivos'] as List).first as Map)['extra'] = 1));
    cenarios['arquivos não é lista'] = (f, manifesto(f, (m) => m['arquivos'] = {'a': 1}));
    cenarios['arquivos[0] não é objeto'] =
        (f, manifesto(f, (m) => (m['arquivos'] as List)[0] = 'assets/base_espacial/nos.csv'));
    cenarios['caminho de arquivo fora do pacote'] = (f, manifesto(f, (m) =>
        ((m['arquivos'] as List).first as Map)['caminho'] = 'assets/base_espacial/../fora.csv'));
    cenarios['planta fora de assets/map'] =
        (f, manifesto(f, (m) => (m['planta'] as Map)['arquivo'] = 'assets/map/../../fora.png'));
    // Correção final: PNG indexado do tamanho da planta, com PLTE vazio
    // (CRC e dados coerentes; manifesto com tamanho e hash dele).
    final indexada = {...f, planPath: pngIndexado(2918, 3040, plte: const [])};
    cenarios['planta indexada com paleta vazia'] = (indexada, manifesto(indexada));
    cenarios['publicadoEm 2026-02-31'] = (f, manifesto(f, (m) => m['publicadoEm'] = '2026-02-31'));
  }

  for (final MapEntry(key: nome, value: (files, manifest)) in cenarios.entries) {
    test('recusado pelo Python e pelo app: $nome', () async {
      final dir = await Directory.systemTemp.createTemp('expogo_invalido_');
      addTearDown(() => dir.delete(recursive: true));
      final root = p.join(dir.path, 'pacote');
      for (final MapEntry(key: path, value: bytes) in {...files, kManifestPath: manifest}.entries) {
        final file = File(p.join(root, path));
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes);
      }

      final py = await Process.run(
          'python', ['-I', 'tool/package/montar_pacote.py', '--certificar', root]);
      expect(py.exitCode, 1, reason: '${py.stdout}\n${py.stderr}');
      expect('${py.stderr}', contains('REPROVADO'));
      expect('${py.stderr}', isNot(contains('Traceback')));

      final store = PackageStore(p.join(dir.path, 'expogo_pacotes'));
      await expectLater(
        store.prepare(
          FilePackageSource(root),
          appVersionCode: AppConstants.versionCode,
          supportedSchema: AppDatabase.schemaVersion,
        ),
        throwsA(isA<SpatialPackageException>()),
      );
      expect(await store.pendingHash(), isNull);
    });
  }

  test('PNG indexado: paleta, posição, tipo de cor e filtros conferidos', () async {
    final casos = <String, (Uint8List, bool)>{
      'paleta válida': (pngIndexado(8, 4), true),
      'paleta vazia': (pngIndexado(8, 4, plte: const []), false),
      'paleta com bytes soltos': (pngIndexado(8, 4, plte: const [0, 0, 0, 255]), false),
      'paleta acima de 2^bits': (pngIndexado(8, 4, plte: List.filled(9, 7)), false),
      'PLTE depois do IDAT': (pngIndexado(8, 4, plteAfterIdat: true), false),
      'PLTE em tons de cinza': (pngIndexado(8, 4, color: 0), false),
      'filtro de linha inválido': (pngIndexado(8, 4, filter: 7), false),
    };
    final dir = await Directory.systemTemp.createTemp('expogo_png_');
    addTearDown(() => dir.delete(recursive: true));
    for (final MapEntry(key: nome, value: (png, valido)) in casos.entries) {
      expect(pngIntegrityProblem(png) == null, valido, reason: 'Dart: $nome');
      final arquivo = File(p.join(dir.path, '${casos.keys.toList().indexOf(nome)}.png'))
        ..writeAsBytesSync(png);
      final py = await Process.run('python', [
        '-I', '-c',
        'import sys; sys.path.insert(0, "tool/package"); import gerar_manifesto as g\n'
            'try:\n    g.dimensoes_png(open(sys.argv[1], "rb").read()); print("ok")\n'
            'except g.ErroGeracao as e:\n    print("recusado", e)',
        arquivo.path,
      ]);
      expect('${py.stdout}'.trim() == 'ok', valido, reason: 'Python: $nome ${py.stdout}${py.stderr}');
    }
  }, skip: temPython ? null : 'python indisponível');

  test('o pacote embutido continua aceito pelas duas validações', () async {
    final dir = await Directory.systemTemp.createTemp('expogo_valido_');
    addTearDown(() => dir.delete(recursive: true));
    final root = p.join(dir.path, 'pacote');
    final files = originais();
    for (final MapEntry(key: path, value: bytes)
        in {...files, kManifestPath: File(kManifestPath).readAsBytesSync()}.entries) {
      final file = File(p.join(root, path));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes);
    }
    final py = await Process.run(
        'python', ['-I', 'tool/package/montar_pacote.py', '--certificar', root]);
    expect(py.exitCode, 0, reason: '${py.stdout}\n${py.stderr}');
    expect(pngIntegrityProblem(files[planPath]!), isNull);
    final store = PackageStore(p.join(dir.path, 'expogo_pacotes'));
    await store.prepare(FilePackageSource(root),
        appVersionCode: AppConstants.versionCode, supportedSchema: AppDatabase.schemaVersion);
  }, skip: pular);
}

/// PNG indexado de 1 bit [w] × [h], todo no índice 0, com a paleta [plte]
/// (bytes RGB), filtro [filter] em todas as linhas e, com [plteAfterIdat],
/// a paleta depois dos dados. [color]/[depth] mudam o IHDR.
Uint8List pngIndexado(int w, int h,
    {List<int> plte = const [0, 0, 0, 255, 255, 255], int filter = 0,
    bool plteAfterIdat = false, int color = 3, int depth = 1}) {
  final out = BytesBuilder()..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> body) {
    final head = ByteData(4)..setUint32(0, body.length);
    final data = [...type.codeUnits, ...body];
    final crc = ByteData(4)..setUint32(0, _crc(data));
    out
      ..add(head.buffer.asUint8List())
      ..add(data)
      ..add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, w)
    ..setUint32(4, h)
    ..setUint8(8, depth)
    ..setUint8(9, color);
  final rowBytes = (w * depth + 7) ~/ 8;
  final raw = Uint8List((1 + rowBytes) * h);
  for (var r = 0; r < h; r++) {
    raw[r * (1 + rowBytes)] = filter;
  }
  chunk('IHDR', ihdr.buffer.asUint8List());
  if (!plteAfterIdat) chunk('PLTE', plte);
  chunk('IDAT', zlib.encode(raw));
  if (plteAfterIdat) chunk('PLTE', plte);
  chunk('IEND', const []);
  return out.takeBytes();
}

int _crc(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}
