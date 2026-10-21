import 'dart:io';

import 'package:expogo/data/user/sqlite_catalog_capture.dart';
import 'package:expogo/data/user/sqlite_text_bytes_capture.dart';
import 'package:expogo/data/user/user_database_gate.dart';
import 'package:expogo/data/user/user_database_materializer.dart';
import 'package:expogo/data/user/user_database_reader.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:expogo/data/user/user_database_source_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B2.2b-5 — captura consistente da origem: uma conexão somente
/// leitura, `BEGIN` diferido, uma transação. Só bancos fictícios (FFI).
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String source;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b22b5_c_');
    source = p.join(directory.path, 'ficticio.db');
  });
  tearDown(() async => directory.delete(recursive: true));

  Map<String, List<int>> files() => {
    for (final suffix in ['', '-wal', '-journal', '-shm'])
      if (File('$source$suffix').existsSync())
        suffix: File('$source$suffix').readAsBytesSync(),
  };

  Future<StepResult<MaterializationSource>> capture(_Factory f) async {
    final before = files();
    final r = await captureConsistentSource(f, source);
    expect(files(), before, reason: 'a origem nunca é escrita');
    for (final (_, options) in f.opens) {
      expect(options!.readOnly, isTrue);
      expect(options.singleInstance, isFalse);
    }
    return r;
  }

  String why(StepResult<Object?> r) => switch (r) {
    StepRefused(:final motivo) ||
    StepRetryable(:final motivo) ||
    StepUncertain(:final motivo) => motivo,
    StepSucceeded() => '',
  };

  group('sucesso', () {
    setUp(() => createLegacyFixture(source));

    test('BEGIN → leituras → ROLLBACK → close, numa só conexão', () async {
      final f = _Factory();
      final r = await capture(f);
      expect(r, isA<StepSucceeded<MaterializationSource>>(), reason: why(r));
      final db = f.opened.single;
      expect(db.executed, ['BEGIN', 'ROLLBACK'], reason: 'nada além disso');
      expect(db.closeCalls, 1);
      expect(db.queriesOutsideTransaction, isEmpty);
      expect(db.queries, isNotEmpty);

      // Igual ao que os módulos aprovados capturam separadamente.
      final src = (r as StepSucceeded<MaterializationSource>).value;
      final read = await UserDatabaseReader(factory: databaseFactoryFfi).read(
        source,
      );
      final reference = (read as StepSucceeded<UserDatabaseReadCapture>).value;
      expect(src.capture.classe, UserDatabaseClass.v0Completo);
      expect(
        src.capture.snapshot.compareWith(reference.snapshot).equivalente,
        isTrue,
      );
      final ro = await databaseFactoryFfi.openDatabase(
        source,
        options: UserDatabaseReader.openOptions,
      );
      final catalog = await const SqliteCatalogCapture().capture(ro);
      final bytes = await const SqliteTextBytesCapture().capture(
        ro,
        tables: reference.snapshot.app.rows.keys,
      );
      await ro.close();
      expect(
        src.catalog.entries.map((e) => (e.type, e.name, e.tblName, e.sql)),
        catalog.entries.map((e) => (e.type, e.name, e.tblName, e.sql)),
      );
      expect(src.textBytes.sameAs(bytes), isTrue);
    });

    test('escrita concorrente durante a captura: bloqueada e invisível',
        () async {
      Object? writerError;
      var attempted = false;
      final f = _Factory(
        beforeQuery: (sql) async {
          // Entre o S0 e o catálogo, outro escritor tenta gravar.
          if (attempted || !sql.contains('schema_rowid')) return;
          attempted = true;
          final w = await openTemporaryUserDb(source);
          try {
            await w.execute(
              "INSERT INTO preferencias VALUES ('intrusa', 'x')",
            );
          } catch (e) {
            writerError = e;
          } finally {
            await w.close();
          }
        },
      );
      final r = await captureConsistentSource(f, source);
      expect(attempted, isTrue);
      expect(writerError, isA<DatabaseException>());
      expect(writerError.toString(), contains('locked'));

      final src = (r as StepSucceeded<MaterializationSource>).value;
      expect(
        src.capture.snapshot.app.rows['preferencias']!.values.any(
          (row) => row['chave']!.canonical == 'intrusa',
        ),
        isFalse,
      );
      // Os três artefatos veem o mesmo estado: 3 preferências da fixture.
      expect(src.capture.snapshot.app.rows['preferencias'], hasLength(3));
      expect(src.textBytes.cells['preferencias'], hasLength(3));
      expect(
        src.textBytes.cells['preferencias']!.values.map((c) => c['chave']),
        isNot(contains('696E7472757361')),
      );

      // Depois do ROLLBACK e do close, o escritor grava normalmente.
      final w = await openTemporaryUserDb(source);
      await w.execute("INSERT INTO preferencias VALUES ('intrusa', 'x')");
      await w.close();
    });
  });

  group('falhas', () {
    setUp(() => createLegacyFixture(source));

    test('abertura falha → Refused, nada a fechar', () async {
      final r = await capture(_Factory(openFails: true));
      expect(r, isA<StepRefused<MaterializationSource>>());
    });

    test('BEGIN falha → Refused, sem leituras independentes', () async {
      final f = _Factory(executeFails: (sql) => sql == 'BEGIN');
      final r = await capture(f);
      expect(r, isA<StepRefused<MaterializationSource>>());
      expect(why(r), contains('transação de leitura indisponível'));
      final db = f.opened.single;
      expect(db.queries, isEmpty, reason: 'nunca lê sem transação');
      expect(db.executed, ['BEGIN']);
      expect(db.closeCalls, 1);
    });

    test('consulta falha → Retryable, com ROLLBACK e close', () async {
      final f = _Factory(
        queryFails: (sql) => sql.contains('schema_rowid'),
      );
      final r = await capture(f);
      expect(r, isA<StepRetryable<MaterializationSource>>());
      expect(f.opened.single.executed, ['BEGIN', 'ROLLBACK']);
      expect(f.opened.single.closeCalls, 1);
    });

    test('ROLLBACK falha → Retryable, captura descartada, close', () async {
      final f = _Factory(executeFails: (sql) => sql == 'ROLLBACK');
      final r = await capture(f);
      expect(r, isA<StepRetryable<MaterializationSource>>());
      expect(why(r), contains('ROLLBACK'));
      expect(f.opened.single.closeCalls, 1);
    });

    test('close falha → Uncertain, mesmo com captura completa', () async {
      final r = await capture(_Factory(closeFails: true));
      expect(r, isA<StepUncertain<MaterializationSource>>());
    });

    test('close falha tem prioridade sobre falha de consulta', () async {
      final r = await capture(
        _Factory(closeFails: true, queryFails: (sql) => true),
      );
      expect(r, isA<StepUncertain<MaterializationSource>>());
    });
  });

  group('classes incompatíveis', () {
    for (final (name, prepare) in <(String, Future<void> Function(String))>[
      ('vazia', (path) async => (await openTemporaryUserDb(path)).close()),
      (
        'v0Parcial',
        (path) => createLegacyFixture(path, shape: LegacyShape.partial),
      ),
      (
        'desconhecido',
        (path) => createLegacyFixture(path, shape: LegacyShape.unknown),
      ),
    ]) {
      test('$name → Refused, com ROLLBACK e close', () async {
        await prepare(source);
        final f = _Factory();
        final r = await capture(f);
        expect(r, isA<StepRefused<MaterializationSource>>());
        expect(f.opened.single.executed, ['BEGIN', 'ROLLBACK']);
        expect(f.opened.single.closeCalls, 1);
      });
    }
  });
}

