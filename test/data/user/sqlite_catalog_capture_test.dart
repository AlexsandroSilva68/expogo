import 'dart:io';

import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/data/user/sqlite_catalog_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B2.2b-1 — captura somente leitura do catálogo original. Só bancos
/// fictícios em pastas temporárias (FFI); o componente recebe a conexão do
/// teste e não a abre nem fecha.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b22b1_');
    path = p.join(directory.path, 'ficticio.db');
  });
  tearDown(() async => directory.delete(recursive: true));

  const capture = SqliteCatalogCapture();

  /// Captura por uma conexão aberta e fechada pelo próprio teste.
  Future<SqliteCatalog> captureFile() async {
    final db = await openTemporaryUserDb(path);
    try {
      return await capture.capture(db);
    } finally {
      await db.close();
    }
  }

  Future<void> run(List<String> statements) async {
    final db = await openTemporaryUserDb(path);
    try {
      for (final s in statements) {
        await db.execute(s);
      }
    } finally {
      await db.close();
    }
  }

  /// O texto exatamente como o SQLite o devolve, por consulta direta.
  Future<String?> rawSql(String name) async {
    final db = await openTemporaryUserDb(path);
    try {
      return (await db.rawQuery(
        'SELECT sql FROM sqlite_master WHERE name = ?',
        [name],
      )).single['sql'] as String?;
    } finally {
      await db.close();
    }
  }

  test('catálogo do legado v0: tabelas, sqlite_sequence e índices '
      'automáticos', () async {
    await createLegacyFixture(path);
    final c = await captureFile();
    expect(
      {for (final e in c.ofType('table')) e.name},
      {'favoritos', 'visitas', 'gastos', 'preferencias', 'sqlite_sequence'},
    );
    expect(
      {for (final e in c.ofType('index')) e.name},
      {
        'sqlite_autoindex_favoritos_1',
        'sqlite_autoindex_visitas_1',
        'sqlite_autoindex_preferencias_1',
      },
    );
    expect(c.ofType('view'), isEmpty);
    expect(c.ofType('trigger'), isEmpty);
    expect(c.entries, hasLength(8));
  });

  test('SQL original preservado literalmente (v0 criado pelo '
      'MinhaFeiraStore real: IF NOT EXISTS, quebras de linha, recuo)',
      () async {
    final store = MinhaFeiraStore(
      openDatabase: () => openTemporaryUserDb(path),
    );
    await store.load();
    await store.close();

    final c = await captureFile();
    for (final table in ['favoritos', 'visitas', 'gastos', 'preferencias']) {
      final original = await rawSql(table);
      expect(c.byName(table)!.sql, original, reason: table);
      expect(c.byName(table)!.sql, contains('\n'), reason: 'sem normalização');
      expect(c.byName(table)!.sql, contains(table), reason: 'caixa original');
    }
    expect(c.byName('gastos')!.sql, contains('AUTOINCREMENT'));
    expect(c.byName('gastos')!.sql, contains('CHECK (valor_centavos > 0)'));
  });

  test('caixa, aspas, espaços e comentários dos identificadores e do SQL '
      'preservados', () async {
    const tabela = 'CREATE TABLE "Tabela Estranha" ("Col A" TEXT, [b] INT, '
        '`c` TEXT) -- comentário final';
    const mista = 'CREATE TABLE MiXeD (\n  x  INTEGER /* bloco */ ,\n  Y TEXT\n)';
    await run([tabela, mista]);
    final c = await captureFile();
    final estranha = c.byName('Tabela Estranha')!;
    expect(estranha.name, 'Tabela Estranha');
    expect(estranha.tblName, 'Tabela Estranha');
    expect(estranha.sql, await rawSql('Tabela Estranha'));
    expect(estranha.sql, contains('"Col A"'));
    expect(estranha.sql, contains('[b]'));
    expect(estranha.sql, contains('`c`'));
    expect(c.byName('MiXeD')!.sql, await rawSql('MiXeD'));
    expect(c.byName('MiXeD')!.sql, contains('/* bloco */'));
    expect(c.byName('mixed'), isNull, reason: 'busca por nome é exata');
  });

  test('índices automáticos têm SQL nulo (valor legítimo, não erro)',
      () async {
    await createLegacyFixture(path);
    final c = await captureFile();
    for (final e in c.ofType('index')) {
      expect(e.sql, isNull, reason: e.name);
      expect(e.name, startsWith('sqlite_autoindex_'));
    }
    expect(c.byName('sqlite_autoindex_favoritos_1')!.tblName, 'favoritos');
  });

  test('sqlite_sequence capturada com o SQL que o próprio SQLite gerou',
      () async {
    await createLegacyFixture(path);
    final c = await captureFile();
    final seq = c.byName('sqlite_sequence')!;
    expect(seq.type, 'table');
    expect(seq.sql, await rawSql('sqlite_sequence'));
    expect(seq.sql, 'CREATE TABLE sqlite_sequence(name,seq)');
  });

  test('android_metadata, quando presente', () async {
    await createLegacyFixture(path);
    await run(const [
      'CREATE TABLE android_metadata (locale TEXT)',
      "INSERT INTO android_metadata VALUES ('pt_BR')",
    ]);
    final c = await captureFile();
    final meta = c.byName('android_metadata')!;
    expect(meta.type, 'table');
    expect(meta.sql, 'CREATE TABLE android_metadata (locale TEXT)');
  });

  test('views, triggers e índices explícitos também são observados (sem '
      'execução)', () async {
    await createLegacyFixture(path);
    await run(const [
      'CREATE INDEX idx_extra ON gastos (criado_em)',
      'CREATE VIEW v_gastos AS SELECT id FROM gastos',
      'CREATE TRIGGER t_extra AFTER INSERT ON gastos BEGIN SELECT 1; END',
    ]);
    final c = await captureFile();
    expect(c.byName('idx_extra')!.sql, await rawSql('idx_extra'));
    expect(c.byName('v_gastos')!.type, 'view');
    expect(c.byName('t_extra')!.type, 'trigger');
    expect(c.byName('t_extra')!.tblName, 'gastos');
  });

  test('ordem: rowid de sqlite_master crescente, determinística; o '
      'critério é declarado', () async {
    await run(const [
      'CREATE TABLE zzz (a)',
      'CREATE TABLE aaa (a)',
      'CREATE TABLE mmm (a)',
    ]);
    final c1 = await captureFile();
    final c2 = await captureFile();
    expect(c1.entries.map((e) => e.name), ['zzz', 'aaa', 'mmm']);
    final rowids = c1.entries.map((e) => e.schemaRowid).toList();
    expect(rowids, [...rowids]..sort());
    expect(c2.entries, c1.entries, reason: 'determinística');
    expect(SqliteCatalog.orderCriterion, contains('rowid de sqlite_master'));
    expect(SqliteCatalog.orderCriterion, contains('não é a ordem histórica'));
  });

  test('ordem observada NÃO é a histórica: depois de um DROP, o rowid pode '
      'ser reaproveitado', () async {
    await run(const [
      'CREATE TABLE primeira (a)',
      'CREATE TABLE segunda (a)',
      'DROP TABLE primeira',
      'CREATE TABLE terceira (a)',
    ]);
    final c = await captureFile();
    // Só se afirma a ordem por rowid; não se infere a ordem de criação.
    final rowids = c.entries.map((e) => e.schemaRowid).toList();
    expect(rowids, [...rowids]..sort());
    expect(c.entries.map((e) => e.name).toSet(), {'segunda', 'terceira'});
  });

  test('resultado profundamente imutável', () async {
    await createLegacyFixture(path);
    final c = await captureFile();
    expect(() => c.entries.add(c.entries.first), throwsUnsupportedError);
    expect(() => c.entries.removeAt(0), throwsUnsupportedError);
    expect(() => c.entries[0] = c.entries[1], throwsUnsupportedError);
    expect(() => c.entries.clear(), throwsUnsupportedError);
    final tables = c.ofType('table');
    expect(() => tables.add(c.entries.first), throwsUnsupportedError);
    // Os campos das entradas são final e imutáveis (String/int/null).
    expect(c.entries.first.name, isA<String>());
    expect(c.entries.first.schemaRowid, isA<int>());
  });

  group('erros: exceção clara e nenhum catálogo parcial', () {
    test('consulta que falha', () async {
      final fake = _FakeExecutor(throwOnQuery: true);
      await expectLater(
        capture.capture(fake),
        throwsA(isA<SqliteCatalogCaptureException>()
            .having((e) => e.message, 'message', contains('consulta'))),
      );
    });

    final linhas = <String, List<Map<String, Object?>>>{
      'type nulo': [
        {'schema_rowid': 1, 'type': null, 'name': 'a', 'tbl_name': 'a', 'sql': 'x'},
      ],
      'rowid não inteiro': [
        {'schema_rowid': '1', 'type': 'table', 'name': 'a', 'tbl_name': 'a', 'sql': 'x'},
      ],
      'sql não textual': [
        {'schema_rowid': 1, 'type': 'table', 'name': 'a', 'tbl_name': 'a', 'sql': 7},
      ],
      'rowid repetido (depois de uma linha válida)': [
        {'schema_rowid': 1, 'type': 'table', 'name': 'a', 'tbl_name': 'a', 'sql': 'x'},
        {'schema_rowid': 1, 'type': 'table', 'name': 'b', 'tbl_name': 'b', 'sql': 'y'},
      ],
      'ordem decrescente': [
        {'schema_rowid': 2, 'type': 'table', 'name': 'a', 'tbl_name': 'a', 'sql': 'x'},
        {'schema_rowid': 1, 'type': 'table', 'name': 'b', 'tbl_name': 'b', 'sql': 'y'},
      ],
    };
    linhas.forEach((caso, rows) {
      test(caso, () async {
        SqliteCatalog? resultado;
        Object? erro;
        try {
          resultado = await capture.capture(_FakeExecutor(rows: rows));
        } catch (e) {
          erro = e;
        }
        expect(resultado, isNull, reason: 'nenhum catálogo parcial');
        expect(erro, isA<SqliteCatalogCaptureException>());
      });
    });
  });

  test('o componente só faz UMA leitura: nenhuma abertura, fechamento, '
      'escrita ou execução do SQL capturado', () async {
    await createLegacyFixture(path);
    final db = await openTemporaryUserDb(path);
    try {
      final spy = _SpyExecutor(db);
      final c = await capture.capture(spy);
      expect(c.entries, isNotEmpty);
      expect(spy.queries, [SqliteCatalogCapture.query]);
      expect(spy.otherCalls, isEmpty);
      expect(db.isOpen, isTrue, reason: 'o componente não fecha a conexão');
    } finally {
      await db.close();
    }
  });
}

/// Executor falso: devolve [rows] ou lança; qualquer outra chamada falha.
class _FakeExecutor implements DatabaseExecutor {
  _FakeExecutor({this.rows = const [], this.throwOnQuery = false});

  final List<Map<String, Object?>> rows;
  final bool throwOnQuery;

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    if (throwOnQuery) throw StateError('falha simulada');
    return rows;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('DatabaseExecutor.${invocation.memberName}');
}

/// Espião: repassa só `rawQuery` e registra qualquer outra tentativa.
class _SpyExecutor implements DatabaseExecutor {
  _SpyExecutor(this.inner);

  final DatabaseExecutor inner;
  final List<String> queries = [];
  final List<Symbol> otherCalls = [];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    queries.add(sql);
    return inner.rawQuery(sql, arguments);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    otherCalls.add(invocation.memberName);
    throw UnsupportedError('DatabaseExecutor.${invocation.memberName}');
  }
}
