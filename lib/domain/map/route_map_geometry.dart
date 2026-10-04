import '../routing/route_physical_path.dart';
import '../routing/route_plan.dart';
import 'map_frame.dart';

/// Retângulo alinhado aos eixos no referencial da planta.
class MapBounds {
  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  const MapBounds({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  /// Menor retângulo que contém todos os [points]. Pode ter largura ou
  /// altura zero (rota reta ou de um ponto só) — quem enquadra trata isso.
  factory MapBounds.around(Iterable<MapPoint> points) {
    final iterator = points.iterator;
    if (!iterator.moveNext()) {
      throw ArgumentError('Não há retângulo em torno de nenhum ponto.');
    }
    var minX = iterator.current.x, maxX = minX;
    var minY = iterator.current.y, maxY = minY;
    while (iterator.moveNext()) {
      final p = iterator.current;
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    return MapBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY);
  }

  double get width => maxX - minX;
  double get height => maxY - minY;
  MapPoint get center => MapPoint((minX + maxX) / 2, (minY + maxY) / 2);

  bool contains(MapPoint p) =>
      p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY;

  @override
  String toString() => 'MapBounds($minX, $minY → $maxX, $maxY)';
}

/// Representação visual de uma rota já calculada (M3.2): o `RoutePlan`
/// projetado na planta.
///
/// É **só desenho**. Não roteia, não escolhe caminho, não simplifica nem
/// resolve origem e destino. O plano continua sendo a fonte da verdade.
///
/// ## Como a linha é montada (M3.2.3A)
///
/// Percorre as arestas **exatas** de `RoutePlanFound.edges`, na ordem:
///
/// ```
/// nó 0 → traçado da aresta 0 → nó 1 → traçado da aresta 1 → … → nó N
/// ```
///
/// O traçado de cada aresta vem no sentido em que o plano a percorre
/// (`GraphEdge.geometryFrom`), então uma aresta percorrida de B para A tem
/// os pontos invertidos e a linha segue contínua. Sem traçado — o caso de
/// toda a base hoje — a linha tem exatamente um ponto por nó, como antes.
///
/// Os pontos de traçado **não são nós**: [nodeIds] e [nodePolylineIndices]
/// dizem onde cada nó do caminho está na linha. Nós consecutivos no mesmo
/// lugar, se o plano os tiver, são preservados.
///
/// ## Percurso físico (M3.2.3B)
///
/// A linha é o `RoutePhysicalPath`: onde o percurso voltaria exatamente
/// sobre uma perna de traçado (nó lógico fora do cruzamento físico), o
/// vai-e-volta não é desenhado, porque não é andado: o nó passa a estar no
/// ponto onde a curva física acontece — o mesmo que dá o sentido da curva
/// na instrução e o `decisionPoint` do checkpoint. Por isso
/// [nodePolylineIndices] é não decrescente (dois nós podem cair no mesmo
/// vértice).
class RouteMapGeometry {
  /// Linha da rota: nós do caminho intercalados com os traçados das
  /// arestas, na ordem do plano.
  final List<MapPoint> polyline;

  /// Id de cada nó do caminho, na ordem do plano (igual a `plan.path`).
  final List<String> nodeIds;

  /// Posição de cada nó do caminho em [polyline], mesmo índice de
  /// [nodeIds], já no percurso físico. Não decrescente; o primeiro é 0 e o
  /// último é o fim da linha.
  final List<int> nodePolylineIndices;

  /// Retângulo que contém a rota inteira, traçado incluído.
  final MapBounds bounds;

  RouteMapGeometry._(this.polyline, this.nodeIds, this.nodePolylineIndices)
      : bounds = MapBounds.around(polyline);

  /// Projeta [plan] em [frame]. Lê `plan.path` e `plan.edges`; não altera
  /// nada.
  ///
  /// Um plano sem nenhuma aresta (custo zero, ou planos sintéticos de
  /// teste) é desenhado nó a nó. Com arestas, elas precisam ser uma por
  /// trecho e ligar exatamente os nós consecutivos do caminho — senão o
  /// plano é incoerente e a projeção recusa, em vez de adivinhar.
  factory RouteMapGeometry.fromPlan(RoutePlanFound plan, MapFrame frame) {
    final path = plan.path;
    if (path.isEmpty) {
      throw ArgumentError('Plano de rota sem nenhum nó no caminho.');
    }
    final edges = plan.edges;
    if (edges.isNotEmpty && edges.length != path.length - 1) {
      throw ArgumentError(
        'Plano incoerente: ${path.length} nós e ${edges.length} arestas.',
      );
    }

    // Plano sem arestas: nó a nó. Com arestas: o percurso físico
    // (`RoutePhysicalPath`) — a mesma fonte do sentido das curvas e do
    // ponto de decisão dos checkpoints.
    final List<MapPoint> polyline;
    final List<int> indices;
    if (edges.isEmpty) {
      polyline = [for (final n in path) frame.project(n)];
      indices = [for (var i = 0; i < path.length; i++) i];
    } else {
      final physical = RoutePhysicalPath.fromPlan(plan);
      polyline = [
        for (final p in physical.points) frame.projectDomain(p.x, p.y),
      ];
      indices = physical.nodeVertex;
    }

    return RouteMapGeometry._(
      List.unmodifiable(polyline),
      List.unmodifiable([for (final node in path) node.id]),
      List.unmodifiable(indices),
    );
  }

  /// Onde a rota começa — o primeiro nó do plano.
  MapPoint get origin => polyline[nodePolylineIndices.first];

  /// Onde a rota termina — o último nó do plano (o destino que o roteador
  /// escolheu).
  MapPoint get destination => polyline[nodePolylineIndices.last];

  /// Ponto da linha onde está o nó de índice [pathIndex] do caminho.
  MapPoint nodePoint(int pathIndex) => polyline[nodePolylineIndices[pathIndex]];
}
