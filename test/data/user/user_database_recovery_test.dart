import 'dart:convert';
import 'dart:io';

import 'package:expogo/data/user/sqlite_journal.dart';
import 'package:expogo/data/user/user_database_backup.dart';
import 'package:expogo/data/user/user_database_exclusivity.dart';
import 'package:expogo/data/user/user_database_inspector.dart';
import 'package:expogo/data/user/user_database_marker.dart';
import 'package:expogo/data/user/user_database_recovery.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:expogo/data/user/user_database_v1_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2C / Bloco D (desktop) — journal do SQLite e recuperação
/// transacional. Só bancos fictícios; as "interrupções" são imagens reais
/// (banco + journal copiados com a transação aberta), feitas pelo SQLite.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late String original;
  late String crash;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_recup_');
    original = p.join(dir.path, 'origem', 'ficticio.db');
    crash = p.join(dir.path, 'interrompido', 'expogo_usuario.db');
    await Directory(p.dirname(original)).create();
    await Directory(p.dirname(crash)).create();
    await createLegacyFixture(original);
    // Preferências extras (dado v0 válido) para ocupar várias páginas.
    final db = await openTemporaryUserDb(original);
    final batch = db.batch();
    for (var i = 0; i < 3000; i++) {
      batch.insert('preferencias', {'chave': 'extra_$i', 'valor': 'valor fictício $i ${'z' * 40}'});
    }
    await batch.commit(noResult: true);
    await db.close();
  });
  tearDown(() async => dir.delete(recursive: true));

  Future<Map<String, Object?>> raw(String path) async {
    final db = await openTemporaryUserDb(path);
    try {
      return await legacySnapshot(db);
    } finally {
      await db.close();
    }
  }

  Map<String, List<int>> files(String path) => {
    for (final s in ['', '-journal', '-wal', '-shm'])
      if (File('$path$s').existsSync()) s: File('$path$s').readAsBytesSync(),
  };

  /// Imagem de um processo encerrado com a transação aberta: banco e
  /// journal copiados antes do ROLLBACK. Com [spill], o cache mínimo força o
  /// SQLite a gravar o magic e páginas alteradas no banco (interrupção
  /// durante a escrita).
  Future<void> interrupt({required bool spill}) async {
    final db = await openTemporaryUserDb(original);
    await db.rawQuery('PRAGMA journal_mode=PERSIST');
    if (spill) await db.execute('PRAGMA cache_size = 2');
    await db.execute('BEGIN IMMEDIATE');
    await db.execute("UPDATE preferencias SET valor = valor || ' alterado'");
    File(original).copySync(crash);
    File('$original-journal').copySync('$crash-journal');
    await db.execute('ROLLBACK');
    await db.close();
  }

  UserDatabaseRecovery recovery() => UserDatabaseRecovery(
    factory: databaseFactoryFfi,
    databasePath: crash,
    evidenceParent: p.join(p.dirname(crash), UserDatabaseBackup.stagingParentName),
  );

  UserDatabaseV1Preparation prep() => UserDatabaseV1Preparation(
    factory: databaseFactoryFfi,
    databasePath: crash,
    backupDir: p.dirname(crash),
    markerStore: InstallationMarkerStore(
      p.join(p.dirname(crash), UserDatabaseBackup.stagingParentName),
    ),
  );

  Future<UserDatabaseClass> classe(String path) async {
    final db = await openTemporaryUserDb(path);
    try {
      return (await const UserDatabaseInspector().inspect(db)).classe;
    } finally {
      await db.close();
    }
  }

  group('classificação do journal', () {
    test('PERSIST residual depois do commit: cabeçalho zerado', () async {
      final db = await openTemporaryUserDb(original);
      await db.rawQuery('PRAGMA journal_mode=PERSIST');
      await db.insert('preferencias', {'chave': 'k', 'valor': 'v'});
      await db.close();
      final j = await inspectRollbackJournal(original);
      expect(j.state, JournalState.residual, reason: '$j');
      expect(j.header.every((b) => b == 0), isTrue);
    });

    test('interrupção antes do commit: magic zerado, resto preenchido → residual', () async {
      await interrupt(spill: false);
      final j = await inspectRollbackJournal(crash);
      expect(j.state, JournalState.residual, reason: '$j');
      expect(j.header.any((b) => b != 0), isTrue);
    });

    test('interrupção durante a escrita: magic do SQLite → ativo', () async {
      await interrupt(spill: true);
      final j = await inspectRollbackJournal(crash);
      expect(j.state, JournalState.ativo, reason: '$j');
      // O banco interrompido tem páginas da transação incompleta.
      expect(File(crash).readAsBytesSync(), isNot(File(original).readAsBytesSync()));
    });

    final casos = <String, (List<int>, JournalState)>{
      'vazio': (const [], JournalState.vazio),
      'truncado zerado': (List.filled(5, 0), JournalState.residual),
      'truncado com bytes': (const [0xd9, 0xd5, 0x05], JournalState.invalido),
      'magic desconhecido': (List.filled(64, 1), JournalState.invalido),
      'magic presente': ([...sqliteJournalMagic, ...List.filled(40, 0)], JournalState.ativo),
    };
    casos.forEach((caso, c) {
      test('$caso → ${c.$2.name}', () async {
        File('$original-journal').writeAsBytesSync(c.$1);
        expect((await inspectRollbackJournal(original)).state, c.$2);
      });
    });

    test('diretório no lugar do journal → invalido', () async {
      Directory('$original-journal').createSync();
      expect((await inspectRollbackJournal(original)).state, JournalState.invalido);
    });
  });

  group('recuperação transacional', () {
    test('interrupção antes do commit: nada a recuperar, nada é aberto', () async {
      await interrupt(spill: false);
      final before = files(crash);
      expect(await recovery().run(), isA<RecoveryNotNeeded>());
      expect(files(crash), before);
      // O próprio SQLite lê normalmente (somente leitura): dados intactos.
      expect(await raw(crash), await raw(original));
    });

    test('interrupção durante a escrita: leitura somente leitura não '
        'consegue desfazer; a recuperação devolve o último estado confirmado', () async {
      await interrupt(spill: true);
      final confirmado = await raw(original);
      final journalAntes = File('$crash-journal').readAsBytesSync();

      // Sem recuperação, a leitura somente leitura falha (precisa escrever
      // para desfazer a transação).
      Object? roError;
      try {
        final ro = await databaseFactoryFfi.openDatabase(
          crash,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
        );
        try {
          await ro.rawQuery('SELECT count(*) FROM preferencias');
        } finally {
          await ro.close();
        }
      } catch (e) {
        roError = e;
      }
      expect(roError, isNotNull, reason: 'o SQLite recusa ler com journal quente sem poder desfazê-lo');

      final r = await recovery().run();
      expect(r, isA<RecoveryDone>(), reason: '$r');
      r as RecoveryDone;
      expect(r.antes.state, JournalState.ativo);
      expect(r.depois.semPendencia, isTrue, reason: '${r.depois}');

      // Evidência de pré-recuperação: banco e journal integrais, com nomes
      // que o SQLite não associa; ensaio isolado; estados anterior e
      // posterior.
      final names = Directory(r.evidenceDir).listSync().map((e) => p.basename(e.path)).toList()..sort();
      expect(names, [
        'banco_anterior.bin',
        'ensaio',
        'ensaio.json',
        'estado_anterior.json',
        'estado_posterior.json',
        'journal_anterior.bin',
      ]);
      expect(File(p.join(r.evidenceDir, 'journal_anterior.bin')).readAsBytesSync(), journalAntes);
      final anterior = jsonDecode(File(p.join(r.evidenceDir, 'estado_anterior.json')).readAsStringSync()) as Map;
      expect(anterior['nota'], contains('NÃO é backup'));
      final posterior = jsonDecode(File(p.join(r.evidenceDir, 'estado_posterior.json')).readAsStringSync()) as Map;
      expect(posterior['integrity_check'], 'ok');

      // Dados: exatamente o último estado confirmado; integridade ok.
      expect(await raw(crash), confirmado);
      expect(await classe(crash), UserDatabaseClass.v0Completo);
    });

    test('reabertura após a recuperação: nada pendente, banco estável', () async {
      await interrupt(spill: true);
      expect(await recovery().run(), isA<RecoveryDone>());
      final after = await raw(crash);
      expect(await recovery().run(), isA<RecoveryNotNeeded>());
      expect(await raw(crash), after);
    });

    test('journal ativo com -wal presente → recusa, nada aberto', () async {
      await interrupt(spill: true);
      File('$crash-wal').writeAsBytesSync(const []);
      final before = files(crash);
      expect(await recovery().run(), isA<RecoveryRefused>());
      expect(files(crash), before);
    });

    test('journal ativo sem o banco → recusa', () async {
      await interrupt(spill: true);
      File(crash).deleteSync();
      expect(await recovery().run(), isA<RecoveryRefused>());
      expect(File('$crash-journal').existsSync(), isTrue);
    });
  });

  group('bloqueio 3: preservação antes da recuperação', () {
    late _SpyFactory spy;
    setUp(() => spy = _SpyFactory(databaseFactoryFfi));

    UserDatabaseRecovery rec({RecoveryCopy? copy}) => UserDatabaseRecovery(
      factory: spy,
      databasePath: crash,
      evidenceParent: p.join(p.dirname(crash), UserDatabaseBackup.stagingParentName),
      copyFile: copy,
    );

    bool writableOpenOfOriginal() => spy.writable.any((w) => p.equals(w, crash));

    test('evidência integral: banco e journal byte a byte, hashes registrados', () async {
      await interrupt(spill: true);
      final antes = files(crash);
      final r = await rec().run();
      expect(r, isA<RecoveryDone>(), reason: '$r');
      final ev = (r as RecoveryDone).evidenceDir;
      expect(File(p.join(ev, 'banco_anterior.bin')).readAsBytesSync(), antes['']);
      expect(File(p.join(ev, 'journal_anterior.bin')).readAsBytesSync(), antes['-journal']);
      final anterior = jsonDecode(File(p.join(ev, 'estado_anterior.json')).readAsStringSync()) as Map;
      expect(anterior['original'], anterior['copias'] is Map ? isNotNull : isNull);
      // O ensaio usou o par reconstruído com os nomes corretos.
      expect(File(p.join(ev, 'ensaio', p.basename(crash))).existsSync(), isTrue);
      // A ordem: ensaio antes do original.
      final iEnsaio = spy.writable.indexWhere((w) => w.contains('${p.separator}ensaio${p.separator}'));
      final iOriginal = spy.writable.indexWhere((w) => p.equals(w, crash));
      expect(iEnsaio, lessThan(iOriginal));
    });

    test('falha na cópia: recusa e nenhuma abertura gravável do original', () async {
      await interrupt(spill: true);
      final antes = files(crash);
      final r = await rec(copy: (from, to) async {
        if (to.endsWith('journal_anterior.bin')) throw const FileSystemException('disco cheio');
        await File(from).copy(to);
      }).run();
      expect(r, isA<RecoveryRefused>(), reason: '$r');
      expect((r as RecoveryRefused).transitoria, isTrue);
      expect(writableOpenOfOriginal(), isFalse);
      expect(files(crash), antes);
    });

    test('original muda durante a captura: recusa sem abrir com escrita', () async {
      await interrupt(spill: true);
      final r = await rec(copy: (from, to) async {
        await File(from).copy(to);
        if (to.endsWith('journal_anterior.bin')) {
          // "Escritor" fictício altera o original depois das duas cópias.
          File(crash).writeAsBytesSync([0], mode: FileMode.append);
        }
      }).run();
      expect(r, isA<RecoveryRefused>(), reason: '$r');
      expect((r as RecoveryRefused).motivo, contains('mudou durante a captura'));
      expect(writableOpenOfOriginal(), isFalse);
    });

    test('handler destrutivo no ensaio: original intacto e nunca aberto com escrita', () async {
      await interrupt(spill: true);
      final antes = files(crash);
      spy.destroyWhen = (path) => path.contains('${p.separator}ensaio${p.separator}');
      final r = await rec().run();
      expect(r, isA<RecoveryRefused>(), reason: '$r');
      expect((r as RecoveryRefused).motivo, contains('ensaio'));
      expect(writableOpenOfOriginal(), isFalse);
      expect(files(crash), antes);
      expect(File(p.join(r.evidenceDir!, 'banco_anterior.bin')).readAsBytesSync(), antes['']);
    });

    test('handler destrutivo no original: evidência íntegra, nada restaurado', () async {
      await interrupt(spill: true);
      final antes = files(crash);
      spy.destroyWhen = (path) => p.equals(path, crash);
      final r = await rec().run();
      expect(r, isA<RecoveryFailed>(), reason: '$r');
      final ev = (r as RecoveryFailed).evidenceDir!;
      expect(r.motivo, contains('deixou de existir'));
      expect(File(crash).existsSync(), isFalse, reason: 'nada é restaurado automaticamente');
      expect(File(p.join(ev, 'banco_anterior.bin')).readAsBytesSync(), antes['']);
      expect(File(p.join(ev, 'journal_anterior.bin')).readAsBytesSync(), antes['-journal']);
    });

    test('banco corrompido com journal ativo: o ensaio falha e o original fica intacto', () async {
      await interrupt(spill: true);
      // Corrompe páginas do banco interrompido (dado fictício).
      final bytes = File(crash).readAsBytesSync();
      for (var i = 4096 * 3; i < 4096 * 6 && i < bytes.length; i++) {
        bytes[i] = 0xAB;
      }
      File(crash).writeAsBytesSync(bytes);
      final antes = files(crash);
      final r = await rec().run();
      expect(r, isA<RecoveryRefused>(), reason: '$r');
      // ignore: avoid_print
      print('corrupção → ${(r as RecoveryRefused).motivo}');
      expect(r.motivo, contains('ensaio'));
      expect(writableOpenOfOriginal(), isFalse);
      expect(files(crash), antes);
    });

    test('auxiliar inesperado (super-journal) ao lado do banco: recusa sem tocar', () async {
      await interrupt(spill: true);
      File('$crash-mj0A1B2C').writeAsBytesSync([1, 2, 3]);
      final antes = files(crash);
      final r = await rec().run();
      expect(r, isA<RecoveryRefused>(), reason: '$r');
      expect((r as RecoveryRefused).motivo, contains('auxiliar inesperado'));
      expect(writableOpenOfOriginal(), isFalse);
      expect(files(crash), antes);
      expect(File('$crash-mj0A1B2C').existsSync(), isTrue);
    });

    test('conexão de uso aberta no processo: recusa', () async {
      await interrupt(spill: true);
      final outro = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      UserDatabaseExclusivity.registerConnection(crash, outro);
      final r = await rec().run();
      await outro.close();
      expect(r, isA<RecoveryRefused>(), reason: '$r');
      expect((r as RecoveryRefused).motivo, contains('conexão de uso'));
      expect(writableOpenOfOriginal(), isFalse);
    });

    test('outra recuperação em andamento: recusa', () async {
      await interrupt(spill: true);
      expect(UserDatabaseExclusivity.tryBeginRecovery(crash), isTrue);
      try {
        final r = await rec().run();
        expect(r, isA<RecoveryRefused>(), reason: '$r');
        expect(writableOpenOfOriginal(), isFalse);
      } finally {
        UserDatabaseExclusivity.endRecovery(crash);
      }
    });

    test('magic presente, mas o SQLite não precisa desfazer (banco vazio): recusa', () async {
      File(crash).writeAsBytesSync(const []);
      File('$crash-journal').writeAsBytesSync([...sqliteJournalMagic, ...List.filled(40, 0)]);
      final antes = files(crash);
      final r = await rec().run();
      expect(r, isA<RecoveryRefused>(), reason: '$r');
      expect(writableOpenOfOriginal(), isFalse);
      expect(files(crash), antes);
    });
  });

  group('preparação com interrupção', () {
    test('interrupção durante a escrita: recupera e só então migra', () async {
      await interrupt(spill: true);
      final confirmado = await raw(original);
      final p0 = prep();
      final r = await p0.run();
      expect(r, isA<V1Ready>(), reason: '$r');
      expect(p0.lastRecovery, isA<RecoveryDone>());
      expect(await classe(crash), UserDatabaseClass.v1Completo);
      final prefs = (confirmado['rows'] as Map)['preferencias'] as List;
      final db = await openTemporaryUserDb(crash);
      try {
        expect((await db.rawQuery('SELECT count(*) AS n FROM preferencias')).single['n'], prefs.length);
        expect(
          (await db.rawQuery("SELECT count(*) AS n FROM preferencias WHERE valor LIKE '% alterado'")).single['n'],
          0,
        );
      } finally {
        await db.close();
      }
      // Reabertura: nada pendente, v1 aberto.
      final again = prep();
      expect(await again.run(), isA<V1Ready>());
      expect(again.lastRecovery, isA<RecoveryNotNeeded>());
    });

    test('interrupção antes do commit: migra sem recuperação', () async {
      await interrupt(spill: false);
      final p0 = prep();
      expect(await p0.run(), isA<V1Ready>());
      expect(p0.lastRecovery, isA<RecoveryNotNeeded>());
    });

    test('journal não reconhecido: bloqueia sem tocar em nada', () async {
      File(original).copySync(crash);
      File('$crash-journal').writeAsBytesSync(List<int>.filled(64, 1));
      final before = files(crash);
      final r = await prep().run();
      expect((r as V1Blocked).block.codigo, 'journalNaoReconhecido');
      expect(files(crash), before);
    });
  });
}

/// Fábrica que registra aberturas graváveis e pode simular o tratamento
/// destrutivo de corrupção do Android (apaga banco e journal e falha).
class _SpyFactory implements DatabaseFactory {
  _SpyFactory(this.inner);
  final DatabaseFactory inner;
  final writable = <String>[];
  bool Function(String path)? destroyWhen;

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) async {
    final readOnly = options?.readOnly ?? false;
    if (!readOnly) {
      writable.add(path);
      if (destroyWhen?.call(path) ?? false) {
        for (final s in ['', '-journal']) {
          final f = File('$path$s');
          if (f.existsSync()) f.deleteSync();
        }
        throw StateError('simulação do tratamento destrutivo de corrupção');
      }
    }
    return inner.openDatabase(path, options: options);
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}
