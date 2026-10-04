import '../graph/graph_edge.dart';
import '../graph/graph_node.dart';

/// Natureza de um ponto lógico reconhecível da rota.
enum RouteCheckpointKind {
  /// Onde a rota começa.
  origin,

  /// Ponto de decisão onde se passa a seguir por outra via.
  viaChange,

  /// Destino da rota.
  arrival,
}

/// Ponto lógico reconhecível da rota, que a UI pode apresentar ou pedir que
/// o usuário confirme.
///
/// > **Não é posição detectada automaticamente.** Nada aqui envolve
/// > pedômetro, distância percorrida, score de confiança ou avanço
/// > automático — isso pertencia à estratégia anterior do Módulo 5, que está
/// > superseded (`CLAUDE.md` §13, §23.1). Esta fase apenas **estrutura** os
/// > pontos; quem decide o que fazer com eles é a Fase 4.
class RouteCheckpoint {
  /// Posição na sequência de checkpoints, começando em 0.
  final int index;

  final RouteCheckpointKind kind;

  final GraphNode node;

  /// Via seguida **a partir** deste checkpoint, quando existe.
  ///
  /// `null` no checkpoint de chegada (não há trecho seguinte) e em trechos
  /// compostos apenas de conectores sem via nomeada.
  final String? nextVia;

  /// Índice da instrução que começa neste checkpoint, quando existe.
  ///
  /// `null` no checkpoint de chegada.
  final int? instructionIndex;

  /// Onde a decisão acontece **fisicamente**, em coordenada de domínio
  /// (`RoutePhysicalPath.decisionPoint`). Coincide com [node] quando o nó
  /// está no cruzamento real; difere quando o nó lógico ficou fora dele e
  /// a curva acontece na ponta de uma perna de traçado. O checkpoint
  /// continua sendo [node] (topologia); isto é só a posição da decisão.
  /// `null` quando não calculado (chegada, rotas sintéticas).
  final EdgeGeometryPoint? decisionPoint;

  const RouteCheckpoint({
    required this.index,
    required this.kind,
    required this.node,
    required this.nextVia,
    required this.instructionIndex,
    this.decisionPoint,
  });

  @override
  String toString() =>
      'RouteCheckpoint($index, $kind, ${node.id}, próxima via: $nextVia)';
}
