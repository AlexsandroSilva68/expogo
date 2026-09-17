import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/place_selection/origin_selection_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testes de widget da Fase 4.3 — usam `loadOrigins`/`onSelect` injetados
/// (dados sintéticos), nunca SQLite: o comportamento contra a base real
/// (`selectOrigin`, `PlaceCatalog`) já é coberto em
/// `test/app/navigation_session_controller_test.dart`.
void main() {
  const origemA = Place(
    id: 'referencia:P|PA0001',
    type: PlaceType.referencePoint,
    displayName: 'Rua 11 — entre a Avenida P e a Avenida Q — ao lado de ZEEK',
    subtitle: '3UD PLASTIC',
    technicalId: 'P|PA0001',
  );
  const origemB = Place(
    id: 'referencia:P|PA0003',
    type: PlaceType.referencePoint,
    displayName: 'Rua 6 — entre a Avenida Q e a Avenida R',
    subtitle: 'XPERT INTERNACIONAL',
    technicalId: 'P|PA0003',
  );

  testWidgets('lista as origens pelo nome amigável, sem id técnico', (
    tester,
  ) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: OriginSelectionScreen(
          controller: controller,
          loadOrigins: () async => [origemA, origemB],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(origemA.displayName), findsOneWidget);
    expect(find.text(origemB.displayName), findsOneWidget);
    expect(find.textContaining('P|PA0001'), findsNothing);
    expect(find.textContaining('P|PA0003'), findsNothing);
  });

  testWidgets('busca textual filtra a lista carregada', (tester) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: OriginSelectionScreen(
          controller: controller,
          loadOrigins: () async => [origemA, origemB],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'XPERT');
    await tester.pumpAndSettle();

    expect(find.text(origemA.displayName), findsNothing);
    expect(find.text(origemB.displayName), findsOneWidget);
  });

  testWidgets('selecionar uma origem repassa exatamente o Place escolhido', (
    tester,
  ) async {
    final controller = NavigationSessionController();
    Place? selecionado;
    await tester.pumpWidget(
      MaterialApp(
        home: OriginSelectionScreen(
          controller: controller,
          loadOrigins: () async => [origemA, origemB],
          onSelect: (place) => selecionado = place,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Sem `pump()` depois do tap: o callback síncrono já roda durante o
    // próprio evento de toque. Um `pump()` aqui deixaria a navegação
    // seguinte tentar montar `DestinationSelectionScreen` com o
    // carregamento real (não configurado nesta suíte, que testa só esta
    // tela) — irrelevante para o que este teste verifica.
    await tester.tap(find.text(origemB.displayName));

    expect(selecionado, origemB);
  });

  testWidgets(
    'erro ao carregar origens: mensagem amigável com "Tentar novamente", '
    'sem spinner infinito e sem expor a exceção técnica',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OriginSelectionScreen(
            controller: NavigationSessionController(),
            loadOrigins: () async =>
                throw StateError('falha simulada de leitura'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.textContaining('falha simulada'), findsNothing);
      expect(find.text('Não foi possível carregar as opções.'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
    },
  );

  testWidgets(
    '"Tentar novamente" reexecuta o carregamento real — sucesso após falha '
    'mostra a lista',
    (tester) async {
      var chamadas = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: OriginSelectionScreen(
            controller: NavigationSessionController(),
            loadOrigins: () async {
              chamadas++;
              if (chamadas == 1) {
                throw StateError('falha simulada de leitura');
              }
              return [origemA];
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tentar novamente'), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(chamadas, 2);
      expect(find.text('Tentar novamente'), findsNothing);
      expect(find.text(origemA.displayName), findsOneWidget);
    },
  );
}
