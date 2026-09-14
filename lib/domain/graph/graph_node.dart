/// Tipo de um nó do grafo navegável.
///
/// Os valores cobrem tanto o grafo de exemplo original quanto os tipos da
/// base espacial da ABCasa. A persistência apenas representa o tipo
/// corretamente; **quem decide o comportamento de cada tipo é o roteador**
/// (a regra de POI/POI_WC/CONTROLE como destino e não passagem, CLAUDE.md
/// §7.3, entra na Fase 2).
enum GraphNodeType {
  /// Cruzamento entre vias (`CRUZAMENTO` na base da ABCasa).
  crossing,

  /// Porta. Usado pelo grafo de exemplo; a base da ABCasa usa [accessControl].
  door,

  /// Ponto de interesse (`POI` na base da ABCasa).
  pointOfInterest,

  /// Ponto de aproximação de um expositor (`APROXIMACAO` na base da ABCasa).
  exhibitorAccess,

  /// Banheiro (`POI_WC` na base da ABCasa).
  poiWc,

  /// Controle de acesso / portão (`CONTROLE` na base da ABCasa).
  accessControl,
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
