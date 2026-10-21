import 'dart:io';

import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/data/user/sqlite_catalog_capture.dart';
import 'package:expogo/data/user/sqlite_text_bytes_capture.dart';
import 'package:expogo/data/user/sqlite_value_codec.dart';
import 'package:expogo/data/user/user_database_gate.dart';
import 'package:expogo/data/user/user_database_materializer.dart';
import 'package:expogo/data/user/user_database_reader.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:expogo/data/user/user_database_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B2.2b-3 — materializador de backup lógico v0. Só bancos fictícios
/// em pastas temporárias (FFI); falhas simuladas por fakes.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String source;
  late String target;
  late Directory verification;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b22b3_');
    source = p.join(directory.path, 'origem', 'ficticio.db');
    await Directory(p.dirname(source)).create();
    final out = await Directory(p.join(directory.path, 'destino')).create();
    target = p.join(out.path, 'candidato_v0.db');
    verification = await Directory(p.join(directory.path, 'verif')).create();
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<void> run(List<String> statements, {int? version}) async {
    final db = await openTemporaryUserDb(source);
    try {
      for (final s in statements) {
        await db.execute(s);
      }
      if (version != null) await db.setVersion(version);
    } finally {
      await db.close();
    }
  }

  List<String> v0Schema() => [for (final t in legacySchema.values) t];

  /// Captura a origem pelos módulos aprovados, só com aberturas somente
  /// leitura (B2.2a + B2.2b-1 + captura de bytes de TEXT).
  Future<MaterializationSource> captureSource([String? path]) async {
    path ??= source;
    final read = await UserDatabaseReader(factory: databaseFactoryFfi).read(
      path,
    );
    final capture = (read as StepSucceeded<UserDatabaseReadCapture>).value;
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: UserDatabaseReader.openOptions,
    );
    try {
      return MaterializationSource(
        capture: capture,
        catalog: await const SqliteCatalogCapture().capture(db),
        textBytes: await const SqliteTextBytesCapture().capture(
          db,
          tables: capture.snapshot.app.rows.keys,
        ),
      );
    } finally {
      await db.close();
    }
  }

  /// Arquivos (principal e auxiliares) com seus bytes.
  Map<String, List<int>> files(String path) => {
    for (final suffix in ['', '-wal', '-journal', '-shm'])
      if (File('$path$suffix').existsSync())
        suffix: File('$path$suffix').readAsBytesSync(),
  };

  /// Dump bruto: SQL do catálogo, `rowid`, valores e `typeof` de cada
  /// célula, `sqlite_sequence` com rowid e `user_version`.
  Future<Map<String, Object?>> dump(String path) async {
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: UserDatabaseReader.openOptions,
    );
    try {
      final master = await db.rawQuery(
        "SELECT type, name, tbl_name, sql FROM sqlite_master "
        "WHERE name <> 'android_metadata' ORDER BY type, name",
      );
      final rows = <String, Object?>{};
      for (final t in master.where((r) => r['type'] == 'table')) {
        final name = t['name'] as String;
        final columns = [
          for (final c in await db.rawQuery('PRAGMA table_info("$name")'))
            c['name'] as String,
        ];
        final select = [
          '_rowid_ AS r',
          for (final c in columns) '"$c", typeof("$c") AS "t_$c", '
              'hex(CAST("$c" AS BLOB)) AS "h_$c"',
        ].join(', ');
        rows[name] = await db.rawQuery(
          'SELECT $select FROM "$name" ORDER BY _rowid_',
        );
      }
      return {
        'version': (await db.rawQuery('PRAGMA user_version')).single,
        'encoding': (await db.rawQuery('PRAGMA encoding')).single,
        'master': master,
        'rows': rows,
      };
    } finally {
      await db.close();
    }
  }

  Future<StepResult<MaterializedCandidate>> materialize(
    MaterializationSource src, {
    DatabaseFactory? factory,
    String? to,
    Iterable<String> forbidden = const [],
  }) => UserDatabaseMaterializer(
    factory: factory ?? databaseFactoryFfi,
  ).materialize(
    src,
    targetPath: to ?? target,
    verificationParent: verification.path,
    forbiddenPaths: forbidden,
  );

  Future<MaterializedCandidate> expectSuccess(
    MaterializationSource src, {
    DatabaseFactory? factory,
  }) async {
    final before = files(source);
    final result = await materialize(src, factory: factory);
    expect(
      result,
      isA<StepSucceeded<MaterializedCandidate>>(),
      reason: switch (result) {
        StepRefused(:final motivo) ||
        StepRetryable(:final motivo) ||
        StepUncertain(:final motivo) => motivo,
        _ => '',
      },
    );
    expect(files(source), before, reason: 'a origem nunca é escrita');
    return (result as StepSucceeded<MaterializedCandidate>).value;
  }

  // ======================================================================
  group('ida e volta', () {
    test('fixture v0 completa: destino fiel, verificado e autossuficiente',
        () async {
      await createLegacyFixture(source);
      final src = await captureSource();

      final candidate = await expectSuccess(src);

      expect(candidate.path, target);
      expect(await dump(target), await dump(source));
      expect(
        candidate.s0AppCanonical,
        encodeS0AppCanonical(src.capture.snapshot.app),
      );
      // Sem dependência de WAL/journal: só o arquivo principal ao lado.
      expect(files(target).keys, ['']);
      // A cópia de verificação vive num diretório exclusivo, sozinha.
      final copyDir = Directory(p.dirname(candidate.verificationCopyPath));
      expect(p.dirname(copyDir.path), verification.path);
      expect(
        copyDir.listSync().map((e) => p.basename(e.path)),
        ['candidato.db'],
      );
      // Uma releitura independente do destino reproduz o S0 da origem.
      final again = await captureSource(target);
      expect(
        again.capture.snapshot.compareWith(src.capture.snapshot).equivalente,
        isTrue,
      );
      expect(again.textBytes.sameAs(src.textBytes), isTrue);
    });

    test('SQL literal do MinhaFeiraStore é preservado byte a byte', () async {
      final store = MinhaFeiraStore(
        openDatabase: () => openTemporaryUserDb(source),
      );
      await store.load();
      await store.addExpense(valueCents: 990, description: 'Água');
      await store.addExpense(valueCents: 15, description: 'Café');
      await store.removeExpense(2);
      await store.setVoiceGuidance(true);
      await store.close();
      final src = await captureSource();
      expect(src.capture.classe, UserDatabaseClass.v0Completo);

      await expectSuccess(src);

      Future<List<Map<String, Object?>>> master(String path) async {
        final db = await databaseFactoryFfi.openDatabase(
          path,
          options: UserDatabaseReader.openOptions,
        );
        try {
          return await db.rawQuery(
            "SELECT type, name, tbl_name, sql FROM sqlite_master "
            'ORDER BY type, name',
          );
        } finally {
          await db.close();
        }
      }

      final original = await master(source);
      expect(await master(target), original);
      // O SQL guardado é o do store (multilinha, com a indentação dele).
      expect(
        original.firstWhere((r) => r['name'] == 'gastos')['sql'],
        contains('\n        valor_centavos INTEGER NOT NULL CHECK'),
      );
    });
  });

  // ======================================================================
  group('rowid e sqlite_sequence', () {
    test('sqlite_sequence: rowid, nome e seq históricos, sem deduplicar',
        () async {
      await run([
        ...v0Schema(),
        "INSERT INTO gastos (id, descricao, valor_centavos, criado_em) "
            "VALUES (5, 'x', 1, 1)",
        'DELETE FROM sqlite_sequence',
        "INSERT INTO sqlite_sequence (rowid, name, seq) "
            "VALUES (42, 'gastos', 90)",
        "INSERT INTO sqlite_sequence (rowid, name, seq) "
            "VALUES (-3, 'gastos', 7)",
      ]);
      final src = await captureSource();
      expect(src.capture.classe, UserDatabaseClass.v0Completo);

      await expectSuccess(src);

      final db = await openTemporaryUserDb(
        target,
        options: UserDatabaseReader.openOptions,
      );
      try {
        expect(
          await db.rawQuery(
            'SELECT rowid, name, seq, typeof(seq) AS t FROM sqlite_sequence '
            'ORDER BY rowid',
          ),
          [
            {'rowid': -3, 'name': 'gastos', 'seq': 7, 't': 'integer'},
            {'rowid': 42, 'name': 'gastos', 'seq': 90, 't': 'integer'},
          ],
        );
      } finally {
        await db.close();
      }
      expect(await dump(target), await dump(source));
    });

    test('rowids negativos, esparsos e extremos; gastos usa só id', () async {
      await run([
        ...v0Schema(),
        "INSERT INTO favoritos (rowid, tipo, id, nome, criado_em) VALUES "
            "(-9223372036854775808, 'poi', 'A', 'a', 1), "
            "(-5, 'poi', 'B', 'b', 2), (1000, 'poi', 'C', 'c', 3), "
            "(9223372036854775807, 'poi', 'D', 'd', 4)",
        "INSERT INTO visitas (rowid, id_expositor, nome, ordem) VALUES "
            "(-1, 'E1', 'e', 1), (77, 'E2', 'f', 2)",
        "INSERT INTO preferencias (rowid, chave, valor) VALUES "
            "(-2, 'k', 'v')",
        "INSERT INTO gastos (id, descricao, valor_centavos, criado_em) VALUES "
            "(-9, 'neg', 1, 1), (3, 'pos', 2, 2), "
            "(9223372036854775807, 'max', 3, 3)",
      ]);
      final src = await captureSource();

      final recording = _HookFactory();
      await expectSuccess(src, factory: recording);

      expect(await dump(target), await dump(source));
      final gastosInserts = recording.executed.where(
        (s) => s.startsWith('INSERT INTO "gastos"'),
      );
      expect(gastosInserts, hasLength(3));
      for (final s in gastosInserts) {
        expect(s, isNot(contains('rowid')), reason: s);
        expect(s, contains('"id"'));
      }
      final favoritosInserts = recording.executed.where(
        (s) => s.startsWith('INSERT INTO "favoritos"'),
      );
      expect(favoritosInserts, everyElement(contains('(rowid, ')));
    });
  });

  // ======================================================================
  group('tipos e afinidade', () {
    test('INTEGER 64 bits, REAL, TEXT, BLOB, NULL e typeof preservados',
        () async {
      await run([
        ...v0Schema(),
        // criado_em INTEGER recebendo cada classe de armazenamento.
        "INSERT INTO favoritos (tipo, id, nome, categoria, criado_em) VALUES "
            "('t', 'int_min', 'n', NULL, -9223372036854775808), "
            "('t', 'int_max', 'n', 'c', 9223372036854775807), "
            "('t', 'real', 'n', 'c', 3.5), "
            "('t', 'real_grande', 'n', 'c', 1e300), "
            "('t', 'real_neg', 'n', 'c', -0.000001), "
            "('t', 'texto', 'n', 'c', 'abc'), "
            "('t', 'blob', x'00ff10', 'c', x''), "
            "('t', 'vazio', '', '', 0)",
        // Afinidade: '12' e 2.0 viram INTEGER na coluna INTEGER; 12 vira
        // TEXT na coluna TEXT.
        "INSERT INTO visitas (id_expositor, nome, ordem, visitado) VALUES "
            "('V1', 12, '12', 2.0), (NULL, 'sem pk', 1, 0), "
            "(NULL, 'sem pk 2', 2, 0)",
        // sqlite_sequence não tem afinidade: REAL e TEXT continuam assim.
        'DELETE FROM sqlite_sequence',
        "INSERT INTO sqlite_sequence (name, seq) VALUES ('gastos', 1.5), "
            "('gastos', '90'), ('gastos', NULL), ('gastos', x'01')",
      ]);
      final src = await captureSource();

      await expectSuccess(src);

      final original = await dump(source);
      expect(await dump(target), original);
      final visitas = (original['rows']! as Map)['visitas'] as List;
      expect((visitas.first as Map)['t_ordem'], 'integer');
      expect((visitas.first as Map)['t_visitado'], 'integer');
      expect((visitas.first as Map)['t_nome'], 'text');
    });
  });

  // ======================================================================
  group('recusa antes de qualquer escrita', () {
    Future<void> expectRefusedWithoutTarget(
      MaterializationSource src, {
      Pattern? because,
    }) async {
      final result = await materialize(src);
      expect(result, isA<StepRefused<MaterializedCandidate>>());
      if (because != null) {
        expect((result as StepRefused).motivo, contains(because));
      }
      expect(files(target), isEmpty, reason: 'nada pode ser escrito');
      expect(verification.listSync(), isEmpty);
    }

    test('classe diferente de v0Completo (vazia)', () async {
      await run([]);
      final src = await captureSource();
      expect(src.capture.classe, UserDatabaseClass.vazia);
      await expectRefusedWithoutTarget(src, because: 'v0Completo');
    });

    test('UTF-16 malformado no S0', () async {
      await createLegacyFixture(source);
      final src = _withCell(
        await captureSource(),
        'preferencias',
        'valor',
        const SnapshotValue('text', 'quebrado \uD800'),
      );
      await expectRefusedWithoutTarget(src, because: 'S0 inválido');
    });

    test('TEXT originalmente incompatível (UTF-8 inválido gravado)', () async {
      await run([
        ...v0Schema(),
        "INSERT INTO preferencias VALUES ('k', CAST(x'61FF62' AS TEXT))",
      ]);
      // No FFI o próprio leitor B2.2a já recusa (decodificação estrita).
      final read = await UserDatabaseReader(
        factory: databaseFactoryFfi,
      ).read(source);
      expect(read, isA<StepRefused<UserDatabaseReadCapture>>());

      // Um decodificador tolerante (como o getString do Android) entregaria
      // U+FFFD no S0; os bytes originais continuam 61 FF 62.
      final ro = await databaseFactoryFfi.openDatabase(
        source,
        options: UserDatabaseReader.openOptions,
      );
      final catalog = await const SqliteCatalogCapture().capture(ro);
      final bytes = await const SqliteTextBytesCapture().capture(
        ro,
        tables: [...legacySchema.keys, 'sqlite_sequence'],
      );
      await ro.close();
      expect(bytes.cells['preferencias']!.values.single['valor'], '61FF62');

      final tolerant = p.join(directory.path, 'origem', 'tolerante.db');
      final db = await openTemporaryUserDb(tolerant);
      for (final s in v0Schema()) {
        await db.execute(s);
      }
      await db.insert('preferencias', {'chave': 'k', 'valor': 'a�b'});
      await db.close();
      final lenient = await captureSource(tolerant);

      await expectRefusedWithoutTarget(
        MaterializationSource(
          capture: lenient.capture,
          catalog: catalog,
          textBytes: bytes,
        ),
        because: 'bytes originais',
      );
    });

    test('banco em UTF-16 é recusado pela codificação', () async {
      await run(["PRAGMA encoding = 'UTF-16le'", ...v0Schema()]);
      final src = await captureSource();
      expect(src.textBytes.encoding, 'UTF-16le');
      await expectRefusedWithoutTarget(src, because: 'codificação');
    });

    test('bytes de TEXT faltantes ou extras', () async {
      await createLegacyFixture(source);
      final src = await captureSource();
      final cells = {
        for (final t in src.textBytes.cells.entries)
          t.key: {
            for (final r in t.value.entries) r.key: {...r.value},
          },
      };
      final missing = {
        ...cells,
        'preferencias': {
          for (final r in cells['preferencias']!.entries)
            r.key: {...r.value}..remove('valor'),
        },
      };
      await expectRefusedWithoutTarget(
        MaterializationSource(
          capture: src.capture,
          catalog: src.catalog,
          textBytes: TextBytesCapture.fromCells('UTF-8', missing),
        ),
        because: 'bytes originais',
      );
      final extra = {
        ...cells,
        'gastos': {
          for (final r in cells['gastos']!.entries)
            r.key: {...r.value, 'valor_centavos': '31'},
        },
      };
      await expectRefusedWithoutTarget(
        MaterializationSource(
          capture: src.capture,
          catalog: src.catalog,
          textBytes: TextBytesCapture.fromCells('UTF-8', extra),
        ),
        because: 'bytes originais',
      );
    });

    for (final (name, extra) in [
      ('índice explícito', 'CREATE INDEX ix_nome ON favoritos (nome)'),
      ('trigger', 'CREATE TRIGGER tg AFTER INSERT ON gastos BEGIN SELECT 1; END'),
      ('view', 'CREATE VIEW vw AS SELECT * FROM gastos'),
      ('tabela extra', 'CREATE TABLE dado_desconhecido (x TEXT)'),
    ]) {
      test('catálogo com objeto extra: $name', () async {
        await createLegacyFixture(source);
        final clean = await captureSource();
        // Catálogo capturado de outra cópia com o objeto a mais (capturas
        // independentes): o materializador não pode confiar no S0 sozinho.
        final other = p.join(directory.path, 'origem', 'outro.db');
        await File(source).copy(other);
        final db = await openTemporaryUserDb(other);
        await db.execute(extra);
        await db.close();
        final ro = await databaseFactoryFfi.openDatabase(
          other,
          options: UserDatabaseReader.openOptions,
        );
        final catalog = await const SqliteCatalogCapture().capture(ro);
        await ro.close();

        await expectRefusedWithoutTarget(
          MaterializationSource(
            capture: clean.capture,
            catalog: catalog,
            textBytes: clean.textBytes,
          ),
          because: 'não admitido',
        );
      });
    }

    test('catálogo sem uma tabela v0', () async {
      await createLegacyFixture(source);
      final clean = await captureSource();
      final other = p.join(directory.path, 'origem', 'outro.db');
      final db = await openTemporaryUserDb(other);
      // Mesmo esquema aceito, outro SQL literal (sem o CHECK não seria v0;
      // aqui só muda a forma, que o S0 normalizado iguala) e sem gastos.
      for (final t in ['favoritos', 'visitas', 'preferencias']) {
        await db.execute(legacySchema[t]!);
      }
      await db.close();
      final ro = await databaseFactoryFfi.openDatabase(
        other,
        options: UserDatabaseReader.openOptions,
      );
      final catalog = await const SqliteCatalogCapture().capture(ro);
      await ro.close();
      await expectRefusedWithoutTarget(
        MaterializationSource(
          capture: clean.capture,
          catalog: catalog,
          textBytes: clean.textBytes,
        ),
        because: 'ausente',
      );
    });

    test('gastos.id diferente do rowid no S0', () async {
      await createLegacyFixture(source);
      final src = _withCell(
        await captureSource(),
        'gastos',
        'id',
        const SnapshotValue('integer', '8'),
      );
      await expectRefusedWithoutTarget(src, because: 'diferente do rowid');
    });
  });

  // ======================================================================
  group('destino exclusivo', () {
    late MaterializationSource src;
    setUp(() async {
      await createLegacyFixture(source);
      src = await captureSource();
    });

    test('destino preexistente: recusa sem sobrescrever', () async {
      File(target).writeAsStringSync('não sobrescrever');
      final result = await materialize(src);
      expect(result, isA<StepRefused<MaterializedCandidate>>());
      expect(File(target).readAsStringSync(), 'não sobrescrever');
      expect(files(target).keys, ['']);
    });

    for (final suffix in ['-wal', '-journal', '-shm']) {
      test('auxiliar preexistente $suffix: recusa sem criar o destino',
          () async {
        File('$target$suffix').writeAsStringSync('aux');
        final result = await materialize(src);
        expect(result, isA<StepRefused<MaterializedCandidate>>());
        expect(File(target).existsSync(), isFalse);
        expect(File('$target$suffix').readAsStringSync(), 'aux');
      });
    }

    test('nome do banco real e caminhos proibidos são recusados', () async {
      final real = p.join(p.dirname(target), 'expogo_usuario.db');
      expect(
        await materialize(src, to: real),
        isA<StepRefused<MaterializedCandidate>>(),
      );
      expect(File(real).existsSync(), isFalse);

      final before = files(source);
      expect(
        await materialize(src, to: source, forbidden: [source]),
        isA<StepRefused<MaterializedCandidate>>(),
      );
      expect(files(source), before);
    });

    test('nenhuma abertura, gravável ou não, toca a origem', () async {
      final recording = _HookFactory();
      await expectSuccess(src, factory: recording);
      expect(
        recording.opens.map((o) => p.normalize(o.$1)),
        isNot(contains(p.normalize(source))),
      );
      // Só o destino é aberto sem readOnly; a cópia, sempre readOnly.
      final writable = recording.opens.where((o) => o.$2?.readOnly != true);
      expect(writable.map((o) => o.$1), [target]);
      expect(writable.single.$2!.singleInstance, isFalse);
      expect(writable.single.$2!.onCreate, isNull);
      expect(writable.single.$2!.version, isNull);
    });
  });

  // ======================================================================
  group('falhas injetadas', () {
    late MaterializationSource src;
    setUp(() async {
      await createLegacyFixture(source);
      src = await captureSource();
    });

    bool isTarget(String path) => p.equals(path, target);

    /// O destino incompleto fica no disco (não aprovado), nunca apagado.
    void expectLeftUnapproved() =>
        expect(File(target).existsSync(), isTrue);

    test('abertura do destino → Retryable, reserva preservada', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(openFails: isTarget),
      );
      expect(result, isA<StepRetryable<MaterializedCandidate>>());
      expectLeftUnapproved();
      expect(File(target).lengthSync(), 0);
      expect(verification.listSync(), isEmpty);
    });

    test('escrita → Retryable, transação desfeita', () async {
      final f = _HookFactory(
        executeFails: (sql) => sql.startsWith('INSERT INTO "visitas"'),
      );
      final result = await materialize(src, factory: f);
      expect(result, isA<StepRetryable<MaterializedCandidate>>());
      expectLeftUnapproved();
      expect(f.closed, [target]);
      expect(verification.listSync(), isEmpty);
      final d = await dump(target);
      expect(d['master'], isEmpty, reason: 'rollback da transação');
    });

    test('restrição violada (entrada incompatível) → Refused', () async {
      final bad = _withCell(
        src,
        'gastos',
        'valor_centavos',
        const SnapshotValue('integer', '0'),
      );
      final result = await materialize(bad);
      expect(result, isA<StepRefused<MaterializedCandidate>>());
      expect((result as StepRefused).motivo, contains('CHECK'));
      expectLeftUnapproved();
    });

    test('commit → Retryable', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(commitFails: true),
      );
      expect(result, isA<StepRetryable<MaterializedCandidate>>());
      expectLeftUnapproved();
      expect(verification.listSync(), isEmpty);
    });

    test('fechamento do destino → Uncertain, mesmo após escrita ok', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(closeFails: isTarget),
      );
      expect(result, isA<StepUncertain<MaterializedCandidate>>());
      expectLeftUnapproved();
      expect(verification.listSync(), isEmpty);
    });

    test('fechamento do destino tem prioridade sobre falha de escrita',
        () async {
      final result = await materialize(
        src,
        factory: _HookFactory(
          executeFails: (sql) => sql.startsWith('INSERT'),
          closeFails: isTarget,
        ),
      );
      expect(result, isA<StepUncertain<MaterializedCandidate>>());
    });

    test('WAL não vazio deixado ao lado do destino → Refused', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(
          afterClose: (path) {
            if (isTarget(path)) File('$path-wal').writeAsStringSync('x');
          },
        ),
      );
      expect(result, isA<StepRefused<MaterializedCandidate>>());
      expect((result as StepRefused).motivo, contains('-wal'));
    });

    test('linha perdida na escrita → verificação Refused', () async {
      var skipped = false;
      final result = await materialize(
        src,
        factory: _HookFactory(
          skipExecute: (sql) {
            if (skipped || !sql.startsWith('INSERT INTO "preferencias"')) {
              return false;
            }
            return skipped = true;
          },
        ),
      );
      expect(result, isA<StepRefused<MaterializedCandidate>>());
      expect((result as StepRefused).motivo, contains('S0.app divergente'));
      expectLeftUnapproved();
    });

    test('sqlite_sequence não restaurada → verificação Refused', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(
          skipExecute: (sql) => sql.startsWith('INSERT INTO sqlite_sequence'),
        ),
      );
      expect(result, isA<StepRefused<MaterializedCandidate>>());
    });

    test('abertura da cópia de verificação → não aprovado', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(
          openFails: (path) => p.basename(path) == 'candidato.db',
        ),
      );
      expect(result, isA<StepRefused<MaterializedCandidate>>());
      expectLeftUnapproved();
    });

    test('leitura da verificação → Retryable', () async {
      var reads = 0;
      final result = await materialize(
        src,
        factory: _HookFactory(
          queryFails: (path, sql) =>
              p.basename(path) == 'candidato.db' &&
              sql.startsWith('PRAGMA encoding') &&
              ++reads == 1,
        ),
      );
      expect(result, isA<StepRetryable<MaterializedCandidate>>());
    });

    test('fechamento da verificação → Uncertain', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(
          closeFails: (path) => p.basename(path) == 'candidato.db',
        ),
      );
      expect(result, isA<StepUncertain<MaterializedCandidate>>());
    });

    test('catálogo literal divergente na cópia → Refused', () async {
      final result = await materialize(
        src,
        factory: _HookFactory(
          rewriteExecute: (sql) => sql.startsWith('CREATE TABLE preferencias')
              ? 'CREATE TABLE preferencias '
                    '(chave TEXT PRIMARY KEY, valor TEXT NOT NULL)'
              : sql,
        ),
      );
      expect(result, isA<StepRefused<MaterializedCandidate>>());
      expect((result as StepRefused).motivo, contains('catálogo literal'));
    });
  });
}

