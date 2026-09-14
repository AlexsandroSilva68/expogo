import '../../domain/graph/graph_edge.dart';
import '../../domain/graph/graph_edge_type.dart';
import '../../domain/graph/graph_node.dart';
import '../../domain/graph/navigable_graph.dart';

/// Grafo de exemplo fixo: um corredor simples com 2 cruzamentos e acessos
/// a expositores, inspirado em um trecho simplificado de corredor da UNIP.
///
/// Layout (coordenadas e pesos em unidades relativas — nao sao metros,
/// CLAUDE.md 7.1):
///
/// ```
/// portaPrincipal --- cruzamentoA --- praçaAlimentacao --- cruzamentoB --- portaFundos
///                          |                                    |
///                   acessoExpositor12                    acessoExpositor45
/// ```
///
/// Não existe aresta direta entre `portaPrincipal` e `praçaAlimentacao`
/// (nem entre os dois cruzamentos) — a rota entre eles precisa passar
/// pelos nós intermediários.
class SampleCorridorGraph {
  const SampleCorridorGraph._();

  static const String portaPrincipalId = 'porta_principal';
  static const String cruzamentoAId = 'cruzamento_a';
  static const String acessoExpositor12Id = 'acesso_expositor_12';
  static const String pracaAlimentacaoId = 'praca_alimentacao';
  static const String cruzamentoBId = 'cruzamento_b';
  static const String acessoExpositor45Id = 'acesso_expositor_45';
  static const String portaFundosId = 'porta_fundos';

  static NavigableGraph build() {
    final nodes = [
      const GraphNode(
        id: portaPrincipalId,
        name: 'Porta Principal',
        x: 0,
        y: 0,
        type: GraphNodeType.door,
      ),
      const GraphNode(
        id: cruzamentoAId,
        name: 'Cruzamento A',
        x: 10,
        y: 0,
        type: GraphNodeType.crossing,
      ),
      const GraphNode(
        id: acessoExpositor12Id,
        name: 'Acesso Expositor 12',
        x: 10,
        y: 5,
        type: GraphNodeType.exhibitorAccess,
      ),
      const GraphNode(
        id: pracaAlimentacaoId,
        name: 'Praça de Alimentação',
        x: 20,
        y: 0,
        type: GraphNodeType.pointOfInterest,
      ),
      const GraphNode(
        id: cruzamentoBId,
        name: 'Cruzamento B',
        x: 30,
        y: 0,
        type: GraphNodeType.crossing,
      ),
      const GraphNode(
        id: acessoExpositor45Id,
        name: 'Acesso Expositor 45',
        x: 30,
        y: 5,
        type: GraphNodeType.exhibitorAccess,
      ),
      const GraphNode(
        id: portaFundosId,
        name: 'Porta Fundos',
        x: 40,
        y: 0,
        type: GraphNodeType.door,
      ),
    ];

    // Todas as arestas pertencem ao mesmo corredor e são bidirecionais.
    // Como não há mudança de via aqui, este fixture NÃO serve para exercitar
    // o critério de mínimas mudanças de via da Fase 2 — que terá fixture
    // própria (decisão D7).
    const via = 'Corredor Central';

    final edges = [
      const GraphEdge(
        nodeAId: portaPrincipalId,
        nodeBId: cruzamentoAId,
        weight: 10,
        type: GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      ),
      const GraphEdge(
        nodeAId: cruzamentoAId,
        nodeBId: acessoExpositor12Id,
        weight: 5,
        type: GraphEdgeType.access,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      ),
      const GraphEdge(
        nodeAId: cruzamentoAId,
        nodeBId: pracaAlimentacaoId,
        weight: 10,
        type: GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      ),
      const GraphEdge(
        nodeAId: pracaAlimentacaoId,
        nodeBId: cruzamentoBId,
        weight: 10,
        type: GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      ),
      const GraphEdge(
        nodeAId: cruzamentoBId,
        nodeBId: acessoExpositor45Id,
        weight: 5,
        type: GraphEdgeType.access,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      ),
      const GraphEdge(
        nodeAId: cruzamentoBId,
        nodeBId: portaFundosId,
        weight: 10,
        type: GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      ),
    ];

    return NavigableGraph(nodes: nodes, edges: edges);
  }
}
