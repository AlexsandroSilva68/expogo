import 'dart:math' as math;

import '../graph/graph_edge.dart';
import '../instructions/turn_direction.dart';
import 'route_plan.dart';

/// Percurso **físico** de uma rota, em coordenada de domínio: os nós do
/// caminho intercalados com o traçado das arestas exatas do plano, sem os
/// trechos que ninguém anda.
///
/// É a fonte única de onde vêm o desenho da linha, o ponto físico de cada
/// decisão e o sentido da curva — para que mapa, checkpoint e instrução
/// descrevam a **mesma** decisão.
///
/// ## Retorno sobre a perna de traçado
///
/// Quando um nó lógico não está no ponto físico do cruzamento (ex.: a
/// Rua 7 × Avenida O ficou acima da faixa do corredor), a rota que chega
/// pela avenida do lado da faixa precisaria subir até o nó e descer de volta
/// pela perna de traçado. Esse vai-e-volta não é percorrido: o visitante
/// vira no fim da perna. Por isso, onde o percurso volta exatamente sobre a
/// própria linha **e um dos dois segmentos é de traçado**, o trecho
/// sobreposto é removido e o nó passa a estar, fisicamente, no ponto onde a
/// curva acontece.
///
/// Retornos entre segmentos só de nós (padrões de acesso da base, que já
/// existiam antes do traçado) não são tocados: sem traçado, o percurso é
/// exatamente nó a nó, como sempre foi.
///
/// ## Ponto de decisão
///
/// [decisionVertex] é onde o nó de índice `k` do caminho é decidido:
///
/// - o vértice do próprio nó, se ali há curva (ou se não há traçado nas
///   arestas vizinhas);
/// - se o percurso **atravessa reto** o nó e a curva física está numa perna
///   de traçado contígua (ex.: a faixa da Rua 7 sobe pela Avenida O até o
///   nó), o vértice dessa curva — o mais próximo do nó; empate, o próprio
///   nó.
///
/// A topologia não muda: o checkpoint continua sendo o nó do grafo; só a
/// sua posição física e o sentido da curva passam a vir do percurso real.
/// Pontos de traçado nunca viram checkpoint nem instrução.
class RoutePhysicalPath {
  /// Vértices do percurso, em ordem, coordenada de domínio.
  final List<EdgeGeometryPoint> points;

  /// Para cada índice de `plan.path`, o vértice de [points] em que o nó
  /// está fisicamente. Não decrescente; o primeiro é 0 e o último é o fim.
  final List<int> nodeVertex;

  final List<bool> _isGeometry;
  final List<int?> _edgeOf; // traçado: índice da aresta; nó: null

  RoutePhysicalPath._(this.points, this.nodeVertex, this._isGeometry, this._edgeOf);

  factory RoutePhysicalPath.fromPlan(RoutePlanFound plan) {
    final path = plan.path;
    final edges = plan.edges;
    final vs = <_Vertex>[_Vertex(path.first.x, path.first.y, null, {0})];
    for (var i = 1; i < path.length; i++) {
      if (edges.isNotEmpty) {
        final edge = edges[i - 1];
        if (edge.otherNode(path[i - 1].id) != path[i].id) {
          throw ArgumentError('A aresta ${edge.id ?? i - 1} não liga '
              '${path[i - 1].id} a ${path[i].id}.');
        }
        for (final p in edge.geometryFrom(path[i - 1].id)) {
          vs.add(_Vertex(p.x, p.y, i - 1, {}));
        }
      }
      vs.add(_Vertex(path[i].x, path[i].y, null, {i}));
    }

    _collapseGeometryRetraces(vs);

    final nodeVertex = List<int>.filled(path.length, 0);
    for (var v = 0; v < vs.length; v++) {
      for (final k in vs[v].owners) {
        nodeVertex[k] = v;
      }
    }
    return RoutePhysicalPath._(
      List.unmodifiable([for (final v in vs) EdgeGeometryPoint(v.x, v.y)]),
      List.unmodifiable(nodeVertex),
      List.unmodifiable([for (final v in vs) v.edge != null]),
      List.unmodifiable([for (final v in vs) v.edge]),
    );
  }

