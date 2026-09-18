import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_checkpoint.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/features/route/checkpoint_navigation_screen.dart';
import 'package:expogo/features/route/recommended_route_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fluxo visível da Fase 4.5: rota recomendada -> iniciar navegação ->
/// etapa atual -> confirmar -> chegada.
///
/// Usa um controller de teste com a rota já pronta (sem SQLite e sem
/// roteamento), mas com a **sessão real** (`CheckpointSession`) e os
/// métodos reais de confirmação do controller — a progressão testada aqui é
/// a de produção.
void main() {
  const origem = Place(
    id: 'referencia:P|PA0001',
    type: PlaceType.referencePoint,
    displayName: 'Rua 11 — ao lado de ZEEK',
    technicalId: 'P|PA0001',
  );
  const destino = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    technicalId: 'EXP001',
  );

  GraphNode no(String id) =>
      GraphNode(id: id, name: id, x: 0, y: 0, type: GraphNodeType.crossing);

  /// Rota com dois trechos: 2 instruções e 3 checkpoints, como o gerador da
  /// Fase 3 produz.
  RecommendedRouteFound rotaDeDuasEtapas() {
    final nodes = [no('N0'), no('N1'), no('N2')];
    final edges = [
      GraphEdge(
        nodeAId: 'N0',
        nodeBId: 'N1',
        weight: 10,
        type: GraphEdgeType.corridor,
        via: 'Avenida K',
        direction: GraphEdgeDirection.bidirectional,
      ),
      GraphEdge(
        nodeAId: 'N1',
        nodeBId: 'N2',
        weight: 10,
        type: GraphEdgeType.corridor,
        via: 'Rua 9',
        direction: GraphEdgeDirection.bidirectional,
      ),
    ];

    return RecommendedRouteFound(
      origin: origem,
      destination: destino,
      plan: RoutePlanFound(
        path: nodes,
        edges: edges,
        totalWeight: 20,
        viaChanges: 1,
        destinationNodeId: 'N2',
        dminWeight: 20,
        weightLimit: 20.4,
      ),
      instructions: RouteInstructions(
        instructions: [
          RouteInstruction(
            index: 0,
            kind: RouteInstructionKind.departure,
            direction: null,
            via: 'Avenida K',
            decisionNode: nodes[0],
            segmentEdges: [edges[0]],
            endsAtDestination: false,
            destinationNode: null,
          ),
          RouteInstruction(
            index: 1,
            kind: RouteInstructionKind.turnRight,
            direction: null,
            via: 'Rua 9',
            decisionNode: nodes[1],
            segmentEdges: [edges[1]],
            endsAtDestination: true,
            destinationNode: nodes[2],
          ),
        ],
        checkpoints: [
          RouteCheckpoint(
            index: 0,
            kind: RouteCheckpointKind.origin,
            node: nodes[0],
            nextVia: 'Avenida K',
            instructionIndex: 0,
          ),
          RouteCheckpoint(
            index: 1,
            kind: RouteCheckpointKind.viaChange,
            node: nodes[1],
            nextVia: 'Rua 9',
            instructionIndex: 1,
          ),
          RouteCheckpoint(
            index: 2,
            kind: RouteCheckpointKind.arrival,
            node: nodes[2],
            nextVia: null,
            instructionIndex: null,
          ),
        ],
      ),
      instructionTexts: const [
        'Siga pela Avenida K até o próximo cruzamento.',
        'Vire à direita na Rua 9 e siga até 3UD PLASTIC.',
      ],
    );
  }

  testWidgets(
    'da rota recomendada até a chegada: iniciar, confirmar cada etapa e '
    'não passar do fim',
    (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());

      await tester.pumpWidget(
        MaterialApp(
          home: RecommendedRouteScreen(
            controller: controller,
            autoCalculate: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Inicia a navegação a partir da rota já calculada.
      await tester.tap(find.text('Iniciar navegação'));
      await tester.pumpAndSettle();

      expect(find.text('Seguindo a rota'), findsOneWidget);
      expect(find.text('Etapa 1 de 2'), findsOneWidget);
      expect(
        find.text('Siga pela Avenida K até o próximo cruzamento.'),
        findsOneWidget,
      );
      expect(find.text('Cheguei aqui'), findsOneWidget);
      // Posição lógica inicial é a origem: nada confirmado ainda.
      expect(controller.checkpointSession!.confirmedSteps, 0);
      expect(
        controller.checkpointSession!.logicalPosition.kind,
        RouteCheckpointKind.origin,
      );

      // Confirma a primeira etapa.
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();

      expect(find.text('Etapa 2 de 2'), findsOneWidget);
      expect(
        find.text('Vire à direita na Rua 9 e siga até 3UD PLASTIC.'),
        findsOneWidget,
      );
      expect(controller.checkpointSession!.confirmedSteps, 1);

      // Confirma a última: chegada.
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();

      expect(find.text('Você chegou a 3UD PLASTIC.'), findsOneWidget);
      expect(find.text('Cheguei aqui'), findsNothing);
      expect(find.textContaining('Etapa'), findsNothing);
      expect(controller.checkpointSession!.hasArrived, isTrue);
      // Nenhum id técnico na tela.
      expect(find.textContaining('N2'), findsNothing);
      expect(find.textContaining('EXP001'), findsNothing);
    },
  );

  testWidgets(
    'dois toques rápidos em "Cheguei aqui" avançam apenas uma etapa',
    (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();

      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Etapa 1 de 2'), findsOneWidget);

      // Sem `pump()` entre os toques: a árvore ainda não foi reconstruída,
      // então o segundo toque usa o botão que aponta para o checkpoint já
      // confirmado — e o controller o ignora.
      await tester.tap(find.text('Cheguei aqui'));
      await tester.tap(find.text('Cheguei aqui'));

      expect(
        controller.checkpointSession!.confirmedSteps,
        1,
        reason: 'o segundo toque não pode pular uma etapa',
      );

      await tester.pumpAndSettle();
      expect(find.text('Etapa 2 de 2'), findsOneWidget);
    },
  );

  testWidgets('voltar uma etapa desfaz a confirmação', (tester) async {
    final controller = _RouteReadyController(rotaDeDuasEtapas());
    controller.startNavigation();

    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    // Na origem não há o que voltar.
    expect(find.text('Voltar uma etapa'), findsNothing);

    await tester.tap(find.text('Cheguei aqui'));
    await tester.pumpAndSettle();
    expect(find.text('Etapa 2 de 2'), findsOneWidget);

    await tester.tap(find.text('Voltar uma etapa'));
    await tester.pumpAndSettle();

    expect(find.text('Etapa 1 de 2'), findsOneWidget);
    expect(controller.checkpointSession!.confirmedSteps, 0);
    expect(find.text('Voltar uma etapa'), findsNothing);
  });

  testWidgets('rota de custo zero não oferece etapa para confirmar', (
    tester,
  ) async {
    final semDeslocamento = RecommendedRouteFound(
      origin: origem,
      destination: destino,
      plan: RoutePlanFound(
        path: [no('N0')],
        edges: const [],
        totalWeight: 0,
        viaChanges: 0,
        destinationNodeId: 'N0',
        dminWeight: 0,
        weightLimit: 0,
      ),
      instructions: RouteInstructions(
        instructions: const [],
        checkpoints: [
          RouteCheckpoint(
            index: 0,
            kind: RouteCheckpointKind.arrival,
            node: no('N0'),
            nextVia: null,
            instructionIndex: null,
          ),
        ],
      ),
      instructionTexts: const [],
    );
    final controller = _RouteReadyController(semDeslocamento);
    controller.startNavigation();

    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Você chegou a 3UD PLASTIC.'), findsOneWidget);
    expect(find.text('Cheguei aqui'), findsNothing);
    expect(find.textContaining('Etapa'), findsNothing);
  });
}

/// Controller de teste que só **fornece uma rota pronta** sem banco.
///
/// `startNavigation`, `confirmCheckpoint`, `goBackOneCheckpoint` e
/// `checkpointSession` não são sobrescritos: a progressão exercitada por
/// estes testes é exatamente a de produção.
class _RouteReadyController extends NavigationSessionController {
  final RecommendedRouteFound _ready;

  _RouteReadyController(this._ready);

  @override
  RouteRequestStatus get routeStatus => RouteRequestStatus.ready;

  @override
  RecommendedRouteFound? get route => _ready;
}
