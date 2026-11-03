import 'dart:async';
import 'dart:io';

import 'package:expogo/core/fair_edition.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/data/user/user_database_backup.dart';
import 'package:expogo/data/user/user_database_coordinator.dart';
import 'package:expogo/data/user/user_database_marker.dart';
import 'package:expogo/data/user/user_database_v1_migrator.dart';
import 'package:expogo/data/user/user_database_v1_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2C / Bloco C — `MinhaFeiraStore` no fluxo v1 (edição explícita,
/// coordenador único). Só bancos fictícios em pastas temporárias.
void main() {
  setUpAll(sqfliteFfiInit);

  const exp094 = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP094',
    name: '5L TREVISAN',
    category: 'Decoração',
  );
  const exp198 = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP198',
    name: 'BEST KAZA',
  );
  const exp292 = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP292',
    name: 'BONATTO PRESENTES',
  );
  const poi002 = SavedPlace(
    kind: SavedPlaceKind.poi,
    id: 'POI002',
    name: 'Praça de Alimentação',
  );
  const e2026 = FairEdition.currentId;
  const e2027 = 'abcasa-2027';

  late Directory dir;
  late String dbPath;
  late InstallationMarkerStore markers;
  final abertos = <MinhaFeiraStore>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_store_v1_');
    dbPath = p.join(dir.path, MinhaFeiraStore.fileName);
    markers = InstallationMarkerStore(
      p.join(dir.path, UserDatabaseBackup.stagingParentName),
    );
  });
  tearDown(() async {
    for (final s in abertos) {
      await s.close();
    }
    abertos.clear();
    await dir.delete(recursive: true);
  });

  UserDatabaseV1Preparation preparation({
    DatabaseFactory? factory,
    UserDatabaseV1Migrator Function()? migrator,
  }) => UserDatabaseV1Preparation(
    factory: factory ?? databaseFactoryFfi,
    databasePath: dbPath,
    backupDir: dir.path,
    markerStore: markers,
    migratorFactory: migrator,
  );

  UserDatabaseCoordinator coordinator([UserDatabaseV1Preparation? prep]) =>
      UserDatabaseCoordinator.forPreparation(prep ?? preparation());

  MinhaFeiraStore storeFor(String edition, UserDatabaseCoordinator c) {
    final s = MinhaFeiraStore.v1(editionId: edition, openPrepared: c.open);
    abertos.add(s);
    return s;
  }

  /// Abre um store da edição, carrega e devolve; fecha antes de outro
  /// (um consumidor por vez no coordenador).
  Future<MinhaFeiraStore> abrir(String edition, [UserDatabaseCoordinator? c]) async {
    final s = storeFor(edition, c ?? coordinator());
    await s.load();
    expect(s.isLoaded, isTrue, reason: '${s.error}');
    return s;
  }

  Future<void> criarV0Fixture() => createLegacyFixture(dbPath);

  Future<Map<String, Object?>> raw() async {
    final db = await openTemporaryUserDb(dbPath);
    try {
      return await legacySnapshot(db);
    } finally {
      await db.close();
    }
  }

  group('edição explícita', () {
    test('edição fora do formato é recusada no construtor', () {
      for (final e in ['', 'ABCasa', 'abcasa--2026', 'x' * 65]) {
        expect(
          () => MinhaFeiraStore.v1(editionId: e, openPrepared: ({bool manualRetry = false}) => throw StateError('não abre')),
          throwsArgumentError,
          reason: e,
        );
      }
    });

    test('o store guarda a edição recebida; o legado não tem edição', () {
      final c = coordinator();
      expect(MinhaFeiraStore.v1(editionId: e2027, openPrepared: c.open).editionId, e2027);
      expect(MinhaFeiraStore().editionId, isNull);
    });
  });

  group('isolamento por edição (M10–M12)', () {
    Future<void> popular2026() async {
      final s = await abrir(e2026);
      await s.toggleFavorite(exp094);
      await s.toggleFavorite(poi002);
      await s.addVisit(exp094);
      await s.addVisit(exp198);
      await s.addExpense(valueCents: 1500, expositor: exp094);
      await s.setBudget(50000);
      await s.close();
    }

    test('M10: dados de 2026 não aparecem em 2027 (mesmos idLocal)', () async {
      await popular2026();
      final s27 = await abrir(e2027);
      expect(s27.favorites, isEmpty);
      expect(s27.planned, isEmpty);
      expect(s27.expenses, isEmpty);
      expect(s27.budgetCents, isNull);
      expect(s27.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isFalse);
      // Mesmo idLocal na outra edição: entidade independente.
      await s27.toggleFavorite(exp094);
      await s27.addVisit(exp094);
      await s27.addExpense(valueCents: 700, description: 'Café');
      expect(s27.favorites.map((f) => f.id), ['EXP094']);
      expect(s27.spentCents, 700);
      await s27.close();

      final s26 = await abrir(e2026);
      expect(s26.favorites.map((f) => f.id), ['EXP094', 'POI002']);
      expect(s26.planned.map((v) => v.place.id), ['EXP094', 'EXP198']);
      expect(s26.spentCents, 1500);
      expect(s26.budgetCents, 50000);
    });

    test('orçamento isolado: definir e remover em 2027 não toca 2026', () async {
      await popular2026();
      final s27 = await abrir(e2027);
      await s27.setBudget(999);
      expect(s27.budgetCents, 999);
      await s27.setBudget(null);
      expect(s27.budgetCents, isNull);
      await s27.close();
      final s26 = await abrir(e2026);
      expect(s26.budgetCents, 50000);
    });

    test('M11: remover gasto de outra edição não remove nada', () async {
      await popular2026();
      final s26 = await abrir(e2026);
      final id2026 = s26.expenses.single.id;
      await s26.close();
      final s27 = await abrir(e2027);
      await s27.removeExpense(id2026);
      await s27.close();
      final again = await abrir(e2026);
      expect(again.expenses.single.id, id2026);
    });

    test('M11: MAX(ordem) e reordenação por edição', () async {
      await popular2026(); // 2026: ordens 0 e 1
      final s27 = await abrir(e2027);
      await s27.addVisit(exp292);
      await s27.addVisit(exp094);
      expect(s27.planned.map((v) => v.order), [0, 1]);
      await s27.reorderPlanned(1, 0);
      expect(s27.planned.map((v) => v.place.id), ['EXP094', 'EXP292']);
      await s27.setVisited('EXP094', true);
      await s27.close();
      final s26 = await abrir(e2026);
      expect(
        s26.planned.map((v) => (v.place.id, v.order)),
        [('EXP094', 0), ('EXP198', 1)],
      );
      expect(s26.visited, isEmpty);
    });

    test('M12: orientação por voz é global', () async {
      final s26 = await abrir(e2026);
      await s26.setVoiceGuidance(true);
      await s26.close();
      final s27 = await abrir(e2027);
      expect(s27.voiceGuidance, isTrue);
      await s27.setVoiceGuidance(false);
      await s27.close();
      expect((await abrir(e2026)).voiceGuidance, isFalse);
    });
  });

  group('migração de dados reais fictícios (v0 → store v1)', () {
    test('o store 2026 mostra o v0 migrado; 2027 começa vazio', () async {
      await createLegacyFixture(dbPath);
      final s26 = await abrir(e2026);
      expect(s26.favorites.map((f) => f.id), ['TEST_EXP_A', 'TEST_POI_A']);
      expect(s26.planned.map((v) => v.place.id), ['TEST_EXP_A']);
      expect(s26.visited.map((v) => v.place.id), ['TEST_EXP_B']);
      expect(s26.expenses.map((e) => e.id), [23, 7]);
      expect(s26.budgetCents, 50001);
      expect(s26.voiceGuidance, isTrue);
      await s26.addExpense(valueCents: 1, description: 'novo');
      expect(s26.expenses.first.id, 91);
      await s26.close();
      final s27 = await abrir(e2027);
      expect(s27.favorites, isEmpty);
      expect(s27.planned, isEmpty);
      expect(s27.expenses, isEmpty);
      expect(s27.budgetCents, isNull);
    });

    test('falha de migração: store indisponível, nada perdido', () async {
      await createLegacyFixture(dbPath);
      final before = await raw();
      final c = coordinator(preparation(
        migrator: () => UserDatabaseV1Migrator(
          factory: databaseFactoryFfi,
          path: dbPath,
          afterStep: (s) async {
            if (s == V1Step.dropVisitasV0) throw StateError('falha injetada');
          },
        ),
      ));
      final s = storeFor(e2026, c);
      await s.load();
      expect(s.isLoaded, isFalse);
      expect(s.error, isA<UserDatabaseUnavailable>());
      await expectLater(
        s.toggleFavorite(exp094),
        throwsA(isA<MinhaFeiraUnavailableException>()),
      );
      expect(await raw(), before);
    });
  });

  group('coordenador único', () {
    /// Conta conexões simultâneas ao banco do visitante.
    late _CountingFactory counting;
    setUp(() => counting = _CountingFactory(databaseFactoryFfi, () => dbPath));

    test('sem abertura concorrente durante a preparação (criação e migração)', () async {
      for (final legado in [false, true]) {
        if (legado) {
          await File(dbPath).delete();
          for (final d in Directory(dir.path).listSync()) {
            if (d is Directory) await d.delete(recursive: true);
          }
          await createLegacyFixture(dbPath);
        }
        counting.reset();
        final c = coordinator(preparation(factory: counting));
        final s = MinhaFeiraStore.v1(editionId: e2026, openPrepared: c.open);
        await s.load();
        expect(s.isLoaded, isTrue, reason: '${s.error}');
        expect(counting.maxConcurrent, 1, reason: 'legado=$legado');
        // A conexão de uso só abriu depois da preparação concluída.
        expect(c.lastResult, isA<V1Ready>());
        await s.close();
      }
    });

    test('Future compartilhado: chamadas concorrentes, uma preparação', () async {
      var runs = 0;
      final gate = Completer<void>();
      final c = UserDatabaseCoordinator(
        factory: databaseFactoryFfi,
        databasePath: dbPath,
        preparation: ({bool manualRetry = false}) async {
          runs++;
          await gate.future;
          return preparation().run(manualRetry: manualRetry);
        },
      );
      final a = c.prepare();
      final b = c.prepare();
      expect(identical(a, b), isTrue);
      gate.complete();
      expect(await a, isA<V1Ready>());
      expect(await c.prepare(), isA<V1Ready>());
      expect(runs, 1);
    });

    test('um consumidor por vez; outro só depois do fechamento', () async {
      final c = coordinator();
      final s1 = await abrir(e2026, c);
      final s2 = storeFor(e2027, c);
      await s2.load();
      expect((s2.error as UserDatabaseUnavailable).block.codigo, 'emUso');
      await s1.close();
      final s3 = await abrir(e2027, c);
      expect(s3.isLoaded, isTrue);
    });

    test('bloqueio estrutural: só a ação manual prepara de novo', () async {
      await createLegacyFixture(dbPath);
      var useBadEdition = true;
      final c = coordinator(preparation(
        migrator: () => UserDatabaseV1Migrator(
          factory: databaseFactoryFfi,
          path: dbPath,
          editionId: useBadEdition ? 'X' : e2026,
        ),
      ));
      final first = await c.prepare();
      expect((first as V1Blocked).block.codigo, 'edicaoInvalida');
      useBadEdition = false;
      expect(identical(await c.prepare(), first), isTrue);
      final retried = await c.prepare(manualRetry: true);
      expect(retried, isA<V1Ready>(), reason: '$retried');
      expect((await abrir(e2026, c)).budgetCents, 50001);
    });
  });

  group('bloqueio 1: "tentar novamente" com o coordenador real', () {
    test('load falha → condição corrigida → retry prepara de novo e carrega', () async {
      await criarV0Fixture();
      var corrigido = false;
      final counting = _CountingFactory(databaseFactoryFfi, () => dbPath);
      final prep = UserDatabaseV1Preparation(
        factory: counting,
        databasePath: dbPath,
        backupDir: dir.path,
        markerStore: markers,
        // Falha determinística até a "correção" (edição fora do formato).
        migratorFactory: () => UserDatabaseV1Migrator(
          factory: counting,
          path: dbPath,
          editionId: corrigido ? e2026 : 'X',
        ),
      );
      final c = UserDatabaseCoordinator.forPreparation(prep);
      final s = storeFor(e2026, c);

      await s.load();
      expect(s.isLoaded, isFalse);
      expect(s.canRetry, isTrue, reason: '${s.error}');
      expect(c.preparationsStarted, 1);

      corrigido = true;
      // Chamadas simultâneas: dois retry do store e um prepare manual direto.
      await Future.wait([
        s.retry(),
        s.retry(),
        c.prepare(manualRetry: true),
      ]);
      expect(c.preparationsStarted, 2, reason: 'uma só nova preparação');
      expect(s.isLoaded, isTrue, reason: '${s.error}');
      expect(s.budgetCents, 50001);
      expect(counting.maxConcurrent, 1, reason: 'nunca duas conexões ao banco');
      expect(c.lastResult, isA<V1Ready>());
    });

    test('durante a nova preparação o resultado anterior não vale', () async {
      await criarV0Fixture();
      final gate = Completer<void>();
      var chamadas = 0;
      final c = UserDatabaseCoordinator(
        factory: databaseFactoryFfi,
        databasePath: dbPath,
        preparation: ({bool manualRetry = false}) async {
          chamadas++;
          if (chamadas == 1) {
            return const V1Blocked(V1Block('falhaEstrutural', 'x', manualRetryAllowed: true));
          }
          await gate.future;
          return preparation().run(manualRetry: manualRetry);
        },
      );
      expect(await c.prepare(), isA<V1Blocked>());
      final nova = c.prepare(manualRetry: true);
      expect(c.lastResult, isNull);
      expect(identical(c.prepare(manualRetry: true), nova), isTrue);
      gate.complete();
      expect(await nova, isA<V1Ready>());
      expect(chamadas, 2);
    });

    test('bloqueio sem ação manual: retry não prepara de novo', () async {
      var chamadas = 0;
      final c = UserDatabaseCoordinator(
        factory: databaseFactoryFfi,
        databasePath: dbPath,
        preparation: ({bool manualRetry = false}) async {
          chamadas++;
          return const V1Blocked(V1Block('marcadorInvalido', 'x'));
        },
      );
      final s = storeFor(e2026, c);
      await s.load();
      expect(s.canRetry, isFalse);
      await s.retry();
      await c.prepare(manualRetry: true);
      expect(chamadas, 1);
    });
  });

  group('M14: escrita esperando a preparação; fechamento durante ela', () {
    UserDatabaseCoordinator gated(Completer<void> gate) => UserDatabaseCoordinator(
      factory: databaseFactoryFfi,
      databasePath: dbPath,
      preparation: ({bool manualRetry = false}) async {
        await gate.future;
        return preparation().run(manualRetry: manualRetry);
      },
    );

    test('a escrita pedida durante a preparação espera e grava', () async {
      final gate = Completer<void>();
      final s = storeFor(e2026, gated(gate));
      final loading = s.load();
      expect(s.isPreparing, isTrue);
      final write = s.toggleFavorite(exp094);
      gate.complete();
      await loading;
      await write;
      expect(s.favorites.map((f) => f.id), ['EXP094']);
    });

    test('fechar durante a preparação: nada publicado, escrita falha, '
        'conexão fechada', () async {
      final gate = Completer<void>();
      final c = gated(gate);
      final s = storeFor(e2026, c);
      final loading = s.load();
      final write = s.toggleFavorite(exp094);
      await s.close();
      await expectLater(write, throwsA(isA<MinhaFeiraUnavailableException>()));
      gate.complete();
      await loading;
      expect(s.isLoaded, isFalse);
      // A conexão que o coordenador entregou tarde foi fechada pelo store:
      // um novo consumidor consegue abrir.
      final s2 = await abrir(e2026, c);
      expect(s2.favorites, isEmpty);
    });
  });

  group('regressão do Minha Feira no fluxo v1', () {
    test('favoritos alternam, POIs incluídos', () async {
      final s = await abrir(e2026);
      await s.toggleFavorite(exp094);
      await s.toggleFavorite(poi002);
      expect(s.favorites.map((f) => f.id), ['EXP094', 'POI002']);
      await s.toggleFavorite(exp094);
      expect(s.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isFalse);
    });

    test('visitas: lacunas, visitado, devolver ao fim, desfazer', () async {
      final s = await abrir(e2026);
      await s.addVisit(exp094);
      await s.addVisit(exp198);
      await s.addVisit(exp292);
      await s.addVisit(exp094); // repetido: ignorado
      await s.removeVisit('EXP198');
      await s.addVisit(exp198); // depois da maior (2), não da contagem
      expect(s.planned.map((v) => (v.place.id, v.order)),
          [('EXP094', 0), ('EXP292', 2), ('EXP198', 3)]);
      final before = s.planned.first;
      await s.setVisited('EXP094', true);
      expect(s.visited.map((v) => v.place.id), ['EXP094']);
      await s.restoreVisit('EXP094', visited: before.visited, order: before.order);
      expect(s.planned.first.place.id, 'EXP094');
      await s.setVisited('EXP094', true);
      await s.returnToPlanned('EXP094');
      expect(s.planned.last.place.id, 'EXP094');
    });

    test('gastos e orçamento: valores inválidos recusados antes de gravar', () async {
      final s = await abrir(e2026);
      await expectLater(s.addExpense(valueCents: 0, description: 'x'), throwsArgumentError);
      await expectLater(s.setBudget(-1), throwsArgumentError);
      await s.addExpense(valueCents: 250, description: 'Água');
      await s.addExpense(valueCents: 1000, expositor: exp292);
      expect(s.spentCents, 1250);
      expect(s.expenses.first.expositor?.id, 'EXP292');
      await s.removeExpense(s.expenses.first.id);
      expect(s.spentCents, 250);
      await s.setBudget(10000);
      expect(s.budgetCents, 10000);
    });

    test('persistência entre aberturas', () async {
      final c = coordinator();
      final s = await abrir(e2026, c);
      await s.toggleFavorite(exp094);
      await s.addExpense(valueCents: 5, description: 'x');
      await s.close();
      final again = await abrir(e2026, coordinator());
      expect(again.favorites.map((f) => f.id), ['EXP094']);
      expect(again.spentCents, 5);
    });
  });
}

/// Fábrica que conta conexões simultâneas a um caminho (sem alterar nada).
class _CountingFactory implements DatabaseFactory {
  _CountingFactory(this.inner, this.watched);

  final DatabaseFactory inner;
  final String Function() watched;
  final _open = <Database>[];
  int maxConcurrent = 0;

  void reset() {
    _open.clear();
    maxConcurrent = 0;
  }

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) async {
    final mine = p.normalize(path) == p.normalize(watched());
    if (mine) {
      _open.removeWhere((d) => !d.isOpen);
      // Conta antes da abertura: a nova conexão + as que seguem abertas.
      final now = _open.length + 1;
      if (now > maxConcurrent) maxConcurrent = now;
    }
    final db = await inner.openDatabase(path, options: options);
    if (mine) _open.add(db);
    return db;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('DatabaseFactory.${invocation.memberName}');
}
