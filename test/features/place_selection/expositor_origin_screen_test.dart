import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/domain/catalog/expositor_approach_point.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/place_selection/expositor_origin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Origem por expositor (Fase 4.6A.1) — dois passos: qual expositor, e por
/// qual lado.
///
/// Os dados aqui são sintéticos, mas **copiados da base real**: a ZEEK é
/// EXP371 com os pontos `P|PA0882` (Rua 11) e `P|PA0883` (Avenida Q), e o
/// ponto da Avenida P pertence à 3UD PLASTIC (EXP001) apesar de o rótulo
/// mencionar ZEEK. A garantia estrutural contra a base real está em
/// `test/data/repositories/place_catalog_test.dart`; aqui se verifica o
/// comportamento da tela.
void main() {
  Widget app(Widget home) =>
      MaterialApp(theme: ExpoGoTheme.light(), home: home);

  const zeek = Place(
    id: 'expositor:EXP371',
    type: PlaceType.expositor,
    displayName: 'ZEEK',
    subtitle: 'Utilidades',
    technicalId: 'EXP371',
  );
  const tresUd = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    subtitle: 'Utilidades',
    technicalId: 'EXP001',
  );

  // Os dois lados próprios da ZEEK, como `approachPointsOfExpositor`
  // devolve: via única dentro do expositor, então o rótulo curto basta.
  const rua11 = ExpositorApproachPoint(
    nodeId: 'P|PA0882',
    via: 'Rua 11',
    fullLabel: 'Rua 11 — entre a Avenida P e a Avenida Q — ao lado de '
        '3UD PLASTIC',
    label: 'Rua 11',
    needsContext: false,
  );
  const avenidaQ = ExpositorApproachPoint(
    nodeId: 'P|PA0883',
    via: 'Avenida Q',
    fullLabel: 'Avenida Q — entre a Rua 12 e a Rua 11 — ao lado de '
        '3UD PLASTIC',
    label: 'Avenida Q',
    needsContext: false,
  );

  group('Escolha do expositor', () {
    testWidgets('busca sobre os expositores — "zeek" não traz a vizinhança', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          ExpositorOriginScreen(
            controller: NavigationSessionController(),
            loadExpositores: () async => [tresUd, zeek],
            onExpositorTap: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'zeek');
      await tester.pumpAndSettle();

      expect(find.text('ZEEK'), findsOneWidget);
      // A 3UD PLASTIC tem uma referência cujo rótulo menciona ZEEK, mas a
      // busca agora é sobre o nome do expositor — então ela não entra.
      expect(find.text('3UD PLASTIC'), findsNothing);
    });

    testWidgets('a busca ignora acento e caixa', (tester) async {
      const construcao = Place(
        id: 'expositor:EXP900',
        type: PlaceType.expositor,
        displayName: 'DECORAÇÃO & CIA',
        subtitle: 'Decoração',
        technicalId: 'EXP900',
      );

      await tester.pumpWidget(
        app(
          ExpositorOriginScreen(
            controller: NavigationSessionController(),
            loadExpositores: () async => [construcao, zeek],
            onExpositorTap: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'decoracao');
      await tester.pumpAndSettle();

      expect(find.text('DECORAÇÃO & CIA'), findsOneWidget);
      expect(find.text('ZEEK'), findsNothing);
    });

    testWidgets('escolher um expositor repassa exatamente aquele Place', (
      tester,
    ) async {
      Place? escolhido;
      await tester.pumpWidget(
        app(
          ExpositorOriginScreen(
            controller: NavigationSessionController(),
            loadExpositores: () async => [tresUd, zeek],
            onExpositorTap: (_, expositor) => escolhido = expositor,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('ZEEK'));
      await tester.pumpAndSettle();

      expect(escolhido, zeek);
      expect(escolhido!.technicalId, 'EXP371');
    });

    testWidgets('falha ao carregar: mensagem amigável com "Tentar novamente", '
        'sem spinner infinito', (tester) async {
      var chamadas = 0;
      await tester.pumpWidget(
        app(
          ExpositorOriginScreen(
            controller: NavigationSessionController(),
            loadExpositores: () async {
              chamadas++;
              if (chamadas == 1) throw StateError('falha simulada');
              return [zeek];
            },
            onExpositorTap: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.textContaining('falha simulada'), findsNothing);
      expect(find.text('Não foi possível carregar as opções.'), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(chamadas, 2);
      expect(find.text('ZEEK'), findsOneWidget);
    });
  });

  group('Escolha do lado (caso ZEEK)', () {
    testWidgets('mostra só os lados próprios: Rua 11 e Avenida Q — Avenida P '
        'não aparece', (tester) async {
      await tester.pumpWidget(
        app(
          ExpositorSideSelectionScreen(
            controller: NavigationSessionController(),
            expositor: zeek,
            loadPoints: () async => [rua11, avenidaQ],
            onSelect: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ZEEK'), findsOneWidget);
      expect(find.text('Rua 11'), findsOneWidget);
      expect(find.text('Avenida Q'), findsOneWidget);
      expect(
        find.textContaining('Avenida P'),
        findsNothing,
        reason: 'Avenida P é lado da 3UD PLASTIC, não da ZEEK',
      );
      // Nenhum id de nó na tela.
      expect(find.textContaining('P|PA'), findsNothing);
    });

    testWidgets('escolher um lado produz a origem com o nó certo e a '
        'apresentação "expositor / lado"', (tester) async {
      Place? origem;
      await tester.pumpWidget(
        app(
          ExpositorSideSelectionScreen(
            controller: NavigationSessionController(),
            expositor: zeek,
            loadPoints: () async => [rua11, avenidaQ],
            onSelect: (place) async => origem = place,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Avenida Q'));
      await tester.pumpAndSettle();

      expect(origem, isNotNull);
      // Identidade estrutural: o nó real, não texto.
      expect(origem!.technicalId, 'P|PA0883');
      expect(origem!.type, PlaceType.referencePoint);
      // Apresentação: o expositor é o nome, o lado é o detalhe.
      expect(origem!.displayName, 'ZEEK');
      expect(origem!.subtitle, 'Avenida Q');
    });

    testWidgets('dois lados na mesma via continuam sendo duas entradas '
        'distinguíveis', (tester) async {
      // Caso real da base: EXP201 tem dois pontos próprios na Rua 8.
      const norte = ExpositorApproachPoint(
        nodeId: 'P|PA0473',
        via: 'Rua 8',
        fullLabel: 'Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 9',
        label: 'Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 9',
        needsContext: true,
      );
      const sul = ExpositorApproachPoint(
        nodeId: 'P|PA0476',
        via: 'Rua 8',
        fullLabel: 'Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 7',
        label: 'Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 7',
        needsContext: true,
      );
      const btc = Place(
        id: 'expositor:EXP201',
        type: PlaceType.expositor,
        displayName: 'BTC DECOR',
        subtitle: 'Decoração',
        technicalId: 'EXP201',
      );

      final origens = <Place>[];
      await tester.pumpWidget(
        app(
          ExpositorSideSelectionScreen(
            controller: NavigationSessionController(),
            expositor: btc,
            loadPoints: () async => [norte, sul],
            onSelect: (place) async => origens.add(place),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Duas entradas, não uma "Rua 8" colapsada.
      expect(find.textContaining('lado da Rua 9'), findsOneWidget);
      expect(find.textContaining('lado da Rua 7'), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(2));

      await tester.tap(find.textContaining('lado da Rua 7'));
      await tester.pumpAndSettle();

      // E cada uma leva ao seu nó, não ao do vizinho.
      expect(origens, hasLength(1));
      expect(origens.single.technicalId, 'P|PA0476');
    });

    testWidgets('expositor sem pontos cadastrados mostra mensagem, não lista '
        'vazia sem explicação', (tester) async {
      await tester.pumpWidget(
        app(
          ExpositorSideSelectionScreen(
            controller: NavigationSessionController(),
            expositor: zeek,
            loadPoints: () async => const [],
            onSelect: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('não tem pontos de referência'),
        findsOneWidget,
      );
      expect(find.byType(ListTile), findsNothing);
    });
  });
}
