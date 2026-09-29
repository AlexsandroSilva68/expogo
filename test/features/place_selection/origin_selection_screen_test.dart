import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/features/place_selection/crossing_origin_screen.dart';
import 'package:expogo/features/place_selection/expositor_origin_screen.dart';
import 'package:expogo/features/place_selection/origin_selection_screen.dart';
import 'package:expogo/features/place_selection/poi_origin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Onde você está?" — o passo que escolhe **a forma** de dizer a posição
/// (Fase 4.6A.1).
///
/// A tela deixou de ser uma lista das 885 referências filtrada por texto.
/// Aquele desenho misturava "qual lugar eu reconheço?" com "qual ponto
/// navegável representa minha posição?", e por isso buscar `ZEEK` trazia
/// pontos de estandes vizinhos cujo rótulo menciona ZEEK.
void main() {
  Widget app(Widget home) => MaterialApp(theme: ExpoGoTheme.light(), home: home);

  testWidgets('oferece as três formas de origem, sem id técnico', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(OriginSelectionScreen(controller: NavigationSessionController())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Onde você está?'), findsOneWidget);
    expect(find.text('Estou em um expositor'), findsOneWidget);
    expect(find.text('Estou em um ponto de interesse'), findsOneWidget);
    expect(find.text('Estou em uma rua ou avenida'), findsOneWidget);

    // Nada de id técnico nem de lista gigante de referências aqui.
    expect(find.textContaining('P|PA'), findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('cada forma encaminha para a etapa correspondente', (
    tester,
  ) async {
    final escolhas = <OriginKind>[];
    await tester.pumpWidget(
      app(
        OriginSelectionScreen(
          controller: NavigationSessionController(),
          onKindSelected: (_, kind) => escolhas.add(kind),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Estou em um expositor'));
    await tester.tap(find.text('Estou em um ponto de interesse'));
    await tester.tap(find.text('Estou em uma rua ou avenida'));

    expect(escolhas, [
      OriginKind.expositor,
      OriginKind.pointOfInterest,
      OriginKind.street,
    ]);
  });

  // Um teste por forma, cada um com a árvore recém-montada: depois de um
  // `tap` que empurra rota, a transição já começou e um segundo toque na
  // mesma árvore não chega mais ao cartão de baixo.
  for (final caso in [
    ('Estou em um expositor', isA<ExpositorOriginScreen>()),
    ('Estou em um ponto de interesse', isA<PoiOriginScreen>()),
    ('Estou em uma rua ou avenida', isA<CrossingOriginScreen>()),
  ]) {
    testWidgets('sem espião, "${caso.$1}" empurra a tela real — '
        'exatamente uma navegação', (tester) async {
      // Controller sem boot: a tela seguinte usaria o catálogo real, por
      // isso o teste inspeciona o widget que a rota constrói, sem montá-lo.
      final observer = _PushCountingObserver();
      await tester.pumpWidget(
        MaterialApp(
          theme: ExpoGoTheme.light(),
          navigatorObservers: [observer],
          home: OriginSelectionScreen(
            controller: NavigationSessionController(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final contexto = tester.element(find.byType(OriginSelectionScreen));
      // A rota raiz "/" também é um push: conta-se a partir daqui.
      final antes = observer.pushed.length;

      await tester.tap(find.text(caso.$1));

      expect(observer.pushed.length - antes, 1);
      expect(observer.pushed.last.builder(contexto), caso.$2);
    });
  }

  testWidgets('a tela cabe em tela pequena com fonte ampliada', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.25;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: OriginSelectionScreen(
            controller: NavigationSessionController(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Estou em um expositor'), findsOneWidget);
  });
}

/// Registra as rotas empurradas, para afirmar objetivamente "exatamente
/// uma navegação" sem depender de montar a tela de destino.
class _PushCountingObserver extends NavigatorObserver {
  final List<MaterialPageRoute<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) pushed.add(route);
    super.didPush(route, previousRoute);
  }
}
