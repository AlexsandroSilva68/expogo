@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/expositores/expositor_details_screen.dart';
import 'package:expogo/features/map/route_planning_map_screen.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:expogo/features/place_selection/origin_selection_screen.dart';
import 'package:expogo/features/route/recommended_route_screen.dart';
import 'package:expogo/features/search/global_search_panel.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fluxo completo da busca global (F5.2), feita na própria Home, no app em
/// abas, sobre a base real: Busca → Resultado → Detalhes → "Criar rota até
/// aqui" → Origem → Voltar / "Trocar o destino" (de volta à Home com a busca
/// e o termo) — e a viagem em curso preservada enquanto o visitante só
/// pesquisa.
void main() {
  late BaseEspacialLoadResult realLoad;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    String read(String n) => File('assets/base_espacial/$n').readAsStringSync();
    realLoad = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      edgeGeometryCsv: read('arestas_geometria.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
    );
  });

  /// Deixa o I/O real (SQLite via FFI) terminar e as transições acabarem.
  /// Pumps com tempo, e não `pumpAndSettle`: enquanto o I/O não volta, o
  /// indicador de carregamento anima sem parar.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  /// Desmonta o app e deixa o I/O pendente terminar ANTES de fechar os
  /// bancos no tearDown — senão o fechamento espera telas ainda montadas.
  Future<void> desmonta(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Future<(NavigationSessionController, MinhaFeiraStore)> boot(
    WidgetTester tester,
  ) async {
    late NavigationSessionController controller;
    late MinhaFeiraStore store;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('expogo_f52_');
      addTearDown(() => dir.delete(recursive: true));
      controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(p.join(dir.path, 'e.db')),
        loader: _PrebuiltLoader(realLoad),
      );
      await controller.initialize();
      store = MinhaFeiraStore(
        openDatabase: () =>
            databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
      );
      await store.load();
    });
    addTearDown(
      () => tester.runAsync(() async {
        await store.close();
        await controller.database?.close();
      }),
    );
    return (controller, store);
  }

  Widget app(NavigationSessionController c, MinhaFeiraStore s) => MaterialApp(
    theme: ExpoGoTheme.light(),
    builder: (context, child) =>
        ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
    home: AppShell(controller: c),
  );

  Future<void> busca(WidgetTester tester, String termo) async {
    await tester.tap(find.byKey(const Key('home-search')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('home-search-campo')), termo);
    await settle(tester);
  }

  final todas = find.byType(GlobalSearchPanel, skipOffstage: false);

  testWidgets('expositor pela busca → detalhes → "Criar rota até aqui": abre '
      'o mapa em modo de planejamento com o destino preenchido; voltar do '
      'mapa volta à busca, sem duplicar nem passar pela escolha da origem', (
    tester,
  ) async {
    final (controller, store) = await boot(tester);
    await tester.pumpWidget(app(controller, store));
    await settle(tester);

    await busca(tester, 'bonatto');
    await tester.tap(find.text('BONATTO PRESENTES'));
    await settle(tester);
    expect(find.byType(ExpositorDetailsScreen), findsOneWidget);

    await tester.tap(find.byKey(const Key('detalhes-criar-rota')));
    await settle(tester);
    expect(find.byType(ExpositorDetailsScreen), findsNothing);
    expect(find.byType(RoutePlanningMapScreen), findsOneWidget);
    expect(find.byType(OriginSelectionScreen), findsNothing);
    expect(controller.destination?.id, 'expositor:EXP292');
    expect(controller.origin, isNull);
    expect(find.text('Seu local'), findsOneWidget);
    expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    expect(todas, findsOneWidget, reason: 'a busca continua por baixo');

    // Voltar do mapa: a busca, com o termo e o resultado; a seleção
    // abandonada não fica pendurada no controller.
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(RoutePlanningMapScreen), findsNothing);
    expect(find.byType(GlobalSearchPanel), findsOneWidget);
    expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    expect(controller.destination, isNull);

    // De novo: um mapa só, nenhuma busca duplicada.
    await tester.tap(find.text('BONATTO PRESENTES'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('detalhes-criar-rota')));
    await settle(tester);
    expect(find.byType(RoutePlanningMapScreen), findsOneWidget);
    expect(todas, findsOneWidget, reason: 'nenhuma busca duplicada');
    await desmonta(tester);
  });

  testWidgets('abrir, usar e fechar a busca NÃO encerra a viagem em curso; '
      'só "Rotas" começa uma nova', (tester) async {
    final (controller, store) = await boot(tester);
    await tester.pumpWidget(app(controller, store));
    await settle(tester);

    // Viagem em curso: origem, destino e rota calculada.
    final catalog = controller.placeCatalog!;
    final origem = (await tester.runAsync(
      () => catalog.crossingOf(rua: 'Rua 10', avenida: 'Avenida G'),
    ))!.asOriginPlace;
    final destino = (await tester.runAsync(catalog.listExpositores))!
        .singleWhere((p) => p.technicalId == 'EXP292');
    await tester.runAsync(() async {
      await controller.selectOrigin(origem);
      await controller.selectDestination(destino);
      await controller.calculateRoute();
    });
    final rota = controller.route;
    expect(rota, isNotNull);

    // Pesquisar, favoritar um POI e fechar a busca.
    await busca(tester, 'praca');
    await tester.tap(find.text('Praça de Alimentação'));
    await settle(tester);
    // A gravação é I/O real: o toque acontece fora do tempo simulado, senão
    // a fila de escrita do armazenamento nunca anda.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('busca-acao-favoritos')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(tester);
    expect(store.isFavorite(SavedPlaceKind.poi, 'POI002'), isTrue);
    await tester.tapAt(const Offset(10, 10)); // fecha a folha de ações
    await settle(tester);
    await tester.tap(
      find.byKey(const Key('home-search-fechar')),
    ); // fecha a busca
    await settle(tester);
    expect(find.byType(GlobalSearchPanel), findsNothing);

    expect(controller.origin, origem);
    expect(controller.destination, destino);
    expect(controller.route, same(rota));

    // "Rotas" num resultado: aí sim, rota nova (a origem é perguntada).
    await busca(tester, 'rua 9');
    await tester.tap(find.text('Rua 9 × Avenida D'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('busca-acao-rotas')));
    await settle(tester);
    expect(controller.origin, isNull);
    expect(controller.destination?.type, PlaceType.crossing);
    expect(controller.route, isNull);
    expect(find.byType(OriginSelectionScreen), findsOneWidget);
    expect(todas, findsOneWidget);
    await desmonta(tester);
  });

  testWidgets('pela navegação real: busca → "Rotas" → origem escolhida na '
      'tela → rota recomendada → "Trocar o destino" volta à busca', (
    tester,
  ) async {
    final (controller, store) = await boot(tester);
    await tester.pumpWidget(app(controller, store));
    await settle(tester);

    await busca(tester, 'rua 9');
    await tester.tap(find.text('Rua 9 × Avenida D'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('busca-acao-rotas')));
    await settle(tester);
    expect(find.byType(OriginSelectionScreen), findsOneWidget);

    // Origem pela interface: Rua ou Avenida → Rua 10 → Avenida G.
    await tester.tap(find.text('Rua ou Avenida'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Rua 10');
    await settle(tester);
    // Primeira etapa (padrão de duas etapas): a Rua 10 na lista de ruas.
    await tester.tap(find.byKey(const Key('via-Rua 10')));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('Avenida G'),
      ),
    );
    await settle(tester);
    expect(find.byType(RecommendedRouteScreen), findsOneWidget);
    expect(controller.destination?.displayName, 'Rua 9 × Avenida D');

    await tester.tap(find.byTooltip('Trocar o destino'));
    await settle(tester);
    expect(find.byType(RecommendedRouteScreen), findsNothing);
    expect(find.byType(GlobalSearchPanel), findsOneWidget);
    expect(find.text('Rua 9 × Avenida D'), findsOneWidget); // termo preservado
    expect(
      find.byType(DestinationSelectionScreen, skipOffstage: false),
      findsNothing,
    );
    expect(todas, findsOneWidget);
    await desmonta(tester);
  });

  testWidgets('seguindo uma rota (navegação iniciada): "Rotas" pede '
      'confirmação; "Manter rota atual" preserva origem, destino, rota e '
      'checkpoints; "Iniciar nova rota" substitui sem sessão concorrente', (
    tester,
  ) async {
    final (controller, store) = await boot(tester);
    await tester.pumpWidget(app(controller, store));
    await settle(tester);

    final catalog = controller.placeCatalog!;
    final origem = (await tester.runAsync(
      () => catalog.crossingOf(rua: 'Rua 10', avenida: 'Avenida G'),
    ))!.asOriginPlace;
    final destino = (await tester.runAsync(catalog.listExpositores))!
        .singleWhere((p) => p.technicalId == 'EXP292');
    await tester.runAsync(() async {
      await controller.selectOrigin(origem);
      await controller.selectDestination(destino);
      await controller.calculateRoute();
    });
    controller.startNavigation();
    final rota = controller.route;
    final sessao = controller.checkpointSession;
    expect(sessao, isNotNull);

    final confirmacao = find.text(
      'Você já está seguindo uma rota. Deseja substituí-la pelo novo destino?',
    );
    Future<void> pedeRotaParaRua9() async {
      await tester.tap(find.text('Rua 9 × Avenida D'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('busca-acao-rotas')));
      await settle(tester);
      expect(confirmacao, findsOneWidget);
    }

    await busca(tester, 'rua 9');
    await pedeRotaParaRua9();
    await tester.tap(find.text('Manter rota atual'));
    await settle(tester);
    expect(confirmacao, findsNothing);
    expect(controller.origin, origem);
    expect(controller.destination, destino);
    expect(controller.route, same(rota));
    expect(controller.checkpointSession, same(sessao));
    expect(find.byType(OriginSelectionScreen), findsNothing);
    expect(find.byType(GlobalSearchPanel), findsOneWidget);

    await pedeRotaParaRua9();
    await tester.tap(find.text('Iniciar nova rota'));
    await settle(tester);
    expect(controller.checkpointSession, isNull);
    expect(controller.route, isNull);
    expect(controller.origin, isNull);
    expect(controller.destination?.displayName, 'Rua 9 × Avenida D');
    expect(find.byType(OriginSelectionScreen), findsOneWidget);
    expect(todas, findsOneWidget);
    await desmonta(tester);
  });
}

class _PrebuiltLoader extends BaseEspacialLoader {
  final BaseEspacialLoadResult result;

  const _PrebuiltLoader(this.result);

  @override
  Future<BaseEspacialLoadResult> loadFromAssets() async => result;

  @override
  Future<String> computeAssetsFingerprint() async => 'fp-f52';
}
