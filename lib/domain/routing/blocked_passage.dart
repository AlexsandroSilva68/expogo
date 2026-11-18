import 'dart:collection';

import '../graph/graph_edge.dart';
import '../graph/graph_edge_type.dart';
import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';

/// Motivo informado pelo visitante para um bloqueio. É só apresentação:
/// não muda o que sai do cálculo.
enum BlockReason {
  obra('Obra ou manutenção'),
  aglomeracao('Aglomeração ou fila'),
  montagem('Montagem de estande'),
  evento('Evento ou palestra'),
  outro('Outro motivo');

  final String label;
  const BlockReason(this.label);
}

/// Um bloqueio que o **visitante** informou durante a navegação: uma via
/// inteira ou o trecho dela entre dois cruzamentos.
///
/// Vale **só para a rota dele** (`CLAUDE.md` §7.3): é o estado
/// "inativo, temporário" de conexões que fisicamente existem — nunca uma
/// alteração do grafo certificado. As arestas são as da própria base,
/// identificadas pelo id oficial.
class BlockedPassage {
  /// Via bloqueada (`arestas.csv`, coluna `via`), ex.: `Rua 5`.
  final String via;

  /// Cruzamentos que delimitam o trecho, ou `null` para a via inteira.
  final String? fromCrossingNodeId;
  final String? toCrossingNodeId;

  /// Nomes legíveis dos limites (ex.: `Avenida K`), para a apresentação.
  final String? fromLabel;
  final String? toLabel;

  final BlockReason? reason;

  /// Arestas que saem do cálculo. Nunca vazio num bloqueio válido.
  final Set<String> edgeIds;

  const BlockedPassage({
    required this.via,
    required this.edgeIds,
    this.fromCrossingNodeId,
    this.toCrossingNodeId,
    this.fromLabel,
    this.toLabel,
    this.reason,
  });

  bool get wholeVia => fromCrossingNodeId == null;

  /// "Rua 5" ou "Rua 5, entre a Avenida K e a Avenida L".
  String get label => wholeVia || fromLabel == null || toLabel == null
      ? via
      : '$via, entre a $fromLabel e a $toLabel';

  /// Com o motivo, quando houver: "Rua 5 (Obra ou manutenção)".
  String get labelWithReason =>
      reason == null ? label : '$label (${reason!.label.toLowerCase()})';
}

/// Todas as arestas da [via]: corredores **e** os acessos que correm ao
/// longo dela (lados de estande, banheiros, pontos de interesse).
///
/// Bloquear a via inteira é a opção mais segura: o visitante nunca é
/// mandado para dentro do bloqueio. Atravessar a via num cruzamento
/// continua possível, porque a travessia usa as arestas da **outra** via.
Set<String> edgesOfVia(NavigableGraph graph, String via) => {
  for (final e in graph.edges)
    if (e.id != null && e.via == via) e.id!,
};

