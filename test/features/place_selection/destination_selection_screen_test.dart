import 'dart:async';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testes de widget da Fase 4.3 — usam `loadDestinations`/`onSelect`
/// injetados (dados sintéticos), nunca SQLite. A resolução real de
/// roteabilidade (`PlaceCatalog.routableNodeIdOfPoi`,
/// `NavigationSessionController.selectDestination`) já é coberta em
/// `test/app/navigation_session_controller_test.dart`.
void main() {
  const expositorA = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    subtitle: 'Utilidades',
    technicalId: 'EXP001',
  );
  const wcRoteavel = Place(
    id: 'wc:WC001',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 16 / Avenida K (oeste)',
    subtitle: 'FEIRA',
    technicalId: 'WC001',
  );
  const wcCatalogOnly = Place(
    id: 'wc:WC033',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 5 / Avenida J (oeste)',
    subtitle: 'PÚBLICA',
    technicalId: 'WC033',
  );

  testWidgets('lista expositores e POIs pelo nome amigável, sem id técnico', (
    tester,
  ) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, wcRoteavel],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(expositorA.displayName), findsOneWidget);
    expect(find.text(wcRoteavel.displayName), findsOneWidget);
    expect(find.textContaining('EXP001'), findsNothing);
    expect(find.textContaining('WC001'), findsNothing);
  });

  testWidgets('filtro por tipo restringe a lista exibida', (tester) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, wcRoteavel],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(expositorA.displayName), findsOneWidget);
    expect(find.text(wcRoteavel.displayName), findsOneWidget);

    await tester.tap(find.text('Banheiros'));
    await tester.pumpAndSettle();

    expect(find.text(expositorA.displayName), findsNothing);
    expect(find.text(wcRoteavel.displayName), findsOneWidget);
  });

  testWidgets('busca textual filtra a lista carregada', (tester) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, wcRoteavel],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '3UD');
    await tester.pumpAndSettle();

    expect(find.text(expositorA.displayName), findsOneWidget);
    expect(find.text(wcRoteavel.displayName), findsNothing);
  });

  testWidgets('destino roteável (expositor): onSelect roda e navega para a '
      'confirmação', (tester) async {
    final controller = NavigationSessionController();
    Place? selecionado;
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA],
          onSelect: (place) async => selecionado = place,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(expositorA.displayName));
    await tester.pumpAndSettle();

    expect(selecionado, expositorA);
    expect(find.text('Confirmar'), findsOneWidget);
  });

  testWidgets(
    'POI catalog-only: mensagem amigável, sem detalhe técnico, sem avançar',
    (tester) async {
      final controller = NavigationSessionController();
      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: controller,
            loadDestinations: () async => [wcCatalogOnly],
            onSelect: (place) async => throw PlaceNotRoutableException(place),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(wcCatalogOnly.displayName));
      await tester.pumpAndSettle();

      expect(
        find.text('Este local ainda não está disponível para navegação.'),
        findsOneWidget,
      );
      // Não avançou para a confirmação.
      expect(find.text('Confirmar'), findsNothing);
      // Nenhum motivo técnico exposto ao usuário.
      expect(find.textContaining(wcCatalogOnly.technicalId), findsNothing);
      expect(find.textContaining('PlaceNotRoutableException'), findsNothing);
    },
  );

  testWidgets(
    'erro ao carregar destinos: mensagem amigável com "Tentar novamente", '
    'sem spinner infinito e sem expor a exceção técnica',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: NavigationSessionController(),
            loadDestinations: () async =>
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

  testWidgets('"Tentar novamente" reexecuta o carregamento real — sucesso após '
      'falha mostra a lista', (tester) async {
    var chamadas = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: NavigationSessionController(),
          loadDestinations: () async {
            chamadas++;
            if (chamadas == 1) {
              throw StateError('falha simulada de leitura');
            }
            return [expositorA];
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
    expect(find.text(expositorA.displayName), findsOneWidget);
  });

  testWidgets(
    'erro inesperado (não PlaceNotRoutableException) durante a seleção: '
    'mensagem genérica, sem detalhe técnico, sem avançar',
    (tester) async {
      final controller = NavigationSessionController();
      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: controller,
            loadDestinations: () async => [wcRoteavel],
            onSelect: (place) async =>
                throw StateError('falha inesperada de resolução'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(wcRoteavel.displayName));
      await tester.pumpAndSettle();

      expect(
        find.text('Não foi possível selecionar este destino. Tente novamente.'),
        findsOneWidget,
      );
      expect(find.text('Confirmar'), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.textContaining('falha inesperada'), findsNothing);
    },
  );

  testWidgets('seleção concorrente: a trava interna (_selecting) bloqueia a '
      'reentrância, não só o onTap desabilitado após rebuild; exatamente um '
      'push de confirmação ocorre', (tester) async {
    final controller = NavigationSessionController();
    final completer = Completer<void>();
    var chamadas = 0;
    Place? selecionadoNaChamada;
    final observer = _PushCountingNavigatorObserver();

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, wcRoteavel],
          onSelect: (place) async {
            chamadas++;
            selecionadoNaChamada = place;
            await completer.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pushesAntes = observer.pushCount;

    // Primeiro toque: inicia a seleção e fica pendente (o `Completer`
    // controla deterministicamente quando ela termina — sem
    // `Future.delayed` arbitrário).
    await tester.tap(find.text(expositorA.displayName));

    // Segundo toque IMEDIATAMENTE em seguida — sem `pump()` entre os
    // dois. A árvore de widgets ainda não foi reconstruída neste ponto
    // (rebuild só acontece num frame, disparado por `pump`), então o
    // `ListTile` de `wcRoteavel` continua com o `onTap` do build
    // anterior (não `null`). Este toque chega de fato a chamar
    // `_select` de novo e é a trava interna `if (_selecting) return`
    // — não a desabilitação visual, que ainda nem foi aplicada — quem
    // precisa impedir uma segunda chamada a `onSelect`.
    await tester.tap(find.text(wcRoteavel.displayName));

    expect(
      chamadas,
      1,
      reason:
          'a trava interna deveria ter bloqueado a reentrância mesmo '
          'com o onTap ainda não desabilitado pelo rebuild',
    );
    expect(selecionadoNaChamada, expositorA);

    // Só agora um pump, para refletir visualmente o estado
    // "selecionando" (a desabilitação e o indicador de progresso).
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    // Conclui a primeira (e única) operação pendente.
    completer.complete();
    await tester.pumpAndSettle();

    expect(chamadas, 1);
    expect(find.text('Confirmar'), findsOneWidget);
    // Prova objetiva de exatamente UMA navegação de confirmação — um
    // `find.text('Confirmar')` sozinho não distinguiria duas rotas
    // empilhadas (a de cima cobriria a de baixo de qualquer forma).
    expect(observer.pushCount - pushesAntes, 1);
  });

  testWidgets(
    'abandonar a tela antes da conclusão da seleção não causa navegação '
    'tardia',
    (tester) async {
      final controller = NavigationSessionController();
      final completer = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: controller,
            loadDestinations: () async => [expositorA],
            onSelect: (place) async => completer.future,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(expositorA.displayName));
      await tester.pump();

      // Abandona a tela (equivalente a voltar/trocar de rota) enquanto a
      // seleção ainda está pendente — desmonta `DestinationSelectionScreen`.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Outra tela'))),
      );
      await tester.pumpAndSettle();

      // Só agora a operação pendente conclui — depois que a tela que a
      // originou já não existe mais.
      completer.complete();
      await tester.pumpAndSettle();

      // Nenhuma navegação tardia para a confirmação.
      expect(find.text('Confirmar'), findsNothing);
    },
  );
}

/// Conta pushes de rota — prova objetiva de "exatamente uma navegação",
/// que `find.text(...)` sozinho não garante (uma segunda rota empilhada
/// por cima também deixaria o texto da primeira "encontrável" na árvore).
class _PushCountingNavigatorObserver extends NavigatorObserver {
  int pushCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushCount++;
    super.didPush(route, previousRoute);
  }
}
