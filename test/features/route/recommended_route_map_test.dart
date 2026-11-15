import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:expogo/features/map/expo_map_view.dart';
import 'package:expogo/features/route/checkpoint_navigation_screen.dart';
import 'package:expogo/features/route/recommended_route_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Rota recomendada" com a rota desenhada na planta (M3.2).
///
/// O controller de teste entrega grafo, transformação e uma rota pronta —
/// sem banco nem roteador. Sem planta no build (`mapPlan: null`), que é o
/// caso do clone limpo: a rota precisa aparecer sobre o traçado de reserva.
void main() {
  const transform = SpatialCoordinateTransform(maxImageY: 2820);
  final frame = MapFrame.abcasa(transform);

  GraphNode node(String id, double x, double imageY, GraphNodeType type) =>
      GraphNode(
        id: id,
        name: id,
        x: x,
        y: transform.toDomainY(imageY),
        type: type,
      );

  // Rota em "L": origem, um cruzamento e o destino.
  final origemNo = node('P|O', 1000, 1000, GraphNodeType.exhibitorAccess);
  final meio = node('X|M', 1400, 1000, GraphNodeType.crossing);
  final destinoNo = node('P|D', 1400, 1300, GraphNodeType.exhibitorAccess);
  final outro = node('X|N', 1400, 700, GraphNodeType.crossing);

  GraphEdge edge(String a, String b, GraphEdgeType type) => GraphEdge(
    nodeAId: a,
    nodeBId: b,
    weight: 100,
    type: type,
    via: 'Rua 1',
    direction: GraphEdgeDirection.bidirectional,
  );

  final graph = NavigableGraph(
    nodes: [origemNo, meio, destinoNo, outro],
    edges: [
      edge('P|O', 'X|M', GraphEdgeType.access),
      edge('X|M', 'P|D', GraphEdgeType.access),
      edge('X|M', 'X|N', GraphEdgeType.corridor),
    ],
  );

  final route = RecommendedRouteFound(
    origin: const Place(
      id: 'expositor:EXP001',
      type: PlaceType.expositor,
      displayName: '3UD PLASTIC',
      subtitle: 'Rua 11',
      technicalId: 'EXP001',
    ),
    destination: const Place(
      id: 'expositor:EXP002',
      type: PlaceType.expositor,
      displayName: '5L TREVISAN',
      subtitle: 'Decoração',
      technicalId: 'EXP002',
    ),
    plan: RoutePlanFound(
      path: [origemNo, meio, destinoNo],
      edges: [
        edge('P|O', 'X|M', GraphEdgeType.access),
        edge('X|M', 'P|D', GraphEdgeType.access),
      ],
      totalWeight: 200,
      viaChanges: 1,
      destinationNodeId: 'P|D',
      dminWeight: 200,
      weightLimit: 204,
    ),
    instructions: const RouteInstructions(instructions: [], checkpoints: []),
    instructionTexts: const [
      'Siga pela Rua 11 até o cruzamento com a Avenida P.',
      'Vire à direita na Avenida P e siga até 5L TREVISAN.',
    ],
  );

  Future<_MapStubController> open(
    WidgetTester tester, {
    NavigatorObserver? observer,
  }) async {
    // Tela de celular (~390 × 844 lógicos).
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = _MapStubController(route, graph, transform);
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        navigatorObservers: [?observer],
        home: RecommendedRouteScreen(
          controller: controller,
          autoCalculate: false,
          mapPlan: null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  RouteOverlayPainter routePainter(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<RouteOverlayPainter>()
      .single;

  Matrix4 matrix(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value;

  Offset onScreen(Matrix4 m, MapPoint p) => Offset(
    p.x * m.entry(0, 0) + m.entry(0, 3),
    p.y * m.entry(1, 1) + m.entry(1, 3),
  );

  testWidgets('rota encontrada mostra o mapa com a geometria do plano', (
    tester,
  ) async {
    await open(tester);

    expect(find.byKey(const Key('route-map')), findsOneWidget);
    final painter = routePainter(tester);
    // A linha é exatamente o RoutePlan projetado — nada recalculado.
    expect(painter.route.polyline, [
      frame.project(origemNo),
      frame.project(meio),
      frame.project(destinoNo),
    ]);
    expect(painter.route.origin, frame.project(origemNo));
    expect(painter.route.destination, frame.project(destinoNo));

    // Origem e destino num cartão só, instruções e ação principal. Sem o
    // resumo de vias e instruções: a lista de etapas já diz isso.
    expect(
      find.descendant(
        of: find.byKey(const Key('trip-origin')),
        matching: find.text('3UD PLASTIC'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('trip-destination')),
        matching: find.text('5L TREVISAN'),
      ),
      findsOneWidget,
    );
    expect(find.text(route.instructionTexts[0]), findsOneWidget);
    expect(find.text(route.instructionTexts[1]), findsOneWidget);
    expect(find.text('2 instruções'), findsNothing);
    expect(find.text('2 vias'), findsNothing);
    expect(find.text('1 mudança de via'), findsNothing);
    expect(find.text('Iniciar navegação'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sem distância, tempo, posição nem pontos de diagnóstico', (
    tester,
  ) async {
    await open(tester);

    for (final ausente in [
      'metros',
      ' m ',
      'km',
      'minutos',
      'min',
      'Você está aqui',
      'Pontos de validação',
    ]) {
      expect(find.textContaining(ausente), findsNothing, reason: ausente);
    }
    // A camada dos 165 cruzamentos é só da tela de exploração.
    expect(find.byKey(const Key('map-validation-toggle')), findsNothing);
    expect(
      tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<MapPointsPainter>(),
      isEmpty,
    );
  });

  testWidgets('abre enquadrando a rota, não a planta inteira', (tester) async {
    await open(tester);

    final m = matrix(tester);
    final viewport = tester.getSize(find.byType(InteractiveViewer));
    final bounds = RouteMapGeometry.fromPlan(route.plan, frame).bounds;

    // Mais perto que a planta inteira, e a rota no centro da vista.
    expect(m.entry(0, 0), greaterThan(fitPlanScale(viewport, frame)));
    final centro = onScreen(m, bounds.center);
    expect(centro.dx, closeTo(viewport.width / 2, 0.5));
    expect(centro.dy, closeTo(viewport.height / 2, 0.5));
    // Origem, trajeto e destino dentro da vista.
    for (final p in routePainter(tester).route.polyline) {
      expect(
        (Offset.zero & viewport).contains(onScreen(m, p)),
        isTrue,
        reason: '$p',
      );
    }

    // "Centralizar no destino" aproxima no destino, e "enquadrar a rota"
    // volta ao enquadramento inicial.
    await tester.tap(find.byKey(const Key('route-map-destination')));
    await tester.pump();
    expect(matrix(tester).entry(0, 0), greaterThan(m.entry(0, 0)));
    final destino = onScreen(matrix(tester), frame.project(destinoNo));
    expect(destino.dx, closeTo(viewport.width / 2, 0.5));
    expect(destino.dy, closeTo(viewport.height / 2, 0.5));
    await tester.tap(find.byKey(const Key('route-map-fit')));
    await tester.pump();
    expect(matrix(tester), m);
    expect(find.byTooltip('Enquadrar a rota'), findsOneWidget);

    // Camadas: liga e desliga o traçado dos corredores sobre o mapa.
    await tester.tap(find.byKey(const Key('route-map-layers')));
    await tester.pump();
    expect(find.byTooltip('Ocultar o traçado dos corredores'), findsOneWidget);
  });

  testWidgets('sem a planta no build, a rota aparece sobre os corredores', (
    tester,
  ) async {
    await open(tester);

    expect(find.byKey(const Key('map-plan-missing')), findsOneWidget);
    final corredores = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<CorridorsPainter>()
        .single;
    expect(corredores.segments, hasLength(1));
    expect(routePainter(tester).route.polyline, hasLength(3));
  });

  testWidgets('"Iniciar navegação" segue abrindo a navegação atual', (
    tester,
  ) async {
    final observer = _PushCountingObserver();
    final controller = await open(tester, observer: observer);
    final antes = observer.pushed.length;

    await tester.tap(find.text('Iniciar navegação'));

    expect(controller.startCalls, 1);
    final novas = observer.pushed.skip(antes).toList();
    expect(novas, hasLength(1));
    expect(
      novas.single.builder(tester.element(find.byType(RecommendedRouteScreen))),
      isA<CheckpointNavigationScreen>(),
    );
  });

  testWidgets('tela pequena com fonte ampliada: sem estouro de layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1280); // ~320 × 569 lógicos
    tester.view.devicePixelRatio = 2.25;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
          child: RecommendedRouteScreen(
            controller: _MapStubController(route, graph, transform),
            autoCalculate: false,
            mapPlan: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('route-map')), findsOneWidget);
    expect(
      find.text('Iniciar navegação').hitTestable(),
      findsOneWidget,
      reason: 'a ação principal fica sempre visível',
    );
  });

  group('fitBoundsTransform', () {
    const viewport = Size(390, 500);
    final minScale = fitPlanScale(viewport, frame);
    final maxScale = minScale * ExpoMapView.maxZoomOverFit;

    Matrix4 fit(MapBounds b) =>
        fitBoundsTransform(viewport, b, minScale: minScale, maxScale: maxScale);

    void expectCenteredAndInside(MapBounds b) {
      final m = fit(b);
      final c = onScreen(m, b.center);
      expect(c.dx, closeTo(viewport.width / 2, 1e-6));
      expect(c.dy, closeTo(viewport.height / 2, 1e-6));
      for (final p in [MapPoint(b.minX, b.minY), MapPoint(b.maxX, b.maxY)]) {
        expect((Offset.zero & viewport).contains(onScreen(m, p)), isTrue);
      }
      expect(m.entry(0, 0), inInclusiveRange(minScale, maxScale));
      // Escala uniforme também em z (o InteractiveViewer lê os três eixos).
      expect(m.getMaxScaleOnAxis(), closeTo(m.entry(0, 0), 1e-12));
    }

    test('rota horizontal (altura zero) e vertical (largura zero)', () {
      expectCenteredAndInside(
        const MapBounds(minX: 500, minY: 900, maxX: 1800, maxY: 900),
      );
      expectCenteredAndInside(
        const MapBounds(minX: 700, minY: 300, maxX: 700, maxY: 2500),
      );
    });

    test('rota curta e rota perto da borda da planta', () {
      expectCenteredAndInside(
        const MapBounds(minX: 1000, minY: 1000, maxX: 1060, maxY: 1030),
      );
      expectCenteredAndInside(
        const MapBounds(minX: 110, minY: 2600, maxX: 400, maxY: 2820),
      );
    });

    test('origem e destino no mesmo ponto: sem divisão por zero, escala no '
        'máximo', () {
      final m = fit(
        const MapBounds(minX: 800, minY: 800, maxX: 800, maxY: 800),
      );
      expect(m.entry(0, 0).isFinite, isTrue);
      expect(m.entry(0, 0), maxScale);
    });

    test('rota que cruza a planta inteira não afasta além do mínimo', () {
      final m = fit(const MapBounds(minX: 0, minY: 0, maxX: 2918, maxY: 3040));
      expect(m.entry(0, 0), minScale);
    });
  });
}

class _MapStubController extends NavigationSessionController {
  final RecommendedRouteFound _route;
  final NavigableGraph _graph;
  final SpatialCoordinateTransform _transform;
  int startCalls = 0;

  _MapStubController(this._route, this._graph, this._transform);

  @override
  RouteRequestStatus get routeStatus => RouteRequestStatus.ready;

  @override
  RecommendedRouteFound? get route => _route;

  @override
  NavigableGraph? get graph => _graph;

  @override
  SpatialCoordinateTransform? get spatialTransform => _transform;

  /// O quadro que o boot montaria a partir do manifesto (2918 × 3040).
  late final MapFrame _frame = MapFrame.abcasa(_transform);

  @override
  MapFrame? get mapFrame => _frame;

  @override
  Future<void> calculateRoute() async {}

  @override
  void startNavigation() => startCalls++;
}

class _PushCountingObserver extends NavigatorObserver {
  final List<MaterialPageRoute<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) pushed.add(route);
    super.didPush(route, previousRoute);
  }
}
