import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';
import 'route_result.dart';

/// Calcula a rota mais curta entre dois nós de um [NavigableGraph] com A*.
///
/// Heurística: distância euclidiana entre coordenadas. É admissível porque
/// a distância cadastrada de uma aresta nunca é menor que a distância em
/// linha reta entre os nós que ela conecta (ver CLAUDE.md, seção 8).
class AStarRouter {
  const AStarRouter();

  RouteResult findRoute(
    NavigableGraph graph, {
    required String startId,
    required String goalId,
  }) {
    final start = graph.nodeById(startId);
    final goal = graph.nodeById(goalId);
    if (start == null || goal == null) {
      return const RouteNotFound();
    }
    if (start.id == goal.id) {
      return RouteFound(path: [start], totalDistanceMeters: 0);
    }

    final openSet = HeapPriorityQueue<_ScoredId>(
      (a, b) => a.fScore.compareTo(b.fScore),
    );
    final cameFrom = <String, String>{};
    final gScore = <String, double>{start.id: 0};
    final closed = <String>{};

    openSet.add(_ScoredId(start.id, _heuristic(start, goal)));

    while (openSet.isNotEmpty) {
      final current = openSet.removeFirst();
      if (closed.contains(current.id)) {
        continue;
      }
      if (current.id == goal.id) {
        return _reconstructPath(graph, cameFrom, current.id, gScore[current.id]!);
      }
      closed.add(current.id);

      for (final edge in graph.edgesFrom(current.id)) {
        final neighborId = edge.otherNode(current.id);
        if (closed.contains(neighborId)) {
          continue;
        }

        final tentativeGScore = gScore[current.id]! + edge.distanceMeters;
        final knownGScore = gScore[neighborId];
        if (knownGScore == null || tentativeGScore < knownGScore) {
          cameFrom[neighborId] = current.id;
          gScore[neighborId] = tentativeGScore;
          final neighborNode = graph.nodeById(neighborId)!;
          final fScore = tentativeGScore + _heuristic(neighborNode, goal);
          openSet.add(_ScoredId(neighborId, fScore));
        }
      }
    }

    return const RouteNotFound();
  }

  double _heuristic(GraphNode from, GraphNode to) {
    final dx = from.x - to.x;
    final dy = from.y - to.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  RouteResult _reconstructPath(
    NavigableGraph graph,
    Map<String, String> cameFrom,
    String goalId,
    double totalDistanceMeters,
  ) {
    final path = <GraphNode>[graph.nodeById(goalId)!];
    var currentId = goalId;
    while (cameFrom.containsKey(currentId)) {
      currentId = cameFrom[currentId]!;
      path.add(graph.nodeById(currentId)!);
    }
    return RouteFound(
      path: path.reversed.toList(),
      totalDistanceMeters: totalDistanceMeters,
    );
  }
}

class _ScoredId {
  final String id;
  final double fScore;

  const _ScoredId(this.id, this.fScore);
}
