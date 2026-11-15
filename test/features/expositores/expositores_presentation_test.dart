import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/base_espacial/catalogo_rows.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/common/favorite_button.dart';
import 'package:expogo/features/expositores/expositor_details_screen.dart';
import 'package:expogo/features/expositores/expositores_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// F5.2 — apresentação voltada ao visitante: os cartões da aba Expositores
/// mostram só iniciais, nome, categoria e favorito. O código interno
/// (`EXP001`) e a região saem da tela, mas continuam nos dados: a região
/// segue no filtro, e o código continua sendo a identidade do favorito.
void main() {
  setUpAll(sqfliteFfiInit);

  const rows = [
    ExpositorCatalogRow(
      idExpositor: 'EXP001',
      nome: '3UD PLASTIC',
      categoria: 'Utilidades',
      regiao: 'Norte / Leste',
      referenciaProxima: 'Rua 11 × Avenida P',
    ),
    ExpositorCatalogRow(
      idExpositor: 'EXP094',
      nome: '5L TREVISAN',
      categoria: 'Decoração',
      regiao: 'Central / Centro-Leste',
      referenciaProxima: 'Cruzamento Rua 7 × Avenida L',
    ),
  ];

  Future<MinhaFeiraStore> storeEmMemoria(WidgetTester tester) async {
    final store = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
    );
    await tester.runAsync(store.load);
    addTearDown(() => tester.runAsync(store.close));
    return store;
  }

  Widget comApp(Widget home, MinhaFeiraStore store) => MaterialApp(
    theme: ExpoGoTheme.light(),
    builder: (context, child) =>
        ExpoGoAppScope(link: AppShellLink(), store: store, child: child!),
    home: home,
  );

  Future<void> abrirLista(WidgetTester tester, MinhaFeiraStore store) async {
    await tester.pumpWidget(
      comApp(
        ExpositoresScreen(
          controller: NavigationSessionController(),
          loadRows: () async => rows,
        ),
        store,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('cartões: nome e categoria, sem código interno nem região', (
    tester,
  ) async {
    final store = await storeEmMemoria(tester);
    await abrirLista(tester, store);

    expect(find.text('3UD PLASTIC'), findsOneWidget);
    expect(find.text('Utilidades'), findsWidgets);
    expect(find.text('5L TREVISAN'), findsOneWidget);
    for (final interno in ['EXP001', 'EXP094']) {
      expect(find.textContaining(interno), findsNothing, reason: interno);
    }
    for (final regiao in ['Norte / Leste', 'Central / Centro-Leste']) {
      expect(find.text(regiao), findsNothing, reason: regiao);
    }
    // A região continua disponível como filtro.
    expect(find.byKey(const Key('filtro-regiao')), findsOneWidget);
  });

  testWidgets('favoritar pelo cartão grava o expositor certo (pelo código '
      'interno, que só não aparece)', (tester) async {
    final store = await storeEmMemoria(tester);
    await abrirLista(tester, store);

    final cartao = find.ancestor(
      of: find.text('5L TREVISAN'),
      matching: find.byType(InkWell),
    );
    final favorito = find.descendant(
      of: cartao.first,
      matching: find.byType(FavoriteButton),
    );
    await tester.runAsync(() async {
      await tester.tap(
        find.descendant(of: favorito, matching: find.byType(IconButton)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(store.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isTrue);
    expect(store.isFavorite(SavedPlaceKind.expositor, 'EXP001'), isFalse);
    expect(store.favorites.single.name, '5L TREVISAN');
  });

  testWidgets('filtro "Favoritos" mostra só os favoritados e acompanha a '
      'estrela', (tester) async {
    final store = await storeEmMemoria(tester);
    await tester.runAsync(() => store.toggleFavorite(const SavedPlace(
          kind: SavedPlaceKind.expositor,
          id: 'EXP094',
          name: '5L TREVISAN',
          category: 'Decoração',
        )));
    await abrirLista(tester, store);
    expect(find.text('3UD PLASTIC'), findsOneWidget);

    await tester.tap(find.byKey(const Key('filtro-favoritos')));
    await tester.pumpAndSettle();
    expect(find.text('5L TREVISAN'), findsOneWidget);
    expect(find.text('3UD PLASTIC'), findsNothing);
    expect(find.text('1 expositor encontrado'), findsOneWidget);

    // Desfavoritar com o filtro ligado tira o expositor da lista.
    await tester.runAsync(() => store.toggleFavorite(const SavedPlace(
          kind: SavedPlaceKind.expositor,
          id: 'EXP094',
          name: '5L TREVISAN',
          category: 'Decoração',
        )));
    await tester.pumpAndSettle();
    expect(find.text('5L TREVISAN'), findsNothing);
    expect(find.text('Nenhum favorito com esses filtros.'), findsOneWidget);

    await tester.tap(find.text('Limpar filtros'));
    await tester.pumpAndSettle();
    expect(find.text('3UD PLASTIC'), findsOneWidget);
  });

  testWidgets('ordenar: só por nome (A–Z, Z–A); nada de "Código"', (
    tester,
  ) async {
    final store = await storeEmMemoria(tester);
    await abrirLista(tester, store);

    await tester.tap(find.byKey(const Key('filtro-ordenar')));
    await tester.pumpAndSettle();
    expect(find.text('Nome (A–Z)'), findsOneWidget);
    expect(find.text('Nome (Z–A)'), findsOneWidget);
    expect(find.text('Código'), findsNothing);

    // Z–A funciona: 5L TREVISAN antes de 3UD PLASTIC.
    await tester.tap(find.text('Nome (Z–A)'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('3UD PLASTIC')).dy,
      greaterThan(tester.getTopLeft(find.text('5L TREVISAN')).dy),
    );
  });

  testWidgets('tocar no cartão abre os detalhes', (tester) async {
    final store = await storeEmMemoria(tester);
    await abrirLista(tester, store);
    await tester.tap(find.text('3UD PLASTIC'));
    await tester.pumpAndSettle();
    expect(find.byType(ExpositorDetailsScreen), findsOneWidget);
  });

  testWidgets('detalhes: sem código; região só quando falta a referência', (
    tester,
  ) async {
    final store = await storeEmMemoria(tester);
    Future<void> detalhes(ExpositorCatalogRow row) async {
      await tester.pumpWidget(
        comApp(ExpositorDetailsScreen(load: () async => row), store),
      );
      await tester.pumpAndSettle();
    }

    await detalhes(rows.first);
    expect(find.text('3UD PLASTIC'), findsOneWidget);
    expect(find.text('Utilidades'), findsOneWidget);
    expect(find.text('Rua 11 × Avenida P'), findsOneWidget);
    expect(find.textContaining('EXP001'), findsNothing);
    expect(find.text('Norte / Leste'), findsNothing);

    // Sem referência cadastrada, a região é a única pista: fica.
    await detalhes(
      const ExpositorCatalogRow(
        idExpositor: 'EXP777',
        nome: 'SEM REFERÊNCIA',
        categoria: 'Utilidades',
        regiao: 'Sul / Oeste',
        referenciaProxima: null,
      ),
    );
    expect(find.text('Sul / Oeste'), findsOneWidget);
    expect(find.textContaining('EXP777'), findsNothing);
  });
}
