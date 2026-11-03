import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/core/fair_edition.dart';
import 'package:expogo/data/user/sql_tokens.dart';
import 'package:expogo/data/user/sqlite_value_codec.dart';
import 'package:expogo/data/user/user_database_inspector.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:expogo/data/user/user_database_snapshot.dart';
import 'package:expogo/data/user/user_database_v1_migrator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2C — migrador v1 isolado. Só bancos fictícios em pastas temporárias
/// exclusivas; nenhum caminho real do app, nenhuma factory global.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_v1_');
    path = p.join(directory.path, 'ficticio.db');
  });
  tearDown(() async => directory.delete(recursive: true));

  UserDatabaseV1Migrator migrator({V1StepHook? afterStep, String? edition}) =>
      UserDatabaseV1Migrator(
        factory: databaseFactoryFfi,
        path: path,
        editionId: edition ?? FairEdition.currentId,
        afterStep: afterStep,
      );

  Future<T> withDb<T>(Future<T> Function(Database db) body) async {
    final db = await openTemporaryUserDb(path);
    try {
      return await body(db);
    } finally {
      await db.close();
    }
  }

  Future<void> exec(List<String> statements) => withDb((db) async {
    for (final s in statements) {
      await db.execute(s);
    }
  });

  Future<String> s0Hash() => withDb(
    (db) async => sha256
        .convert(
          encodeS0AppCanonical((await UserDatabaseSnapshot.capture(db)).app),
        )
        .toString(),
  );

  Future<Map<String, Object?>> raw() => withDb(legacySnapshot);

  Future<UserDatabaseInspection> inspect() =>
      withDb((db) => const UserDatabaseInspector().inspect(db));

  Future<List<Map<String, Object?>>> query(String sql) =>
      withDb((db) => db.rawQuery(sql));

  Future<V1MigrationOutcome> migrateFixture({V1StepHook? afterStep}) async =>
      migrator(afterStep: afterStep).migrate(expectedS0AppSha256: await s0Hash());

  void expectFailed(
    V1MigrationOutcome o,
    V1FailureKind kind,
    String codigo,
  ) {
    expect(o, isA<V1MigrationFailed>(), reason: '$o');
    o as V1MigrationFailed;
    expect((o.kind, o.codigo), (kind, codigo), reason: o.detalhe);
  }

  group('banco novo (M05)', () {
    test('arquivo ausente → v1Completo vazio, user_version 1', () async {
      final o = await migrator().createNew();
      expect(o, isA<V1Migrated>(), reason: '$o');
      expect((o as V1Migrated).origin, V1Origin.nova);
      final i = await inspect();
      expect(i.classe, UserDatabaseClass.v1Completo, reason: '$i');
      expect(i.userVersion, 1);
      for (final t in ['favoritos', 'visitas', 'gastos', 'preferencias', 'orcamentos']) {
        expect((await query('SELECT count(*) AS n FROM $t')).single['n'], 0);
      }
    });

    test('recusa criar sobre um v0 com dados', () async {
      await createLegacyFixture(path);
      final before = await raw();
      expectFailed(
        await migrator().createNew(),
        V1FailureKind.estrutural,
        'classeInesperada',
      );
      expect(await raw(), before);
    });
  });

  group('migração de v0 válido', () {
    test('M01: valores e tipos preservados, edição na definição única', () async {
      await createLegacyFixture(path);
      final legacy = await raw();
      final o = await migrateFixture();
      expect(o, isA<V1Migrated>(), reason: '$o');
      expect((o as V1Migrated).budget, const LegacyBudget(LegacyBudgetClass.aceito, 50001));
      expect((await inspect()).classe, UserDatabaseClass.v1Completo);

      final rows = (legacy['rows'] as Map)['favoritos'] as List;
      final fav = await query(
        'SELECT edition_id, tipo, id, nome, categoria, criado_em FROM favoritos ORDER BY rowid',
      );
      expect(fav, [
        for (final r in rows) {'edition_id': FairEdition.currentId, ...r as Map},
      ]);
      final vis = await query(
        'SELECT edition_id, id_expositor, nome, categoria, ordem, visitado FROM visitas ORDER BY id_expositor',
      );
      expect(vis, [
        for (final r in (legacy['rows'] as Map)['visitas'] as List)
          {'edition_id': FairEdition.currentId, ...r as Map},
      ]);
      final tipos = await query(
        "SELECT DISTINCT typeof(criado_em) AS a, typeof(categoria) AS b FROM favoritos WHERE categoria IS NOT NULL",
      );
      expect(tipos, [
        {'a': 'integer', 'b': 'text'},
      ]);
    });

    test('M02: gastos com ids históricos e sqlite_sequence preservados', () async {
      await createLegacyFixture(path);
      await migrateFixture();
      expect(
        await query('SELECT id, valor_centavos, edition_id FROM gastos ORDER BY id'),
        [
          {'id': 7, 'valor_centavos': 12345, 'edition_id': FairEdition.currentId},
          {'id': 23, 'valor_centavos': 1, 'edition_id': FairEdition.currentId},
        ],
      );
      expect(await query('SELECT name, seq FROM sqlite_sequence'), [
        {'name': 'gastos', 'seq': 90},
      ]);
      final id = await withDb(
        (db) => db.insert('gastos', {
          'descricao': 'novo',
          'valor_centavos': 1,
          'criado_em': 1,
          'edition_id': FairEdition.currentId,
        }),
      );
      expect(id, 91);
    });

    test('M03: orçamento por edição; voz e chave desconhecida intactas', () async {
      await createLegacyFixture(path);
      final legacyPrefs = (((await raw())['rows']) as Map)['preferencias'];
      await migrateFixture();
      expect(await query('SELECT * FROM orcamentos'), [
        {'edition_id': FairEdition.currentId, 'valor_centavos': 50001},
      ]);
      expect(
        await query('SELECT * FROM preferencias ORDER BY rowid'),
        legacyPrefs,
      );
    });

    test('esquema migrado = esquema novo (tokens, colunas, índices)', () async {
      final novo = p.join(directory.path, 'novo.db');
      final o = await UserDatabaseV1Migrator(
        factory: databaseFactoryFfi,
        path: novo,
      ).createNew();
      expect(o, isA<V1Migrated>());
      await createLegacyFixture(path);
      await migrateFixture();

      Future<Map<String, Object?>> schemaOf(String file) async {
        final db = await openTemporaryUserDb(file);
        try {
          final out = <String, Object?>{};
          for (final r in await db.rawQuery(
            'SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name',
          )) {
            final name = r['name'] as String;
            out['${r['type']}:$name'] = [
              r['tbl_name'],
              r['sql'] == null
                  ? null
                  : normalizedCreateTokens(r['sql'] as String).join(' '),
              if (r['type'] == 'table') await db.rawQuery('PRAGMA table_info("$name")'),
              if (r['type'] == 'table') await db.rawQuery('PRAGMA index_list("$name")'),
              if (r['type'] == 'index') await db.rawQuery('PRAGMA index_xinfo("$name")'),
            ];
          }
          out['user_version'] = await db.getVersion();
          return out;
        } finally {
          await db.close();
        }
      }

      expect(await schemaOf(path), await schemaOf(novo));
    });

    test('M04: reabrir o v1 não muda nada (sem callback)', () async {
      await createLegacyFixture(path);
      await migrateFixture();
      final before = await raw();
      expectFailed(
        await migrator().migrate(expectedS0AppSha256: '0' * 64),
        V1FailureKind.estrutural,
        'semCallback',
      );
      expectFailed(
        await migrator().createNew(),
        V1FailureKind.estrutural,
        'semCallback',
      );
      expect(await raw(), before);
      expect((await inspect()).classe, UserDatabaseClass.v1Completo);
    });
  });

  group('dados por edição (depois da migração)', () {
    test('mesmo id em duas edições: favoritos, visitas, gastos e orçamento', () async {
      await createLegacyFixture(path);
      await migrateFixture();
      await withDb((db) async {
        await db.insert('favoritos', {
          'edition_id': 'abcasa-2027', 'tipo': 'expositor', 'id': 'TEST_EXP_A',
          'nome': 'Outra edição', 'categoria': null, 'criado_em': 1,
        });
        await db.insert('visitas', {
          'edition_id': 'abcasa-2027', 'id_expositor': 'TEST_EXP_A',
          'nome': 'Outra edição', 'categoria': null, 'ordem': 1, 'visitado': 0,
        });
        await db.insert('orcamentos', {
          'edition_id': 'abcasa-2027', 'valor_centavos': 999,
        });
        final id = await db.insert('gastos', {
          'descricao': 'outra', 'valor_centavos': 5, 'criado_em': 1,
          'edition_id': 'abcasa-2027',
        });
        expect(id, 91);
        // Duplicata na mesma edição continua recusada pela chave.
        await expectLater(
          db.insert('favoritos', {
            'edition_id': FairEdition.currentId, 'tipo': 'expositor',
            'id': 'TEST_EXP_A', 'nome': 'x', 'categoria': null, 'criado_em': 1,
          }),
          throwsA(isA<DatabaseException>()),
        );
      });
      expect(
        await query(
          "SELECT edition_id, count(*) AS n FROM favoritos GROUP BY edition_id ORDER BY edition_id",
        ),
        [
          {'edition_id': FairEdition.currentId, 'n': 2},
          {'edition_id': 'abcasa-2027', 'n': 1},
        ],
      );
      expect((await inspect()).classe, UserDatabaseClass.v1Completo);
    });

    test('N01–N05: gatilhos e CHECK recusam edição e tipos inválidos', () async {
      await createLegacyFixture(path);
      await migrateFixture();
      await withDb((db) async {
        Future<bool> refused(String sql, [List<Object?>? args]) async {
          try {
            await db.execute(sql, args);
            return false;
          } on DatabaseException {
            return true;
          }
        }

        const gasto =
            'INSERT INTO gastos (descricao, valor_centavos, criado_em, edition_id) VALUES (?, ?, ?, ?)';
        expect(await refused(
          "INSERT INTO gastos (descricao, valor_centavos, criado_em) VALUES ('d', 1, 1)",
        ), isTrue);
        for (final e in ['', 'ABCasa', '-x', 'x-', 'a--b', 'a' * 65, 'abc\u0000x']) {
          expect(await refused(gasto, ['d', 1, 1, e]), isTrue, reason: e);
          expect(await refused(
            "INSERT INTO favoritos VALUES (?, 'poi', 'Z', 'n', NULL, 1)",
            [e],
          ), isTrue, reason: e);
        }
        expect(await refused(gasto, ['d', 1, 1, Uint8List.fromList([97])]), isTrue);
        expect(await refused(gasto, ['d', '5.5', 1, FairEdition.currentId]), isTrue);
        expect(await refused(gasto, ['d', 0, 1, FairEdition.currentId]), isTrue);
        expect(await refused(
          'UPDATE gastos SET edition_id = ? WHERE id = 7',
          ['abcasa-2026\u0000'],
        ), isTrue);
        // Conversão exata aceita: '5' vira o inteiro 5.
        expect(await refused(gasto, ['d', '5', 1, FairEdition.currentId]), isFalse);
      });
      expect(await query("SELECT seq FROM sqlite_sequence WHERE name = 'gastos'"), [
        {'seq': 91},
      ]);
      expect((await inspect()).classe, UserDatabaseClass.v1Completo);
    });
  });

  group('orçamento legado (política do int.tryParse do v0)', () {
    final casos = <String?, LegacyBudget>{
      null: const LegacyBudget(LegacyBudgetClass.ausente),
      '50001': const LegacyBudget(LegacyBudgetClass.aceito, 50001),
      '050001': const LegacyBudget(LegacyBudgetClass.aceito, 50001),
      '+5': const LegacyBudget(LegacyBudgetClass.aceito, 5),
      ' 5': const LegacyBudget(LegacyBudgetClass.aceito, 5),
      '0x10': const LegacyBudget(LegacyBudgetClass.aceito, 16),
      '0': const LegacyBudget(LegacyBudgetClass.naoPositivo),
      '-5': const LegacyBudget(LegacyBudgetClass.naoPositivo),
      '5.0': const LegacyBudget(LegacyBudgetClass.naoInterpretavel),
      '': const LegacyBudget(LegacyBudgetClass.naoInterpretavel),
      '12,50': const LegacyBudget(LegacyBudgetClass.naoInterpretavel),
      '9223372036854775808': const LegacyBudget(LegacyBudgetClass.naoInterpretavel),
    };
    casos.forEach((valor, esperado) {
      test('${valor == null ? 'sem chave' : '"$valor"'} → $esperado', () async {
        await createLegacyFixture(path);
        await exec([
          "DELETE FROM preferencias WHERE chave = 'orcamento_centavos'",
          if (valor != null)
            "INSERT INTO preferencias VALUES ('orcamento_centavos', '$valor')",
        ]);
        final prefs = await query('SELECT * FROM preferencias ORDER BY chave');
        final o = await migrateFixture();
        expect(o, isA<V1Migrated>(), reason: '$o');
        expect((o as V1Migrated).budget, esperado);
        expect(
          await query('SELECT valor_centavos FROM orcamentos'),
          esperado.classe == LegacyBudgetClass.aceito
              ? [
                  {'valor_centavos': esperado.centavos},
                ]
              : isEmpty,
        );
        expect(await query('SELECT * FROM preferencias ORDER BY chave'), prefs);
      });
    });

    test('orçamento não texto (BLOB) → recusa integral', () async {
      await createLegacyFixture(path);
      await exec([
        "UPDATE preferencias SET valor = x'3530' WHERE chave = 'orcamento_centavos'",
      ]);
      final before = await raw();
      expectFailed(await migrateFixture(), V1FailureKind.estrutural, 'preValidacao');
      expect(await raw(), before);
    });
  });

  group('recusa de dados incompatíveis (N06/N07): nada muda', () {
    final casos = <String, List<String>>{
      'visita id NULL': ["INSERT INTO visitas VALUES (NULL, 'n', NULL, 1, 0)"],
      'visita id vazio': ["INSERT INTO visitas VALUES ('', 'n', NULL, 1, 0)"],
      'visita nome BLOB': ["INSERT INTO visitas VALUES ('X1', x'00', NULL, 1, 0)"],
      'visita categoria BLOB': ["INSERT INTO visitas VALUES ('X1', 'n', x'00', 1, 0)"],
      'visita visitado 2': ["INSERT INTO visitas VALUES ('X1', 'n', NULL, 1, 2)"],
      'visita ordem texto': ["INSERT INTO visitas VALUES ('X1', 'n', NULL, 'abc', 0)"],
      'favorito tipo desconhecido': ["INSERT INTO favoritos VALUES ('outro', 'X1', 'n', NULL, 1)"],
      'favorito criado_em texto': ["INSERT INTO favoritos VALUES ('poi', 'X1', 'n', NULL, 'x')"],
      'gasto valor real': ["INSERT INTO gastos (descricao, valor_centavos, criado_em) VALUES ('d', 5.5, 1)"],
      // Coluna TEXT: um inteiro viraria '5' pela afinidade; só BLOB (ou a
      // chave NULL que a PK de texto do v0 permite) fica com tipo não texto.
      'preferência valor BLOB': ["INSERT INTO preferencias VALUES ('outra', x'35')"],
      'preferência chave NULL': ["INSERT INTO preferencias VALUES (NULL, 'v')"],
      'sequência abaixo do maior id': ["UPDATE sqlite_sequence SET seq = 3 WHERE name = 'gastos'"],
    };
    casos.forEach((caso, statements) {
      test(caso, () async {
        await createLegacyFixture(path);
        await exec(statements);
        final before = await raw();
        expectFailed(await migrateFixture(), V1FailureKind.estrutural, 'preValidacao');
        expect(await raw(), before);
      });
    });

    test('S0 diferente do selo (escrita depois do backup) → aborto', () async {
      await createLegacyFixture(path);
      final before = await raw();
      expectFailed(
        await migrator().migrate(expectedS0AppSha256: 'f' * 64),
        V1FailureKind.estrutural,
        's0Divergente',
      );
      expect(await raw(), before);
    });

    test('v0 parcial e estrutura desconhecida → classe inesperada', () async {
      for (final shape in [LegacyShape.partial, LegacyShape.unknown]) {
        await File(path).delete().catchError((_) => File(path));
        await createLegacyFixture(path, shape: shape);
        final before = await raw();
        expectFailed(
          await migrator().migrate(expectedS0AppSha256: '0' * 64),
          V1FailureKind.estrutural,
          'classeInesperada',
        );
        expect(await raw(), before, reason: '$shape');
      }
    });

    test('N14: user_version 2 → recusa sem rebaixar', () async {
      await createLegacyFixture(path);
      await withDb((db) => db.setVersion(2));
      final before = await raw();
      expectFailed(
        await migrator().migrate(expectedS0AppSha256: '0' * 64),
        V1FailureKind.estrutural,
        'versaoFutura',
      );
      expect(await raw(), before);
      expect(before['version'], 2);
    });

    test('user_version negativo → recusa sem alterar', () async {
      await createLegacyFixture(path);
      await exec(['PRAGMA user_version = -1']);
      final before = await raw();
      expectFailed(
        await migrator().createNew(),
        V1FailureKind.estrutural,
        'versaoInesperada',
      );
      expect(await raw(), before);
    });

    test('edição fora do formato → recusa antes de abrir', () async {
      await createLegacyFixture(path);
      final before = await raw();
      expectFailed(
        await migrator(edition: 'ABCasa').migrate(expectedS0AppSha256: '0' * 64),
        V1FailureKind.estrutural,
        'edicaoInvalida',
      );
      expect(await raw(), before);
    });
  });

  group('falha em cada etapa → rollback integral (M08)', () {
    const migrationSteps = [
      V1Step.renomearFavoritos,
      V1Step.criarFavoritos,
      V1Step.copiarFavoritos,
      V1Step.renomearVisitas,
      V1Step.criarVisitas,
      V1Step.copiarVisitas,
      V1Step.alterarGastos,
      V1Step.atualizarGastos,
      V1Step.criarGatilhoInsert,
      V1Step.criarGatilhoUpdate,
      V1Step.criarOrcamentos,
      V1Step.inserirOrcamento,
      V1Step.conferencias,
      V1Step.dropFavoritosV0,
      V1Step.dropVisitasV0,
      V1Step.validacaoFinal,
    ];
    for (final step in migrationSteps) {
      test('migração: falha depois de ${step.name}', () async {
        await createLegacyFixture(path);
        final before = await raw();
        final hash = await s0Hash();
        final seen = <V1Step>[];
        final o = await migrator(
          afterStep: (s) async {
            seen.add(s);
            if (s == step) throw StateError('falha injetada');
          },
        ).migrate(expectedS0AppSha256: hash);
        expect(seen.last, step);
        expectFailed(o, V1FailureKind.transitoria, 'excecao');
        expect(await raw(), before);
        expect((await inspect()).classe, UserDatabaseClass.v0Completo);
        // Depois do rollback, a migração completa funciona.
        expect(await migrator().migrate(expectedS0AppSha256: hash), isA<V1Migrated>());
      });
    }

    test('a migração passa por todas as etapas, na ordem', () async {
      await createLegacyFixture(path);
      final seen = <V1Step>[];
      await migrateFixture(afterStep: (s) async => seen.add(s));
      expect(seen, migrationSteps);
    });

    const creationSteps = [
      V1Step.criarFavoritos,
      V1Step.criarVisitas,
      V1Step.criarGastos,
      V1Step.alterarGastos,
      V1Step.criarGatilhoInsert,
      V1Step.criarGatilhoUpdate,
      V1Step.criarPreferencias,
      V1Step.criarOrcamentos,
      V1Step.validacaoFinal,
    ];
    for (final step in creationSteps) {
      test('criação: falha depois de ${step.name}', () async {
        final o = await migrator(
          afterStep: (s) async {
            if (s == step) throw StateError('falha injetada');
          },
        ).createNew();
        expectFailed(o, V1FailureKind.transitoria, 'excecao');
        final i = await inspect();
        expect(i.classe, UserDatabaseClass.vazia, reason: '$i');
        expect(i.userVersion, 0);
        expect(await migrator().createNew(), isA<V1Migrated>());
      });
    }
  });

  group('classificação final e integridade (N08/N09)', () {
    Future<void> migrated() async {
      await createLegacyFixture(path);
      expect(await migrateFixture(), isA<V1Migrated>());
    }

    final divergencias = <String, List<String>>{
      'índice a mais': ['CREATE INDEX extra ON gastos(criado_em)'],
      'gatilho a menos': ['DROP TRIGGER gastos_valida_update'],
      'gatilho a mais': [
        'CREATE TRIGGER extra AFTER DELETE ON gastos BEGIN SELECT 1; END',
      ],
      'coluna a mais': ['ALTER TABLE orcamentos ADD COLUMN nota TEXT'],
      'tabela a mais': ['CREATE TABLE extra (x)'],
      'visão': ['CREATE VIEW extra AS SELECT 1'],
      'tabela v1 ausente': ['DROP TABLE orcamentos'],
      'N09: linha inválida com gatilhos recriados': [
        'DROP TRIGGER gastos_valida_insert',
        "INSERT INTO gastos (descricao, valor_centavos, criado_em, edition_id) VALUES ('d', 1, 1, 'X')",
        // Recriado com o texto exato da especificação.
        v1Triggers.first.acceptedSql,
      ],
      'sequência abaixo do maior id': [
        "UPDATE sqlite_sequence SET seq = 1 WHERE name = 'gastos'",
      ],
    };
    divergencias.forEach((caso, statements) {
      test(caso, () async {
        await migrated();
        await exec(statements);
        final i = await inspect();
        expect(i.classe, UserDatabaseClass.v1Divergente, reason: '$i');
      });
    });

    test('v1 migrado: integridade ok e classe v1Completo', () async {
      await migrated();
      expect(await query('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'},
      ]);
      final i = await inspect();
      expect(i.classe, UserDatabaseClass.v1Completo, reason: '$i');
      expect(i.motivos, isEmpty);
    });

    test('caminho alternativo (SQLite sem table_xinfo, Android 7)', () async {
      await migrated();
      final i = await withDb(
        (db) => const UserDatabaseInspector(sqliteVersionOverride: '3.9.2')
            .inspect(db),
      );
      expect(i.classe, UserDatabaseClass.v1Completo, reason: '$i');
      expect(i.capability!.hasTableXinfo, isFalse);
    });

    test('M13: expositor ausente do catálogo continua (sem FK)', () async {
      await migrated();
      expect(await query('PRAGMA foreign_key_list(favoritos)'), isEmpty);
      expect(
        (await query("SELECT count(*) AS n FROM visitas WHERE id_expositor = 'TEST_EXP_B'"))
            .single['n'],
        1,
      );
    });
  });
}
