import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';

/// Deriva o **peso** de cada trecho de [path], a partir das arestas de
/// [graph].
///
/// > **AVISO — Módulo 5 é experimental e está fora do fluxo principal**
/// > (CLAUDE.md §23.1).
/// >
/// > Esta função pertence à estratégia anterior, na qual o valor de cada
/// > trecho era uma **distância em metros**, comparável com a estimativa do
/// > pedômetro. Isso deixou de valer: o peso de uma aresta é custo
/// > geométrico relativo em unidades da planta (CLAUDE.md §7.1).
/// >
/// > Com a base da ABCasa, o valor devolvido aqui **não é metro** e
/// > **não pode ser comparado com `StepSession.estimatedDistanceMeters`**
/// > nem com qualquer leitura do pedômetro. Não existe fator de conversão
/// > conhecido, e inventar um reintroduziria exatamente a dependência que
/// > motivou a mudança de arquitetura (CLAUDE.md §13).
/// >
/// > A função segue aqui apenas para manter o Módulo 5 compilável e
/// > isolado, como registro do experimento. **Não integrar ao novo
/// > roteamento sem redesenhar o módulo.**
///
/// O valor no índice `i` do resultado corresponde ao trecho entre `path[i]`
/// e `path[i+1]` — mesmo índice usado pelo `CheckpointTracker`.
List<double> deriveExpectedLegDistances({
  required List<GraphNode> path,
  required NavigableGraph graph,
}) {
  final weights = <double>[];
  for (var i = 0; i < path.length - 1; i++) {
    final from = path[i];
    final to = path[i + 1];

    double? weight;
    for (final edge in graph.edgesFrom(from.id)) {
      if (edge.otherNode(from.id) == to.id) {
        weight = edge.weight;
        break;
      }
    }

    if (weight == null) {
      throw ArgumentError(
        'Sem aresta direta entre "${from.id}" e "${to.id}" no grafo — '
        'caminho inválido para derivar os pesos por trecho.',
      );
    }

    weights.add(weight);
  }
  return weights;
}
