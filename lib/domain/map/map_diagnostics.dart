import '../graph/graph_edge_type.dart';
import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';
import 'map_frame.dart';

/// Camadas de **diagnóstico** do mapa (M3.1), derivadas do grafo real.
///
/// Servem para conferir visualmente que a base cai sobre a planta. Não são
/// posição de visitante, não são rota e não alteram nada da base.
class MapDiagnostics {
  const MapDiagnostics._();

  /// Os cruzamentos estruturais do grafo, projetados na planta, em ordem de
  /// id (estável entre execuções).
  static List<MapPoint> crossings(NavigableGraph graph, MapFrame frame) {
    final nodes = graph.nodes
        .where((node) => node.type == GraphNodeType.crossing)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return [for (final node in nodes) frame.project(node)];
  }

  /// Os corredores (arestas CORREDOR) como segmentos retos na planta —
  /// traçado de reserva quando a imagem da planta não está no build.
  static List<MapSegment> corridors(NavigableGraph graph, MapFrame frame) => [
        for (final edge in graph.edges)
          if (edge.type == GraphEdgeType.corridor)
            MapSegment(
              frame.project(graph.nodeById(edge.nodeAId)!),
              frame.project(graph.nodeById(edge.nodeBId)!),
            ),
      ];
}
