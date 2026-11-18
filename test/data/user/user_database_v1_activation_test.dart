import 'dart:io';

import 'package:expogo/core/fair_edition.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/data/user/minha_feira_v1_activation.dart';
import 'package:expogo/data/user/user_database_backup.dart';
import 'package:expogo/data/user/user_database_inspector.dart';
import 'package:expogo/data/user/user_database_marker.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// F5.3 — o app operacional usa o fluxo v1 **só** pelo ponto de entrada
/// preparado ([MinhaFeiraV1Activation.createStore]), e a ativação funciona
/// como descrito. Só pastas temporárias.
void main() {
  setUpAll(sqfliteFfiInit);

  /// Símbolos que **montam ou executam** o fluxo v1. A interface pode
  /// conhecer o tipo do erro de indisponibilidade (`UserDatabaseUnavailable`)
  /// para mostrar a mensagem certa, mas não pode criar o fluxo.
  const v1Symbols = [
    'MinhaFeiraStore.v1',
    'MinhaFeiraV1Activation',
    'minha_feira_v1_activation.dart',
    'UserDatabaseCoordinator(',
    'UserDatabaseCoordinator.forPreparation',
    'UserDatabaseV1Preparation',
    'UserDatabaseV1Migrator',
    'user_database_v1_protocol.dart',
    'user_database_v1_migrator.dart',
  ];

  /// O único acesso permitido ao `main.dart`: o ponto de entrada preparado.
  const activationEntry = [
    'MinhaFeiraV1Activation',
    'minha_feira_v1_activation.dart',
  ];

  test('main.dart usa o fluxo v1 só pelo ponto de entrada preparado', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains("import 'data/user/minha_feira_v1_activation.dart';"));
    // App do comprador: aberto depois do boot, na edição ativa e **por
    // conta** (cada conta num banco só dela, pela mesma preparação v1).
    expect(main, contains('MinhaFeiraV1Activation.createStoreForAccount('));
    expect(main, contains('editionId: editionId,'));
    expect(main.contains('MinhaFeiraV1Activation.createStore('), isFalse);
    // O store legado não é mais criado pelo app.
    expect(main.contains('MinhaFeiraStore()'), isFalse);
    // Nada de montar o fluxo por fora da ativação preparada.
    for (final symbol in v1Symbols.where((s) => !activationEntry.contains(s))) {
      expect(main.contains(symbol), isFalse, reason: symbol);
    }
  });

  test('fora de lib/data/user, só o main.dart usa a ativação e nada monta o fluxo v1', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path.startsWith('lib/data/user/')) continue;
      final text = f.readAsStringSync();
      for (final symbol in v1Symbols) {
        if (path == 'lib/main.dart' && activationEntry.contains(symbol)) continue;
        if (text.contains(symbol)) offenders.add('$path: $symbol');
      }
    }
    expect(offenders, isEmpty);
  });

  group('com pasta temporária', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('expogo_ativ_'));
    tearDown(() async => dir.delete(recursive: true));
    String db() => p.join(dir.path, MinhaFeiraStore.fileName);

    MinhaFeiraStore legado() => MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(db()),
    );

    MinhaFeiraStore ativado() => MinhaFeiraV1Activation.createStore(
      databasesDir: () async => dir.path,
      factory: databaseFactoryFfi,
    );

    Future<UserDatabaseClass> classe() async {
      final d = await databaseFactoryFfi.openDatabase(db());
      try {
        return (await const UserDatabaseInspector().inspect(d)).classe;
      } finally {
        await d.close();
      }
    }

    MinhaFeiraStore daConta(String email) => MinhaFeiraV1Activation.createStoreForAccount(
      accountKey: MinhaFeiraV1Activation.accountKey(email),
      editionId: FairEdition.currentId,
      databasesDir: () async => dir.path,
      factory: databaseFactoryFfi,
    );

    test('POR CONTA: cada conta tem o próprio banco; uma nunca vê os dados da '
        'outra, e o arquivo do aparelho não é tocado', () async {
      // Dados de antes das contas, no arquivo do aparelho.
      final aparelho = legado();
      await aparelho.load();
      await aparelho.addExpense(valueCents: 999, description: 'Antigo');
      await aparelho.close();
      final antes = await File(db()).readAsBytes();

      final maria = daConta('Maria@Exemplo.com ');
      await maria.load();
      expect(maria.isLoaded, isTrue, reason: '${maria.error}');
      expect(maria.spentCents, 0, reason: 'conta nova começa vazia');
      await maria.addExpense(valueCents: 200000, description: 'DAYHOME');
      await maria.toggleFavorite(const SavedPlace(
          kind: SavedPlaceKind.expositor, id: 'EXP094', name: '5L TREVISAN'));
      await maria.close();

      final joao = daConta('joao@exemplo.com');
      await joao.load();
      expect(joao.isLoaded, isTrue, reason: '${joao.error}');
      expect(joao.spentCents, 0);
      expect(joao.favorites, isEmpty);
      await joao.close();

      // A Maria volta (mesmo e-mail, outra caixa): os dados dela estão lá.
      final mariaDeNovo = daConta('maria@exemplo.com');
      await mariaDeNovo.load();
      expect(mariaDeNovo.spentCents, 200000);
      expect(mariaDeNovo.favorites.map((f) => f.id), ['EXP094']);
      await mariaDeNovo.close();

      // O e-mail não aparece no disco; cada conta numa pasta própria.
      final contas = Directory(p.join(dir.path, MinhaFeiraV1Activation.accountsDirName))
          .listSync().map((e) => p.basename(e.path)).toList();
      expect(contas, hasLength(2));
      for (final nome in contas) {
        expect(nome, matches(RegExp(r'^[0-9a-f]{64}$')));
      }
      // O banco do aparelho continua byte a byte igual.
      expect(await File(db()).readAsBytes(), antes);
    });

    test('o fluxo legado continua criando o v0 (sem edição, sem marcador)', () async {
      final s = legado();
      await s.load();
      expect(s.isLoaded, isTrue);
      expect(s.editionId, isNull);
      await s.toggleFavorite(
        const SavedPlace(kind: SavedPlaceKind.expositor, id: 'EXP094', name: 'x'),
      );
      await s.setBudget(500);
      await s.close();
      expect(await classe(), UserDatabaseClass.v0Completo);
      expect(
        Directory(p.join(dir.path, UserDatabaseBackup.stagingParentName)).existsSync(),
        isFalse,
      );
    });

    test('ATIVAÇÃO: app atual com dados → app ativado migra e mostra os mesmos dados', () async {
      // 1. O visitante usa o app atual (v0).
      final antes = legado();
      await antes.load();
      await antes.toggleFavorite(const SavedPlace(
        kind: SavedPlaceKind.expositor, id: 'EXP094', name: '5L TREVISAN'));
      await antes.addVisit(const SavedPlace(
        kind: SavedPlaceKind.expositor, id: 'EXP198', name: 'BEST KAZA'));
      await antes.addExpense(valueCents: 1500, description: 'Café');
      await antes.setBudget(50000);
      await antes.setVoiceGuidance(true);
      await antes.close();

      // 2. Primeira abertura do app ativado.
      final depois = ativado();
      expect(depois.editionId, FairEdition.currentId);
      await depois.load();
      expect(depois.isLoaded, isTrue, reason: '${depois.error}');
      expect(depois.favorites.map((f) => f.id), ['EXP094']);
      expect(depois.planned.map((v) => v.place.id), ['EXP198']);
      expect(depois.spentCents, 1500);
      expect(depois.budgetCents, 50000);
      expect(depois.voiceGuidance, isTrue);
      await depois.close();

      // 3. Estado no disco: v1, backup oficial e marcador pronto; nenhuma
      //    pasta tentativa_* sobrando.
      expect(await classe(), UserDatabaseClass.v1Completo);
      expect(
        Directory(p.join(dir.path, UserDatabaseBackup.containerName)).existsSync(),
        isTrue,
      );
      final marker = await InstallationMarkerStore(
        p.join(dir.path, UserDatabaseBackup.stagingParentName),
      ).read();
      expect((marker as MarkerValid).marker.estado, MarkerState.pronto);
      final restos = Directory(p.join(dir.path, UserDatabaseBackup.stagingParentName))
          .listSync()
          .map((e) => p.basename(e.path))
          .where((n) => n.startsWith('tentativa_'));
      expect(restos, isEmpty);

      // 4. Aberturas seguintes: nada a migrar.
      final outra = ativado();
      await outra.load();
      expect(outra.favorites.map((f) => f.id), ['EXP094']);
      await outra.close();
    });

    test('REVERSÃO: o app antigo sobre um banco já migrado lê, mas não grava', () async {
      // Fundamenta o plano de reversão: voltar só o main.dart (ou o APK)
      // depois da migração NÃO restaura o funcionamento.
      final antes = legado();
      await antes.load();
      await antes.toggleFavorite(const SavedPlace(
        kind: SavedPlaceKind.expositor, id: 'EXP094', name: '5L TREVISAN'));
      await antes.close();
      final ativ = ativado();
      await ativ.load();
      await ativ.close();

      final velho = legado();
      await velho.load();
      expect(velho.isLoaded, isTrue);
      expect(velho.favorites.map((f) => f.id), ['EXP094']);
      await expectLater(
        velho.toggleFavorite(const SavedPlace(
          kind: SavedPlaceKind.poi, id: 'POI002', name: 'Praça')),
        throwsA(isA<MinhaFeiraWriteException>()),
      );
      await expectLater(
        velho.addExpense(valueCents: 100, description: 'x'),
        throwsA(isA<MinhaFeiraWriteException>()),
      );
      await velho.close();
      // O banco continua v1 válido: a falha do app antigo não o corrompe.
      expect(await classe(), UserDatabaseClass.v1Completo);
    });
  });
}
