import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/routing/blocked_passage.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';

/// Bloqueio informado pelo visitante ("O caminho está bloqueado"): que
/// arestas saem do cálculo, e que a rota de fato desvia (CLAUDE.md §7.3).
void main() {
  GraphNode node(String id, [GraphNodeType type = GraphNodeType.crossing]) =>
      GraphNode(id: id, name: id, x: 0, y: 0, type: type);

  GraphEdge edge(String id, String a, String b, double w, String? via,
          [GraphEdgeType type = GraphEdgeType.corridor]) =>
      GraphEdge(
        id: id,
        nodeAId: a,
        nodeBId: b,
        weight: w,
        type: type,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      );

  // Rua 5:   A ── B ── C ── D      (corredores R1..R3)
  // Estande S fica entre B e C, na Rua 5 (acessos S-B e S-C).
  // Avenida K liga A e D por fora (K1, K2 via E), e cruza a Rua 5 em B
  // (KB: B-F, outra via).
  final graph = NavigableGraph(
    nodes: [
      node('A'), node('B'), node('C'), node('D'), node('E'), node('F'),
      node('S', GraphNodeType.exhibitorAccess),
      node('T', GraphNodeType.exhibitorAccess),
    ],
    edges: [
      edge('R1', 'A', 'B', 10, 'Rua 5'),
      edge('R2', 'B', 'C', 10, 'Rua 5'),
      edge('R3', 'C', 'D', 10, 'Rua 5'),
      edge('S1', 'S', 'B', 4, 'Rua 5', GraphEdgeType.access),
      edge('S2', 'S', 'C', 6, 'Rua 5', GraphEdgeType.access),
      edge('T1', 'T', 'C', 5, 'Rua 5', GraphEdgeType.access),
      edge('T2', 'T', 'D', 5, 'Rua 5', GraphEdgeType.access),
      edge('K1', 'A', 'E', 30, 'Avenida K'),
      edge('K2', 'E', 'D', 30, 'Avenida K'),
      edge('KB', 'B', 'F', 10, 'Avenida L'),
    ],
  );

  group('edgesOfVia', () {
    test('a via inteira: corredores e acessos que correm ao longo dela', () {
      expect(edgesOfVia(graph, 'Rua 5'),
          {'R1', 'R2', 'R3', 'S1', 'S2', 'T1', 'T2'});
    });

    test('a travessia por outra via continua no grafo', () {
      final g = withoutEdges(graph, edgesOfVia(graph, 'Rua 5'));
      expect(g.edges.map((e) => e.id), containsAll(['K1', 'K2', 'KB']));
      expect(graph.edges, hasLength(10), reason: 'o grafo original não muda');
    });
  });

  group('edgesOfViaStretch', () {
    test('entre B e C: o corredor e o estande que fica dentro do trecho', () {
      expect(edgesOfViaStretch(graph, 'Rua 5', 'B', 'C'), {'R2', 'S1', 'S2'});
    });

    test('a ordem dos cruzamentos não importa', () {
      expect(edgesOfViaStretch(graph, 'Rua 5', 'C', 'B'),
          edgesOfViaStretch(graph, 'Rua 5', 'B', 'C'));
    });

    test('estande com um lado fora do trecho não é bloqueado', () {
      // T liga C (dentro) e D (fora de B–C).
      final edges = edgesOfViaStretch(graph, 'Rua 5', 'B', 'C');
      expect(edges.intersection({'T1', 'T2'}), isEmpty);
    });

    test('trecho longo cobre todos os corredores no caminho', () {
      expect(edgesOfViaStretch(graph, 'Rua 5', 'A', 'D'),
          {'R1', 'R2', 'R3', 'S1', 'S2', 'T1', 'T2'});
    });

    test('mesmo cruzamento ou cruzamentos fora da via: nada', () {
      expect(edgesOfViaStretch(graph, 'Rua 5', 'B', 'B'), isEmpty);
      expect(edgesOfViaStretch(graph, 'Rua 5', 'A', 'E'), isEmpty);
    });
  });

  group('nearbyNodeIds', () {
    test('ordena pelos mais próximos das sementes', () {
      final ids = nearbyNodeIds(graph, {'B'},
          accept: (n) => n.type == GraphNodeType.exhibitorAccess);
      expect(ids, ['S', 'T']);
    });

    test('não atravessa um estande (destino, não passagem)', () {
      // Só com S1 e S2 ligando B a C pelo estande e sem corredor R2, T não
      // pode ser alcançado passando por S.
      final g = withoutEdges(graph, {'R2', 'R1', 'R3', 'K1', 'K2'});
      final ids = nearbyNodeIds(g, {'B'},
          accept: (n) => n.type == GraphNodeType.exhibitorAccess);
      expect(ids, ['S']);
    });

    test('respeita o limite e ignora sementes inexistentes', () {
      final ids = nearbyNodeIds(graph, {'B', 'ZZZ'},
          accept: (n) => true, limit: 3);
      expect(ids, hasLength(3));
      expect(ids.first, 'B');
    });
  });

  test('BlockedPassage: rótulos legíveis', () {
    const whole = BlockedPassage(via: 'Rua 5', edgeIds: {'R1'});
    expect(whole.wholeVia, isTrue);
    expect(whole.label, 'Rua 5');
    const stretch = BlockedPassage(
      via: 'Rua 5',
      edgeIds: {'R2'},
      fromCrossingNodeId: 'B',
      toCrossingNodeId: 'C',
      fromLabel: 'Avenida K',
      toLabel: 'Avenida L',
      reason: BlockReason.obra,
    );
    expect(stretch.label, 'Rua 5, entre a Avenida K e a Avenida L');
    expect(stretch.labelWithReason,
        'Rua 5, entre a Avenida K e a Avenida L (obra ou manutenção)');
  });

  group('base real da ABCasa', () {
    late Database db;
    late NavigableGraph real;
    const router = MulticriteriaRouter();

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final load = const BaseEspacialLoader().loadFromContents(
        nodesCsv: File('assets/base_espacial/nos.csv').readAsStringSync(),
        edgesCsv: File('assets/base_espacial/arestas.csv').readAsStringSync(),
      );
      db = await AppDatabase.open(inMemoryDatabasePath);
      await BaseEspacialImporter(db).import(load);
      real = await GraphRepository(db).loadGraph();
    });

    tearDownAll(() async => db.close());

    Set<String> viasOf(RoutePlanFound plan) => {
      for (final e in plan.edges)
        if (e.via != null) e.via!,
    };

    test('bloquear a Rua 7 inteira: a rota desvia e não usa nada dela', () {
      // Rota de cruzamento a cruzamento ao longo da Rua 7.
      const o = 'X|Rua 7|Avenida H', d = 'X|Rua 7|Avenida L';
      final before = router.findRoute(real, originId: o, destinationIds: {d});
      expect(before, isA<RoutePlanFound>());
      expect(viasOf(before as RoutePlanFound), contains('Rua 7'));

      final blocked = edgesOfVia(real, 'Rua 7');
      final after = router.findRoute(withoutEdges(real, blocked),
          originId: o, destinationIds: {d});
      expect(after, isA<RoutePlanFound>());
      final plan = after as RoutePlanFound;
      expect(plan.edges.where((e) => blocked.contains(e.id)), isEmpty);
      expect(plan.totalWeight, greaterThan(before.totalWeight));
    });

    test('bloquear só um trecho da Rua 7: o resto da via continua usável', () {
      const o = 'X|Rua 7|Avenida H', d = 'X|Rua 7|Avenida L';
      final stretch = edgesOfViaStretch(
          real, 'Rua 7', 'X|Rua 7|Avenida I', 'X|Rua 7|Avenida J');
      expect(stretch, isNotEmpty);
      expect(stretch.length, lessThan(edgesOfVia(real, 'Rua 7').length));
      final after = router.findRoute(withoutEdges(real, stretch),
          originId: o, destinationIds: {d});
      expect(after, isA<RoutePlanFound>());
      final plan = after as RoutePlanFound;
      expect(plan.edges.where((e) => stretch.contains(e.id)), isEmpty);

      // Fora do trecho (de J até L), a Rua 7 continua valendo.
      final outside = router.findRoute(withoutEdges(real, stretch),
          originId: 'X|Rua 7|Avenida J', destinationIds: {d});
      expect(outside, isA<RoutePlanFound>());
      expect(viasOf(outside as RoutePlanFound), {'Rua 7'});
    });
  });
}
