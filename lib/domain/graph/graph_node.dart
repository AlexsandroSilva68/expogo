/// Tipo de um nó do grafo navegável.
enum GraphNodeType {
  crossing,
  door,
  pointOfInterest,
  exhibitorAccess,
}

/// Um ponto navegável do ambiente (nunca uma coordenada livre).
///
/// `x` e `y` são um plano local em metros — não latitude/longitude.
class GraphNode {
  final String id;
  final String name;
  final double x;
  final double y;
  final GraphNodeType type;

  const GraphNode({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    required this.type,
  });

  @override
  String toString() => 'GraphNode($id, $name)';

  @override
  bool operator ==(Object other) => other is GraphNode && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
