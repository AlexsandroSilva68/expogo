import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/domain/catalog/crossing.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/expositores/expositor_details_screen.dart';
import 'package:expogo/features/place_selection/origin_selection_screen.dart';
import 'package:expogo/features/search/global_search_panel.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'search_host.dart';

/// Busca global da barra "Para onde você quer ir?" (F5.2). Dados
/// sintéticos injetados; a fonte real e os endereços reais são cobertos em
/// `test/data/repositories/place_catalog_test.dart`.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const bonatto = Place(
    id: 'expositor:EXP292',
    type: PlaceType.expositor,
    displayName: 'BONATTO PRESENTES',
    subtitle: 'Presentes',
    technicalId: 'EXP292',
    locationLabel: 'Cruzamento Rua 2 × Avenida D',
  );
  const carbono = Place(
    id: 'expositor:EXP900',
    type: PlaceType.expositor,
    displayName: 'CARBONO',
    technicalId: 'EXP900',
    locationLabel: 'Cruzamento Rua 11 × Avenida P',
  );
  const praca = Place(
    id: 'poi:POI002',
    type: PlaceType.poi,
    displayName: 'Praça de Alimentação',
    subtitle: 'FEIRA',
    technicalId: 'POI002',
    locationLabel: 'Rua 15, Rua 14 · Avenida H, Avenida I',
  );
  const wcSemRota = Place(
    id: 'wc:WC033',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 5 / Avenida J (oeste)',
    subtitle: 'PÚBLICA',
    technicalId: 'WC033',
    locationLabel: 'Rua 5 · Avenida J',
  );
  final rua9D = const Crossing(
    nodeId: 'X|Rua 9|Avenida D',
    rua: 'Rua 9',
    avenida: 'Avenida D',
  ).asOriginPlace;
  final lugares = [bonatto, carbono, praca, wcSemRota, rua9D];

  Future<MinhaFeiraStore> store(WidgetTester tester) async {
    final s = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
    );
    await tester.runAsync(s.load);
    addTearDown(() => tester.runAsync(s.close));
    return s;
  }

  Widget app(
    Widget Function(String query) panel, {
    MinhaFeiraStore? s,
    List<NavigatorObserver> observers = const [],
  }) => MaterialApp(
    theme: ExpoGoTheme.light(),
    navigatorObservers: observers,
    builder: (context, child) =>
        ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
    home: SearchHost(panel: panel),
  );

  Widget Function(String query) tela({
    Future<List<Place>> Function()? load,
    Future<void> Function(Place)? onSelect,
    void Function(BuildContext, Place, CreateRouteAction)? onOpenExpositor,
    bool Function()? hasActiveTrip,
    NavigationSessionController? controller,
  }) =>
      (query) => GlobalSearchPanel(
        controller: controller ?? NavigationSessionController(),
        query: query,
        loadPlaces: load ?? () async => lugares,
        onSelectDestination: onSelect ?? (_) async {},
        onOpenExpositor: onOpenExpositor ?? (_, _, _) {},
        isRoutable: (p) async => p.id != wcSemRota.id,
        hasActiveTrip: hasActiveTrip ?? () => false,
      );

  Future<void> digita(WidgetTester tester, String texto) async {
    await tester.enterText(find.byKey(const Key('busca-global-campo')), texto);
    await tester.pumpAndSettle();
  }

  testWidgets('sem termo, o painel não mostra nada (a Home aparece); sem '
      'abas', (tester) async {
    await tester.pumpWidget(app(tela()));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // Sem as pílulas de categoria da escolha por atalho.
    expect(find.text('Ruas e Avenidas'), findsNothing);
    expect(find.text('POIs'), findsNothing);
    await digita(tester, 'bon');
    expect(find.byType(ListTile), findsWidgets);
    await digita(tester, '');
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('uma busca só traz expositor, ponto de interesse e cruzamento, '
      'com sugestões enquanto digita', (tester) async {
    await tester.pumpWidget(app(tela()));
    await tester.pumpAndSettle();

    await digita(tester, 'bo');
    expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    expect(find.text('CARBONO'), findsOneWidget);

    await digita(tester, 'praca');
    expect(find.text('Praça de Alimentação'), findsOneWidget);

    await digita(tester, 'rua 9');
    expect(find.text('Rua 9 × Avenida D'), findsOneWidget);

    await digita(tester, 'zzz');
    expect(find.text('Nenhum resultado encontrado.'), findsOneWidget);
  });

  testWidgets('cada sugestão mostra só nome e endereço — nenhum id técnico', (
    tester,
  ) async {
    await tester.pumpWidget(app(tela()));
    await tester.pumpAndSettle();
    await digita(tester, 'a');
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect(tiles, isNotEmpty);
    for (final tile in tiles) {
      expect(tile.leading, isNull);
      expect(tile.trailing, isNull);
      expect(tile.title, isA<Text>());
      expect(tile.subtitle, isA<Text>());
    }
    for (final id in ['EXP292', 'EXP900', 'POI002', 'WC033', 'X|Rua 9']) {
      expect(find.textContaining(id), findsNothing, reason: id);
    }
    expect(find.text('Cruzamento Rua 2 × Avenida D'), findsOneWidget);
    expect(find.text('Cruzamento da Rua 9 com a Avenida D'), findsOneWidget);
    expect(find.text('Rua 15, Rua 14 · Avenida H, Avenida I'), findsOneWidget);
  });

  testWidgets('relevância: início do nome antes de parte do nome', (
    tester,
  ) async {
    await tester.pumpWidget(app(tela()));
    await tester.pumpAndSettle();
    await digita(tester, 'bon');
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('BONATTO PRESENTES'), lessThan(y('CARBONO')));
  });

  testWidgets('expositor: abre os detalhes que já existem, sem folha nova', (
    tester,
  ) async {
    Place? aberto;
    await tester.pumpWidget(
      app(tela(onOpenExpositor: (_, p, _) => aberto = p)),
    );
    await tester.pumpAndSettle();
    await digita(tester, 'bonatto');
    await tester.tap(find.text('BONATTO PRESENTES'));
    await tester.pumpAndSettle();
    expect(aberto, bonatto);
    expect(find.byKey(const Key('busca-acao-rotas')), findsNothing);
  });

  testWidgets('cruzamento: só "Rotas" — sem favoritos nem lista', (
    tester,
  ) async {
    final s = await store(tester);
    await tester.pumpWidget(app(tela(), s: s));
    await tester.pumpAndSettle();
    await digita(tester, 'rua 9');
    await tester.tap(find.text('Rua 9 × Avenida D'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('busca-acao-rotas')), findsOneWidget);
    expect(find.byKey(const Key('busca-acao-favoritos')), findsNothing);
    expect(find.textContaining('lista'), findsNothing);
    expect(find.textContaining('visitas'), findsNothing);
  });

  testWidgets('ponto de interesse: "Rotas" e "Favoritos" (que grava de '
      'verdade); sem "Adicionar na lista"', (tester) async {
    final s = await store(tester);
    await tester.pumpWidget(app(tela(), s: s));
    await tester.pumpAndSettle();
    await digita(tester, 'praca');
    await tester.tap(find.text('Praça de Alimentação'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('busca-acao-rotas')), findsOneWidget);
    expect(find.text('Adicionar aos favoritos'), findsOneWidget);
    expect(find.textContaining('visitas'), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('busca-acao-favoritos')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(s.isFavorite(SavedPlaceKind.poi, 'POI002'), isTrue);
    expect(find.text('Remover dos favoritos'), findsOneWidget);
  });

  testWidgets('sem armazenamento local, POI mostra só "Rotas"', (tester) async {
    await tester.pumpWidget(app(tela()));
    await tester.pumpAndSettle();
    await digita(tester, 'praca');
    await tester.tap(find.text('Praça de Alimentação'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('busca-acao-rotas')), findsOneWidget);
    expect(find.byKey(const Key('busca-acao-favoritos')), findsNothing);
  });

  testWidgets('ponto de interesse sem nó roteável: sem "Rotas", com a '
      'mensagem amigável', (tester) async {
    await tester.pumpWidget(app(tela()));
    await tester.pumpAndSettle();
    await digita(tester, 'banheiro');
    await tester.tap(find.text('Banheiro — Rua 5 / Avenida J (oeste)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('busca-acao-rotas')), findsNothing);
    expect(
      find.text('Este local ainda não está disponível para navegação.'),
      findsOneWidget,
    );
  });

  testWidgets('"Rotas" escolhe o destino e segue o fluxo existente: sem '
      'origem, pergunta "De onde você vai começar?"', (tester) async {
    final escolhidos = <Place>[];
    await tester.pumpWidget(
      app(tela(onSelect: (p) async => escolhidos.add(p))),
    );
    await tester.pumpAndSettle();
    await digita(tester, 'rua 9');
    await tester.tap(find.text('Rua 9 × Avenida D'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('busca-acao-rotas')));
    await tester.pumpAndSettle();
    expect(escolhidos, [rua9D]);
    expect(find.byType(OriginSelectionScreen), findsOneWidget);
  });

  testWidgets('destino recusado (sem nó roteável): mensagem, sem navegar', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(tela(onSelect: (p) async => throw PlaceNotRoutableException(p))),
    );
    await tester.pumpAndSettle();
    await digita(tester, 'rua 9');
    await tester.tap(find.text('Rua 9 × Avenida D'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('busca-acao-rotas')));
    await tester.pumpAndSettle();
    expect(
      find.text('Este local ainda não está disponível para navegação.'),
      findsOneWidget,
    );
    expect(find.byType(OriginSelectionScreen), findsNothing);
  });

  testWidgets('falha ao carregar: "Tentar novamente" recarrega', (
    tester,
  ) async {
    var chamadas = 0;
    await tester.pumpWidget(
      app(
        tela(
          load: () async {
            chamadas++;
            if (chamadas == 1) throw StateError('falha');
            return lugares;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await digita(tester, 'bon');
    expect(find.text('Não foi possível carregar as opções.'), findsOneWidget);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    expect(chamadas, 2);
  });
}
