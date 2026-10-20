import 'dart:io';

import 'package:expogo/data/user/user_database_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B1 — snapshot lógico S0: S0.app estrito e bidirecional; S0.plat
/// só com as tolerâncias do plano (presença e locale de android_metadata).
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b1_s0_');
    path = p.join(directory.path, 'ficticio.db');
    await createLegacyFixture(path);
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<UserDatabaseSnapshot> capture() async {
    final db = await openTemporaryUserDb(path);
    try {
      return await UserDatabaseSnapshot.capture(db);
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

  /// Aplica [mudanca], e exige divergência nos dois sentidos.
  Future<void> divergeNosDoisSentidos(List<String> mudanca) async {
    final antes = await capture();
    await run(mudanca);
    final depois = await capture();
    final ida = antes.compareWith(depois);
    final volta = depois.compareWith(antes);
    expect(ida.equivalente, isFalse, reason: '$ida');
    expect(volta.equivalente, isFalse, reason: '$volta');
    expect(ida.divergencias.length, volta.divergencias.length);
  }

  test('o mesmo banco capturado duas vezes é equivalente, sem tolerâncias',
      () async {
    final a = await capture();
    final b = await capture();
    final c = a.compareWith(b);
    expect(c.equivalente, isTrue, reason: '$c');
    expect(c.toleradas, isEmpty);
    // Preferências (inclusive a desconhecida), IDs e sequência estão em S0.
    expect(a.app.rows['preferencias']!.length, 3);
    expect(
      a.app.rows['gastos']!.values.map((r) => r['id']!.canonical),
      ['7', '23'],
    );
    expect(
      a.app.rows['sqlite_sequence']!.values.single['seq'],
      const SnapshotValue('integer', '90'),
    );
  });

  group('S0.app detecta, nos dois sentidos', () {
    final casos = <String, List<String>>{
      'linha a mais': [
        "INSERT INTO favoritos VALUES ('poi', 'TEST_POI_B', 'Outro', NULL, 1)",
      ],
      'linha a menos': ["DELETE FROM visitas WHERE id_expositor = 'TEST_EXP_B'"],
      'valor alterado': ['UPDATE gastos SET valor_centavos = 12344 WHERE id = 7'],
      // Coluna sem afinidade: o texto '90' fica texto (numa coluna INTEGER o
      // SQLite o converteria de volta para inteiro, e nada mudaria).
      'tipo alterado (90 inteiro → \'90\' texto, mesmo valor)': [
        "UPDATE sqlite_sequence SET seq = '90' WHERE name = 'gastos'",
      ],
      'NULL → texto': [
        "UPDATE favoritos SET categoria = '' WHERE id = 'TEST_EXP_A'",
      ],
      'preferência desconhecida removida': [
        "DELETE FROM preferencias WHERE chave = 'preferencia_futura_ficticia'",
      ],
      'preferência desconhecida alterada': [
        "UPDATE preferencias SET valor = 'outro' "
            "WHERE chave = 'preferencia_futura_ficticia'",
      ],
      'sqlite_sequence alterada (90 → 91)': [
        "UPDATE sqlite_sequence SET seq = 91 WHERE name = 'gastos'",
      ],
      'tabela a mais': ['CREATE TABLE extra (a TEXT)'],
      'índice a mais': ['CREATE INDEX idx ON gastos (criado_em)'],
      'user_version alterado': ['PRAGMA user_version = 1'],
    };
    casos.forEach((caso, mudanca) {
      test(caso, () => divergeNosDoisSentidos(mudanca));
    });

    test('BLOB alterado', () async {
      await run([
        'CREATE TABLE b (v BLOB)',
        "INSERT INTO b VALUES (x'00ff')",
      ]);
      await divergeNosDoisSentidos(["UPDATE b SET v = x'00fe'"]);
    });
  });

  group('nenhuma linha descartada em silêncio (rowid escondido)', () {
    /// Linhas capturadas de [table], com os valores de [column].
    List<String?> valores(UserDatabaseSnapshot s, String table, String column) =>
        [for (final r in s.app.rows[table]!.values) r[column]!.canonical];

    test('coluna declarada "rowid" com valores repetidos: as duas linhas são '
        'preservadas (lidas pelo rowid interno via _rowid_)', () async {
      await run([
        'CREATE TABLE extra (rowid INTEGER, valor TEXT)',
        "INSERT INTO extra VALUES (1, 'A')",
        "INSERT INTO extra VALUES (1, 'B')",
      ]);
      final s = await capture();
      expect(s.app.rows['extra'], hasLength(2));
      expect(valores(s, 'extra', 'valor'), ['A', 'B']);
      expect(valores(s, 'extra', 'rowid'), ['1', '1']);
    });

    test('remover uma das linhas repetidas diverge nos dois sentidos',
        () async {
      await run([
        'CREATE TABLE extra (rowid INTEGER, valor TEXT)',
        "INSERT INTO extra VALUES (1, 'A')",
        "INSERT INTO extra VALUES (1, 'B')",
      ]);
      await divergeNosDoisSentidos(["DELETE FROM extra WHERE valor = 'B'"]);
    });

    test('alterar uma das linhas repetidas diverge nos dois sentidos',
        () async {
      await run([
        'CREATE TABLE extra (rowid INTEGER, valor TEXT)',
        "INSERT INTO extra VALUES (1, 'A')",
        "INSERT INTO extra VALUES (1, 'B')",
      ]);
      await divergeNosDoisSentidos(["UPDATE extra SET valor = 'C' WHERE valor = 'B'"]);
    });

    test('"ROWID" em maiúsculas também esconde e é tratado', () async {
      await run([
        'CREATE TABLE extra (ROWID INTEGER, valor TEXT)',
        "INSERT INTO extra VALUES (7, 'A')",
        "INSERT INTO extra VALUES (7, 'B')",
      ]);
      expect((await capture()).app.rows['extra'], hasLength(2));
    });

    test('rowid e _rowid_ escondidos: lê pelo oid e preserva as duas linhas',
        () async {
      await run([
        'CREATE TABLE extra (rowid INTEGER, _rowid_ INTEGER, valor TEXT)',
        "INSERT INTO extra VALUES (1, 1, 'A')",
        "INSERT INTO extra VALUES (1, 1, 'B')",
      ]);
      final s = await capture();
      expect(valores(s, 'extra', 'valor'), ['A', 'B']);
      await divergeNosDoisSentidos(["DELETE FROM extra WHERE valor = 'A'"]);
    });

    test('rowid, _rowid_ e oid escondidos: captura recusada com exceção clara, '
        'sem snapshot parcial', () async {
      await run([
        'CREATE TABLE extra (rowid INTEGER, _rowid_ INTEGER, oid INTEGER, '
            'valor TEXT)',
        "INSERT INTO extra VALUES (1, 1, 1, 'A')",
        "INSERT INTO extra VALUES (1, 1, 1, 'B')",
      ]);
      Object? erro;
      UserDatabaseSnapshot? resultado;
      try {
        resultado = await capture();
      } catch (e) {
        erro = e;
      }
      expect(resultado, isNull, reason: 'nenhum snapshot, nem parcial');
      expect(
        erro,
        isA<SnapshotCaptureException>()
            .having((e) => e.table, 'table', 'extra')
            .having((e) => e.message, 'message', contains('rowid, _rowid_, oid')),
      );
    });

    test('tabela WITHOUT ROWID: captura recusada com exceção clara', () async {
      await run([
        'CREATE TABLE sem_rowid (k TEXT PRIMARY KEY, v TEXT) WITHOUT ROWID',
        "INSERT INTO sem_rowid VALUES ('a', '1')",
      ]);
      await expectLater(
        capture(),
        throwsA(
          isA<SnapshotCaptureException>()
              .having((e) => e.table, 'table', 'sem_rowid'),
        ),
      );
    });

    test('coluna INTEGER PRIMARY KEY chamada rowid (é o próprio rowid): '
        'linhas preservadas', () async {
      await run([
        'CREATE TABLE extra (rowid INTEGER PRIMARY KEY, valor TEXT)',
        "INSERT INTO extra VALUES (10, 'A')",
        "INSERT INTO extra VALUES (20, 'B')",
      ]);
      final s = await capture();
      expect(s.app.rows['extra']!.keys, [10, 20]);
    });

    test('as quatro tabelas v0: cada uma capturada inteira (igual a count(*))',
        () async {
      final s = await capture();
      final db = await openTemporaryUserDb(path);
      try {
        for (final table in ['favoritos', 'visitas', 'gastos', 'preferencias',
            'sqlite_sequence']) {
          final count = (await db.rawQuery(
            'SELECT count(*) AS n FROM $table',
          )).single['n'] as int;
          expect(s.app.rows[table], hasLength(count), reason: table);
        }
      } finally {
        await db.close();
      }
      expect(s.app.rows['gastos']!.keys, [7, 23]);
    });
  });

  group('S0.plat: só as tolerâncias previstas', () {
    test('android_metadata presente só depois → tolerada, equivalente',
        () async {
      final antes = await capture();
      await run([
        'CREATE TABLE android_metadata (locale TEXT)',
        "INSERT INTO android_metadata VALUES ('en_US')",
      ]);
      final c = antes.compareWith(await capture());
      expect(c.equivalente, isTrue, reason: '$c');
      expect(c.toleradas.single, contains('só no segundo'));
    });

    test('mudança de locale (en_US → pt_BR) → tolerada, equivalente',
        () async {
      await run([
        'CREATE TABLE android_metadata (locale TEXT)',
        "INSERT INTO android_metadata VALUES ('en_US')",
      ]);
      final antes = await capture();
      await run(["UPDATE android_metadata SET locale = 'pt_BR'"]);
      final c = antes.compareWith(await capture());
      expect(c.equivalente, isTrue, reason: '$c');
      expect(c.toleradas.single, contains('pt_BR'));
    });

    test('android_metadata com estrutura inválida → divergência', () async {
      final antes = await capture();
      await run([
        'CREATE TABLE android_metadata (locale TEXT)',
        "INSERT INTO android_metadata VALUES ('en_US')",
        "INSERT INTO android_metadata VALUES ('pt_BR')",
      ]);
      final c = antes.compareWith(await capture());
      expect(c.equivalente, isFalse, reason: '$c');
    });

    test('tabela parecida (android_metadata2) não é plataforma: entra em '
        'S0.app e diverge', () async {
      await divergeNosDoisSentidos([
        'CREATE TABLE android_metadata2 (locale TEXT)',
      ]);
    });
  });
}
