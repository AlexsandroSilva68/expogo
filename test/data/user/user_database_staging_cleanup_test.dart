import 'dart:io';

import 'package:expogo/data/user/user_database_backup.dart';
import 'package:expogo/data/user/user_database_marker.dart';
import 'package:expogo/data/user/user_database_staging_cleanup.dart';
import 'package:expogo/data/user/user_database_v1_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2C — limpeza conservadora das pastas `tentativa_*`. Só pastas
/// temporárias; na dúvida, preserva.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late String prep;
  late InstallationMarkerStore markers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_limpeza_');
    prep = p.join(dir.path, UserDatabaseBackup.stagingParentName);
    markers = InstallationMarkerStore(prep);
  });
  tearDown(() async => dir.delete(recursive: true));

  String db() => p.join(dir.path, 'expogo_usuario.db');

  UserDatabaseV1Preparation preparation() => UserDatabaseV1Preparation(
    factory: databaseFactoryFfi,
    databasePath: db(),
    backupDir: dir.path,
    markerStore: markers,
  );

  UserDatabaseStagingCleanup cleanup() =>
      UserDatabaseStagingCleanup(backupDir: dir.path, markerStore: markers);

  /// Migração real: deixa o backup oficial, o marcador pronto e (antes da
  /// limpeza automática) uma tentativa_* com a cópia de verificação.
  Future<void> migrated() async {
    await createLegacyFixture(db());
    final r = await preparation().run();
    expect(r, isA<V1Ready>(), reason: '$r');
  }

  List<String> entries() =>
      (Directory(prep).listSync().map((e) => p.basename(e.path)).toList()..sort());

  Directory fakeAttempt(String name) =>
      Directory(p.join(prep, name))..createSync(recursive: true);

  String officialBak() =>
      p.join(dir.path, UserDatabaseBackup.containerName, UserDatabaseBackup.bakName);

  /// Cópia de verificação legítima: os bytes do backup oficial.
  void verifCopy(Directory attempt) {
    final v = Directory(p.join(attempt.path, 'verif', 'verif_ABC123'))..createSync(recursive: true);
    if (File(officialBak()).existsSync()) {
      File(officialBak()).copySync(p.join(v.path, 'candidato.db'));
    } else {
      File(p.join(v.path, 'candidato.db')).writeAsBytesSync([1, 2, 3]);
    }
  }

  /// Bytes de tudo sob [d] (conferência física da preservação).
  Map<String, List<int>> tree(Directory d) => {
    for (final f in d.listSync(recursive: true).whereType<File>())
      p.relative(f.path, from: d.path): f.readAsBytesSync(),
  };

  void officialPairInto(Directory pubDir) {
    final container = p.join(dir.path, UserDatabaseBackup.containerName);
    pubDir.createSync(recursive: true);
    for (final n in [UserDatabaseBackup.bakName, UserDatabaseBackup.sealName]) {
      File(p.join(container, n)).copySync(p.join(pubDir.path, n));
    }
  }

  test('a preparação bem-sucedida remove a tentativa publicada e preserva o resto', () async {
    await createLegacyFixture(db());
    final prepared = preparation();
    expect(await prepared.run(), isA<V1Ready>());
    final report = prepared.lastCleanup!;
    expect(report.naoExecutada, isNull, reason: '$report');
    expect(report.removidas, hasLength(1));
    expect(report.removidas.single, startsWith('tentativa_'));
    expect(entries(), [InstallationMarkerStore.fileName]);
    expect(Directory(p.join(dir.path, UserDatabaseBackup.containerName)).existsSync(), isTrue);
  });

  test('tentativa interrompida com par idêntico ao oficial → removida', () async {
    await migrated();
    final t = fakeAttempt('tentativa_DUPLA1');
    officialPairInto(Directory(p.join(t.path, 'pub')));
    verifCopy(t);
    final r = await cleanup().run();
    expect(r.removidas, ['tentativa_DUPLA1']);
  });

  final preservar = <String, void Function(Directory t)>{
    'arquivo desconhecido na raiz': (t) => File(p.join(t.path, 'nota.txt')).writeAsStringSync('x'),
    'pasta desconhecida': (t) => Directory(p.join(t.path, 'outra')).createSync(),
    'pub com cópia sem selo': (t) {
      final pub = Directory(p.join(t.path, 'pub'))..createSync();
      File(p.join(pub.path, UserDatabaseBackup.bakName)).writeAsBytesSync([1]);
    },
    'pub com selo ilegível': (t) {
      final pub = Directory(p.join(t.path, 'pub'))..createSync();
      File(p.join(pub.path, UserDatabaseBackup.bakName)).writeAsBytesSync([1]);
      File(p.join(pub.path, UserDatabaseBackup.sealName)).writeAsStringSync('{');
    },
    'verificação com arquivo desconhecido': (t) {
      verifCopy(t);
      File(p.join(t.path, 'verif', 'verif_ABC123', 'outro.db')).writeAsBytesSync([1]);
    },
  };
  preservar.forEach((caso, montar) {
    test('preserva: $caso', () async {
      await migrated();
      final t = fakeAttempt('tentativa_X$caso'.replaceAll(RegExp(r'[^A-Za-z0-9_]'), ''));
      montar(t);
      final r = await cleanup().run();
      expect(r.removidas, isEmpty);
      expect(r.preservadas.keys, contains(p.basename(t.path)));
      expect(t.existsSync(), isTrue);
    });
  });

  group('bloqueio 2: validação do backup local antes de excluir', () {
    Future<void> expectPreserved(Directory t, Pattern because) async {
      final antes = tree(t);
      final r = await cleanup().run();
      expect(r.removidas, isEmpty);
      expect(r.preservadas[p.basename(t.path)], contains(because));
      expect(tree(t), antes, reason: 'arquivos fisicamente preservados');
    }

    test('.bak adulterado com selo intacto → preserva', () async {
      await migrated();
      final t = fakeAttempt('tentativa_ADULTERADO');
      final pub = Directory(p.join(t.path, 'pub'));
      officialPairInto(pub);
      final bak = File(p.join(pub.path, UserDatabaseBackup.bakName));
      final bytes = bak.readAsBytesSync();
      bytes[bytes.length ~/ 2] ^= 0xFF;
      bak.writeAsBytesSync(bytes);
      await expectPreserved(t, 'não confere');
    });

    test('.bak ausente (só o selo) → preserva', () async {
      await migrated();
      final t = fakeAttempt('tentativa_SEMBAK');
      final pub = Directory(p.join(t.path, 'pub'));
      officialPairInto(pub);
      File(p.join(pub.path, UserDatabaseBackup.bakName)).deleteSync();
      await expectPreserved(t, 'incompleto');
    });

    test('journal ao lado do .bak → preserva', () async {
      await migrated();
      final t = fakeAttempt('tentativa_JOURNALPUB');
      final pub = Directory(p.join(t.path, 'pub'));
      officialPairInto(pub);
      File(p.join(pub.path, '${UserDatabaseBackup.bakName}-journal')).writeAsBytesSync(List.filled(512, 0));
      await expectPreserved(t, 'auxiliar');
    });

    test('journal ao lado da cópia de verificação → preserva', () async {
      await migrated();
      final t = fakeAttempt('tentativa_JOURNALVERIF');
      verifCopy(t);
      File(p.join(t.path, 'verif', 'verif_ABC123', 'candidato.db-journal')).writeAsBytesSync(List.filled(512, 0));
      await expectPreserved(t, 'auxiliar');
    });

    test('cópia de verificação com bytes diferentes → preserva', () async {
      await migrated();
      final t = fakeAttempt('tentativa_VERIFDIF');
      final v = Directory(p.join(t.path, 'verif', 'verif_ABC123'))..createSync(recursive: true);
      File(p.join(v.path, 'candidato.db')).writeAsBytesSync([1, 2, 3]);
      await expectPreserved(t, 'diferente');
    });

    test('arquivo desconhecido junto do par → preserva', () async {
      await migrated();
      final t = fakeAttempt('tentativa_DESCONHECIDO');
      final pub = Directory(p.join(t.path, 'pub'));
      officialPairInto(pub);
      File(p.join(pub.path, 'outro.txt')).writeAsStringSync('x');
      await expectPreserved(t, 'desconhecido');
    });

    test('backup oficial, marcador e evidências nunca saem', () async {
      await migrated();
      final container = Directory(p.join(dir.path, UserDatabaseBackup.containerName));
      final rec = Directory(p.join(prep, 'recuperacao_X'))..createSync();
      File(p.join(rec.path, 'banco_anterior.bin')).writeAsBytesSync([9]);
      final antesContainer = tree(container);
      final antesRec = tree(rec);
      final antesMarcador = File(markers.path).readAsBytesSync();
      final t = fakeAttempt('tentativa_OK1');
      verifCopy(t);
      final r = await cleanup().run();
      expect(r.removidas, ['tentativa_OK1']);
      expect(tree(container), antesContainer);
      expect(tree(rec), antesRec);
      expect(File(markers.path).readAsBytesSync(), antesMarcador);
    });
  });

  test('preserva pub com cópia diferente do backup oficial', () async {
    await migrated();
    // Par válido de OUTRO banco (S0 diferente): pode guardar dados de outro
    // momento.
    final outro = Directory(p.join(dir.path, 'outro'))..createSync();
    final outroDb = p.join(outro.path, 'o.db');
    await createLegacyFixture(outroDb);
    final odb = await openTemporaryUserDb(outroDb);
    await odb.insert('preferencias', {'chave': 'diferente', 'valor': '1'});
    await odb.close();
    final pubOutro = await UserDatabaseBackup(
      factory: databaseFactoryFfi, sourcePath: outroDb, backupDir: outro.path,
    ).run();
    expect(pubOutro.toString(), contains('StepSucceeded'));
    final t = fakeAttempt('tentativa_OUTRO1');
    final pub = Directory(p.join(t.path, 'pub'))..createSync();
    for (final n in [UserDatabaseBackup.bakName, UserDatabaseBackup.sealName]) {
      File(p.join(outro.path, UserDatabaseBackup.containerName, n)).copySync(p.join(pub.path, n));
    }
    final r = await cleanup().run();
    expect(r.preservadas['tentativa_OUTRO1'], contains('diferente'));
    expect(t.existsSync(), isTrue);
  });

  test('nunca toca no marcador, no backup oficial, em recuperacao_* nem em nomes desconhecidos', () async {
    await migrated();
    final rec = Directory(p.join(prep, 'recuperacao_2026_ABC'))..createSync();
    File(p.join(rec.path, 'estado_anterior.json')).writeAsStringSync('{}');
    final estranho = Directory(p.join(prep, 'tentativa-com-hifen'))..createSync();
    File(p.join(prep, 'tentativa_arquivo')).writeAsStringSync('não é pasta');
    final before = entries();
    final r = await cleanup().run();
    expect(r.removidas, isEmpty);
    expect(entries(), before);
    expect(rec.existsSync(), isTrue);
    expect(estranho.existsSync(), isTrue);
    expect(r.preservadas.keys, contains('tentativa_arquivo'));
  });

  test('sem marcador pronto (tentativa em andamento) → não executa', () async {
    await migrated();
    final atual = await markers.read() as MarkerValid;
    final m = atual.marker;
    await markers.write(
      InstallationMarker(
        estado: MarkerState.preparando,
        origem: m.origem,
        s0: m.s0,
        tentativas: m.tentativas + 1,
        ultimoResultado: MarkerAttemptResult.emAndamento,
        atualizadoEm: '2026-11-03T12:00:00.000Z',
      ),
      expected: atual,
    );
    final t = fakeAttempt('tentativa_ANDAMENTO');
    verifCopy(t);
    final r = await cleanup().run();
    expect(r.naoExecutada, isNotNull);
    expect(t.existsSync(), isTrue);
  });

  test('marcador inválido → não executa e não toca no marcador', () async {
    await migrated();
    File(markers.path).writeAsStringSync('{"lixo"');
    final t = fakeAttempt('tentativa_INVALIDO');
    verifCopy(t);
    final r = await cleanup().run();
    expect(r.naoExecutada, isNotNull);
    expect(t.existsSync(), isTrue);
    expect(File(markers.path).readAsStringSync(), '{"lixo"');
  });

  test('backup oficial ausente ou adulterado → não executa', () async {
    await migrated();
    final t = fakeAttempt('tentativa_SEMOFICIAL');
    verifCopy(t);
    final bak = File(p.join(dir.path, UserDatabaseBackup.containerName, UserDatabaseBackup.bakName));
    bak.writeAsBytesSync([...bak.readAsBytesSync(), 0]);
    final r = await cleanup().run();
    expect(r.naoExecutada, contains('backup oficial'));
    expect(t.existsSync(), isTrue);
  });

  test('instalação nova (sem backup) → não executa', () async {
    final r0 = await preparation().run();
    expect(r0, isA<V1Ready>());
    final t = fakeAttempt('tentativa_NOVA');
    verifCopy(t);
    final r = await cleanup().run();
    expect(r.naoExecutada, contains('backup oficial'));
    expect(t.existsSync(), isTrue);
  });
}
