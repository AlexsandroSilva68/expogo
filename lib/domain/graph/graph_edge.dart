/// Conexão entre dois nós fisicamente possível de percorrer.
///
/// A ausência de uma aresta entre dois nós já significa "não navegável" —
/// não existe um campo de flag para isso (ver CLAUDE.md, seção 7).
/// `distanceMeters` é um dado cadastrado (medido manualmente), nunca
/// calculado a partir das coordenadas dos nós.
class GraphEdge {
  final String nodeAId;
  final String nodeBId;
  final double distanceMeters;

  const GraphEdge({
    required this.nodeAId,
    required this.nodeBId,
    required this.distanceMeters,
  }) : assert(distanceMeters > 0, 'distanceMeters deve ser positiva');

  /// Retorna o id do nó do outro lado da aresta, dado um dos dois nós.
  String otherNode(String nodeId) {
    if (nodeId == nodeAId) return nodeBId;
    if (nodeId == nodeBId) return nodeAId;
    throw ArgumentError('Nó "$nodeId" não pertence a esta aresta');
  }

  @override
  String toString() => 'GraphEdge($nodeAId <-> $nodeBId, ${distanceMeters}m)';
}