/// Arestas da [via] entre os cruzamentos [fromNodeId] e [toNodeId].
///
/// 1. O caminho entre os dois cruzamentos **só pelos corredores da via**
///    (sem trocar de via). Sem esse caminho, devolve vazio: os dois
///    cruzamentos não estão na mesma via.
/// 2. Os nós desse caminho formam o trecho. Um ponto ao longo da via (lado
///    de estande, banheiro) cujas ligações por essa via caem **todas** em
///    nós do trecho fica dentro dele, e essas ligações também saem.
///
/// É conservador de propósito: não se sabe em que altura exata do trecho
/// está o bloqueio, então nenhum pedaço dele é oferecido.
Set<String> edgesOfViaStretch(
  NavigableGraph graph,
  String via,
  String fromNodeId,
  String toNodeId,
) {
  if (fromNodeId == toNodeId) return const {};
  bool corridorOfVia(GraphEdge e) =>
      e.via == via && e.type == GraphEdgeType.corridor;

  // Dijkstra só sobre os corredores da via.
  final dist = <String, double>{fromNodeId: 0};
  final prevEdge = <String, GraphEdge>{};
  final queue = SplayTreeSet<(double, String)>(
    (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
  )..add((0, fromNodeId));
  while (queue.isNotEmpty) {
    final (d, node) = queue.first;
    queue.remove(queue.first);
    if (node == toNodeId) break;
    if (d > (dist[node] ?? double.infinity)) continue;
    for (final e in graph.edgesFrom(node)) {
      if (!corridorOfVia(e)) continue;
      final other = e.nodeAId == node ? e.nodeBId : e.nodeAId;
      final nd = d + e.weight;
      if (nd < (dist[other] ?? double.infinity)) {
        final old = dist[other];
        if (old != null) queue.remove((old, other));
        dist[other] = nd;
        prevEdge[other] = e;
        queue.add((nd, other));
      }
    }
  }
  if (!dist.containsKey(toNodeId)) return const {};

  final stretchNodes = <String>{toNodeId};
  final blocked = <String>{};
  var cursor = toNodeId;
  while (cursor != fromNodeId) {
    final e = prevEdge[cursor]!;
    if (e.id != null) blocked.add(e.id!);
    cursor = e.nodeAId == cursor ? e.nodeBId : e.nodeAId;
    stretchNodes.add(cursor);
  }

  // Pontos ao longo da via, com todas as ligações dela dentro do trecho.
  final candidates = <String>{
    for (final n in stretchNodes)
      for (final e in graph.edgesFrom(n))
        if (e.via == via && !corridorOfVia(e))
          e.nodeAId == n ? e.nodeBId : e.nodeAId,
  }..removeAll(stretchNodes);
  for (final p in candidates) {
    final viaEdges = [
      for (final e in graph.edgesFrom(p))
        if (e.via == via) e,
    ];
    final inside = viaEdges.every((e) =>
        stretchNodes.contains(e.nodeAId == p ? e.nodeBId : e.nodeAId));
    if (!inside) continue;
    for (final e in viaEdges) {
      if (e.id != null) blocked.add(e.id!);
    }
  }
  return blocked;
}

/// O grafo sem as arestas [blockedEdgeIds] — a cópia que o cálculo desta
/// jornada usa. O grafo original não muda.
NavigableGraph withoutEdges(NavigableGraph graph, Set<String> blockedEdgeIds) =>
    blockedEdgeIds.isEmpty
    ? graph
    : NavigableGraph(
        nodes: graph.nodes,
        edges: [
          for (final e in graph.edges)
            if (e.id == null || !blockedEdgeIds.contains(e.id)) e,
        ],
      );

/// Nós aceitos por [accept], do mais perto ao mais longe de [seeds] (em
/// custo relativo da planta, só para **ordenar** sugestões — nunca exibido).
///
/// A busca só se expande por cruzamentos e pelas próprias sementes: um
/// estande ou banheiro não é passagem (§7.3), então a vizinhança não
/// "atravessa" um deles.
List<String> nearbyNodeIds(
  NavigableGraph graph,
  Iterable<String> seeds, {
  required bool Function(GraphNode node) accept,
  int limit = 8,
}) {
  final seedSet = {
    for (final s in seeds)
      if (graph.nodeById(s) != null) s,
  };
  final dist = <String, double>{for (final s in seedSet) s: 0};
  final queue = SplayTreeSet<(double, String)>(
    (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
  )..addAll([for (final s in seedSet) (0.0, s)]);
  final result = <String>[];
  final done = <String>{};
  while (queue.isNotEmpty && result.length < limit) {
    final (d, node) = queue.first;
    queue.remove(queue.first);
    if (!done.add(node)) continue;
    final n = graph.nodeById(node)!;
    if (accept(n)) result.add(node);
    if (n.type != GraphNodeType.crossing && !seedSet.contains(node)) continue;
    for (final e in graph.edgesFrom(node)) {
      final other = e.nodeAId == node ? e.nodeBId : e.nodeAId;
      final nd = d + e.weight;
      if (nd < (dist[other] ?? double.infinity)) {
        final old = dist[other];
        if (old != null) queue.remove((old, other));
        dist[other] = nd;
        queue.add((nd, other));
      }
    }
  }
  return result;
}
