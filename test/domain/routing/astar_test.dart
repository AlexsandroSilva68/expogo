import 'package:expogo/data/fixtures/sample_corridor_graph.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/routing/astar.dart';
import 'package:expogo/domain/routing/route_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final router = const AStarRouter();

  group('AStarRouter com o grafo de exemplo (corredor)', () {
    final graph = SampleCorridorGraph.build();

    test('encontra rota entre dois nós conectados diretamente', () {
      final result = router.findRoute(
        graph,
        startId: SampleCorridorGraph.cruzamentoAId,
        goalId: SampleCorridorGraph.acessoExpositor12Id,
      );

      expect(result, isA<RouteFound>());
      final found = result as RouteFound;
      expect(
        found.path.map((n) => n.id).toList(),
        [SampleCorridorGraph.cruzamentoAId, SampleCorridorGraph.acessoExpositor12Id],
      );
      expect(found.totalWeight, 5);
    });

    test('encontra rota passando por múltiplos nós intermediários', () {
      final result = router.findRoute(
        graph,
        startId: SampleCorridorGraph.portaPrincipalId,
        goalId: SampleCorridorGraph.portaFundosId,
      );

      expect(result, isA<RouteFound>());
      final found = result as RouteFound;
      expect(found.path.map((n) => n.id).toList(), [
        SampleCorridorGraph.portaPrincipalId,
        SampleCorridorGraph.cruzamentoAId,
        SampleCorridorGraph.pracaAlimentacaoId,
        SampleCorridorGraph.cruzamentoBId,
        SampleCorridorGraph.portaFundosId,
      ]);
      // Soma das arestas do caminho: 10 + 10 + 10 + 10 = 40.
      expect(found.totalWeight, 40);
    });

    test(
      'quando a conexão direta entre dois nós não existe, encontra caminho alternativo '
      'sem usar uma conexão inexistente',
      () {
        // Não existe aresta direta entre portaPrincipal e pracaAlimentacao
        // no grafo de exemplo (ver SampleCorridorGraph) — a rota precisa
        // passar por cruzamentoA.
        final result = router.findRoute(
          graph,
          startId: SampleCorridorGraph.portaPrincipalId,
          goalId: SampleCorridorGraph.pracaAlimentacaoId,
        );

        expect(result, isA<RouteFound>());
        final found = result as RouteFound;
        expect(found.path.map((n) => n.id).toList(), [
          SampleCorridorGraph.portaPrincipalId,
          SampleCorridorGraph.cruzamentoAId,
          SampleCorridorGraph.pracaAlimentacaoId,
        ]);
        expect(found.totalWeight, 20);
      },
    );
  });

  group('AStarRouter com destino inalcançável', () {
    test('retorna RouteNotFound sem lançar exceção quando não existe caminho', () {
      // Grafo com um componente desconexo: "isolada" não tem nenhuma
      // aresta ligando-a ao restante do grafo.
      final graph = NavigableGraph(
        nodes: const [
          GraphNode(id: 'a', name: 'A', x: 0, y: 0, type: GraphNodeType.door),
          GraphNode(id: 'b', name: 'B', x: 10, y: 0, type: GraphNodeType.crossing),
          GraphNode(
            id: 'isolada',
            name: 'Sala Isolada',
            x: 100,
            y: 100,
            type: GraphNodeType.pointOfInterest,
          ),
        ],
        edges: const [
          GraphEdge(nodeAId: 'a', nodeBId: 'b', weight: 10, type: GraphEdgeType.corridor, via: 'Rua 1',
          direction: GraphEdgeDirection.bidirectional),
        ],
      );

      RouteResult? result;
      expect(
        () => result = router.findRoute(graph, startId: 'a', goalId: 'isolada'),
        returnsNormally,
      );
      expect(result, isA<RouteNotFound>());
    });
  });
}
