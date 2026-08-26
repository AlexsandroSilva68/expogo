import '../graph/graph_node.dart';

/// Resultado do cálculo de rota — nunca uma exceção não tratada quando
/// não existe caminho (RF09.1).
sealed class RouteResult {
  const RouteResult();
}

/// Uma rota válida foi encontrada.
class RouteFound extends RouteResult {
  final List<GraphNode> path;
  final double totalDistanceMeters;

  const RouteFound({required this.path, required this.totalDistanceMeters});
}

/// Não existe caminho válido entre origem e destino no grafo atual.
class RouteNotFound extends RouteResult {
  const RouteNotFound();
}
