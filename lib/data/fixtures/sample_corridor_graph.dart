import '../../domain/graph/graph_edge.dart';
import '../../domain/graph/graph_node.dart';
import '../../domain/graph/navigable_graph.dart';

/// Grafo de exemplo fixo: um corredor simples com 2 cruzamentos e acessos
/// a expositores, inspirado em um trecho simplificado de corredor da UNIP.
///
/// Layout (coordenadas em metros):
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

    final edges = [
      const GraphEdge(
        nodeAId: portaPrincipalId,
        nodeBId: cruzamentoAId,
        distanceMeters: 10,
      ),
      const GraphEdge(
        nodeAId: cruzamentoAId,
        nodeBId: acessoExpositor12Id,
        distanceMeters: 5,
      ),
      const GraphEdge(
        nodeAId: cruzamentoAId,
        nodeBId: pracaAlimentacaoId,
        distanceMeters: 10,
      ),
      const GraphEdge(
        nodeAId: pracaAlimentacaoId,
        nodeBId: cruzamentoBId,
        distanceMeters: 10,
      ),
      const GraphEdge(
        nodeAId: cruzamentoBId,
        nodeBId: acessoExpositor45Id,
        distanceMeters: 5,
      ),
      const GraphEdge(
        nodeAId: cruzamentoBId,
        nodeBId: portaFundosId,
        distanceMeters: 10,
      ),
    ];

    return NavigableGraph(nodes: nodes, edges: edges);
  }
}
