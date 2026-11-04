import 'dart:convert';
import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:expogo/data/sync/package_updater.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ADR-F53-001, Fase 8, ponta a ponta: a retaguarda real (FastAPI +
/// uvicorn, `backend/tests/servidor_para_app.py`) com a revisão 2 publicada
/// pelo fluxo da Fase 7; o app consulta, baixa, prepara e ativa no boot
/// seguinte. Depois, com o servidor encerrado, o app segue offline.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    HttpOverrides.global = null; // o HttpClient real, contra o servidor local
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

  test('FastAPI real: revisão 2 publicada chega ao app e é ativada no boot seguinte', () async {
    final dir = await Directory.systemTemp.createTemp('expogo_fase8_e2e_');
    final servidor = await Process.start(
      p.absolute(python!),
      ['-m', 'tests.servidor_para_app', p.join(dir.path, 'servidor')],
      workingDirectory: 'backend',
    );
    addTearDown(() async {
      servidor.kill();
      await servidor.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
      await dir.delete(recursive: true);
    });
    final erros = StringBuffer();
    servidor.stderr.transform(utf8.decoder).listen(erros.write);
    final pronto = await servidor.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .firstWhere((l) => l.startsWith('PRONTO '))
        .timeout(const Duration(seconds: 120), onTimeout: () => fail('servidor não subiu: $erros'));
    final porta = int.parse(pronto.split(' ')[1]);

    final dbPath = p.join(dir.path, 'app', 'expogo.db');
    await Directory(p.dirname(dbPath)).create(recursive: true);
    final client = PackageServerClient(
        PackageServerConfig.parse('http://127.0.0.1:$porta', release: false));
    Future<NavigationSessionController> boot(PackageServerClient c) async {
      final controller = NavigationSessionController(
        openDatabase: () => AppDatabase.open(dbPath),
        updateClient: c,
      );
      await controller.initialize();
      expect(controller.status, NavigationSessionStatus.ready, reason: '${controller.error}');
      await controller.packageUpdater!.check(controller.activeRevision!);
      await controller.database?.close();
      return controller;
    }

    final primeiro = await boot(client);
    expect(primeiro.activeRevision!.packageVersion, 1);
    expect(primeiro.packageUpdater!.lastOutcome, PackageUpdateOutcome.prepared,
        reason: primeiro.packageUpdater!.detail);

    final segundo = await boot(client);
    expect(segundo.activeRevision!.packageVersion, 2);
    expect(segundo.packageUpdater!.state, PackageUpdateState.applied);
    final db = await databaseFactoryFfi.openDatabase(dbPath,
        options: OpenDatabaseOptions(singleInstance: false));
    try {
      final rows = await db.query('catalogo_expositores',
          where: 'id_expositor = ?', whereArgs: ['EXP001']);
      expect(rows.single['nome'], '3UD PLASTIC INDÚSTRIA');
    } finally {
      await db.close();
    }

    // Servidor fora do ar: o app abre com a revisão 2 já ativa.
    servidor.kill();
    await servidor.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    final offline = await boot(PackageServerClient(PackageServerConfig.parse(
        'http://127.0.0.1:$porta', release: false, timeout: const Duration(seconds: 3))));
    expect(offline.activeRevision!.packageVersion, 2);
    expect(offline.packageUpdater!.state, PackageUpdateState.unavailable);
  }, skip: pular, timeout: const Timeout(Duration(minutes: 4)));
}
