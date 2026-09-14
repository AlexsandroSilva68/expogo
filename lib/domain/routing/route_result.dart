import '../graph/graph_node.dart';

/// Resultado do cálculo de rota — nunca uma exceção não tratada quando
/// não existe caminho (RF09.1).
sealed class RouteResult {
  const RouteResult();
}

/// Uma rota válida foi encontrada.
class RouteFound extends RouteResult {
  final List<GraphNode> path;

  /// Soma dos pesos das arestas do caminho: **custo geométrico relativo**,
  /// em unidades da planta — não é distância em metros (CLAUDE.md §7.1).
  /// Serve para comparar rotas entre si; nunca deve ser exibido ao usuário
  /// como distância.
  final double totalWeight;

  const RouteFound({required this.path, required this.totalWeight});
}

/// Não existe caminho válido entre origem e destino no grafo atual.
class RouteNotFound extends RouteResult {
  const RouteNotFound();
}