/// Troca o valor de uma célula (de todas as linhas de [table]) no S0.
MaterializationSource _withCell(
  MaterializationSource src,
  String table,
  String column,
  SnapshotValue value,
) {
  final app = src.capture.snapshot.app;
  final rows = {
    for (final t in app.rows.entries)
      t.key: {
        for (final r in t.value.entries)
          r.key: {
            ...r.value,
            if (t.key == table) column: value,
          },
      },
  };
  return MaterializationSource(
    capture: UserDatabaseReadCapture(
      inspection: src.capture.inspection,
      snapshot: UserDatabaseSnapshot(
        AppSnapshot(
          userVersion: app.userVersion,
          schema: app.schema,
          rows: rows,
        ),
        src.capture.snapshot.plat,
      ),
    ),
    catalog: src.catalog,
    textBytes: src.textBytes,
  );
}

/// Factory FFI com falhas injetáveis; registra aberturas, SQL executado e
/// fechamentos.
class _HookFactory implements DatabaseFactory {
  _HookFactory({
    this.openFails,
    this.executeFails,
    this.skipExecute,
    this.rewriteExecute,
    this.queryFails,
    this.closeFails,
    this.afterClose,
    this.commitFails = false,
  });

  final bool Function(String path)? openFails;
  final bool Function(String sql)? executeFails;
  final bool Function(String sql)? skipExecute;
  final String Function(String sql)? rewriteExecute;
  final bool Function(String path, String sql)? queryFails;
  final bool Function(String path)? closeFails;
  final void Function(String path)? afterClose;
  final bool commitFails;

