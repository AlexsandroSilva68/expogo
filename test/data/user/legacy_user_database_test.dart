import 'dart:io';

import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_v0_contract_');
    path = p.join(directory.path, 'ficticio.db');
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<T> inspect<T>(Future<T> Function(Database) action) async {
    final db = await openTemporaryUserDb(path);
    try {
      return await action(db);
    } finally {
      await db.close();
    }
  }

  test('fixture v0 reproduz schema criado pelo store atual', () async {
    await createLegacyFixture(path);
    final productionPath = p.join(directory.path, 'store_v0_ficticio.db');
    final store = MinhaFeiraStore(
      openDatabase: () => openTemporaryUserDb(productionPath),
    );
    try {
      await store.load();
      expect(store.error, isNull);
      expect(store.isLoaded, isTrue);
    } finally {
      await store.close();
    }
    final production = await openTemporaryUserDb(productionPath);
    try {
      // Compara também constraints, tipos, defaults e índices implícitos.
      Future<Object> schema(Database db) async {
        final rows = await db.rawQuery(
          'SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY name',
        );
        return rows.map((row) => {
          ...row,
          'sql': (row['sql'] as String?)
              ?.replaceAll(RegExp(r'IF NOT EXISTS\s+', caseSensitive: false), '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim(),
        }).toList();
      }
      expect(await inspect(schema), await schema(production));
      expect(await production.getVersion(), 0);
    } finally {
      await production.close();
    }
  });

  test('valores brutos, IDs, timestamps e sequência sobrevivem à reabertura',
      () async {
    await createLegacyFixture(path);
    final before = await inspect(legacySnapshot);
    for (var attempt = 0; attempt < 2; attempt++) {
      final store = MinhaFeiraStore(
        openDatabase: () => openTemporaryUserDb(path),
      );
      try {
        await store.load();
        expect(store.error, isNull);
        expect(store.favorites.map((p) => p.id), ['TEST_EXP_A', 'TEST_POI_A']);
        expect(store.planned.single.place.id, 'TEST_EXP_A');
        expect(store.visited.single.place.id, 'TEST_EXP_B');
        expect(store.expenses.map((e) => e.id), [23, 7]);
        expect(store.spentCents, 12346);
        expect(store.budgetCents, 50001);
        expect(store.voiceGuidance, isTrue);
      } finally {
        await store.close();
      }
      expect(await inspect(legacySnapshot), before);
    }
    await inspect((db) async {
      for (final table in legacyRows.keys) {
        expect(await db.query(table, orderBy: 'rowid'), legacyRows[table]);
      }
      expect(await db.getVersion(), 0);
      expect(await db.query('sqlite_sequence'),
          [{'name': 'gastos', 'seq': 90}]);
    });
  });

  test('AUTOINCREMENT usa maior ID histórico excluído, não MAX(id)', () async {
    await createLegacyFixture(path);
    final store = MinhaFeiraStore(
      openDatabase: () => openTemporaryUserDb(path),
    );
    try {
      await store.load();
      await store.addExpense(valueCents: 250, description: 'Novo gasto fictício');
      expect(store.expenses.first.id, 91);
    } finally {
      await store.close();
    }
    await inspect((db) async {
      expect(await db.query('sqlite_sequence'),
          [{'name': 'gastos', 'seq': 91}]);
    });
  });

  test('legado parcial contém favoritos sem completar tabelas ausentes',
      () async {
    await createLegacyFixture(path, shape: LegacyShape.partial);
    await inspect((db) async {
      expect(await db.getVersion(), 0);
      expect(await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name",
      ), [{'name': 'favoritos'}]);
      expect(await db.query('favoritos', orderBy: 'rowid'),
          legacyRows['favoritos']);
    });
  });

  test('estrutura desconhecida contém coluna e tabela extras com dado', () async {
    await createLegacyFixture(path, shape: LegacyShape.unknown);
    await inspect((db) async {
      expect(await db.getVersion(), 0);
      expect((await db.rawQuery('PRAGMA table_info(favoritos)'))
          .map((r) => r['name']), contains('origem_externa'));
      expect(await db.query('dado_desconhecido'), [{'conteudo': 'preservar'}]);
    });
  });

  // Caracterização do store v0 ATUAL diante dos legados anômalos: é a linha
  // de base para a política da F5.3.2B (M06/M07), não a política em si.
  test('store v0 atual com legado parcial: completa as tabelas ausentes vazias '
      'e preserva os favoritos, sem promover a versão', () async {
    await createLegacyFixture(path, shape: LegacyShape.partial);
    final store = MinhaFeiraStore(
      openDatabase: () => openTemporaryUserDb(path),
    );
    try {
      await store.load();
      expect(store.error, isNull);
      expect(store.favorites.map((f) => f.id), ['TEST_EXP_A', 'TEST_POI_A']);
      expect(store.planned, isEmpty);
      expect(store.visited, isEmpty);
      expect(store.expenses, isEmpty);
      expect(store.budgetCents, isNull);
      expect(store.voiceGuidance, isFalse);
    } finally {
      await store.close();
    }
    await inspect((db) async {
      expect(await db.getVersion(), 0);
      expect(
        (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' ORDER BY name",
        )).map((r) => r['name']),
        ['favoritos', 'gastos', 'preferencias', 'visitas'],
      );
      expect(await db.query('favoritos', orderBy: 'rowid'),
          legacyRows['favoritos']);
    });
  });

  test('store v0 atual com estrutura desconhecida: abre sem erro e não altera '
      'coluna, tabela extra, dados nem versão', () async {
    await createLegacyFixture(path, shape: LegacyShape.unknown);
    final before = await inspect(legacySnapshot);
    final store = MinhaFeiraStore(
      openDatabase: () => openTemporaryUserDb(path),
    );
    try {
      await store.load();
      expect(store.error, isNull);
      expect(store.favorites.map((f) => f.id), ['TEST_EXP_A', 'TEST_POI_A']);
      expect(store.spentCents, 12346);
    } finally {
      await store.close();
    }
    expect(await inspect(legacySnapshot), before);
  });

  test('sqflite: v0 existente com version 1 chama onCreate, não onUpgrade',
      () async {
    await createLegacyFixture(path);
    final before = await inspect(legacySnapshot);
    var creates = 0;
    var upgrades = 0;
    final db = await openTemporaryUserDb(
      path,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: 1,
        onCreate: (db, version) async {
          creates++;
          expect(version, 1);
          expect(await db.query('favoritos', orderBy: 'rowid'),
              legacyRows['favoritos']);
        },
        onUpgrade: (_, _, _) async { upgrades++; },
      ),
    );
    try {
      expect(creates, 1);
      expect(upgrades, 0);
      // Sonda do SDK, NÃO migração: callback vazio, apenas versão promovida.
      expect(await legacySnapshot(db), {...before, 'version': 1});
    } finally {
      await db.close();
    }
  });

  test('sqflite: exceção no callback desfaz DDL, dados e promoção de versão',
      () async {
    await createLegacyFixture(path);
    final before = await inspect(legacySnapshot);
    await expectLater(
      openTemporaryUserDb(
        path,
        options: OpenDatabaseOptions(
          singleInstance: false,
          version: 1,
          onCreate: (db, _) async {
            // Sonda transacional isolada; não implementa schema v1.
            await db.execute('CREATE TABLE sonda (valor TEXT)');
            await db.update('gastos', {'descricao': 'alteração descartada'});
            throw StateError('falha fictícia no callback');
          },
        ),
      ),
      throwsA(isA<StateError>()),
    );
    expect(await inspect(legacySnapshot), before);
  });
}
