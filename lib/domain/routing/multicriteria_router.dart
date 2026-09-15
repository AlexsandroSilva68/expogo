import 'package:collection/collection.dart';

import '../graph/graph_edge.dart';
import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';
import 'min_weight_search.dart';
import 'route_plan.dart';
import 'routing_constants.dart';
import 'transit_policy.dart';
import 'via_progress.dart';

/// Roteador multicritério da Fase 2.
///
/// ## Critério oficial
///
/// 1. `Dmin` = menor peso geométrico global entre a origem e **qualquer**
///    destino candidato (Stage A, [MinWeightSearch], Dijkstra `h = 0`);
/// 2. admissível é toda rota com `weight <= Dmin * fator` (padrão 1,02);
/// 3. entre as admissíveis, vence a de **menor número de mudanças de via**;
/// 4. empatando em mudanças, vence a de **menor peso**.
///
/// Não há penalidade arbitrária de curva, nem critério "escadinha". O
/// resultado **não** é uma "rota mais rápida": peso é custo geométrico
/// relativo de planta, não metro nem tempo.
///
/// ## Estado da busca
///
/// O estado **não é** apenas `nodeId`. O custo futuro de mudança de via
/// depende de por qual via o nó foi alcançado, então o estado é:
///
/// ```
/// (nodeId, última via nomeada relevante)
/// ```
///
/// Podar por `nodeId` sozinho descartaria caminhos que chegam pior em peso
/// mas melhor posicionados em via — e isso produz rota pior, ou até
/// "rota não encontrada", sem erro aparente.
///
/// ## Dominância
///
/// Dois rótulos só competem quando estão no **mesmo estado** — mesmo nó e
/// mesma última via nomeada. Aí sim, um domina o outro quando é não pior
/// em peso, não pior em mudanças, e estritamente melhor em pelo menos um.
///
/// A poda é segura porque, a partir de um mesmo estado, as continuações
/// possíveis são idênticas: qualquer extensão do rótulo dominado é pior ou
/// igual à mesma extensão do dominante, nas duas dimensões. E como todo
/// peso é positivo, o peso acumulado só cresce — então cortar um prefixo
/// que já estourou o limite também é seguro.
///
/// ## Multigrafo
///
/// A busca percorre **arestas individuais**, nunca uma adjacência
/// colapsada por `(origem, destino)`. Duas arestas paralelas entre os
/// mesmos nós são alternativas independentes: escolher uma ou outra muda o
/// peso, muda a última via relevante e portanto muda quantas mudanças de
/// via ainda virão. Nenhuma é descartada só por existir outra mais barata
/// entre o mesmo par.
///
/// A identificação `(origem, destino, via)` é única na base atual, mas o
/// roteador **não depende disso**: ele opera sobre os objetos de aresta.
class MulticriteriaRouter {
  /// Tolerância sobre `Dmin`. Configurável (requisito da Fase 2).
  final double toleranceFactor;

  final MinWeightSearch minWeightSearch;

  const MulticriteriaRouter({
    this.toleranceFactor = RoutingConstants.viaToleranceFactor,
    this.minWeightSearch = const MinWeightSearch(),
  });

