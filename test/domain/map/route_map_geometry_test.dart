import 'dart:io';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// `RouteMapGeometry` (M3.2): o `RoutePlan` real, projetado na planta, sem
/// nenhuma decisão de rota. Os planos vêm do roteador de verdade sobre a
/// base da ABCasa.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late MapFrame frame;
  const router = MulticriteriaRouter();

  setUpAll(() async {
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: File('assets/base_espacial/nos.csv').readAsStringSync(),
      edgesCsv: File('assets/base_espacial/arestas.csv').readAsStringSync(),
      edgeGeometryCsv: File('assets/base_espacial/arestas_geometria.csv')
          .readAsStringSync(),
    );
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    final repository = GraphRepository(db);
    graph = await repository.loadGraph();
    frame = MapFrame.abcasa(
      SpatialCoordinateTransform(maxImageY: (await repository.readMaxImageY())!),
    );
  });

  tearDownAll(() async => db.close());

  RoutePlanFound route(String originId, Set<String> destinationIds) {
    final result = router.findRoute(
      graph,
      originId: originId,
      destinationIds: destinationIds,
    );
    expect(result, isA<RoutePlanFound>());
    return result as RoutePlanFound;
  }

  // Pontos reais (nos.csv): 3UD PLASTIC tem PA0001 (Rua 11) e PA0002
  // (Avenida P); 5L TREVISAN tem PA0207 (Rua 7) e PA0208 (Avenida L).
  late final RoutePlanFound tresUdPara5l =
      route('P|PA0001', {'P|PA0207', 'P|PA0208'});
  // Outra região da feira: SHOW HOUSE (Rua 10) → 5L TREVISAN.
  late final RoutePlanFound showHousePara5l =
      route('P|PA0393', {'P|PA0207', 'P|PA0208'});

  group('RouteMapGeometry a partir de planos reais', () {
    for (final (nome, plano) in [
      ('3UD PLASTIC → 5L TREVISAN', () => tresUdPara5l),
      ('SHOW HOUSE → 5L TREVISAN', () => showHousePara5l),
    ]) {
      test('$nome: um ponto por nó do caminho, na ordem do plano', () {
        final plan = plano();
        final geometry = RouteMapGeometry.fromPlan(plan, frame);

        expect(plan.path.length, greaterThan(2),
            reason: 'rota real com nós intermediários');
        expect(geometry.polyline, hasLength(plan.path.length));
        expect(geometry.nodeIds, [for (final n in plan.path) n.id]);
        for (var i = 0; i < plan.path.length; i++) {
          // Cada ponto é exatamente o MapFrame do nó original.
          expect(geometry.polyline[i], frame.project(plan.path[i]),
              reason: plan.path[i].id);
        }
      });

      test('$nome: origem é o primeiro nó e destino o último (o escolhido '
          'pelo roteador)', () {
        final plan = plano();
        final geometry = RouteMapGeometry.fromPlan(plan, frame);

        expect(geometry.origin, frame.project(plan.path.first));
        expect(geometry.destination, frame.project(plan.path.last));
        expect(plan.path.last.id, plan.destinationNodeId);
        expect(geometry.nodeIds.last, plan.destinationNodeId);
      });

      test('$nome: bounds englobam todos os pontos e são justos', () {
        final geometry = RouteMapGeometry.fromPlan(plano(), frame);
        final b = geometry.bounds;

        expect(geometry.polyline.every(b.contains), isTrue);
        final xs = geometry.polyline.map((p) => p.x);
        final ys = geometry.polyline.map((p) => p.y);
        expect(b.minX, xs.reduce((a, c) => a < c ? a : c));
        expect(b.maxX, xs.reduce((a, c) => a > c ? a : c));
        expect(b.minY, ys.reduce((a, c) => a < c ? a : c));
        expect(b.maxY, ys.reduce((a, c) => a > c ? a : c));
        expect(frame.contains(MapPoint(b.minX, b.minY)), isTrue);
        expect(frame.contains(MapPoint(b.maxX, b.maxY)), isTrue);
      });

      test('$nome: projetar não altera o plano', () {
        final plan = plano();
        final pathIds = [for (final n in plan.path) n.id];
        final edges = List.of(plan.edges);
        final weight = plan.totalWeight;
        final changes = plan.viaChanges;

        final geometry = RouteMapGeometry.fromPlan(plan, frame);

        expect([for (final n in plan.path) n.id], pathIds);
        expect(plan.edges, edges);
        expect(plan.totalWeight, weight);
        expect(plan.viaChanges, changes);
        // E a geometria não pode ser editada por quem a recebe.
        expect(() => geometry.polyline.add(const MapPoint(0, 0)),
            throwsUnsupportedError);
        expect(() => geometry.nodeIds.add('X'), throwsUnsupportedError);
      });
    }

    test('as duas rotas ficam em regiões diferentes da planta', () {
      final a = RouteMapGeometry.fromPlan(tresUdPara5l, frame).bounds;
      final b = RouteMapGeometry.fromPlan(showHousePara5l, frame).bounds;
      expect(a.center, isNot(b.center));
    });
  });

  group('rotas degeneradas', () {
    GraphNode node(String id, double x, double y) => GraphNode(
          id: id,
          name: id,
          x: x,
          y: y,
          type: GraphNodeType.crossing,
        );

    RoutePlanFound plan(List<GraphNode> path) => RoutePlanFound(
          path: path,
          edges: const [],
          totalWeight: 0,
          viaChanges: 0,
          destinationNodeId: path.isEmpty ? '' : path.last.id,
          dminWeight: 0,
          weightLimit: 0,
        );

    test('custo zero (um nó só): origem = destino, bounds sem área', () {
      final g = RouteMapGeometry.fromPlan(plan([node('A', 500, 700)]), frame);

      expect(g.polyline, hasLength(1));
      expect(g.origin, g.destination);
      expect(g.bounds.width, 0);
      expect(g.bounds.height, 0);
      expect(g.bounds.contains(g.origin), isTrue);
    });

    test('nós consecutivos no mesmo lugar são preservados, não removidos', () {
      final g = RouteMapGeometry.fromPlan(
        plan([node('A', 100, 100), node('B', 100, 100), node('C', 300, 100)]),
        frame,
      );
      expect(g.nodeIds, ['A', 'B', 'C']);
      expect(g.polyline[0], g.polyline[1]);
      expect(g.bounds.height, 0);
    });

    test('plano sem nenhum nó é recusado com erro claro', () {
      expect(() => RouteMapGeometry.fromPlan(plan(const []), frame),
          throwsArgumentError);
      expect(() => MapBounds.around(const []), throwsArgumentError);
    });
  });
}
