import 'dart:async';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/features/place_selection/trip_summary_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// `selectOrigin` (referencePoint) e `selectDestination` de um expositor
/// não tocam `placeCatalog`/SQLite — por isso estes testes podem usar o
/// controller real diretamente, sem loader/banco algum.
void main() {
  const origem = Place(
    id: 'referencia:P|PA0001',
    type: PlaceType.referencePoint,
    displayName: 'Rua 11 — entre a Avenida P e a Avenida Q — ao lado de ZEEK',
    technicalId: 'P|PA0001',
  );
  const destino = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    technicalId: 'EXP001',
  );

  testWidgets('mostra os nomes amigáveis de origem e destino escolhidos', (
    tester,
  ) async {
    final controller = NavigationSessionController();
    controller.selectOrigin(origem);
    await controller.selectDestination(destino);

    await tester.pumpWidget(
      MaterialApp(home: TripSummaryScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Você está em: ${origem.displayName}'), findsOneWidget);
    expect(find.text('Destino: ${destino.displayName}'), findsOneWidget);
    expect(find.textContaining('P|PA0001'), findsNothing);
    expect(find.textContaining('EXP001'), findsNothing);
  });

  testWidgets('"Continuar" fica desabilitado sem origem e destino', (
    tester,
  ) async {
    final controller = NavigationSessionController();

    await tester.pumpWidget(
      MaterialApp(home: TripSummaryScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Continuar'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('"Continuar" habilita com origem e destino e encaminha para a '
      'rota recomendada, que é quem dispara o cálculo', (tester) async {
    // Controller de teste que **preserva a interação relevante**: como o
    // real, `calculateRoute` muda o estado e chama `notifyListeners()` de
    // forma síncrona, antes de qualquer `await`. É isso que reproduz o
    // risco de "markNeedsBuild during build" na transição, já que a
    // TripSummaryScreen continua montada observando o mesmo controller.
    final controller = _NotifyingRouteController();
    controller.selectOrigin(origem);
    await controller.selectDestination(destino);

    await tester.pumpWidget(
      MaterialApp(home: TripSummaryScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Continuar'),
    );
    expect(button.onPressed, isNotNull);

    await tester.tap(find.text('Continuar'));
    // Pumps explícitos em vez de `pumpAndSettle`: a tela de rota abre no
    // estado "calculando", cujo `CircularProgressIndicator` anima
    // indefinidamente e nunca deixaria a árvore assentar.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // A navegação ocorreu...
    expect(find.text('Rota recomendada'), findsOneWidget);
    // ...o cálculo foi disparado uma única vez...
    expect(
      controller.calculateCalls,
      1,
      reason: 'entrar na tela de rota é o que inicia o cálculo real',
    );
    // ...e a notificação síncrona do controller não quebrou o build.
    expect(
      tester.takeException(),
      isNull,
      reason: 'notifyListeners() síncrono não pode acontecer durante build',
    );
    expect(find.textContaining('Calculando'), findsOneWidget);

    // Estado coerente ao final: o cálculo conclui e a rota aparece.
    controller.concluir();
    await tester.pump();

    expect(find.text('Siga pela Rua 1 até 3UD PLASTIC.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// Reproduz o contrato assíncrono real de `calculateRoute`: estado +
/// `notifyListeners()` síncronos antes do primeiro `await`, conclusão
/// controlada por `Completer` — sem SQLite e sem roteamento.
class _NotifyingRouteController extends NavigationSessionController {
  int calculateCalls = 0;
  RouteRequestStatus _status = RouteRequestStatus.idle;
  RecommendedRouteFound? _result;
  final Completer<void> _gate = Completer<void>();

  @override
  RouteRequestStatus get routeStatus => _status;

  @override
  RecommendedRouteFound? get route => _result;

  @override
  Future<void> calculateRoute() async {
    calculateCalls++;
    _status = RouteRequestStatus.calculating;
    notifyListeners();

    await _gate.future;

    _status = RouteRequestStatus.ready;
    _result = _fakeRoute();
    notifyListeners();
  }

  /// Libera a conclusão do cálculo, de forma determinística.
  void concluir() => _gate.complete();

  static RecommendedRouteFound _fakeRoute() {
    const noOrigem = GraphNode(
      id: 'O',
      name: 'O',
      x: 0,
      y: 0,
      type: GraphNodeType.crossing,
    );
    const noDestino = GraphNode(
      id: 'D',
      name: 'D',
      x: 10,
      y: 0,
      type: GraphNodeType.exhibitorAccess,
    );
    const aresta = GraphEdge(
      nodeAId: 'O',
      nodeBId: 'D',
      weight: 10,
      type: GraphEdgeType.corridor,
      via: 'Rua 1',
      direction: GraphEdgeDirection.bidirectional,
    );

    return const RecommendedRouteFound(
      origin: Place(
        id: 'referencia:P|PA0001',
        type: PlaceType.referencePoint,
        displayName: 'Rua 11 — ao lado de ZEEK',
        technicalId: 'P|PA0001',
      ),
      destination: Place(
        id: 'expositor:EXP001',
        type: PlaceType.expositor,
        displayName: '3UD PLASTIC',
        technicalId: 'EXP001',
      ),
      plan: RoutePlanFound(
        path: [noOrigem, noDestino],
        edges: [aresta],
        totalWeight: 10,
        viaChanges: 0,
        destinationNodeId: 'D',
        dminWeight: 10,
        weightLimit: 10.2,
      ),
      instructions: RouteInstructions(instructions: [], checkpoints: []),
      instructionTexts: ['Siga pela Rua 1 até 3UD PLASTIC.'],
    );
  }
}
