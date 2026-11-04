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
