import '../graph/graph_node.dart';

/// Quais tipos de nó podem ser atravessados como **trânsito intermediário**
/// durante o roteamento (`CLAUDE.md` §7.3).
///
/// `POI`, `POI_WC` e `CONTROLE` são **destino, nunca passagem**. Eles podem
/// ser origem ou destino de uma rota, mas o roteador não pode expandi-los
/// como nó do meio do caminho.
///
/// ## Por que a regra existe
///
/// Na base atual, arestas de acesso a esses nós usam `weight = 1` como
/// piso intencional, para evitar custo zero quando o ponto está
/// praticamente sobre o cruzamento. Sem esta regra, um POI de esquina
/// ligado a duas vias por arestas de peso 1 viraria um atalho de custo 2
/// entre elas — uma ligação que não existe fisicamente.
///
/// Peso 1 aparece em 39 arestas da base atual (`PORTAO`, `ACESSO_WC` e
/// `ACESSO_POI`), então o risco não se limita a um único tipo de aresta.
///
/// ## Onde a regra vive
///
/// **No roteador, não na persistência.** O banco representa fielmente o
/// tipo do nó; quem decide o comportamento desse tipo é quem roteia.
class TransitPolicy {
  const TransitPolicy();

  /// Tipos que nunca podem ser nó intermediário de uma rota.
  static const Set<GraphNodeType> nonTransitTypes = {
    GraphNodeType.pointOfInterest,
    GraphNodeType.poiWc,
    GraphNodeType.accessControl,
  };

  /// Se um nó deste tipo pode ser atravessado como passagem.
  static bool isTransitable(GraphNodeType type) =>
      !nonTransitTypes.contains(type);

  /// Se a busca pode expandir as arestas que saem de [node].
  ///
  /// Um nó restrito **pode** ser expandido quando é a origem da rota — é
  /// assim que uma rota que começa num controle de acesso consegue sair
  /// dali. Fora disso, nó restrito é ponto final, não passagem.
  static bool canExpandFrom(GraphNode node, {required String originId}) {
    if (node.id == originId) return true;
    return isTransitable(node.type);
  }
}
