import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_dimensions.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/core/design/expogo_wordmark.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/home/home_screen.dart';
import 'package:expogo/features/map/explore_map_screen.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:expogo/features/search/global_search_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Início — "Eu sei onde quero ir." Busca e atalhos começam a rota pelo
/// destino; o cartão da planta abre o mapa; nada de "Planeje sua visita".
void main() {
  Widget app(
    NavigationSessionController controller, {
    List<NavigatorObserver> observers = const [],
  }) => MaterialApp(
    theme: ExpoGoTheme.light(),
    navigatorObservers: observers,
    home: HomeScreen(controller: controller, mapPlan: null),
  );

  testWidgets('marca, mensagem, busca, três atalhos e o cartão da planta', (
    tester,
  ) async {
    await tester.pumpWidget(app(NavigationSessionController()));
    await tester.pumpAndSettle();

    expect(find.byType(ExpoGoWordmark), findsOneWidget);
    expect(
      find.text('Navegue pela feira\ncom mais facilidade'),
      findsOneWidget,
    );
    expect(find.text('Para onde você quer ir?'), findsOneWidget);
    expect(find.text('Expositores'), findsOneWidget);
    expect(find.text('Ruas e\navenidas'), findsOneWidget);
    expect(find.text('Pontos de\ninteresse'), findsOneWidget);
    expect(find.text('Explore a planta da feira'), findsOneWidget);
  });

  testWidgets('a Home NÃO tem "Planeje sua visita" nem atalhos de Minha '
      'feira', (tester) async {
    await tester.pumpWidget(app(NavigationSessionController()));
    await tester.pumpAndSettle();
    for (final ausente in [
      'Planeje sua visita',
      'Meus favoritos',
      'Minhas visitas',
      'Meus gastos',
      'Favoritos',
      'Perto de você',
      'Promoções',
    ]) {
      expect(find.text(ausente), findsNothing, reason: ausente);
    }
    expect(find.textContaining(' km'), findsNothing);
    expect(find.textContaining('metros'), findsNothing);
    expect(find.textContaining(' min'), findsNothing);
  });

  group('Busca na própria Home (F5.2)', () {
    const bonatto = Place(
      id: 'expositor:EXP292',
      type: PlaceType.expositor,
      displayName: 'BONATTO PRESENTES',
      technicalId: 'EXP292',
      locationLabel: 'Cruzamento Rua 2 × Avenida D',
    );
    Widget homeComBusca(List<NavigatorObserver> observers) => MaterialApp(
      theme: ExpoGoTheme.light(),
      navigatorObservers: observers,
      home: HomeScreen(
        controller: NavigationSessionController(),
        mapPlan: null,
        searchPlaces: () async => [bonatto],
      ),
    );
    final campo = find.byKey(const Key('home-search-campo'));

    testWidgets('tocar na barra a torna editável, com foco e teclado, SEM '
        'abrir outra tela', (tester) async {
      final observer = _PushCountingObserver();
      await tester.pumpWidget(homeComBusca([observer]));
      await tester.pumpAndSettle();
      final antes = observer.pushes.length;

      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();

      expect(observer.pushes.length, antes, reason: 'nenhuma tela nova');
      expect(campo, findsOneWidget);
      final editavel = tester.widget<EditableText>(
        find.descendant(of: campo, matching: find.byType(EditableText)),
      );
      expect(editavel.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      // Sem termo, a Home continua inteira e visível.
      expect(find.byKey(const Key('home-shortcut-ruas')), findsOneWidget);
      expect(find.text('Explore a planta da feira'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('o campo não herda contorno do tema: sem borda interna, '
        'focado ou não — a barra branca é a única moldura', (tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();

      // Decoração EFETIVA (já com os padrões do tema aplicados pelo
      // TextField): o tema do app define contornos para os campos.
      InputDecorator decorador() => tester.widget<InputDecorator>(
        find.descendant(of: campo, matching: find.byType(InputDecorator)),
      );
      void semContorno() {
        final d = decorador().decoration;
        for (final borda in [
          d.border,
          d.enabledBorder,
          d.focusedBorder,
          d.disabledBorder,
        ]) {
          expect(borda, InputBorder.none);
        }
        expect(d.filled, isFalse, reason: 'sem segundo fundo dentro da barra');
      }

      expect(decorador().isFocused, isTrue);
      semContorno();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();
      semContorno();
      // Cursor visível e o "×" à direita, como antes.
      final editavel = tester.widget<EditableText>(
        find.descendant(of: campo, matching: find.byType(EditableText)),
      );
      expect(editavel.showCursor, isNot(false));
      expect(find.byKey(const Key('home-search-fechar')), findsOneWidget);

      // Sem foco (ex.: depois de ir à origem): também sem contorno cinza.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(decorador().isFocused, isFalse);
      semContorno();
    });

    testWidgets('digitar mostra as sugestões logo abaixo da barra, sobre o '
        'conteúdo, sem substituir a Home', (tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();

      expect(find.byType(GlobalSearchPanel), findsOneWidget);
      expect(find.text('BONATTO PRESENTES'), findsOneWidget);
      expect(find.text('Cruzamento Rua 2 × Avenida D'), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('BONATTO PRESENTES')).dy,
        greaterThan(tester.getBottomLeft(campo).dy),
        reason: 'as sugestões ficam abaixo da barra',
      );
    });

    testWidgets('fechar a busca restaura a Home normal', (tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-search-fechar')));
      await tester.pumpAndSettle();
      expect(campo, findsNothing);
      expect(find.byKey(const Key('home-search')), findsOneWidget);
      expect(find.text('Para onde você quer ir?'), findsOneWidget);
      expect(find.text('BONATTO PRESENTES'), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byKey(const Key('home-shortcut-pois')), findsOneWidget);
    });

    testWidgets('Voltar do Android fecha primeiro a busca, sem sair da Home', (
      tester,
    ) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(campo, findsNothing);
      expect(find.text('BONATTO PRESENTES'), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(const Key('home-search')), findsOneWidget);
    });

    /// Retângulos da barra (o Material que contém o campo) e das sugestões
    /// — já com a transformação da camada que as prende à barra.
    Rect barra(WidgetTester tester) => tester.getRect(
      find.ancestor(of: campo, matching: find.byType(Material)).first,
    );
    Rect sugestoes(WidgetTester tester) =>
        tester.getRect(find.byKey(const Key('home-search-sugestoes')));

    void alinhadas(WidgetTester tester, {required double limiteInferior}) {
      final b = barra(tester), s = sugestoes(tester);
      expect(s.left, moreOrLessEquals(b.left), reason: 'mesma esquerda');
      expect(s.width, moreOrLessEquals(b.width), reason: 'mesma largura');
      expect(
        s.top,
        moreOrLessEquals(b.bottom + ExpoGoSpacing.xs),
        reason: 'logo abaixo da barra',
      );
      expect(s.height, greaterThan(0));
      expect(
        s.bottom,
        lessThanOrEqualTo(limiteInferior - ExpoGoSpacing.md + 0.5),
        reason: 'acima do teclado / do fim da área visível',
      );
    }

    Future<void> abreComTermo(WidgetTester tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();
      expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    }

    /// Tela de celular pequena (390 × 620), em que a Home precisa rolar.
    void telaPequena(WidgetTester tester) {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 620 * 3);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
    }

    testWidgets('as sugestões acompanham a barra ao rolar a Home, sem '
        'redigitar o termo', (tester) async {
      telaPequena(tester);
      await abreComTermo(tester);
      alinhadas(tester, limiteInferior: 620);
      final antes = barra(tester).top;

      // Rola arrastando pelo cabeçalho (acima da barra) e confere NO MEIO do
      // gesto, um único quadro depois de cada passo: posição medida no build
      // ficaria um quadro atrasada em relação à barra.
      final gesto = await tester.startGesture(
        tester.getCenter(find.text('Navegue pela feira\ncom mais facilidade')),
      );
      for (var i = 0; i < 4; i++) {
        await gesto.moveBy(const Offset(0, -20));
        await tester.pump();
        alinhadas(tester, limiteInferior: 620);
      }
      await gesto.up();
      await tester.pumpAndSettle();

      expect(barra(tester).top, lessThan(antes), reason: 'a Home rolou');
      alinhadas(tester, limiteInferior: 620);
      expect(
        tester.widget<TextField>(campo).controller!.text,
        'bon',
        reason: 'o termo não muda',
      );
      expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    });

    testWidgets('redimensionar a tela refaz a largura e a posição', (
      tester,
    ) async {
      telaPequena(tester);
      await abreComTermo(tester);
      final larguraAntes = sugestoes(tester).width;

      tester.view.physicalSize = const Size(600 * 3, 700 * 3);
      await tester.pumpAndSettle();

      expect(sugestoes(tester).width, greaterThan(larguraAntes));
      alinhadas(tester, limiteInferior: 700);
      expect(barra(tester).width, moreOrLessEquals(600 - 2 * 20));
    });

    testWidgets('com o teclado aberto, as sugestões terminam acima dele e '
        'continuam acessíveis', (tester) async {
      telaPequena(tester);
      await abreComTermo(tester);

      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
      await tester.pumpAndSettle();

      alinhadas(tester, limiteInferior: 620 - 300);
      final resultado = tester.getRect(find.text('BONATTO PRESENTES'));
      expect(resultado.bottom, lessThanOrEqualTo(620 - 300));
      expect(
        find.text('BONATTO PRESENTES').hitTestable(),
        findsOneWidget,
        reason: 'alcançável ao toque, fora do teclado',
      );

      // Teclado fechado: o painel volta a ocupar o espaço até o fim.
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      alinhadas(tester, limiteInferior: 620);
      expect(sugestoes(tester).bottom, greaterThan(620 - 300));
    });

    testWidgets('com as sugestões abertas, a Home mantém o layout embaixo', (
      tester,
    ) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      Rect atalho() => tester.getRect(
        find.byKey(const Key('home-shortcut-ruas'), skipOffstage: false),
      );
      final antes = atalho();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();
      expect(atalho(), antes, reason: 'nada da Home se mexe por baixo');
      await tester.tap(find.byKey(const Key('home-search-fechar')));
      await tester.pumpAndSettle();
      expect(atalho(), antes);
    });
  });

  // Os três atalhos NÃO mudam com a F5.2: continuam na escolha por categoria.
  for (final (nome, chave, aba) in [
    ('Expositores', 'home-shortcut-expositores', DestinationTab.expositores),
    ('Ruas e avenidas', 'home-shortcut-ruas', DestinationTab.ruas),
    ('Pontos de interesse', 'home-shortcut-pois', DestinationTab.pois),
  ]) {
    testWidgets('$nome abre a busca do DESTINO (aba $aba) exatamente uma vez', (
      tester,
    ) async {
      final observer = _PushCountingObserver();
      await tester.pumpWidget(
        app(NavigationSessionController(), observers: [observer]),
      );
      await tester.pumpAndSettle();
      final antes = observer.pushes.length;

      // Sem `pump()` depois do toque: o `didPush` é síncrono, e não pumpar
      // evita montar a tela seguinte (que consultaria o catálogo real).
      await tester.tap(find.byKey(Key(chave)));

      final novas = observer.pushes.skip(antes).toList();
      expect(novas, hasLength(1), reason: 'um toque, uma navegação');
      final tela = novas.single.builder(
        tester.element(find.byType(HomeScreen)),
      );
      expect(tela, isA<DestinationSelectionScreen>());
      expect((tela as DestinationSelectionScreen).initialTab, aba);
    });
  }

  testWidgets('"Explore a planta da feira" abre o mapa', (tester) async {
    final observer = _PushCountingObserver();
    await tester.pumpWidget(
      app(NavigationSessionController(), observers: [observer]),
    );
    await tester.pumpAndSettle();
    final antes = observer.pushes.length;

    await tester.tap(find.byKey(const Key('home-map-card')));

    final novas = observer.pushes.skip(antes).toList();
    expect(novas, hasLength(1));
    expect(
      novas.single.builder(tester.element(find.byType(HomeScreen))),
      isA<ExploreMapScreen>(),
    );
  });

  testWidgets('cabe em tela pequena com fonte ampliada', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.25;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: HomeScreen(
            controller: NavigationSessionController(),
            mapPlan: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'a Home precisa rolar em vez de estourar',
    );
  });
}

/// Registra as rotas empurradas, para afirmar objetivamente "exatamente
/// uma navegação" sem depender de montar a tela seguinte.
class _PushCountingObserver extends NavigatorObserver {
  final List<MaterialPageRoute<dynamic>> pushes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) pushes.add(route);
    super.didPush(route, previousRoute);
  }
}