/// Factory FFI com falhas injetáveis; registra aberturas, SQL e fechamentos.
class _Factory implements DatabaseFactory {
  _Factory({
    this.openFails = false,
    this.closeFails = false,
    this.executeFails,
    this.queryFails,
    this.beforeQuery,
  });

  final bool openFails;
  final bool closeFails;
  final bool Function(String sql)? executeFails;
  final bool Function(String sql)? queryFails;
  final Future<void> Function(String sql)? beforeQuery;
  final List<(String, OpenDatabaseOptions?)> opens = [];
  final List<_Db> opened = [];

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    opens.add((path, options));
    if (openFails) throw StateError('abertura simulada falhou');
    final db = _Db(
      this,
      await databaseFactoryFfi.openDatabase(path, options: options),
    );
    opened.add(db);
    return db;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('DatabaseFactory.${invocation.memberName}');
}

class _Db implements Database {
  _Db(this.f, this.inner);

  final _Factory f;
  final Database inner;
  final List<String> executed = [];
  final List<String> queries = [];
  final List<String> queriesOutsideTransaction = [];
  int closeCalls = 0;
  bool _inTransaction = false;

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    executed.add(sql);
    if (f.executeFails?.call(sql) ?? false) {
      throw StateError('$sql simulado falhou');
    }
    await inner.execute(sql, arguments);
    if (sql == 'BEGIN') _inTransaction = true;
    if (sql == 'ROLLBACK') _inTransaction = false;
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    queries.add(sql);
    if (!_inTransaction) queriesOutsideTransaction.add(sql);
    await f.beforeQuery?.call(sql);
    if (f.queryFails?.call(sql) ?? false) {
      throw StateError('consulta simulada falhou');
    }
    return inner.rawQuery(sql, arguments);
  }

  @override
  Future<void> close() async {
    closeCalls++;
    await inner.close(); // o recurso real é solto mesmo no teste de falha
    if (f.closeFails) throw StateError('close simulado falhou');
  }

  @override
  bool get isOpen => inner.isOpen;

  @override
  String get path => inner.path;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Database.${invocation.memberName}');
}
