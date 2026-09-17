import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/features/route/recommended_route_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testes de widget da tela "Rota recomendada".
///
/// O estado vem de um controller de teste com os getters sobrescritos —
/// nada de SQLite nem de roteamento aqui. O pipeline real
/// (catálogo -> roteador -> instruções) é coberto em
/// `test/app/recommended_route_service_test.dart` sobre a base da ABCasa.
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
    subtitle: 'Utilidades',
    technicalId: 'EXP001',
  );

  const noOrigem = GraphNode(
    id: 'P|PA0001',
    name: 'PA0001',
    x: 0,
    y: 0,
    type: GraphNodeType.exhibitorAccess,
  );
  const noDestino = GraphNode(
    id: 'P|PA0050',
    name: 'PA0050',
    x: 10,
    y: 0,
    type: GraphNodeType.exhibitorAccess,
  );
  const aresta = GraphEdge(
    nodeAId: 'P|PA0001',
    nodeBId: 'P|PA0050',
    weight: 10,
    type: GraphEdgeType.corridor,
    via: 'Rua 11',
    direction: GraphEdgeDirection.bidirectional,
  );

  /// Rota pronta, com textos escritos à mão: o que está sob teste aqui é a
  /// apresentação, não a redação (essa é da Fase 3).
  RecommendedRouteFound rota({
    required List<String> textos,
    bool semDeslocamento = false,
  }) {
    return RecommendedRouteFound(
      origin: origem,
      destination: destino,
      plan: RoutePlanFound(
        path: semDeslocamento ? const [noOrigem] : const [noOrigem, noDestino],
        edges: semDeslocamento ? const [] : const [aresta],
        totalWeight: semDeslocamento ? 0 : 10,
        viaChanges: 0,
        destinationNodeId: semDeslocamento ? 'P|PA0001' : 'P|PA0050',
        dminWeight: semDeslocamento ? 0 : 10,
        weightLimit: semDeslocamento ? 0 : 10.2,
      ),
      instructions: const RouteInstructions(instructions: [], checkpoints: []),
      instructionTexts: textos,
    );
  }

  testWidgets('entrar na tela dispara o cálculo e mostra "calculando"', (
    tester,
  ) async {
    final controller = _StubController(
      statusValue: RouteRequestStatus.calculating,
    );

    await tester.pumpWidget(
      MaterialApp(home: RecommendedRouteScreen(controller: controller)),
    );
    await tester.pump();

    expect(controller.calculateCalls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('Calculando'), findsOneWidget);
  });

  testWidgets('rota encontrada: origem, destino e instruções amigáveis, sem id '
      'técnico e sem distância', (tester) async {
    final controller = _StubController(
      statusValue: RouteRequestStatus.ready,
      route: rota(
        textos: [
          'Siga pela Rua 11 até a Avenida P.',
          'Vire à direita na Avenida P e siga até 3UD PLASTIC.',
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RecommendedRouteScreen(
          controller: controller,
          autoCalculate: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rota recomendada'), findsWidgets);
    expect(find.textContaining(origem.displayName), findsOneWidget);
    expect(find.textContaining('3UD PLASTIC'), findsWidgets);
    expect(find.text('Siga pela Rua 11 até a Avenida P.'), findsOneWidget);
    expect(
      find.text('Vire à direita na Avenida P e siga até 3UD PLASTIC.'),
      findsOneWidget,
    );

    // Nada de id técnico nem de distância física na tela.
    expect(find.textContaining('P|PA0001'), findsNothing);
    expect(find.textContaining('EXP001'), findsNothing);
    expect(find.textContaining('metros'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets(
    'origem e destino no mesmo ponto: diz que já está no destino, sem '
    'instrução inventada',
    (tester) async {
      final controller = _StubController(
        statusValue: RouteRequestStatus.ready,
        route: rota(textos: const [], semDeslocamento: true),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: RecommendedRouteScreen(
            controller: controller,
            autoCalculate: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Você já está no destino.'), findsOneWidget);
      expect(find.text('1. '), findsNothing);
    },
  );

  testWidgets(
    'destino sem nó roteável: mensagem amigável e caminho de volta para '
    'ajustar a seleção',
    (tester) async {
      final controller = _StubController(
        statusValue: RouteRequestStatus.unavailable,
        reason: RecommendedRouteUnavailableReason.destinationNotRoutable,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: RecommendedRouteScreen(
            controller: controller,
            autoCalculate: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Este local ainda não está disponível para navegação.'),
        findsOneWidget,
      );
      expect(find.text('Ajustar origem ou destino'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // Nenhum motivo técnico exposto.
      expect(find.textContaining('destinationNotRoutable'), findsNothing);
    },
  );

  testWidgets('rota não encontrada tem mensagem própria', (tester) async {
    final controller = _StubController(
      statusValue: RouteRequestStatus.unavailable,
      reason: RecommendedRouteUnavailableReason.noRouteFound,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RecommendedRouteScreen(
          controller: controller,
          autoCalculate: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Não encontramos um caminho entre esses dois pontos.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'erro inesperado: mensagem genérica e "Tentar novamente" recalcula',
    (tester) async {
      final controller = _StubController(statusValue: RouteRequestStatus.error);

      await tester.pumpWidget(
        MaterialApp(
          home: RecommendedRouteScreen(
            controller: controller,
            autoCalculate: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Não foi possível calcular a rota.'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pump();

      expect(controller.calculateCalls, 1);
    },
  );
}

/// Controller de teste: expõe o estado de rota desejado e conta os pedidos
/// de cálculo, sem tocar em banco nem em roteamento.
class _StubController extends NavigationSessionController {
  final RouteRequestStatus statusValue;
  final RecommendedRouteFound? _stubRoute;
  final RecommendedRouteUnavailableReason? reason;
  int calculateCalls = 0;

  _StubController({
    required this.statusValue,
    RecommendedRouteFound? route,
    this.reason,
  }) : _stubRoute = route;

  @override
  RouteRequestStatus get routeStatus => statusValue;

  @override
  RecommendedRouteFound? get route => _stubRoute;

  @override
  RecommendedRouteUnavailableReason? get routeUnavailableReason => reason;

  @override
  Future<void> calculateRoute() async {
    calculateCalls++;
  }
}
