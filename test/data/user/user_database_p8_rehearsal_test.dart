import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:expogo/data/user/sqlite_value_codec.dart';
import 'package:expogo/data/user/user_database_backup.dart';
import 'package:expogo/data/user/user_database_gate.dart';
import 'package:expogo/data/user/user_database_marker.dart';
import 'package:expogo/data/user/user_database_reader.dart';
import 'package:expogo/data/user/user_database_seal.dart';
import 'package:expogo/data/user/user_database_v1_migrator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

// Ensaio, não utilitário operacional: nenhum caminho externo é aceito.
// Todas as conexões da fixture são conhecidas e encerradas pelo teste.
class _Rehearsal {
  late Directory root;
  late PublishedBackup backup;
  Database? connection;
  String get db => p.join(root.path, 'expogo_usuario.db');
  String get preparation => p.join(root.path, UserDatabaseBackup.stagingParentName);
  String? evidence;

  Future<void> setUp() async {
    root = await Directory.systemTemp.createTemp('expogo_p8_ficticio_');
    await createLegacyFixture(db);
    final result = await UserDatabaseBackup(
      factory: databaseFactoryFfi, sourcePath: db, backupDir: root.path,
    ).run();
    expect(result, isA<StepSucceeded<PublishedBackup>>());
    backup = (result as StepSucceeded<PublishedBackup>).value;
    expect(await UserDatabaseV1Migrator(
      factory: databaseFactoryFfi, path: db,
    ).migrate(expectedS0AppSha256: backup.seal.s0AppSha256), isA<V1Migrated>());
    // Dado confirmado posterior ao backup: não deve reaparecer na restauração.
    connection = await openTemporaryUserDb(db);
    await connection!.insert('gastos', {
      'descricao': 'POSTERIOR AO BACKUP', 'valor_centavos': 321,
      'criado_em': 1800000000000, 'edition_id': 'abcasa-2026',
    });
    await connection!.close();
    await Directory(preparation).create(recursive: true);
    await File(p.join(preparation, 'instalacao.json')).writeAsString('marcador anterior fictício');
  }

  Map<String, List<int>> currentFiles() => {
    for (final suffix in ['', '-journal', '-wal', '-shm'])
      if (File('$db$suffix').existsSync())
        p.basename('$db$suffix'): File('$db$suffix').readAsBytesSync(),
    if (Directory(preparation).existsSync())
      for (final f in Directory(preparation).listSync(recursive: true).whereType<File>())
        p.relative(f.path, from: root.path): f.readAsBytesSync(),
  };

  Future<void> validateCopy(String path, UserDatabaseSeal seal) async {
    final result = await UserDatabaseReader(factory: databaseFactoryFfi).read(path);
    expect(result, isA<StepSucceeded<UserDatabaseReadCapture>>());
    final capture = (result as StepSucceeded<UserDatabaseReadCapture>).value;
    expect(capture.classe.name, 'v0Completo');
    final bytes = encodeS0AppCanonical(capture.snapshot.app);
    expect(bytes.length, seal.s0AppBytes);
    expect(sha256.convert(bytes).toString(), seal.s0AppSha256);
    final ro = await databaseFactoryFfi.openDatabase(path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      expect(await ro.getVersion(), 0);
      expect((await ro.rawQuery('PRAGMA integrity_check')).single.values.single, 'ok');
      expect((await ro.rawQuery('PRAGMA encoding')).single.values.single, 'UTF-8');
    } finally {
      await ro.close();
    }
    expect(await File(path).readAsBytes(), await File(backup.bakPath).readAsBytes());
  }

