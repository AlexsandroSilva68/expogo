import 'graph_edge.dart';
import 'graph_node.dart';

/// Grafo do ambiente navegável: nós conhecidos e as conexões
/// fisicamente possíveis entre eles.
///
/// As arestas são não-direcionadas (se é possível andar de A até B, também
/// é possível andar de B até A).
class NavigableGraph {
  final Map<String, GraphNode> _nodesById;
  final List<GraphEdge> _edges;
  final Map<String, List<GraphEdge>> _edgesByNodeId;

  NavigableGraph({required List<GraphNode> nodes, required List<GraphEdge> edges})
      : _nodesById = {for (final node in nodes) node.id: node},
        _edges = List.unmodifiable(edges),
        _edgesByNodeId = _buildAdjacency(edges) {
    for (final edge in _edges) {
      if (!_nodesById.containsKey(edge.nodeAId) ||
          !_nodesById.containsKey(edge.nodeBId)) {
        throw ArgumentError(
          'Aresta referencia nó inexistente: ${edge.nodeAId} <-> ${edge.nodeBId}',
        );
      }
    }
  }

  static Map<String, List<GraphEdge>> _buildAdjacency(List<GraphEdge> edges) {
    final adjacency = <String, List<GraphEdge>>{};
    for (final edge in edges) {
      adjacency.putIfAbsent(edge.nodeAId, () => []).add(edge);
      adjacency.putIfAbsent(edge.nodeBId, () => []).add(edge);
    }
    return adjacency;
  }

  List<GraphNode> get nodes => List.unmodifiable(_nodesById.values);

  List<GraphEdge> get edges => _edges;

  GraphNode? nodeById(String id) => _nodesById[id];

  /// Arestas que partem de [nodeId]. Vazia se o nó não existir ou não
  /// tiver conexões — nunca lança exceção.
  List<GraphEdge> edgesFrom(String nodeId) =>
      _edgesByNodeId[nodeId] ?? const [];
}
