import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/db/corridor_seeder.dart';
import 'package:expogo/data/fixtures/sample_corridor_graph.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/routing/astar.dart';
import 'package:expogo/domain/routing/route_result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late GraphRepository repository;

  setUp(() async {
    // Banco em memória isolado por teste — nenhum teste depende de estado
    // deixado por outro, nem da ordem de execução.
    db = await AppDatabase.open(inMemoryDatabasePath);
    repository = GraphRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('round-trip: nó e aresta inseridos são recuperados com os mesmos dados', () async {
    const nodeA = GraphNode(id: 'a', name: 'Nó A', x: 0, y: 0, type: GraphNodeType.door);
    const nodeB = GraphNode(id: 'b', name: 'Nó B', x: 10, y: 0, type: GraphNodeType.crossing);
    const edge = GraphEdge(nodeAId: 'a', nodeBId: 'b', weight: 12.5, type: GraphEdgeType.corridor, via: 'Rua 1',
          direction: GraphEdgeDirection.bidirectional);

    await repository.insertNode(nodeA);
    await repository.insertNode(nodeB);
    await repository.insertEdge(edge);

    final graph = await repository.loadGraph();

    expect(graph.nodeById('a'), nodeA);
    expect(graph.nodeById('b'), nodeB);
    final edgesFromA = graph.edgesFrom('a');
    expect(edgesFromA, hasLength(1));
    expect(edgesFromA.single.weight, 12.5);
    expect(edgesFromA.single.otherNode('a'), 'b');
  });

  test('arestas com ativo=false são excluídas do grafo reconstruído para roteamento', () async {
    const nodeA = GraphNode(id: 'a', name: 'A', x: 0, y: 0, type: GraphNodeType.door);
    const nodeB = GraphNode(id: 'b', name: 'B', x: 10, y: 0, type: GraphNodeType.crossing);
    const nodeC = GraphNode(id: 'c', name: 'C', x: 20, y: 0, type: GraphNodeType.door);

    await repository.insertNode(nodeA);
    await repository.insertNode(nodeB);
    await repository.insertNode(nodeC);
    await repository.insertEdge(
      const GraphEdge(nodeAId: 'a', nodeBId: 'b', weight: 10, type: GraphEdgeType.corridor, via: 'Rua 1',
          direction: GraphEdgeDirection.bidirectional),
    );
    await repository.insertEdge(
      const GraphEdge(nodeAId: 'b', nodeBId: 'c', weight: 10, type: GraphEdgeType.corridor, via: 'Rua 1',
          direction: GraphEdgeDirection.bidirectional),
      ativo: false,
    );

    final graph = await repository.loadGraph();

    // O nó continua existindo, mas a aresta inativa não aparece no grafo
    // usado para roteamento.
    expect(graph.nodeById('c'), nodeC);
    expect(graph.edgesFrom('b'), hasLength(1));
    expect(graph.edgesFrom('b').single.otherNode('b'), 'a');
    expect(graph.edgesFrom('c'), isEmpty);

    final router = const AStarRouter();
    final result = router.findRoute(graph, startId: 'a', goalId: 'c');
    expect(result, isA<RouteNotFound>());
  });

  test(
    'recusa aresta referenciando nó inexistente (chaves estrangeiras habilitadas)',
    () async {
      const nodeA = GraphNode(id: 'a', name: 'A', x: 0, y: 0, type: GraphNodeType.door);
      await repository.insertNode(nodeA);

      expect(
        () => repository.insertEdge(
          const GraphEdge(nodeAId: 'a', nodeBId: 'nao_existe', weight: 5, type: GraphEdgeType.corridor, via: 'Rua 1',
          direction: GraphEdgeDirection.bidirectional),
        ),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test(
    'grafo reconstruído a partir dos dados do seed produz a mesma rota do fixture em memória',
    () async {
      await CorridorSeeder(db).seedIfEmpty();

      final graph = await repository.loadGraph();
      final router = const AStarRouter();
      final result = router.findRoute(
        graph,
        startId: SampleCorridorGraph.portaPrincipalId,
        goalId: SampleCorridorGraph.portaFundosId,
      );

      // Mesmo cenário e mesmo resultado esperado do teste equivalente do
      // Módulo 1 (test/domain/routing/astar_test.dart), agora com o grafo
      // vindo do SQLite em vez do fixture direto em memória.
      expect(result, isA<RouteFound>());
      final found = result as RouteFound;
      expect(found.path.map((n) => n.id).toList(), [
        SampleCorridorGraph.portaPrincipalId,
        SampleCorridorGraph.cruzamentoAId,
        SampleCorridorGraph.pracaAlimentacaoId,
        SampleCorridorGraph.cruzamentoBId,
        SampleCorridorGraph.portaFundosId,
      ]);
      expect(found.totalWeight, 40);
    },
  );
}
