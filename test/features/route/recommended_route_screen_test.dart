import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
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
  // Origem como a Fase 4.6A.1 a monta: o expositor é o nome, e o lado
  // escolhido é o detalhe curto. O rótulo longo do cadastro
  // ("Avenida Q — entre a Rua 12 e a Rua 11 — ao lado de 3UD PLASTIC") não
  // chega mais a esta tela.
  const origem = Place(
    id: 'referencia:P|PA0883',
    type: PlaceType.referencePoint,
    displayName: 'ZEEK',
    subtitle: 'Avenida Q',
    technicalId: 'P|PA0883',
  );
  const destino = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    subtitle: 'Utilidades',
    technicalId: 'EXP001',
  );

  const noOrigem = GraphNode(
    id: 'P|PA0883',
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
    nodeAId: 'P|PA0883',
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
        destinationNodeId: semDeslocamento ? 'P|PA0883' : 'P|PA0050',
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

    // As duas pontas da viagem, rotuladas, com o lado da origem e a
    // categoria do destino — nunca o código interno (PA0883 / EXP001).
    final origem = find.byKey(const Key('trip-origin'));
    final destino = find.byKey(const Key('trip-destination'));
    for (final (ponta, texto) in [
      (origem, 'ZEEK'),
      (origem, 'Avenida Q'),
      (destino, '3UD PLASTIC'),
      (destino, 'Utilidades'),
    ]) {
      expect(
        find.descendant(of: ponta, matching: find.text(texto)),
        findsOneWidget,
        reason: texto,
      );
    }
    // Rótulos só para leitores de tela.
    expect(tester.getSemantics(origem).label, contains('Origem'));
    expect(tester.getSemantics(destino).label, contains('Destino'));
    expect(find.textContaining('PA0883'), findsNothing);
    expect(find.textContaining('EXP001'), findsNothing);
    // Sem resumo de instruções e checkpoints no topo: a lista de etapas
    // abaixo já mostra cada uma.
    expect(find.text('2 instruções'), findsNothing);
    expect(find.text('2 checkpoints'), findsNothing);

    // As instruções reais, numeradas.
    expect(find.text('Siga pela Rua 11 até a Avenida P.'), findsOneWidget);
    expect(
      find.text('Vire à direita na Avenida P e siga até 3UD PLASTIC.'),
      findsOneWidget,
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    // A ação principal.
    expect(find.text('Iniciar navegação'), findsOneWidget);

    // Nada de id de nó nem de distância física na tela.
    expect(find.textContaining('P|PA0883'), findsNothing);
    expect(find.textContaining(' km'), findsNothing);
    expect(find.textContaining('metros'), findsNothing);
    expect(find.textContaining('minutos'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a origem não repete o rótulo longo do cadastro', (tester) async {
    final controller = _StubController(
      statusValue: RouteRequestStatus.ready,
      route: rota(textos: const ['Siga pela Avenida Q até 3UD PLASTIC.']),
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

    expect(find.textContaining('entre a Rua 12'), findsNothing);
    expect(find.textContaining('ao lado de'), findsNothing);
  });

  testWidgets('"Iniciar navegação" inicia a sessão e navega uma única vez', (
    tester,
  ) async {
    final controller = _StubController(
      statusValue: RouteRequestStatus.ready,
      route: rota(textos: const ['Siga pela Avenida Q até 3UD PLASTIC.']),
    );
    final observer = _PushCountingObserver();

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: RecommendedRouteScreen(
          controller: controller,
          autoCalculate: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final antes = observer.pushed.length;

    await tester.tap(find.text('Iniciar navegação'));

    expect(controller.startCalls, 1);
    expect(observer.pushed.length - antes, 1);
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
      // Nenhuma instrução numerada — e nenhuma ação de navegar, que não
      // teria etapa alguma.
      expect(find.text('1'), findsNothing);
      expect(find.text('Iniciar navegação'), findsNothing);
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

  group('Custo zero: encerramento explícito (pós-review)', () {
    // Por que este grupo percorre o fluxo real, em vez de montar a tela
    // de chegada:
    //
    // No caso de custo zero o visitante **nunca** abre a navegação por
    // etapas — não há etapa para confirmar —, então a tela de chegada e o
    // seu "Finalizar navegação" ficavam inalcançáveis. A viagem ficava
    // presa com origem, destino e rota ainda escolhidos. Provar o conserto
    // exige entrar pelo caminho que o usuário realmente faz.

    /// Origem e destino reais, com o destino resolvendo para o mesmo nó da
    /// origem — é o que `arrivesWithoutMoving` representa.
    _ZeroCostController controllerDeCustoZero() =>
        _ZeroCostController(rota(textos: const [], semDeslocamento: true));

    /// Árvore igual à de produção: a Home é a rota raiz, e as telas da
    /// viagem são empilhadas sobre ela.
    Widget appComHome(_ZeroCostController controller) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DestinationSelectionScreen(
                    controller: controller,
                    loadDestinations: () async => [destino],
                  ),
                ),
              ),
              child: const Text('Home de teste'),
            ),
          ),
        ),
      ),
    );

    testWidgets('do destino até a finalização: a viagem de custo zero '
        'termina e volta à Home', (tester) async {
      final controller = controllerDeCustoZero();
      // Origem escolhida antes, como no fluxo real (a tela de origem já
      // ficou atrás quando o destino é escolhido).
      await controller.selectOrigin(origem);

      await tester.pumpWidget(appComHome(controller));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home de teste'));
      await tester.pumpAndSettle();

      // Escolhe o destino pelo `selectDestination` real (expositor não
      // consulta o catálogo), e a tela de rota abre em seguida.
      await tester.tap(find.text(destino.displayName));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Rota recomendada'), findsOneWidget);
      expect(find.text('Você já está no destino.'), findsOneWidget);
      // Nenhuma etapa inventada para chegar ao encerramento.
      expect(find.text('Iniciar navegação'), findsNothing);
      expect(find.text('Cheguei aqui'), findsNothing);
      expect(find.textContaining('Etapa'), findsNothing);
      // O estado da viagem existe de verdade neste ponto.
      expect(controller.origin, origem);
      expect(controller.destination, destino);

      // A ação que faltava.
      expect(find.text('Finalizar navegação'), findsOneWidget);
      await tester.tap(find.text('Finalizar navegação'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Passou pela API real de encerramento...
      expect(controller.finishCalls, 1);
      // ...o estado ficou limpo...
      expect(controller.origin, isNull);
      expect(controller.destination, isNull);
      expect(controller.route, isNull);
      expect(controller.routeStatus, RouteRequestStatus.idle);
      expect(controller.checkpointSession, isNull);
      expect(controller.hasOriginAndDestination, isFalse);
      // ...e as telas da viagem saíram da pilha.
      expect(find.text('Home de teste'), findsOneWidget);
      expect(find.text('Rota recomendada'), findsNothing);
      expect(find.text('Para onde você quer ir?'), findsNothing);
    });

    testWidgets('a rota de custo zero encerrada não é reaproveitável', (
      tester,
    ) async {
      final controller = controllerDeCustoZero();
      await controller.selectOrigin(origem);

      await tester.pumpWidget(appComHome(controller));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home de teste'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(destino.displayName));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Finalizar navegação'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Sem rota, `startNavigation` não ressuscita sessão nenhuma.
      controller.startNavigation();
      expect(controller.checkpointSession, isNull);
      expect(controller.route, isNull);
      expect(controller.routeStatus, RouteRequestStatus.idle);
      // E nada sobrou para reiniciar a viagem por acidente. (Que
      // `calculateRoute` passe a exigir nova seleção é verificado no
      // controller, em navigation_session_controller_test.dart.)
      expect(controller.hasOriginAndDestination, isFalse);
    });
  });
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

  int startCalls = 0;

  @override
  void startNavigation() {
    startCalls++;
  }
}

/// Registra as rotas empurradas — prova objetiva de "exatamente uma
/// navegação".
class _PushCountingObserver extends NavigatorObserver {
  final List<MaterialPageRoute<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) pushed.add(route);
    super.didPush(route, previousRoute);
  }
}

/// Controller de custo zero: entrega uma rota sem deslocamento e usa o
/// `finishNavigation` **real**, que é o que limpa origem, destino, rota e
/// sessão. `calculateRoute` é neutralizado porque esta suíte não tem banco
/// nem grafo — a tela já abre com a rota pronta.
class _ZeroCostController extends NavigationSessionController {
  final RecommendedRouteFound _ready;

  _ZeroCostController(this._ready);

  int finishCalls = 0;
  bool _finished = false;

  @override
  RouteRequestStatus get routeStatus =>
      _finished ? RouteRequestStatus.idle : RouteRequestStatus.ready;

  @override
  RecommendedRouteFound? get route => _finished ? null : _ready;

  @override
  Future<void> calculateRoute() async {}

  @override
  void finishNavigation() {
    finishCalls++;
    _finished = true;
    super.finishNavigation();
  }
}
