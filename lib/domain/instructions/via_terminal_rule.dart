import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';
import '../routing/transit_policy.dart';

/// Tolerância de projeção ao comparar posições ao longo de uma via.
const double _projectionEpsilon = 1e-9;

/// Se o destino pode ser descrito ao visitante como **o fim da via**.
///
/// A afirmação "siga pela Avenida K até o fim" é espacial, então exige
/// **duas dimensões de evidência**, nunca uma só:
///
/// 1. **Classificação cadastral** — o nó é um banheiro com
///    `WcLayout.terminal` (coluna `modelo_wc` da base).
/// 2. **Confirmação topológica no grafo** — tudo abaixo:
///    - o nó tem exatamente **uma** aresta incidente (é folha);
///    - essa aresta pertence a uma via nomeada;
///    - essa via é a mesma pela qual a rota chegou ([approachVia]);
///    - o vizinho é um nó transitável;
///    - o vizinho é o **último ponto navegável** dessa via na direção do
///      destino, isto é, nenhum outro ponto navegável da via fica além dele
///      nessa direção.
///
/// ## Por que as duas dimensões
///
/// O cadastro sozinho não prova nada sobre a malha: um nó marcado
/// `TERMINAL` pode estar ligado a duas vias diferentes, e aí "o fim" não
/// identifica lugar nenhum. Na base atual isso acontece de fato — há um
/// `TERMINAL` com grau 2 e dois com coordenada coincidente à do vizinho.
///
/// A topologia sozinha também não basta: `degree == 1` prova apenas que o
/// nó é folha. Todo ponto de aproximação de expositor é folha, e nenhum
/// deles é "o fim de uma via".
///
/// ## Sem heurística de texto
///
/// Nada aqui olha o nome do nó: nem prefixo "WC", nem texto após travessão,
/// nem a palavra "módulo", nem endereço embutido no rótulo. A decisão vem
/// do campo estruturado mais da estrutura do grafo.
bool isViaTerminalDestination({
  required NavigableGraph graph,
  required GraphNode destination,
  required String? approachVia,
}) {
  // (1) Classificação cadastral: banheiro, e cadastrado como terminal.
  //
  // O tipo do nó é exigido junto do campo porque `modelo_wc` só tem
  // significado em `POI_WC`. Sem essa checagem, um dado incoerente — um
  // ponto de aproximação de expositor marcado TERMINAL — receberia a
  // formulação do fim da via, o que é justamente o que não pode acontecer.
  if (destination.type != GraphNodeType.poiWc) return false;
  if (destination.wcLayout != WcLayout.terminal) return false;

  // (2a) Folha: exatamente uma aresta incidente.
  final incident = graph.edgesFrom(destination.id);
  if (incident.length != 1) return false;

  final edge = incident.single;
  final via = edge.via;

  // (2b) A aresta pertence a uma via nomeada...
  if (via == null) return false;
  // ...e é a via pela qual a rota efetivamente chegou.
  if (approachVia == null || via != approachVia) return false;

  // (2c) O vizinho existe e é transitável.
  final neighbor = graph.nodeById(edge.otherNode(destination.id));
  if (neighbor == null) return false;
  if (!TransitPolicy.isTransitable(neighbor.type)) return false;

  // (2d) O vizinho é o último ponto navegável da via na direção do destino.
  final dx = destination.x - neighbor.x;
  final dy = destination.y - neighbor.y;
  // Destino em cima do vizinho: não há direção, então não há "fim" a afirmar.
  if (dx == 0 && dy == 0) return false;

  final neighborProjection = neighbor.x * dx + neighbor.y * dy;
  for (final node in _navigableNodesOnVia(graph, via)) {
    if (node.id == destination.id || node.id == neighbor.id) continue;
    final projection = node.x * dx + node.y * dy;
    if (projection > neighborProjection + _projectionEpsilon) return false;
  }

  return true;
}

/// Nós transitáveis tocados por alguma aresta de [via].
///
/// Exclui nós não transitáveis (POI, POI_WC, CONTROLE) de propósito: o que
/// interessa é o último **ponto navegável** da via, e os próprios banheiros
/// pendurados nela não são pontos de passagem. Sem isso, um banheiro gêmeo
/// na mesma coordenada apareceria como "ponto além do vizinho" e invalidaria
/// o caso.
Iterable<GraphNode> _navigableNodesOnVia(NavigableGraph graph, String via) {
  final ids = <String>{};
  for (final edge in graph.edges) {
    if (edge.via != via) continue;
    ids.add(edge.nodeAId);
    ids.add(edge.nodeBId);
  }
  return [
    for (final id in ids)
      if (graph.nodeById(id) case final node?)
        if (TransitPolicy.isTransitable(node.type)) node,
  ];
}
