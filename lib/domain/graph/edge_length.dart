import 'graph_edge.dart';
import 'graph_node.dart';

/// Comprimento L1 (Manhattan) do traçado físico de [edge]: [nodeA] →
/// pontos de `edge.geometry` → [nodeB], somando cada segmento.
///
/// Sem traçado, é o L1 entre as pontas. Com traçado, nunca é menor que
/// ele (desigualdade triangular do L1) — por isso, se um dia o peso de uma
/// aresta com traçado for definido por este comprimento, qualquer
/// estimativa por L1 (ou euclidiana) entre nós continua admissível.
///
/// **Não é metro** e não é o `weight` cadastrado (`CLAUDE.md` §7.1): é a
/// regra geométrica de referência para conferir ou, no futuro, derivar o
/// peso. Nada no roteamento a usa hoje.
///
/// [nodeA] e [nodeB] precisam ser as pontas da aresta, nessa ordem.
double edgeL1Length(GraphEdge edge, GraphNode nodeA, GraphNode nodeB) {
  if (nodeA.id != edge.nodeAId || nodeB.id != edge.nodeBId) {
    throw ArgumentError(
      'As pontas informadas (${nodeA.id}, ${nodeB.id}) não são as da aresta '
      '(${edge.nodeAId}, ${edge.nodeBId}).',
    );
  }
  var length = 0.0;
  var (px, py) = (nodeA.x, nodeA.y);
  for (final p in [...edge.geometry, EdgeGeometryPoint(nodeB.x, nodeB.y)]) {
    length += (p.x - px).abs() + (p.y - py).abs();
    (px, py) = (p.x, p.y);
  }
  return length;
}
