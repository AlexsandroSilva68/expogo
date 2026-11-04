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

/// ADR-F53-001, Fases 6 e 7: os pacotes publicados pela retaguarda e
/// baixados pela consulta pública (`backend/tests/exportar_para_app.py`)
/// são os que o app aceita. A revisão 1 (publicada, depois substituída) sai
/// igual ao pacote embutido; a revisão 2 (criada a partir da publicada, com
/// o EXP001 renomeado no painel e publicada) é preparada pelo
/// `PackageStore` e ativada no boot. Só pastas temporárias.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final python = [
    p.join('backend', '.venv', 'Scripts', 'python.exe'),
    p.join('backend', '.venv', 'bin', 'python'),
  ].where((f) => File(f).existsSync()).firstOrNull;
  const planta = 'assets/map/planta_abcasa_2026.png';
  final pular = python == null
      ? 'ambiente Python do backend ausente (backend/.venv)'
      : !File(planta).existsSync()
          ? 'planta local ausente (fora do git)'
          : null;

  test('pacote publicado pela retaguarda: revisão 1 = embutida; revisão 2 ativada', () async {
    final dir = await Directory.systemTemp.createTemp('expogo_fase6_');
    addTearDown(() => dir.delete(recursive: true));
    final saida = p.join(dir.path, 'exportado');
    final r = await Process.run(
      p.absolute(python!),
      ['-m', 'tests.exportar_para_app', saida],
      workingDirectory: 'backend',
    );
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');

    final rev1 = p.join(saida, 'rev1');
    for (final path in [kManifestPath, ...kPackageCsvPaths, planta]) {
      expect(File(p.join(rev1, path)).readAsBytesSync(), File(path).readAsBytesSync(),
          reason: path);
    }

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
      FilePackageSource(p.join(saida, 'rev2')),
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
      final rows =
          await db.query('catalogo_expositores', where: 'id_expositor = ?', whereArgs: ['EXP001']);
      expect(rows.single['nome'], '3UD PLASTIC INDÚSTRIA');
    } finally {
      await db.close();
    }
  }, skip: pular);
}
