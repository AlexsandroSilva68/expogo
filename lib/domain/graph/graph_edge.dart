import 'graph_edge_type.dart';

/// Conexão entre dois nós fisicamente possível de percorrer.
///
/// A ausência de uma aresta entre dois nós já significa "não navegável" —
/// não existe um campo de flag para isso (ver CLAUDE.md, seção 7.2).
///
/// [weight] é o **custo geométrico relativo** da conexão, em unidades da
/// planta — **não é metro** (CLAUDE.md §7.1). Serve exclusivamente para
/// comparar custos entre rotas: nunca converter, nunca exibir ao usuário.
/// É um dado cadastrado na base, nunca calculado a partir das coordenadas
/// dos nós.
class GraphEdge {
  final String nodeAId;
  final String nodeBId;

  /// Custo geométrico relativo. Obrigatório: uma aresta sem custo não pode
  /// participar de comparação de rotas.
  final double weight;

  /// Natureza física da conexão. Obrigatório: o tipo existe para toda
  /// aresta da base, e um valor padrão esconderia ausência de dado.
  final GraphEdgeType type;

  /// Via (rua/avenida) à qual a aresta pertence, quando existe.
  ///
  /// **Legitimamente nulo** para as arestas de portão: na base da ABCasa,
  /// as 3 arestas `PORTAO` são exatamente as 3 sem via. Em todas as outras
  /// 2.124 a via está preenchida. `null` aqui significa "esta conexão não
  /// pertence a uma via", não "dado faltando".
  final String? via;

  /// Sentido de percurso permitido. Obrigatório e explícito (decisão D3).
  final GraphEdgeDirection direction;

  const GraphEdge({
    required this.nodeAId,
    required this.nodeBId,
    required this.weight,
    required this.type,
    required this.via,
    required this.direction,
  }) : assert(weight > 0, 'weight deve ser positivo');

  /// Retorna o id do nó do outro lado da aresta, dado um dos dois nós.
  String otherNode(String nodeId) {
    if (nodeId == nodeAId) return nodeBId;
    if (nodeId == nodeBId) return nodeAId;
    throw ArgumentError('Nó "$nodeId" não pertence a esta aresta');
  }

  /// Se é possível percorrer esta aresta partindo de [fromNodeId].
  ///
  /// Toda a base atual é bidirecional; este método existe para que o
  /// roteamento nunca precise presumir isso.
  bool isTraversableFrom(String fromNodeId) {
    return switch (direction) {
      GraphEdgeDirection.bidirectional => true,
      GraphEdgeDirection.aToB => fromNodeId == nodeAId,
      GraphEdgeDirection.bToA => fromNodeId == nodeBId,
    };
  }

  // Sem sufixo de unidade: o peso não tem unidade física declarada.
  @override
  String toString() => 'GraphEdge($nodeAId <-> $nodeBId, peso $weight)';
}
