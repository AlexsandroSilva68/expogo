import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:expogo/features/map/expo_map_view.dart';
import 'package:expogo/features/map/explore_map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Explorar a feira" (M3.1). O alinhamento com a base real é testado em
/// `map_frame_test.dart`; aqui um grafo mínimo basta para o comportamento
/// da tela. Sem planta (`plan: null`), que é o caso de um clone sem o
/// asset local — e deixa o teste determinístico.
void main() {
  const transform = SpatialCoordinateTransform(maxImageY: 2820);
  final frame = MapFrame.abcasa(transform);

  GraphNode crossing(String id, double x, double imageY) => GraphNode(
        id: id,
        name: id,
        x: x,
        y: transform.toDomainY(imageY),
        type: GraphNodeType.crossing,
      );

  final graph = NavigableGraph(
    nodes: [
      crossing('X|A', 100, 200),
      crossing('X|B', 300, 200),
      crossing('X|C', 300, 900),
      const GraphNode(
        id: 'P|PA',
        name: 'PA',
        x: 200,
        y: 2620,
        type: GraphNodeType.exhibitorAccess,
      ),
    ],
    edges: const [
      GraphEdge(
        nodeAId: 'X|A',
        nodeBId: 'X|B',
        weight: 200,
        type: GraphEdgeType.corridor,
        via: 'Rua 1',
        direction: GraphEdgeDirection.bidirectional,
      ),
      GraphEdge(
        nodeAId: 'P|PA',
        nodeBId: 'X|A',
        weight: 100,
        type: GraphEdgeType.access,
        via: 'Rua 1',
        direction: GraphEdgeDirection.bidirectional,
      ),
    ],
  );

  Widget app({NavigableGraph? g, SpatialCoordinateTransform? t}) =>
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: ExploreMapScreen(
          graph: g,
          frame: t == null ? null : MapFrame.abcasa(t),
          plan: null,
        ),
      );

  Iterable<MapPointsPainter> pointPainters(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<MapPointsPainter>();

  Matrix4 transformation(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value;

  testWidgets('mostra o mapa com os controles, sem rota nem posição',
      (tester) async {
    await tester.pumpWidget(app(g: graph, t: transform));
    await tester.pumpAndSettle();

    expect(find.text('Mapa da feira'), findsOneWidget);
    expect(find.byType(ExpoMapView), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    // Zoom só com os dedos: sem botões de aproximar e afastar.
    expect(find.byKey(const Key('map-zoom-in')), findsNothing);
    expect(find.byKey(const Key('map-zoom-out')), findsNothing);
    expect(find.byKey(const Key('map-fit')), findsOneWidget);
    expect(find.byKey(const Key('map-validation-toggle')), findsOneWidget);

    // Sem planta no build: avisa que é só o traçado, sem fingir planta.
    expect(find.byKey(const Key('map-plan-missing')), findsOneWidget);

    // Nada de posição, rota ou distância nesta etapa.
    for (final ausente in ['Você está aqui', 'Cheguei aqui', 'Iniciar']) {
      expect(find.textContaining(ausente), findsNothing, reason: ausente);
    }
    expect(find.textContaining('metros'), findsNothing);
    expect(find.textContaining('minutos'), findsNothing);
  });

  testWidgets('pontos de validação: desligados por padrão e alternáveis',
      (tester) async {
    await tester.pumpWidget(app(g: graph, t: transform));
    await tester.pumpAndSettle();

    expect(pointPainters(tester), isEmpty);
    expect(find.byKey(const Key('map-validation-legend')), findsNothing);

    await tester.tap(find.byKey(const Key('map-validation-toggle')));
    await tester.pumpAndSettle();

    final painters = pointPainters(tester).toList();
    expect(painters, hasLength(1));
    // Só os cruzamentos — o ponto de aproximação não entra.
    expect(painters.single.layer.points, [
      frame.project(graph.nodeById('X|A')!),
      frame.project(graph.nodeById('X|B')!),
      frame.project(graph.nodeById('X|C')!),
    ]);
    expect(find.byKey(const Key('map-validation-legend')), findsOneWidget);
    expect(find.textContaining('diagnóstico'), findsWidgets);

    await tester.tap(find.byKey(const Key('map-validation-toggle')));
    await tester.pumpAndSettle();

    expect(pointPainters(tester), isEmpty);
    expect(find.byKey(const Key('map-validation-legend')), findsNothing);
  });

  testWidgets('abre enquadrado; pinça e "enquadrar" mudam só a vista',
      (tester) async {
    await tester.pumpWidget(app(g: graph, t: transform));
    await tester.pumpAndSettle();

    final fitScale = transformation(tester).entry(0, 0);
    expect(fitScale, lessThan(1), reason: 'a planta inteira cabe na tela');

    // Aproximar com dois dedos.
    final center = tester.getCenter(find.byType(InteractiveViewer));
    final a = await tester.startGesture(center - const Offset(50, 0), pointer: 1);
    final b = await tester.startGesture(center + const Offset(50, 0), pointer: 2);
    await tester.pump();
    for (var i = 1; i <= 10; i++) {
      await a.moveTo(center - Offset(50.0 + i * 10, 0));
      await b.moveTo(center + Offset(50.0 + i * 10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(transformation(tester).entry(0, 0), greaterThan(fitScale));

    await tester.tap(find.byKey(const Key('map-fit')));
    await tester.pump();
    expect(transformation(tester).entry(0, 0), closeTo(fitScale, 1e-9));
  });

  testWidgets('antes do boot terminar, explica em vez de desenhar',
      (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.byType(ExpoMapView), findsNothing);
    expect(find.textContaining('fica disponível'), findsOneWidget);
  });

  group('enquadramento e zoom', () {
    test('fitPlanTransform centraliza a planta inteira no viewport', () {
      const viewport = Size(400, 800);
      final m = fitPlanTransform(viewport, frame);
      final scale = 400 / 2918;

      expect(fitPlanScale(viewport, frame), scale);
      expect(m.entry(0, 0), scale);
      expect(m.entry(1, 1), scale);
      expect(m.entry(0, 3), closeTo(0, 1e-9));
      expect(m.entry(1, 3), closeTo((800 - 3040 * scale) / 2, 1e-9));
    });

    test('zoomPlanTransform mantém parado o ponto sob o foco e respeita '
        'os limites', () {
      final start = fitPlanTransform(const Size(400, 800), frame);
      const focal = Offset(200, 400);
      Offset scenePoint(Matrix4 m) => Offset(
            (focal.dx - m.entry(0, 3)) / m.entry(0, 0),
            (focal.dy - m.entry(1, 3)) / m.entry(0, 0),
          );

      final zoomed = zoomPlanTransform(
        start,
        2,
        focal,
        minScale: 0.1,
        maxScale: 10,
      );
      expect(zoomed.entry(0, 0), closeTo(start.entry(0, 0) * 2, 1e-12));
      expect(scenePoint(zoomed).dx, closeTo(scenePoint(start).dx, 1e-9));
      expect(scenePoint(zoomed).dy, closeTo(scenePoint(start).dy, 1e-9));

      final clamped = zoomPlanTransform(
        start,
        1000,
        focal,
        minScale: 0.1,
        maxScale: 0.5,
      );
      expect(clamped.entry(0, 0), 0.5);
    });
  });
}
