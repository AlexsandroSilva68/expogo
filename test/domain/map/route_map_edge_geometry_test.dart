import 'package:expogo/app/checkpoint_session.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';

/// `RouteMapGeometry` com traçado físico de aresta (M3.2.3A): a linha usa
/// as arestas **exatas** do plano, no sentido percorrido; os pontos de
/// traçado nunca viram nó, checkpoint nem instrução.
void main() {
  const transform = SpatialCoordinateTransform(maxImageY: 2820);
  final frame = MapFrame.abcasa(transform);

  // Coordenadas dadas em imagem (como a planta) e convertidas para domínio.
  GraphNode node(String id, double x, double imageY,
          {String? rua, String? avenida}) =>
      GraphNode(
        id: id,
        name: id,
        x: x,
        y: transform.toDomainY(imageY),
        type: GraphNodeType.crossing,
        rua: rua,
        avenida: avenida,
      );
  EdgeGeometryPoint pt(double x, double imageY) =>
      EdgeGeometryPoint(x, transform.toDomainY(imageY));

  GraphEdge edge(String id, GraphNode a, GraphNode b, String via,
          [List<EdgeGeometryPoint> geometry = const []]) =>
      GraphEdge(
        id: id,
        nodeAId: a.id,
        nodeBId: b.id,
        weight: 100,
        type: GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
        geometry: geometry,
      );

  RoutePlanFound plan(List<GraphNode> path, List<GraphEdge> edges) =>
      RoutePlanFound(
        path: path,
        edges: edges,
        totalWeight: 100.0 * edges.length,
        viaChanges: 0,
        destinationNodeId: path.last.id,
        dminWeight: 100,
        weightLimit: 102,
      );

  final a = node('A', 1000, 1826, rua: 'Rua 7', avenida: 'Avenida G');
  final b = node('B', 1200, 1826, rua: 'Rua 7', avenida: 'Avenida H');
  final c = node('C', 1200, 1665, rua: 'Rua 8', avenida: 'Avenida H');
  // A → B com desvio: desce pela Avenida G e volta.
  final curva = [pt(1000, 1869), pt(1200, 1869)];

  test('A. sem traçado: exatamente a linha nó a nó do M3.2', () {
    final pl = plan([a, b, c], [edge('E1', a, b, 'Rua 7'), edge('E2', b, c, 'Avenida H')]);
    final g = RouteMapGeometry.fromPlan(pl, frame);
    expect(g.polyline, [frame.project(a), frame.project(b), frame.project(c)]);
    expect(g.nodePolylineIndices, [0, 1, 2]);
    expect(g.nodeIds, ['A', 'B', 'C']);
  });

  test('B. aresta com traçado acrescenta os pontos entre os nós', () {
    final pl = plan([a, b], [edge('E1', a, b, 'Rua 7', curva)]);
    final g = RouteMapGeometry.fromPlan(pl, frame);
    expect(g.polyline, [
      const MapPoint(1000, 1826),
      const MapPoint(1000, 1869),
      const MapPoint(1200, 1869),
      const MapPoint(1200, 1826),
    ]);
  });

  test('C. aresta percorrida ao contrário: traçado invertido, linha contínua',
      () {
    // Armazenada A→B, percorrida B→A.
    final pl = plan([b, a], [edge('E1', a, b, 'Rua 7', curva)]);
    final g = RouteMapGeometry.fromPlan(pl, frame);
    expect(g.polyline, [
      const MapPoint(1200, 1826),
      const MapPoint(1200, 1869),
      const MapPoint(1000, 1869),
      const MapPoint(1000, 1826),
    ]);
    // Sem saltos: cada passo muda só x ou só y (traçado ortogonal).
    for (var i = 1; i < g.polyline.length; i++) {
      final d = g.polyline[i], o = g.polyline[i - 1];
      expect(d.x == o.x || d.y == o.y, isTrue, reason: 'passo $i');
    }
  });

  test('D. arestas paralelas: usa o traçado da aresta que o plano escolheu',
      () {
    final reta = edge('E1', a, b, 'Rua 7');
    final comCurva = edge('E2', a, b, 'Rua 7', curva);

    final pelaReta = RouteMapGeometry.fromPlan(plan([a, b], [reta]), frame);
    final pelaCurva = RouteMapGeometry.fromPlan(plan([a, b], [comCurva]), frame);
    expect(pelaReta.polyline, hasLength(2));
    expect(pelaCurva.polyline, hasLength(4));
  });

  test('E/F/G. índices dos nós, origem e destino ignoram pontos de traçado',
      () {
    final pl = plan([a, b, c],
        [edge('E1', a, b, 'Rua 7', curva), edge('E2', b, c, 'Avenida H')]);
    final g = RouteMapGeometry.fromPlan(pl, frame);

    expect(g.polyline, hasLength(5));
    expect(g.nodePolylineIndices, [0, 3, 4]);
    expect(g.nodeIds, ['A', 'B', 'C']);
    for (var i = 0; i < pl.path.length; i++) {
      expect(g.nodePoint(i), frame.project(pl.path[i]));
    }
    expect(g.origin, frame.project(a));
    expect(g.destination, frame.project(c));
  });

  test('H/I. limites incluem o traçado; sem traçado, iguais aos de antes', () {
    final reta = RouteMapGeometry.fromPlan(plan([a, b], [edge('E1', a, b, 'Rua 7')]), frame);
    expect(reta.bounds.maxY, 1826);
    expect(reta.bounds.toString(), MapBounds.around(reta.polyline).toString());

    final comCurva =
        RouteMapGeometry.fromPlan(plan([a, b], [edge('E1', a, b, 'Rua 7', curva)]), frame);
    expect(comCurva.bounds.maxY, 1869, reason: 'a curva não é cortada');
    expect(comCurva.bounds.minX, 1000);
    expect(comCurva.bounds.maxX, 1200);
  });

  test('J. projetar não altera o plano', () {
    final edges = [edge('E1', a, b, 'Rua 7', List.unmodifiable(curva))];
    final pl = plan([a, b], edges);
    RouteMapGeometry.fromPlan(pl, frame);
    expect(pl.path.map((n) => n.id), ['A', 'B']);
    expect(identical(pl.edges.single, edges.single), isTrue);
    expect(pl.edges.single.geometry, curva);
  });

  test('plano incoerente (aresta que não liga os nós) é recusado', () {
    expect(
      () => RouteMapGeometry.fromPlan(plan([a, c], [edge('E1', a, b, 'Rua 7')]), frame),
      throwsArgumentError,
    );
    expect(
      () => RouteMapGeometry.fromPlan(
          plan([a, b, c], [edge('E1', a, b, 'Rua 7')]), frame),
      throwsArgumentError,
    );
  });

  test('pontos de traçado não viram checkpoint nem instrução', () {
    final semCurva = plan([a, b, c],
        [edge('E1', a, b, 'Rua 7'), edge('E2', b, c, 'Avenida H')]);
    final comCurva = plan([a, b, c],
        [edge('E1', a, b, 'Rua 7', curva), edge('E2', b, c, 'Avenida H')]);

    const generator = RouteInstructionGenerator();
    const renderer = RouteInstructionRenderer();
    final i1 = generator.generate(semCurva);
    final i2 = generator.generate(comCurva);

    // O caminho do plano continua só com nós.
    expect(comCurva.path.map((n) => n.id), ['A', 'B', 'C']);
    // Mesmos checkpoints (só nós), mesmas instruções, mesmas frases.
    expect(i2.checkpoints.map((c) => c.node.id), ['A', 'B', 'C']);
    expect(i2.checkpoints.map((c) => c.node.id), i1.checkpoints.map((c) => c.node.id));
    expect(i2.instructions.map((i) => i.kind), i1.instructions.map((i) => i.kind));
    expect(renderer.renderAll(i2.instructions), renderer.renderAll(i1.instructions));

    final session = CheckpointSession.start(RecommendedRouteFound(
      origin: const Place(
          id: 'o', type: PlaceType.crossing, displayName: 'o', technicalId: 'A'),
      destination: const Place(
          id: 'd', type: PlaceType.crossing, displayName: 'd', technicalId: 'C'),
      plan: comCurva,
      instructions: i2,
      instructionTexts: renderer.renderAll(i2.instructions),
    ));
    expect(session.totalSteps, 2);
    expect(session.pendingCheckpoint!.node.id, 'B');
    expect(session.checkpoints.map((c) => c.node.id), ['A', 'B', 'C'],
        reason: 'a sessão só vê nós; os 2 pontos de traçado não aparecem');
  });
}
