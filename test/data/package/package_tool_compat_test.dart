import 'dart:convert';
import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/core/app_constants.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/file_package_source.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/data/package/package_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ADR-F53-001, Fase 5: um pacote montado e certificado por
/// `tool/package/montar_pacote.py` é preparado e ativado pelo fluxo da
/// Fase 4 (`PackageStore.prepare` e o boot). Só pastas temporárias.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final temPython = () {
    try {
      return Process.runSync('python', ['--version']).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }();
  const planta = 'assets/map/planta_abcasa_2026.png';
  final pular = !temPython
      ? 'python indisponível'
      : !File(planta).existsSync()
          ? 'planta local ausente (fora do git)'
          : null;

  Future<void> montar(List<String> args) async {
    final r = await Process.run('python', ['-I', 'tool/package/montar_pacote.py', ...args]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
  }

  test('pacote da ferramenta: revisão 1 = embutida; revisão 2 preparada e ativada', () async {
    final dir = await Directory.systemTemp.createTemp('expogo_fase5_');
    addTearDown(() => dir.delete(recursive: true));
    final regras = File(p.join(dir.path, 'regras.json'))
      ..writeAsStringSync(jsonEncode(
          (jsonDecode(File(kManifestPath).readAsStringSync()) as Map)['regrasLocais']));

    // Revisão 1 montada a partir dos assets: o mesmo manifesto certificado.
    final rev1 = p.join(dir.path, 'rev1');
    await montar(['--entrada', 'assets/base_espacial', '--planta', planta, '--saida', rev1,
        '--regras', regras.path]);
    expect(File(p.join(rev1, kManifestPath)).readAsBytesSync(),
        File(kManifestPath).readAsBytesSync());

    // Revisão 2: POI001 renomeado (confirmado), comparada com a 1.
    final entrada2 = Directory(p.join(dir.path, 'entrada2'))..createSync();
    for (final path in kPackageCsvPaths) {
      var bytes = File(path).readAsBytesSync();
      if (path.endsWith('pois.csv')) {
        bytes = utf8.encode(utf8
            .decode(bytes)
            .replaceFirst('CREDENCIAMENTO NORTE', 'CREDENCIAMENTO PRINCIPAL'));
      }
      File(p.join(entrada2.path, p.basename(path))).writeAsBytesSync(bytes);
    }
    final rev2 = p.join(dir.path, 'rev2');
    await montar(['--entrada', entrada2.path, '--planta', planta, '--saida', rev2,
        '--anterior', rev1, '--package-version', '2', '--confirmar-renome', 'POI001']);

    // Boot com o pacote embutido, preparação da revisão 2 e ativação.
    final dbPath = p.join(dir.path, 'expogo.db');
    final store = PackageStore(p.join(dir.path, 'expogo_pacotes'));
    Future<NavigationSessionController> boot() async {
      final c = NavigationSessionController(openDatabase: () => AppDatabase.open(dbPath));
      await c.initialize();
      await c.database?.close();
      return c;
    }

    expect((await boot()).activeRevision!.packageVersion, 1);
    final v2 = await store.prepare(
      FilePackageSource(rev2),
      appVersionCode: AppConstants.versionCode,
      supportedSchema: AppDatabase.schemaVersion,
    );
    final c = await boot();
    expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
    expect(c.activeRevision, v2);
    expect(c.activeRevision!.packageVersion, 2);
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await db.query('catalogo_pois', where: 'id_poi = ?', whereArgs: ['POI001']);
      expect(rows.single['nome'], 'CREDENCIAMENTO PRINCIPAL');
    } finally {
      await db.close();
    }
  }, skip: pular);
}