  /// Vértice onde o nó de índice [pathIndex] é decidido (ver a classe).
  int decisionVertex(int pathIndex) {
    final v = nodeVertex[pathIndex];
    if (v == 0 || v == points.length - 1) return v;
    if (_turnSine(v) != null &&
        _turnSine(v)!.abs() >= TurnGeometryConstants.turnSineThreshold) {
      return v;
    }
    if (!_isStraightThrough(v)) return v;

    // Atravessa reto: procura a curva numa perna de traçado contígua, para
    // trás (traçado da aresta de chegada) e para a frente (da de saída).
    (int, double)? back, ahead;
    var d = 0.0;
    for (var j = v - 1; j > 0 && _isGeometry[j]; j--) {
      d += _dist(j, j + 1);
      if (_isTurn(j)) {
        back = (j, d);
        break;
      }
      if (!_isStraightThrough(j)) break;
    }
    d = 0.0;
    for (var j = v + 1; j < points.length - 1 && _isGeometry[j]; j++) {
      d += _dist(j - 1, j);
      if (_isTurn(j)) {
        ahead = (j, d);
        break;
      }
      if (!_isStraightThrough(j)) break;
    }
    if (back == null && ahead == null) return v;
    if (back == null) return ahead!.$1;
    if (ahead == null) return back.$1;
    if ((back.$2 - ahead.$2).abs() < 1e-9) return v; // empate: sem lado
    return back.$2 < ahead.$2 ? back.$1 : ahead.$1;
  }

  /// Ponto físico da decisão do nó [pathIndex].
  EdgeGeometryPoint decisionPoint(int pathIndex) =>
      points[decisionVertex(pathIndex)];

  /// Sentido da curva no ponto físico de decisão do nó [pathIndex]: o
  /// segmento que chega a ele e o que sai dele, no percurso real.
  TurnDirection turnAt(int pathIndex) {
    final v = decisionVertex(pathIndex);
    if (v == 0 || v == points.length - 1) return TurnDirection.straight;
    final a = points[v - 1], b = points[v], c = points[v + 1];
    return classifyTurnVectors(b.x - a.x, b.y - a.y, c.x - b.x, c.y - b.y);
  }

  double _dist(int i, int j) {
    final dx = points[j].x - points[i].x, dy = points[j].y - points[i].y;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Seno do ângulo entre o segmento que chega a [v] e o que sai; `null`
  /// se algum dos dois é degenerado.
  double? _turnSine(int v) {
    final a = points[v - 1], b = points[v], c = points[v + 1];
    final ux = b.x - a.x, uy = b.y - a.y, wx = c.x - b.x, wy = c.y - b.y;
    final lu = math.sqrt(ux * ux + uy * uy), lw = math.sqrt(wx * wx + wy * wy);
    if (lu < TurnGeometryConstants.minVectorLength ||
        lw < TurnGeometryConstants.minVectorLength) {
      return null;
    }
    return (ux * wy - uy * wx) / (lu * lw);
  }

  bool _isTurn(int v) {
    final s = _turnSine(v);
    return s != null && s.abs() >= TurnGeometryConstants.turnSineThreshold;
  }

  bool _isStraightThrough(int v) {
    final s = _turnSine(v);
    if (s == null || s.abs() >= TurnGeometryConstants.turnSineThreshold) {
      return false;
    }
    final a = points[v - 1], b = points[v], c = points[v + 1];
    return (b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y) > 0;
  }

  /// Índice da aresta do plano a que pertence o vértice [v], quando ele é
  /// ponto de traçado (`null` para nós). Exposto para testes.
  int? edgeIndexOfVertex(int v) => _edgeOf[v];
}

class _Vertex {
  double x, y;
  int? edge; // não nulo = ponto de traçado da aresta de índice `edge`
  final Set<int> owners; // índices de `plan.path` que estão aqui

  _Vertex(this.x, this.y, this.edge, this.owners);
}

/// Retorno exato (colinear, sentido oposto) num vértice interno, com pelo
/// menos um dos dois segmentos de traçado: remove o vértice do meio e
/// passa os nós dele para a ponta do trecho mais curto — onde a curva
/// física acontece. Repete até não sobrar retorno desse tipo. Simétrico:
/// a rota inversa dá o mesmo percurso invertido.
void _collapseGeometryRetraces(List<_Vertex> vs) {
  var changed = true;
  while (changed) {
    changed = false;
    for (var i = 1; i < vs.length - 1; i++) {
      final a = vs[i - 1], b = vs[i], c = vs[i + 1];
      if (a.edge == null && b.edge == null && c.edge == null) continue;
      final ux = b.x - a.x, uy = b.y - a.y, wx = c.x - b.x, wy = c.y - b.y;
      final lu = math.sqrt(ux * ux + uy * uy), lw = math.sqrt(wx * wx + wy * wy);
      if (lu < 1e-9 || lw < 1e-9) continue;
      final cross = (ux * wy - uy * wx) / (lu * lw);
      final dot = ux * wx + uy * wy;
      if (dot >= 0 || cross.abs() > 1e-9) continue;

      final apex = lw < lu ? c : (lu < lw ? a : c);
      apex.owners.addAll(b.owners);
      vs.removeAt(i);
      // Pontas coincidentes (retorno de mesmo tamanho): funde.
      if (lu == lw) {
        a.owners.addAll(c.owners);
        if (a.edge == null || c.edge == null) a.edge = null;
        vs.removeAt(i);
      }
      changed = true;
      break;
    }
  }
}
