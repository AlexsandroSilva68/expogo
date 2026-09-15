import '../graph/graph_edge.dart';
import '../graph/graph_node.dart';
import 'via_progress.dart';

/// Resultado do roteamento multicritério da Fase 2.
///
/// Tipo próprio, separado de `RouteResult`/`RouteFound` (do A* do Módulo 1):
/// o critério aqui é outro — mínimo de mudanças de via sob tolerância de
/// peso — e o resultado carrega informação que aquele não tem.
sealed class RoutePlanResult {
  const RoutePlanResult();
}

/// Uma rota admissível foi encontrada e escolhida pelo critério oficial.
class RoutePlanFound extends RoutePlanResult {
  /// Nós do caminho, da origem ao destino escolhido.
  final List<GraphNode> path;

  /// Arestas efetivamente percorridas, na ordem.
  ///
  /// Guardadas individualmente porque o grafo é um **multigrafo**: saber
  /// apenas o par de nós não identifica qual alternativa foi usada, e
  /// alternativas paralelas diferem em via e em peso.
  final List<GraphEdge> edges;

  /// Soma dos pesos das arestas percorridas — custo geométrico relativo,
  /// **nunca metro** (`CLAUDE.md` §7.1).
  final double totalWeight;

  /// Número de mudanças de via, pela semântica de [ViaProgress].
  final int viaChanges;

  /// Destino efetivamente alcançado. Relevante quando havia vários pontos
  /// de aproximação candidatos: é o que o sistema escolheu.
  final String destinationNodeId;

  /// `Dmin` global usado para derivar a tolerância.
  final double dminWeight;

  /// Limite de admissibilidade aplicado (`Dmin * fator`).
  final double weightLimit;

  const RoutePlanFound({
    required this.path,
    required this.edges,
    required this.totalWeight,
    required this.viaChanges,
    required this.destinationNodeId,
    required this.dminWeight,
    required this.weightLimit,
  });

  /// Sequência de vias nomeadas percorridas, sem repetir consecutivas e
  /// ignorando conectores sem via.
  ///
  /// Invariante: quando não é vazia, `viaChanges == viaSequence.length - 1`.
  List<String> get viaSequence =>
      namedViaSequence(edges.map((edge) => edge.via));

  @override
  String toString() => 'RoutePlanFound(destino: $destinationNodeId, '
      'peso: $totalWeight, mudanças: $viaChanges)';
}

/// Não existe rota admissível entre a origem e nenhum dos destinos
/// candidatos — nunca uma exceção não tratada (`CLAUDE.md` §8).
class RoutePlanNotFound extends RoutePlanResult {
  /// Motivo, para diagnóstico e relatório.
  final String reason;

  const RoutePlanNotFound(this.reason);

  @override
  String toString() => 'RoutePlanNotFound($reason)';
}
