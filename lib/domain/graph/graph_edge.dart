import 'graph_edge_type.dart';

/// Ponto **só de forma** do traçado físico de uma aresta (M3.2.3A), em
/// coordenada de **domínio** (+y para cima, `CLAUDE.md` §7.4).
///
/// Não é nó: não tem id navegacional, não entra no caminho do roteador,
/// não vira checkpoint, instrução, origem nem destino. Existe apenas para
/// desenhar (e, no futuro, orientar) a conexão como ela é na planta quando
/// ela não é a reta entre os dois nós.
class EdgeGeometryPoint {
  final double x;
  final double y;

  const EdgeGeometryPoint(this.x, this.y);

  @override
  bool operator ==(Object other) =>
      other is EdgeGeometryPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'EdgeGeometryPoint($x, $y)';
}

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
  /// Identificador oficial da aresta na base (`arestas.csv`, coluna `id`,
  /// por exemplo `E0160`). É o que distingue arestas **paralelas** entre os
  /// mesmos dois nós — o par de nós não basta num multigrafo.
  ///
  /// `null` só em grafos sintéticos e no corredor de exemplo do Módulo 1,
  /// que não vêm da base. Toda aresta carregada da base tem id.
  final String? id;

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

  /// Pontos **intermediários** do traçado físico, de [nodeAId] para
  /// [nodeBId] — sem as pontas, que são os próprios nós. Vazio quando a
  /// conexão é a reta entre os nós (o caso de toda a base hoje).
  ///
  /// Para percorrer a aresta num sentido qualquer, use [geometryFrom].
  final List<EdgeGeometryPoint> geometry;

  const GraphEdge({
    this.id,
    required this.nodeAId,
    required this.nodeBId,
    required this.weight,
    required this.type,
    required this.via,
    required this.direction,
    this.geometry = const [],
  }) : assert(weight > 0, 'weight deve ser positivo');

  /// Retorna o id do nó do outro lado da aresta, dado um dos dois nós.
  String otherNode(String nodeId) {
    if (nodeId == nodeAId) return nodeBId;
    if (nodeId == nodeBId) return nodeAId;
    throw ArgumentError('Nó "$nodeId" não pertence a esta aresta');
  }

  /// Pontos intermediários na ordem de quem percorre a aresta saindo de
  /// [fromNodeId]: [geometry] como está (de A para B) ou invertida (de B
  /// para A). Lança se [fromNodeId] não for uma das pontas.
  List<EdgeGeometryPoint> geometryFrom(String fromNodeId) {
    if (fromNodeId == nodeAId) return geometry;
    if (fromNodeId == nodeBId) return geometry.reversed.toList(growable: false);
    throw ArgumentError('Nó "$fromNodeId" não pertence a esta aresta');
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
  String toString() => 'GraphEdge(${id == null ? '' : '$id, '}'
      '$nodeAId <-> $nodeBId, peso $weight)';
}
