import 'dart:io';

import 'package:expogo/data/user/sqlite_journal.dart';
import 'package:expogo/data/user/user_database_backup.dart';
import 'package:expogo/data/user/user_database_gate.dart';
import 'package:expogo/data/user/user_database_reader.dart';
import 'package:expogo/data/user/user_database_seal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B2.2b-5 — orquestração isolada do backup v0 (FFI): captura
/// consistente, staging exclusivo, materialização, selo e publicação por um
/// único `Directory.rename`. Só bancos fictícios em pastas temporárias.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String source;
  late String backupDir;
  late String container;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b22b5_');
    source = p.join(directory.path, 'origem', 'ficticio.db');
    await Directory(p.dirname(source)).create();
    await createLegacyFixture(source);
    backupDir = (await Directory(
      p.join(directory.path, 'backup'),
    ).create()).path;
    container = p.join(backupDir, UserDatabaseBackup.containerName);
  });
  tearDown(() async => directory.delete(recursive: true));

  UserDatabaseBackup backup({
    DatabaseFactory? factory,
    BackupHooks hooks = const BackupHooks(),
  }) => UserDatabaseBackup(
    factory: factory ?? databaseFactoryFfi,
    sourcePath: source,
    backupDir: backupDir,
    hooks: hooks,
  );

  String bakIn(String dir) => p.join(dir, UserDatabaseBackup.bakName);
  String sealIn(String dir) => p.join(dir, UserDatabaseBackup.sealName);
  Directory stagingParent() =>
      Directory(p.join(backupDir, UserDatabaseBackup.stagingParentName));
  List<String> stagings() => stagingParent().existsSync()
      ? (stagingParent().listSync().map((e) => e.path).toList()..sort())
      : const [];

  /// Tipo e bytes de tudo sob [root], sem seguir links.
  Map<String, Object?> tree(String root) => {
    for (final e in Directory(root).listSync(
      recursive: true,
      followLinks: false,
    ))
      p.relative(e.path, from: root): switch (e) {
        File() => e.readAsBytesSync(),
        Link() => 'link -> ${e.targetSync()}',
        _ => 'dir',
      },
  };

  Map<String, List<int>> sourceFiles() => {
    for (final suffix in ['', '-wal', '-journal', '-shm'])
      if (File('$source$suffix').existsSync())
        suffix: File('$source$suffix').readAsBytesSync(),
  };

  String why(StepResult<Object?> r) => switch (r) {
    StepRefused(:final motivo) ||
    StepRetryable(:final motivo) ||
    StepUncertain(:final motivo) => motivo,
    StepSucceeded() => '',
  };

  PublishedBackup expectPublished(StepResult<PublishedBackup> r) {
    expect(r, isA<StepSucceeded<PublishedBackup>>(), reason: why(r));
    return (r as StepSucceeded<PublishedBackup>).value;
  }

  /// O par publicado é exatamente bak + selo, íntegro e fiel à origem.
  Future<void> expectIntactPair(UserDatabaseSeal seal) async {
    expect(
      Directory(container).listSync().map((e) => p.basename(e.path)).toSet(),
      {UserDatabaseBackup.bakName, UserDatabaseBackup.sealName},
    );
    expect(decodeSeal(File(sealIn(container)).readAsBytesSync()), seal);
    expect(
      await verifySeal(seal, bakIn(container)),
      isA<StepSucceeded<void>>(),
    );
    final reader = UserDatabaseReader(factory: databaseFactoryFfi);
    final copy = await reader.read(bakIn(container));
    final original = await reader.read(source);
    expect(
      (copy as StepSucceeded<UserDatabaseReadCapture>).value.snapshot
          .compareWith(
            (original as StepSucceeded<UserDatabaseReadCapture>)
                .value
                .snapshot,
          )
          .equivalente,
      isTrue,
    );
  }

  // ======================================================================
  group('publicação completa', () {
    test('captura → materialização → selo → rename → par íntegro', () async {
      final before = sourceFiles();
      final f = _Factory();
      final published = expectPublished(await backup(factory: f).run());

      expect(published.reused, isFalse);
      expect(published.containerPath, container);
      expect(published.bakPath, bakIn(container));
      expect(published.sealPath, sealIn(container));
      await expectIntactPair(published.seal);

      // Origem: só aberturas somente leitura, bytes intactos.
      expect(sourceFiles(), before);
      final sourceOpens = f.opens.where((o) => p.equals(o.$1, source));
      expect(sourceOpens, isNotEmpty);
      expect(sourceOpens.every((o) => o.$2!.readOnly), isTrue);

      // O staging ficou (sem o pub, que virou o destino); nada foi apagado.
      final staging = published.stagingPath!;
      expect(p.dirname(staging), stagingParent().path);
      expect(Directory(p.join(staging, 'pub')).existsSync(), isFalse);
      expect(Directory(p.join(staging, 'verif')).existsSync(), isTrue);
    });

    test('pelo gate: aceito, e reentrância recusada sem arquivos', () async {
      final gate = UserDatabaseGate(identity: const ProcessIdentity('teste'));
      final b = backup();
      final first = gate.prepare(b.step);
      final second = await gate.prepare(b.step);
      expect(second, isA<PreparationRefused<PublishedBackup>>());
      expect(
        (second as PreparationRefused).reason,
        RefusalReason.ocupado,
      );
      final outcome = await first;
      expect(outcome, isA<PreparationAccepted<PublishedBackup>>());
      expect(stagings(), hasLength(1));
      gate.releaseDelivery(closeConfirmed: true);
      expect(gate.state, PreparationState.livre);
    });
  });

  // ======================================================================
  group('reaproveitamento', () {
    late PublishedBackup first;
    setUp(() async => first = expectPublished(await backup().run()));

    test('par íntegro com o mesmo S0 → reaproveitado sem escrita', () async {
      final before = tree(backupDir);
      final again = expectPublished(await backup().run());
      expect(again.reused, isTrue);
      expect(again.seal, first.seal);
      expect(again.stagingPath, isNull);
      expect(tree(backupDir), before, reason: 'nenhum staging novo');
    });

    Future<void> expectRefusedUntouched([Pattern? because]) async {
      final before = tree(backupDir);
      final r = await backup().run();
      expect(r, isA<StepRefused<PublishedBackup>>());
      if (because != null) expect(why(r), contains(because));
      expect(tree(backupDir), before, reason: 'nada escrito nem apagado');
    }

    test('par incompleto (sem selo) → Refused, intacto', () async {
      File(sealIn(container)).deleteSync();
      await expectRefusedUntouched('não reaproveitável');
    });

    test('arquivo extra no par → Refused, intacto', () async {
      File(p.join(container, 'extra.txt')).writeAsStringSync('preservar');
      await expectRefusedUntouched('não reaproveitável');
    });

    test('bak adulterado → Refused, intacto', () async {
      final bytes = File(bakIn(container)).readAsBytesSync();
      bytes[bytes.length - 1] ^= 0x01;
      File(bakIn(container)).writeAsBytesSync(bytes);
      await expectRefusedUntouched('adulterado');
    });

    test('selo malformado → Refused, intacto', () async {
      File(sealIn(container)).writeAsStringSync('{}');
      await expectRefusedUntouched('selo publicado inválido');
    });

    test('S0 atual diferente → Refused, par antigo intacto', () async {
      final db = await openTemporaryUserDb(source);
      await db.insert('preferencias', {'chave': 'nova', 'valor': '1'});
      await db.close();
      await expectRefusedUntouched('outro S0');
    });

    test('diretório de destino vazio → Refused, intacto', () async {
      Directory(container).deleteSync(recursive: true);
      Directory(container).createSync();
      await expectRefusedUntouched();
    });
  });

  // ======================================================================
  group('pré-verificação (nada é criado)', () {
    Future<void> expectRefusedClean([Pattern? because]) async {
      final r = await backup().run();
      expect(r, isA<StepRefused<PublishedBackup>>(), reason: why(r));
      if (because != null) expect(why(r), contains(because));
      expect(stagings(), isEmpty);
      expect(FileSystemEntity.typeSync(container), isNot(
        FileSystemEntityType.directory,
      ));
    }

    test('origem com -journal pendente', () async {
      File('$source-journal').writeAsBytesSync([1, 2, 3]);
      await expectRefusedClean('-journal');
    });

    test('-journal com magic zerado e resto do cabeçalho preenchido → aceito', () async {
      final bytes = List<int>.filled(512, 0)..[27] = 1..[12] = 7;
      File('$source-journal').writeAsBytesSync(bytes);
      final before = sourceFiles();
      expectPublished(await backup().run());
      expect(sourceFiles(), before);
    });

    test('-journal curto e zerado (truncado) → aceito como residual', () async {
      File('$source-journal').writeAsBytesSync(List.filled(5, 0));
      final before = sourceFiles();
      expectPublished(await backup().run());
      expect(sourceFiles(), before);
    });

    test('-journal que é diretório → Refused', () async {
      Directory('$source-journal').createSync();
      await expectRefusedClean('-journal');
      expect(Directory('$source-journal').existsSync(), isTrue);
    });

    test('-journal com o magic do SQLite (potencialmente ativo) → Refused, intacto', () async {
      final bytes = List<int>.filled(512, 0)..setRange(0, 8, sqliteJournalMagic);
      File('$source-journal').writeAsBytesSync(bytes);
      final before = sourceFiles();
      await expectRefusedClean('ativo');
      expect(sourceFiles(), before);
    });

    test('-journal com início desconhecido → Refused como inválido', () async {
      File('$source-journal').writeAsBytesSync(List<int>.filled(64, 1));
      final before = sourceFiles();
      await expectRefusedClean('invalido');
      expect(sourceFiles(), before);
    });

    test('journal de transação aberta sem escrita no banco (magic zerado) → aceito', () async {
      // Transação fictícia aberta em modo PERSIST, sem transbordo de cache:
      // o SQLite ainda não gravou o magic nem escreveu no banco.
      final db = await openTemporaryUserDb(source);
      await db.rawQuery('PRAGMA journal_mode=PERSIST');
      await db.execute('BEGIN IMMEDIATE');
      await db.execute("UPDATE preferencias SET valor = 'x'");
      final open = File('$source-journal').readAsBytesSync();
      await db.execute('ROLLBACK');
      await db.close();
      expect(open.take(8).every((b) => b == 0), isTrue);
      expect(open.take(UserDatabaseBackup.journalHeaderBytes).any((b) => b != 0), isTrue);
      File('$source-journal').writeAsBytesSync(open);
      final before = sourceFiles();
      expectPublished(await backup().run());
      expect(sourceFiles(), before);
    });

    test('origem com -wal ou -shm', () async {
      File('$source-wal').writeAsBytesSync([]);
      await expectRefusedClean('-wal');
    });

    test('origem ausente', () async {
      File(source).deleteSync();
      await expectRefusedClean('origem ausente');
    });

    test('diretório de backup ausente', () async {
      Directory(backupDir).deleteSync();
      final r = await backup().run();
      expect(r, isA<StepRefused<PublishedBackup>>());
      expect(Directory(backupDir).existsSync(), isFalse);
    });

    test('destino ocupado por arquivo → Refused, arquivo intacto', () async {
      File(container).writeAsStringSync('externo');
      await expectRefusedClean('não é diretório');
      expect(File(container).readAsStringSync(), 'externo');
    });

    for (final (name, shape) in [
      ('v0Parcial', LegacyShape.partial),
      ('desconhecido', LegacyShape.unknown),
    ]) {
      test('classe $name → Refused, sem staging', () async {
        File(source).deleteSync();
        await createLegacyFixture(source, shape: shape);
        await expectRefusedClean('classe');
      });
    }

    test('classe vazia → Refused, sem staging', () async {
      File(source).deleteSync();
      await (await openTemporaryUserDb(source)).close();
      await expectRefusedClean('classe vazia');
    });
  });

  // ======================================================================
  group('corrida na publicação (nada externo é perdido)', () {
    Future<StepResult<PublishedBackup>> racing(
      Future<void> Function() intruder,
    ) => backup(
      hooks: BackupHooks(beforePublish: (_) => intruder()),
    ).run();

    /// O staging continua com o par completo (não publicado).
    void expectStagingPreserved() {
      final pub = Directory(p.join(stagings().single, 'pub'));
      expect(
        pub.listSync().map((e) => p.basename(e.path)).toSet(),
        {UserDatabaseBackup.bakName, UserDatabaseBackup.sealName},
      );
    }

    test('arquivo surge no destino → Uncertain, arquivo intacto', () async {
      final r = await racing(
        () async => File(container).writeAsStringSync('conteúdo externo'),
      );
      expect(r, isA<StepUncertain<PublishedBackup>>(), reason: why(r));
      expect(File(container).readAsStringSync(), 'conteúdo externo');
      expectStagingPreserved();
    });

    test('diretório não vazio surge → Uncertain, conteúdo intacto', () async {
      final r = await racing(() async {
        Directory(container).createSync();
        File(p.join(container, 'externo.txt')).writeAsStringSync('dado');
      });
      expect(r, isA<StepUncertain<PublishedBackup>>(), reason: why(r));
      expect(tree(container), {'externo.txt': 'dado'.codeUnits});
      expectStagingPreserved();
    });

    test('link surge no destino → Uncertain, link e alvo intactos', () async {
      final target = Directory(p.join(directory.path, 'alvo'))..createSync();
      File(p.join(target.path, 'a.txt')).writeAsStringSync('alvo');
      // No Windows, criar link exige privilégio (errno 1314): sem ele o
      // cenário não é exercitável e o teste é pulado explicitamente, em vez
      // de passar sem que o link tenha existido.
      try {
        final probe = Link(p.join(directory.path, 'sonda_link'))
          ..createSync(target.path);
        probe.deleteSync();
      } on FileSystemException catch (e) {
        markTestSkipped('sem permissão para criar link: ${e.osError}');
        return;
      }
      var created = false;
      final r = await racing(() async {
        Link(container).createSync(target.path);
        created = true;
      });
      expect(created, isTrue, reason: 'o link precisa existir na corrida');
      expect(r, isA<StepUncertain<PublishedBackup>>(), reason: why(r));
      expect(
        FileSystemEntity.typeSync(container, followLinks: false),
        FileSystemEntityType.link,
      );
      expect(tree(target.path), {'a.txt': 'alvo'.codeUnits});
      expectStagingPreserved();
    });

    test('diretório vazio surge → sem perda de dado (comportamento da '
        'plataforma registrado)', () async {
      final r = await racing(() async => Directory(container).createSync());
      switch (r) {
        case StepSucceeded(:final value):
          // POSIX: o diretório vazio foi substituído; nada se perdeu.
          await expectIntactPair(value.seal);
        case StepUncertain():
          // Windows (ou recusa): o diretório vazio continua lá, intacto.
          expect(Directory(container).listSync(), isEmpty);
          expectStagingPreserved();
        default:
          fail('resultado inesperado: $r');
      }
      // ignore: avoid_print
      print('diretório vazio no destino em ${Platform.operatingSystem}: '
          '${r.runtimeType}');
    });

    test('duas orquestrações concorrentes: um único par coerente', () async {
      final results = await Future.wait([
        backup().run(),
        backup().run(),
        backup().run(),
      ]);
      final published = results
          .whereType<StepSucceeded<PublishedBackup>>()
          .map((r) => r.value)
          .toList();
      final fresh = published.where((v) => !v.reused).toList();
      expect(fresh, hasLength(1), reason: results.map(why).join(' | '));
      for (final r in results) {
        expect(
          r,
          anyOf(
            isA<StepSucceeded<PublishedBackup>>(),
            isA<StepRefused<PublishedBackup>>(),
            isA<StepUncertain<PublishedBackup>>(),
          ),
        );
      }
      await expectIntactPair(fresh.single.seal);
      expect(
        File(fresh.single.sealPath).readAsBytesSync(),
        encodeSeal(fresh.single.seal),
      );
    });
  });

  // ======================================================================
  group('falhas antes e durante a publicação', () {
    test('gravação do selo falha → Retryable, nada publicado', () async {
      final r = await backup(
        hooks: BackupHooks(
          writeSeal: (file, _) =>
              throw FileSystemException('gravação simulada', file.path),
        ),
      ).run();
      expect(r, isA<StepRetryable<PublishedBackup>>());
      expect(FileSystemEntity.typeSync(container),
          FileSystemEntityType.notFound);
      expect(stagings(), hasLength(1), reason: 'staging preservado');
    });

    test('materialização falha (abertura do destino) → Retryable', () async {
      final r = await backup(
        factory: _Factory(
          openFails: (path) => p.basename(path) == UserDatabaseBackup.bakName,
        ),
      ).run();
      expect(r, isA<StepRetryable<PublishedBackup>>(), reason: why(r));
      expect(FileSystemEntity.typeSync(container),
          FileSystemEntityType.notFound);
    });

    test('fechamento incerto da origem → Uncertain, sem staging', () async {
      final r = await backup(
        factory: _Factory(closeFails: (path) => p.equals(path, source)),
      ).run();
      expect(r, isA<StepUncertain<PublishedBackup>>());
      expect(stagings(), isEmpty);
    });

    test('rename falha → Uncertain, staging com o par preservado; gate '
        'incerto', () async {
      final gate = UserDatabaseGate(identity: const ProcessIdentity('teste'));
      final outcome = await gate.prepare(
        backup(
          hooks: BackupHooks(
            renameDirectory: (dir, _) =>
                throw FileSystemException('rename simulado', dir.path),
          ),
        ).step,
      );
      final refused = outcome as PreparationRefused<PublishedBackup>;
      expect(refused.reason, RefusalReason.incerto);
      expect(gate.state, PreparationState.incerto);
      expect(refused.attempts, 1, reason: 'sem repetição automática');
      expect(FileSystemEntity.typeSync(container),
          FileSystemEntityType.notFound);
      final pub = Directory(p.join(stagings().single, 'pub'));
      expect(pub.listSync(), hasLength(2));
    });

    test('par adulterado logo após o rename → Uncertain, nada apagado',
        () async {
      final r = await backup(
        hooks: BackupHooks(
          afterPublish: (dir) async {
            final bak = File(bakIn(dir));
            final bytes = bak.readAsBytesSync();
            bytes[100] ^= 0x01;
            bak.writeAsBytesSync(bytes);
          },
        ),
      ).run();
      expect(r, isA<StepUncertain<PublishedBackup>>());
      expect(Directory(container).listSync(), hasLength(2));
    });

    test('reinício: staging abandonado é ignorado e preservado', () async {
      final failed = await backup(
        hooks: BackupHooks(
          writeSeal: (file, _) =>
              throw FileSystemException('queda simulada', file.path),
        ),
      ).run();
      expect(failed, isA<StepRetryable<PublishedBackup>>());
      final abandoned = stagings().single;
      final abandonedTree = tree(abandoned);

      final published = expectPublished(await backup().run());
      expect(published.reused, isFalse);
      expect(published.stagingPath, isNot(abandoned));
      expect(tree(abandoned), abandonedTree);
      await expectIntactPair(published.seal);
    });

    test('gate: Retryable e depois sucesso, cada tentativa no seu staging',
        () async {
      var calls = 0;
      final gate = UserDatabaseGate(identity: const ProcessIdentity('teste'));
      final outcome = await gate.prepare(
        backup(
          hooks: BackupHooks(
            writeSeal: (file, bytes) async {
              if (calls++ == 0) {
                throw FileSystemException('falha transitória', file.path);
              }
              await file.writeAsBytes(bytes, flush: true);
            },
          ),
        ).step,
      );
      expect(outcome, isA<PreparationAccepted<PublishedBackup>>());
      expect((outcome as PreparationAccepted).attempts, 2);
      expect(stagings(), hasLength(2));
    });
  });

  // ======================================================================
  group('journal PERSIST (padrão do Android)', () {
    Future<void> persistWrite() async {
      final db = await openTemporaryUserDb(source);
      final mode = await db.rawQuery('PRAGMA journal_mode=PERSIST');
      expect(mode.single.values.single, 'persist');
      await db.insert('preferencias', {'chave': 'persist', 'valor': '1'});
      await db.close();
      final journal = File('$source-journal');
      expect(journal.existsSync(), isTrue);
      expect(journal.lengthSync(), greaterThan(UserDatabaseBackup.journalHeaderBytes));
      expect(
        journal.readAsBytesSync().take(UserDatabaseBackup.journalHeaderBytes).every((b) => b == 0),
        isTrue,
        reason: 'o SQLite zera o cabeçalho no commit em modo PERSIST',
      );
    }

    test('journal persistido de transação concluída → backup publicado', () async {
      await persistWrite();
      final before = sourceFiles();
      final published = expectPublished(await backup().run());
      expect(await verifySeal(published.seal, published.bakPath),
          isA<StepSucceeded<void>>());
      // A origem (banco e journal) não muda; nada é apagado.
      expect(sourceFiles(), before);
      // Reaproveitamento com o mesmo journal persistido.
      expect(expectPublished(await backup().run()).reused, isTrue);
      expect(sourceFiles(), before);
    });

    test('journal vazio (TRUNCATE) → backup publicado', () async {
      File('$source-journal').writeAsBytesSync(const []);
      final before = sourceFiles();
      expectPublished(await backup().run());
      expect(sourceFiles(), before);
    });

    test('journalProblem nunca altera o arquivo', () async {
      await persistWrite();
      final before = sourceFiles();
      expect(await UserDatabaseBackup.journalProblem(source), isNull);
      expect(sourceFiles(), before);
    });
  });
}

/// Factory FFI que registra as aberturas; falhas de abertura e de
/// fechamento injetáveis por caminho.
class _Factory implements DatabaseFactory {
  _Factory({this.openFails, this.closeFails});

  final bool Function(String path)? openFails;
  final bool Function(String path)? closeFails;
  final List<(String, OpenDatabaseOptions?)> opens = [];

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    opens.add((path, options));
    if (openFails?.call(path) ?? false) {
      throw StateError('abertura simulada falhou');
    }
    final db = await databaseFactoryFfi.openDatabase(path, options: options);
    if (closeFails?.call(path) ?? false) return _CloseFails(db);
    return db;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('DatabaseFactory.${invocation.memberName}');
}

class _CloseFails implements Database {
  _CloseFails(this.inner);
  final Database inner;

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) =>
      inner.execute(sql, arguments);

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) => inner.rawQuery(sql, arguments);

  @override
  Future<void> close() async {
    await inner.close();
    throw StateError('close simulado falhou');
  }

  @override
  bool get isOpen => inner.isOpen;

  @override
  String get path => inner.path;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Database.${invocation.memberName}');

}
