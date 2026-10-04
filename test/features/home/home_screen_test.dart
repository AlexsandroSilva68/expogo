import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/core/design/expogo_wordmark.dart';
import 'package:expogo/features/home/home_screen.dart';
import 'package:expogo/features/map/explore_map_screen.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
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

  for (final (nome, chave, aba) in [
    ('a busca', 'home-search', DestinationTab.expositores),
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