  /// Calcula a rota oficial entre [originId] e o melhor dos
  /// [destinationIds].
  ///
  /// [destinationIds] recebe **todos** os pontos de aproximação válidos do
  /// destino. A escolha entre eles é global: primeiro `Dmin` sobre todos,
  /// depois a melhor rota admissível para qualquer um deles. Nunca escolher
  /// um ponto antes e otimizar as vias depois.
  RoutePlanResult findRoute(
    NavigableGraph graph, {
    required String originId,
    required Set<String> destinationIds,
  }) {
    if (graph.nodeById(originId) == null) {
      return const RoutePlanNotFound('origem não existe no grafo');
    }
    if (destinationIds.isEmpty) {
      return const RoutePlanNotFound('nenhum destino candidato informado');
    }

    final knownDestinations =
        destinationIds.where((id) => graph.nodeById(id) != null).toSet();
    if (knownDestinations.isEmpty) {
      return const RoutePlanNotFound(
        'nenhum destino candidato existe no grafo',
      );
    }

    if (knownDestinations.contains(originId)) {
      final origin = graph.nodeById(originId)!;
      return RoutePlanFound(
        path: [origin],
        edges: const [],
        totalWeight: 0,
        viaChanges: 0,
        destinationNodeId: originId,
        dminWeight: 0,
        weightLimit: 0,
      );
    }

    // ---- Stage A: Dmin global ----
    final dmin = minWeightSearch.globalMinWeight(
      graph,
      originId: originId,
      targetIds: knownDestinations,
    );
    if (dmin == null) {
      return const RoutePlanNotFound(
        'nenhum destino candidato é alcançável a partir da origem',
      );
    }

    final limit = dmin * toleranceFactor;

    // ---- Stage B: busca multicritério restrita ao limite ----
    return _searchWithinLimit(
      graph,
      originId: originId,
      destinationIds: knownDestinations,
      dmin: dmin,
      limit: limit,
    );
  }

  RoutePlanResult _searchWithinLimit(
    NavigableGraph graph, {
    required String originId,
    required Set<String> destinationIds,
    required double dmin,
    required double limit,
  }) {
    // Fronteira de Pareto por estado: para cada (nó, última via nomeada),
    // os pares (mudanças, peso) que ninguém domina.
    final frontiers = <_SearchState, List<_Label>>{};

    // Ordem lexicográfica (mudanças, peso). Como estender um rótulo nunca
    // diminui mudanças e sempre aumenta o peso, essa chave cresce de forma
    // monótona — então o primeiro rótulo de destino retirado da fila já é
    // o ótimo do critério oficial, sem precisar enumerar todas as rotas.
    final queue = HeapPriorityQueue<_Label>((a, b) {
      final byChanges = a.viaProgress.changes.compareTo(b.viaProgress.changes);
      if (byChanges != 0) return byChanges;
      return a.weight.compareTo(b.weight);
    });

    final start = _Label(
      nodeId: originId,
      viaProgress: ViaProgress.initial,
      weight: 0,
      previous: null,
      edgeFromPrevious: null,
    );
    frontiers[start.state] = [start];
    queue.add(start);

    while (queue.isNotEmpty) {
      final current = queue.removeFirst();

      if (destinationIds.contains(current.nodeId)) {
        return _buildPlan(
          graph,
          label: current,
          dmin: dmin,
          limit: limit,
        );
      }

      // Rótulo já superado por outro no mesmo estado enquanto esperava na
      // fila: não vale a pena expandir.
      if (!_isStillOnFrontier(frontiers, current)) continue;

      final node = graph.nodeById(current.nodeId);
      if (node == null) continue;

      // Nó restrito que não é origem nem destino: não serve de passagem.
      if (!TransitPolicy.canExpandFrom(node, originId: originId)) continue;

      // Arestas individuais — paralelas incluídas, cada uma avaliada por si.
      for (final edge in graph.edgesFrom(current.nodeId)) {
        if (!edge.isTraversableFrom(current.nodeId)) continue;

        final nextWeight = current.weight + edge.weight;
        if (!RoutingConstants.withinLimit(nextWeight, limit)) continue;

        final candidate = _Label(
          nodeId: edge.otherNode(current.nodeId),
          viaProgress: current.viaProgress.advance(edge.via),
          weight: nextWeight,
          previous: current,
          edgeFromPrevious: edge,
        );

        if (_admitToFrontier(frontiers, candidate)) queue.add(candidate);
      }
    }

    return const RoutePlanNotFound(
      'nenhuma rota admissível dentro da tolerância sobre Dmin',
    );
  }