  final List<(String, OpenDatabaseOptions?)> opens = [];
  final List<String> executed = [];
  final List<String> closed = [];

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    opens.add((path, options));
    if (openFails?.call(path) ?? false) {
      throw StateError('abertura simulada falhou');
    }
    return _HookDb(
      this,
      await databaseFactoryFfi.openDatabase(path, options: options),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('DatabaseFactory.${invocation.memberName}');
}

class _HookDb implements Database {
  _HookDb(this.f, this.inner);

  final _HookFactory f;
  final Database inner;

  Future<void> _execute(DatabaseExecutor e, String sql, List<Object?>? args) {
    final actual = f.rewriteExecute?.call(sql) ?? sql;
    f.executed.add(actual);
    if (f.executeFails?.call(actual) ?? false) {
      throw StateError('escrita simulada falhou');
    }
    if (f.skipExecute?.call(actual) ?? false) return Future.value();
    return e.execute(actual, args);
  }

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) =>
      _execute(inner, sql, arguments);

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    if (f.queryFails?.call(inner.path, sql) ?? false) {
      throw StateError('leitura simulada falhou');
    }
    return inner.rawQuery(sql, arguments);
  }

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) => inner.transaction((txn) async {
    final result = await action(_HookTxn(this, txn));
    if (f.commitFails) throw StateError('commit simulado falhou');
    return result;
  }, exclusive: exclusive);

  @override
  Future<void> close() async {
    await inner.close(); // o recurso real é solto mesmo no teste de falha
    f.closed.add(inner.path);
    f.afterClose?.call(inner.path);
    if (f.closeFails?.call(inner.path) ?? false) {
      throw StateError('close simulado falhou');
    }
  }

  @override
  bool get isOpen => inner.isOpen;

  @override
  String get path => inner.path;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Database.${invocation.memberName}');
}

class _HookTxn implements Transaction {
  _HookTxn(this.db, this.inner);

  final _HookDb db;
  final Transaction inner;

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) =>
      db._execute(inner, sql, arguments);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Transaction.${invocation.memberName}');
}
