import 'package:collection/collection.dart';

import '../graph/navigable_graph.dart';
import 'transit_policy.dart';

/// **Stage A** do critério oficial: menor peso geométrico entre a origem e
/// cada nó alcançável, por **Dijkstra puro (`h = 0`)**.
///
/// Dijkstra e não A*: com ~1.100 nós o desempenho é irrelevante, e usar
/// `h = 0` elimina a heurística como fonte de dúvida enquanto o resto é
/// validado (`CLAUDE.md` §8). Trocar por A* depois é seguro desde que se
/// verifique que as rotas não mudam.
///
/// O peso é custo geométrico relativo da planta — **nunca metro**
/// (`CLAUDE.md` §7.1). O resultado não deve ser rotulado como distância.
///
/// Respeita a mesma regra de trânsito da busca multicritério
/// ([TransitPolicy]): um nó restrito é **alcançado** (recebe peso) mas não
/// é **expandido**. Se esta etapa ignorasse a regra, `Dmin` poderia sair
/// artificialmente baixo — passando por dentro de um POI — e o limite de
/// 2% derivado dele ficaria errado para todo o resto do cálculo.
class MinWeightSearch {
  const MinWeightSearch();

  /// Menor peso acumulado da origem até cada nó alcançável.
  ///
  /// A origem aparece com peso 0. Nós inalcançáveis simplesmente não
  /// aparecem no mapa — nunca lança exceção.
  Map<String, double> shortestWeightsFrom(
    NavigableGraph graph, {
    required String originId,
  }) {
    final best = <String, double>{};
    if (graph.nodeById(originId) == null) return best;

    final settled = <String>{};
    final queue = HeapPriorityQueue<_WeightedNode>(
      (a, b) => a.weight.compareTo(b.weight),
    );

    best[originId] = 0;
    queue.add(_WeightedNode(originId, 0));

    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      if (!settled.add(current.id)) continue;

      final node = graph.nodeById(current.id);
      if (node == null) continue;

      // Nó restrito que não é a origem é ponto final: foi alcançado, mas
      // não serve de passagem.
      if (!TransitPolicy.canExpandFrom(node, originId: originId)) continue;

      // Percorre **cada aresta individualmente** — arestas paralelas entre
      // os mesmos dois nós são alternativas distintas e nenhuma pode ser
      // colapsada (requisito de multigrafo).
      for (final edge in graph.edgesFrom(current.id)) {
        if (!edge.isTraversableFrom(current.id)) continue;

        final neighborId = edge.otherNode(current.id);
        final candidate = current.weight + edge.weight;
        final known = best[neighborId];

        if (known == null || candidate < known) {
          best[neighborId] = candidate;
          queue.add(_WeightedNode(neighborId, candidate));
        }
      }
    }

    return best;
  }

  /// `Dmin` **global**: o menor peso entre a origem e *qualquer* um dos
  /// [targetIds].
  ///
  /// Devolve `null` quando nenhum destino candidato é alcançável.
  ///
  /// Global de propósito: escolher antes um ponto de aproximação e só
  /// depois calcular a tolerância produziria um limite derivado de um
  /// destino que talvez nem seja o melhor.
  double? globalMinWeight(
    NavigableGraph graph, {
    required String originId,
    required Set<String> targetIds,
  }) {
    final weights = shortestWeightsFrom(graph, originId: originId);

    double? minimum;
    for (final targetId in targetIds) {
      final weight = weights[targetId];
      if (weight == null) continue;
      if (minimum == null || weight < minimum) minimum = weight;
    }
    return minimum;
  }
}

class _WeightedNode {
  final String id;
  final double weight;

  const _WeightedNode(this.id, this.weight);
}
