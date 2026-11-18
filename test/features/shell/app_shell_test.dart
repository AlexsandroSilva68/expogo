import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/base_espacial/catalogo_rows.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/expositores/expositor_details_screen.dart';
import 'package:expogo/features/expositores/expositores_screen.dart';
import 'package:expogo/features/home/home_screen.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/feed/feed_screen.dart';
import 'package:expogo/features/more/more_screen.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// App em abas: Início | Minha feira | Expositores | Novidades (o mapa não
/// é aba — abre pela Home e é o centro da rota). Conta e configurações
/// ficam no Perfil, pelo ícone no canto superior direito.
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

  testWidgets('sem login, Minha feira e Novidades pedem para entrar', (tester) async {
    await tester.pumpWidget(
      comApp(AppShell(controller: NavigationSessionController())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-Minha feira')));
    await tester.pumpAndSettle();
    expect(find.text('Entre para usar a Minha feira'), findsOneWidget);
    expect(find.byType(MinhaFeiraScreen), findsNothing);
    await tester.tap(find.byKey(const Key('tab-Novidades')));
    await tester.pumpAndSettle();
    expect(find.text('Entre para ver as novidades'), findsOneWidget);
    expect(find.byType(FeedScreen), findsNothing);
  });

  testWidgets('quatro abas: Início, Minha feira, Expositores e Novidades — sem '
      'aba Mapa nem Mais; o Perfil abre pelo ícone do topo', (tester) async {
    final logado = NavigationSessionController();
    logado.account.debugSignIn(email: 'maria@exemplo.com');
    await tester.pumpWidget(
      comApp(AppShell(controller: logado)),
    );
    await tester.pumpAndSettle();
    final shell = tester.state<AppShellState>(find.byType(AppShell));

    for (final aba in ['Início', 'Minha feira', 'Expositores', 'Novidades']) {
      expect(find.byKey(Key('tab-$aba')), findsOneWidget, reason: aba);
    }
    expect(find.byKey(const Key('tab-Mapa')), findsNothing);
    expect(find.byKey(const Key('tab-Mais')), findsNothing);
    expect(shell.currentTab, 0);
    expect(find.byType(HomeScreen), findsOneWidget);

    for (final (i, aba, tela) in [
      (1, 'Minha feira', MinhaFeiraScreen),
      (2, 'Expositores', ExpositoresScreen),
      (3, 'Novidades', FeedScreen),
      (0, 'Início', HomeScreen),
    ]) {
      await tester.tap(find.byKey(Key('tab-$aba')));
      await tester.pumpAndSettle();
      expect(shell.currentTab, i, reason: aba);
      expect(find.byType(tela), findsOneWidget, reason: aba);
      // O ícone de perfil fica só no topo da aba Início.
      expect(find.byKey(const Key('perfil')), aba == 'Início' ? findsOneWidget : findsNothing,
          reason: aba);
    }

    await tester.tap(find.byKey(const Key('perfil')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.byKey(const Key('perfil-conta')), findsOneWidget);
    // Logada: o cartão mostra a conta, não o convite para entrar.
    expect(find.text('maria@exemplo.com'), findsOneWidget);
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

  testWidgets('a barra "Para onde você quer ir?" vira o campo da busca na '
      'própria Home (F5.2): nenhuma tela nova; os atalhos não mudam', (
    tester,
  ) async {
    await tester.pumpWidget(
      comApp(AppShell(controller: NavigationSessionController())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-search-campo')), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(DestinationSelectionScreen), findsNothing);
    expect(find.byKey(const Key('tab-Início')), findsOneWidget);

    // Atalho: continua a escolha por categoria.
    await tester.tap(find.byKey(const Key('home-shortcut-ruas')));
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsOneWidget);
  });

  testWidgets('trocar de aba com a busca da Home aberta tira o foco e fecha o '
      'teclado; o termo fica; voltar não reabre o teclado (Minha feira, '
      'Expositores e Novidades)', (tester) async {
    await tester.pumpWidget(
      comApp(AppShell(controller: NavigationSessionController())),
    );
    await tester.pumpAndSettle();
    final campo = find.byKey(
      const Key('home-search-campo'),
      skipOffstage: false,
    );
    EditableText editavel() => tester.widget<EditableText>(
      find.descendant(
        of: campo,
        matching: find.byType(EditableText, skipOffstage: false),
        skipOffstage: false,
      ),
    );

    await tester.tap(find.byKey(const Key('home-search')));
    await tester.pumpAndSettle();
    await tester.enterText(campo, 'bon');
    await tester.pumpAndSettle();
    expect(editavel().focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    for (final aba in ['Minha feira', 'Expositores', 'Novidades']) {
      await tester.tap(find.byKey(Key('tab-$aba')));
      await tester.pumpAndSettle();
      expect(editavel().focusNode.hasFocus, isFalse, reason: aba);
      expect(tester.testTextInput.isVisible, isFalse, reason: aba);
      expect(
        tester.testTextInput.hasAnyClients,
        isFalse,
        reason: '$aba: o campo escondido não recebe digitação',
      );

      await tester.tap(find.byKey(const Key('tab-Início')));
      await tester.pumpAndSettle();
      expect(editavel().controller.text, 'bon', reason: aba);
      expect(editavel().focusNode.hasFocus, isFalse, reason: aba);
      expect(tester.testTextInput.isVisible, isFalse, reason: aba);

      // Retomar a busca: tocar na barra.
      await tester.tap(campo);
      await tester.pumpAndSettle();
      expect(editavel().focusNode.hasFocus, isTrue, reason: aba);
      expect(tester.testTextInput.isVisible, isTrue, reason: aba);
    }

    // Os atalhos continuam levando à escolha por categoria.
    await tester.tap(find.byKey(const Key('tab-Início')));
    await tester.pumpAndSettle();
    final atalho = find.byKey(const Key('home-search-fechar'));
    await tester.tap(atalho);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home-shortcut-expositores')));
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsOneWidget);
  });

  testWidgets('"Trocar o destino" com destino vindo da busca da Home volta à '
      'Home; sem essa marca, continua recomeçando pela escolha por categoria', (
    tester,
  ) async {
    await tester.pumpWidget(
      comApp(AppShell(controller: NavigationSessionController())),
    );
    await tester.pumpAndSettle();
    final shell = tester.state<AppShellState>(find.byType(AppShell));

    // Sem marca (rota começada por outra entrada): comportamento de antes.
    shell.backToSelection(destinationSelectionRouteName);
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsOneWidget);
    shell.goHome();
    await tester.pumpAndSettle();

    // Com a marca da busca da Home: fica na Home, sem tela duplicada.
    shell.noteDestinationFromHomeSearch();
    shell.backToSelection(destinationSelectionRouteName);
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);

    // Começar uma rota por um atalho desfaz a marca.
    shell.startRoute();
    await tester.pumpAndSettle();
    shell.goHome();
    await tester.pumpAndSettle();
    shell.backToSelection(destinationSelectionRouteName);
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsOneWidget);
  });

  testWidgets('Perfil: como funciona, acessibilidade, orientação por voz e '
      'sobre — a chave de voz é guardada', (tester) async {
    final store = await storeEmMemoria(tester);
    await tester.pumpWidget(comApp(const ProfileScreen(), store: store));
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

  testWidgets('Perfil: preferências (voz, velocidade, vibração); a feira vira '
      'rodapé discreto, sem item de configuração', (tester) async {
    final store = await storeEmMemoria(tester);
    await tester.pumpWidget(comApp(const ProfileScreen(), store: store));
    await tester.pumpAndSettle();
    expect(find.text('PREFERÊNCIAS'), findsOneWidget);
    expect(find.text('Edição da feira'), findsNothing);
    expect(find.text('Dados da feira'), findsNothing);
    expect(find.text('Velocidade da voz'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mais-velocidade-voz')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('velocidade-rapida')));
    await tester.pumpAndSettle();
    // A gravação no banco do visitante é IO real (sqflite ffi).
    for (var i = 0; i < 5 && store.voiceSpeed != VoiceSpeed.rapida; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
    }
    expect(store.voiceSpeed, VoiceSpeed.rapida);
    expect(find.text('Rápida'), findsOneWidget);

    await tester.runAsync(() => store.setVibrateOnConfirm(false));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byKey(const Key('mais-vibrar'))).value,
      isFalse,
    );
  });

  testWidgets('Acessibilidade não promete navegação autônoma completa', (
    tester,
  ) async {
    await tester.pumpWidget(comApp(const ProfileScreen()));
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
    // Nem código interno nem região: a referência real já localiza o stand.
    expect(find.textContaining('EXP094'), findsNothing);
    expect(find.text('Decoração'), findsOneWidget);
    expect(find.text('Sul / Centro-Leste'), findsNothing);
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
