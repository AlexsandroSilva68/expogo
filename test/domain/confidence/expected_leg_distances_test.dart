import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/data/fixtures/sample_corridor_graph.dart';
import 'package:expogo/domain/confidence/expected_leg_distances.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';

void main() {
  group('deriveExpectedLegDistances', () {
    test('deriva a distância cadastrada de cada aresta do caminho, em ordem', () {
      final graph = SampleCorridorGraph.build();
      final path = [
        graph.nodeById(SampleCorridorGraph.portaPrincipalId)!,
        graph.nodeById(SampleCorridorGraph.cruzamentoAId)!,
        graph.nodeById(SampleCorridorGraph.pracaAlimentacaoId)!,
      ];

      final distances = deriveExpectedLegDistances(path: path, graph: graph);

      expect(distances, [10, 10]);
    });

    test('caminho de um único nó não gera nenhuma distância', () {
      final graph = SampleCorridorGraph.build();
      final path = [graph.nodeById(SampleCorridorGraph.portaPrincipalId)!];

      expect(deriveExpectedLegDistances(path: path, graph: graph), isEmpty);
    });

    test('lança ArgumentError se não houver aresta direta entre nós consecutivos', () {
      const a = GraphNode(id: 'a', name: 'A', x: 0, y: 0, type: GraphNodeType.door);
      const b = GraphNode(id: 'b', name: 'B', x: 10, y: 0, type: GraphNodeType.door);
      final graph = NavigableGraph(nodes: const [a, b], edges: const []);

      expect(
        () => deriveExpectedLegDistances(path: [a, b], graph: graph),
        throwsArgumentError,
      );
    });
  });
}