  /// Insere [candidate] na fronteira do seu estado, se não for dominado.
  /// Remove da fronteira os rótulos que ele passa a dominar.
  bool _admitToFrontier(
    Map<_SearchState, List<_Label>> frontiers,
    _Label candidate,
  ) {
    final frontier = frontiers.putIfAbsent(candidate.state, () => []);

    // Dominância fraca aqui: empate exato em (mudanças, peso) já é motivo
    // para recusar — ver [_Label.weaklyDominates].
    for (final existing in frontier) {
      if (existing.weaklyDominates(candidate)) return false;
    }
    frontier.removeWhere(candidate.dominates);
    frontier.add(candidate);
    return true;
  }

  bool _isStillOnFrontier(
    Map<_SearchState, List<_Label>> frontiers,
    _Label label,
  ) {
    final frontier = frontiers[label.state];
    return frontier != null && frontier.contains(label);
  }

  RoutePlanFound _buildPlan(
    NavigableGraph graph, {
    required _Label label,
    required double dmin,
    required double limit,
  }) {
    final nodes = <GraphNode>[];
    final edges = <GraphEdge>[];

    _Label? cursor = label;
    while (cursor != null) {
      nodes.add(graph.nodeById(cursor.nodeId)!);
      final edge = cursor.edgeFromPrevious;
      if (edge != null) edges.add(edge);
      cursor = cursor.previous;
    }

    return RoutePlanFound(
      path: nodes.reversed.toList(),
      edges: edges.reversed.toList(),
      totalWeight: label.weight,
      viaChanges: label.viaProgress.changes,
      destinationNodeId: label.nodeId,
      dminWeight: dmin,
      weightLimit: limit,
    );
  }
}

/// Estado relevante da busca: o nó **e** a via pela qual se chegou nele.
///
/// Dois rótulos só podem competir por dominância quando estão neste mesmo
/// estado — é a condição que garante que suas continuações futuras custam
/// o mesmo.
class _SearchState {
  final String nodeId;
  final String? lastNamedVia;

  const _SearchState(this.nodeId, this.lastNamedVia);

  @override
  bool operator ==(Object other) =>
      other is _SearchState &&
      other.nodeId == nodeId &&
      other.lastNamedVia == lastNamedVia;

  @override
  int get hashCode => Object.hash(nodeId, lastNamedVia);
}

class _Label {
  final String nodeId;
  final ViaProgress viaProgress;
  final double weight;
  final _Label? previous;
  final GraphEdge? edgeFromPrevious;

  const _Label({
    required this.nodeId,
    required this.viaProgress,
    required this.weight,
    required this.previous,
    required this.edgeFromPrevious,
  });

  _SearchState get state => _SearchState(nodeId, viaProgress.lastNamedVia);

  /// Dominância **estrita**: não pior nas duas dimensões e estritamente
  /// melhor em pelo menos uma. É a definição do critério da Fase 2.
  bool dominates(_Label other) =>
      weaklyDominates(other) &&
      (weight < other.weight ||
          viaProgress.changes < other.viaProgress.changes);

  /// Dominância **fraca**: não pior em nenhuma das duas dimensões,
  /// permitindo empate exato.
  ///
  /// É esta que a fronteira usa para **recusar** candidatos. Manter dois
  /// rótulos com `(mudanças, peso)` idênticos no mesmo estado não agrega
  /// informação — os dois levam a rotas equivalentes pelo critério — e
  /// custa caro: cada um seria expandido de novo, e caminhos de peso
  /// igual são comuns nesta base, o que fazia a fronteira de um único
  /// estado passar de 45 mil rótulos e a busca não terminar.
  ///
  /// Recusar o empate é seguro: qualquer extensão do candidato é igualada
  /// pela mesma extensão do rótulo que já está na fronteira, e o critério
  /// pede **uma** rota ótima, não todas as empatadas.
  bool weaklyDominates(_Label other) =>
      weight <= other.weight &&
      viaProgress.changes <= other.viaProgress.changes;
}