  Future<void> restore({required bool confirmed, bool stopAfterQuarantine = false}) async {
    if (!confirmed || (connection?.isOpen ?? false)) throw StateError('pré-condição');
    final seal = decodeSeal(await File(backup.sealPath).readAsBytes());
    expect(seal.userVersion, 0);
    if (await verifySeal(seal, backup.bakPath) is! StepSucceeded) {
      throw StateError('backup inválido');
    }
    final work = await root.createTemp('trabalho_');
    final checked = p.join(work.path, seal.fileName);
    await File(backup.bakPath).copy(checked);
    await validateCopy(checked, seal);

    final before = currentFiles();
    final saved = await root.createTemp('evidencia_');
    evidence = saved.path;
    for (final entry in before.entries) {
      final copy = File(p.join(saved.path, entry.key));
      await copy.parent.create(recursive: true);
      await copy.create(exclusive: true);
      await copy.writeAsBytes(entry.value, flush: true);
      expect(await copy.readAsBytes(), entry.value);
    }
    // Só após conferir TODA a evidência se retira o conjunto antigo.
    final quarantine = await root.createTemp('quarentena_');
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final f = File('$db$suffix');
      if (await f.exists()) await f.rename(p.join(quarantine.path, p.basename(f.path)));
    }
    await Directory(preparation).rename(p.join(quarantine.path, 'preparacao'));
    if (stopAfterQuarantine) throw StateError('interrupção simulada; app parado');
    await File(db).create(exclusive: true);
    await File(db).writeAsBytes(await File(checked).readAsBytes(), flush: true);
    await validateCopy(db, seal);
    final markerStore = InstallationMarkerStore(preparation);
    final written = await markerStore.write(InstallationMarker(
      estado: MarkerState.preparando, origem: MarkerOrigin.migracao,
      s0: seal.s0AppSha256, tentativas: 0,
      ultimoResultado: MarkerAttemptResult.transitoria,
      atualizadoEm: '2026-11-03T00:00:00.000Z',
    ), expected: const MarkerAbsent());
    expect(written, isA<MarkerWritten>());
    final marker = (await markerStore.read() as MarkerValid).marker;
    expect(marker.s0, seal.s0AppSha256);
    expect(marker.estado, MarkerState.preparando);
    expect(await verifySeal(seal, backup.bakPath), isA<StepSucceeded<void>>());
  }

  Future<void> dispose() async {
    if (connection?.isOpen ?? false) await connection!.close();
    // root é sempre o diretório exclusivo criado por este ensaio.
    await root.delete(recursive: true);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late _Rehearsal r;
  setUp(() async { r = _Rehearsal(); await r.setUp(); });
  tearDown(() => r.dispose());

  test('P8: sem confirmação não altera o conjunto atual', () async {
    final before = r.currentFiles();
    await expectLater(r.restore(confirmed: false), throwsStateError);
    expect(r.currentFiles(), before);
    expect(r.evidence, isNull);
  });

  test('P8: conexão conhecida aberta impede restauração', () async {
    r.connection = await openTemporaryUserDb(r.db);
    final before = r.currentFiles();
    await expectLater(r.restore(confirmed: true), throwsStateError);
    expect(r.currentFiles(), before);
  });

  test('P8: backup adulterado recusa antes de tocar o estado atual', () async {
    await File(r.backup.bakPath).writeAsBytes([1, 2, 3]);
    final before = r.currentFiles();
    await expectLater(r.restore(confirmed: true), throwsStateError);
    expect(r.currentFiles(), before);
    expect(r.evidence, isNull);
  });

  test('P8: restaura S0, preserva evidência e remove auxiliares do caminho operacional', () async {
    // São bytes de evidência, não WAL/journal válidos nem abertos pelo SQLite.
    for (final suffix in ['-journal', '-wal', '-shm']) {
      await File('${r.db}$suffix').writeAsBytes([7, 9, 11]);
    }
    final before = r.currentFiles();
    await r.restore(confirmed: true);
    for (final e in before.entries) {
      expect(await File(p.join(r.evidence!, e.key)).readAsBytes(), e.value);
    }
    for (final suffix in ['-journal', '-wal', '-shm']) {
      expect(await File('${r.db}$suffix').exists(), isFalse);
    }
    final ro = await databaseFactoryFfi.openDatabase(r.db,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      expect(await ro.rawQuery("SELECT * FROM gastos WHERE descricao = 'POSTERIOR AO BACKUP'"), isEmpty);
      expect((await ro.rawQuery("SELECT seq FROM sqlite_sequence WHERE name = 'gastos'" )).single['seq'], 90);
    } finally { await ro.close(); }
  });

  test('P8: interrupção após quarentena preserva evidência e não restaura automaticamente', () async {
    final before = r.currentFiles();
    await expectLater(r.restore(confirmed: true, stopAfterQuarantine: true), throwsStateError);
    expect(await File(r.db).exists(), isFalse);
    for (final e in before.entries) {
      expect(await File(p.join(r.evidence!, e.key)).readAsBytes(), e.value);
    }
    expect(await verifySeal(r.backup.seal, r.backup.bakPath), isA<StepSucceeded<void>>());
  });
}
