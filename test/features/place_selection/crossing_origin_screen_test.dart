import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/domain/catalog/crossing.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/place_selection/crossing_origin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Origem por rua/avenida (Fase 4.6A.1) — dois passos: qual rua, com qual
/// avenida.
///
/// Os cruzamentos usados aqui são reais: `X|Rua 11|Avenida Q` existe;
/// `Rua 11 × Avenida A` não. A garantia estrutural contra a base está em
/// `test/data/repositories/place_catalog_test.dart`.
void main() {
  Widget app(Widget home) =>
      MaterialApp(theme: ExpoGoTheme.light(), home: home);

  const rua11ComQ = Crossing(
    nodeId: 'X|Rua 11|Avenida Q',
    rua: 'Rua 11',
    avenida: 'Avenida Q',
  );
  const rua11ComP = Crossing(
    nodeId: 'X|Rua 11|Avenida P',
    rua: 'Rua 11',
    avenida: 'Avenida P',
  );
  const rua6ComA = Crossing(
    nodeId: 'X|Rua 6|Avenida A',
    rua: 'Rua 6',
    avenida: 'Avenida A',
  );

  group('Começando pela avenida', () {
    testWidgets('a avenida escolhida mostra só as ruas que a cruzam', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          CrossingOriginScreen(
            controller: NavigationSessionController(),
            loadCrossingsByRua: () async => {
              'Rua 6': [rua6ComA],
              'Rua 11': [rua11ComP, rua11ComQ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('via-avenida')));
      await tester.pumpAndSettle();
      for (final av in ['Avenida A', 'Avenida P', 'Avenida Q']) {
        expect(find.text(av), findsOneWidget, reason: av);
      }
      await tester.tap(find.text('Avenida Q'));
      await tester.pumpAndSettle();
      expect(find.text('Com qual rua ela cruza onde você está?'), findsOneWidget);
      expect(find.text('Rua 11'), findsOneWidget);
      expect(find.text('Rua 6'), findsNothing,
          reason: 'Rua 6 não cruza a Avenida Q');
    });
  });

  group('Escolha da rua', () {
    testWidgets('lista as ruas com quantos cruzamentos cada uma forma', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          CrossingOriginScreen(
            controller: NavigationSessionController(),
            loadCrossingsByRua: () async => {
              'Rua 6': [rua6ComA],
              'Rua 11': [rua11ComP, rua11ComQ],
            },
            onRuaTap: (_, _, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rua 6'), findsOneWidget);
      expect(find.text('Rua 11'), findsOneWidget);
      expect(find.text('1 cruzamento'), findsOneWidget);
      expect(find.text('2 cruzamentos'), findsOneWidget);
      // Nenhum id de nó exposto.
      expect(find.textContaining('X|'), findsNothing);
    });

    testWidgets('escolher uma rua repassa só os cruzamentos dela', (
      tester,
    ) async {
      String? ruaEscolhida;
      List<Crossing>? opcoes;

      await tester.pumpWidget(
        app(
          CrossingOriginScreen(
            controller: NavigationSessionController(),
            loadCrossingsByRua: () async => {
              'Rua 6': [rua6ComA],
              'Rua 11': [rua11ComP, rua11ComQ],
            },
            onRuaTap: (_, rua, options) {
              ruaEscolhida = rua;
              opcoes = options;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rua 11'));
      await tester.pumpAndSettle();

      expect(ruaEscolhida, 'Rua 11');
      expect(opcoes, [rua11ComP, rua11ComQ]);
    });
  });

  group('Escolha da avenida', () {
    testWidgets('só as avenidas que cruzam a rua são oferecidas', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          CrossingAvenueSelectionScreen(
            controller: NavigationSessionController(),
            rua: 'Rua 11',
            crossings: const [rua11ComP, rua11ComQ],
            onSelect: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Avenida P'), findsOneWidget);
      expect(find.text('Avenida Q'), findsOneWidget);
      // A Rua 11 não cruza a Avenida A na planta — e a combinação
      // inexistente não chega a ser oferecida.
      expect(
        find.text('Avenida A'),
        findsNothing,
        reason: 'combinação inexistente não é oferecida',
      );
      expect(find.byType(ListTile), findsNWidgets(2));
    });

    testWidgets('Rua 11 + Avenida Q resolve para o nó real do cruzamento', (
      tester,
    ) async {
      Place? origem;
      await tester.pumpWidget(
        app(
          CrossingAvenueSelectionScreen(
            controller: NavigationSessionController(),
            rua: 'Rua 11',
            crossings: const [rua11ComP, rua11ComQ],
            onSelect: (place) async => origem = place,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Avenida Q'));
      await tester.pumpAndSettle();

      expect(origem, isNotNull);
      expect(origem!.type, PlaceType.crossing);
      expect(origem!.technicalId, 'X|Rua 11|Avenida Q');
      expect(origem!.displayName, 'Rua 11 × Avenida Q');
    });

    testWidgets('a tela cabe em tela pequena com fonte ampliada', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2.25;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: ExpoGoTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: CrossingAvenueSelectionScreen(
              controller: NavigationSessionController(),
              rua: 'Rua 11',
              crossings: const [rua11ComP, rua11ComQ],
              onSelect: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Avenida Q'), findsOneWidget);
    });
  });
}
