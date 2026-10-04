import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/base_espacial/catalogo_rows.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/expositores/expositor_details_screen.dart';
import 'package:expogo/features/expositores/expositores_screen.dart';
import 'package:expogo/features/home/home_screen.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/more/more_screen.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// App em abas da segunda rodada: Início | Minha feira | Expositores |
/// Mais (o mapa não é aba — abre pela Home e é o centro da rota).
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<MinhaFeiraStore> storeEmMemoria(WidgetTester tester) async {
    final store = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
    );
    await tester.runAsync(store.load);
    return store;
  }

  Widget comApp(Widget home, {MinhaFeiraStore? store}) {
    final link = AppShellLink();
    return MaterialApp(
      theme: ExpoGoTheme.light(),
      builder: (context, child) =>
          ExpoGoAppScope(link: link, store: store, child: child!),
      home: home,
    );
  }

  testWidgets('quatro abas: Início, Minha feira, Expositores e Mais — sem '
      'aba Mapa', (tester) async {
    await tester.pumpWidget(
      comApp(AppShell(controller: NavigationSessionController())),
    );
    await tester.pumpAndSettle();
    final shell = tester.state<AppShellState>(find.byType(AppShell));

    for (final aba in ['Início', 'Minha feira', 'Expositores', 'Mais']) {
      expect(find.byKey(Key('tab-$aba')), findsOneWidget, reason: aba);
    }
    expect(find.byKey(const Key('tab-Mapa')), findsNothing);
    expect(shell.currentTab, 0);
    expect(find.byType(HomeScreen), findsOneWidget);

    for (final (i, aba, tela) in [
      (1, 'Minha feira', MinhaFeiraScreen),
      (2, 'Expositores', ExpositoresScreen),
      (3, 'Mais', MoreScreen),
      (0, 'Início', HomeScreen),
    ]) {
      await tester.tap(find.byKey(Key('tab-$aba')));
      await tester.pumpAndSettle();
      expect(shell.currentTab, i, reason: aba);
      expect(find.byType(tela), findsOneWidget, reason: aba);
    }
  });

  testWidgets('a busca da Home abre a escolha do destino dentro da aba '
      'Início (barra visível); voltar à Home limpa o fluxo', (tester) async {
    await tester.pumpWidget(
      comApp(AppShell(controller: NavigationSessionController())),
    );
    await tester.pumpAndSettle();
    final shell = tester.state<AppShellState>(find.byType(AppShell));

    shell.startRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsOneWidget);
    expect(find.byKey(const Key('tab-Início')), findsOneWidget);

    shell.goHome();
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('Mais: como funciona, acessibilidade, orientação por voz e '
      'sobre — a chave de voz é guardada', (tester) async {
    final store = await storeEmMemoria(tester);
    await tester.pumpWidget(comApp(const MoreScreen(), store: store));
    await tester.pumpAndSettle();

    for (final item in ['Como funciona', 'Acessibilidade', 'Sobre o ExpoGo']) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    expect(find.text('Orientação por voz'), findsOneWidget);
    for (final ausente in ['Favoritos', 'Minhas visitas', 'Meus gastos']) {
      expect(find.text(ausente), findsNothing, reason: ausente);
    }

    expect(store.voiceGuidance, isFalse);
    await tester.runAsync(() => store.setVoiceGuidance(true));
    await tester.pumpAndSettle();
    final chave = tester.widget<SwitchListTile>(
      find.byKey(const Key('mais-orientacao-voz')),
    );
    expect(chave.value, isTrue);
  });

  testWidgets('Acessibilidade não promete navegação autônoma completa', (
    tester,
  ) async {
    await tester.pumpWidget(comApp(const MoreScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acessibilidade'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('ainda não oferece navegação autônoma completa'),
      findsOneWidget,
    );
  });

  testWidgets('detalhes do expositor: só dados reais; ações reais', (
    tester,
  ) async {
    final store = await storeEmMemoria(tester);
    await tester.pumpWidget(
      comApp(
        ExpositorDetailsScreen(
          load: () async => const ExpositorCatalogRow(
            idExpositor: 'EXP094',
            nome: '5L TREVISAN',
            categoria: 'Decoração',
            regiao: 'Sul / Centro-Leste',
            referenciaProxima: 'Cruzamento Rua 7 × Avenida L',
          ),
        ),
        store: store,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('5L TREVISAN'), findsOneWidget);
    expect(find.text('EXP094'), findsOneWidget);
    expect(find.text('Decoração'), findsOneWidget);
    expect(find.text('Sul / Centro-Leste'), findsOneWidget);
    expect(find.text('Cruzamento Rua 7 × Avenida L'), findsOneWidget);
    expect(find.byType(Image), findsNothing, reason: 'a base não tem foto');

    await tester.tap(find.byKey(const Key('detalhes-visitas')));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(store.isInVisits('EXP094'), isTrue);
    expect(find.text('Nas minhas visitas'), findsOneWidget);
  });
}
