import '../graph/graph_edge.dart';
import '../graph/graph_node.dart';
import 'route_reference.dart';
import 'turn_direction.dart';

/// Natureza da ação em um ponto de decisão da rota.
///
/// Cada instrução corresponde a **um trecho de via** a ser seguido: a ação
/// que inicia o trecho, mais o percurso por ele. Não existe um valor de
/// "chegada" aqui de propósito — ver [RouteInstruction.endsAtDestination].
enum RouteInstructionKind {
  /// Primeira ação da rota: começar a seguir por uma via.
  departure,

  /// Passa a seguir por outra via **sem curva geométrica** — tipicamente
  /// quando a via muda de nome mantendo a trajetória aproximadamente reta.
  continueAhead,

  turnLeft,
  turnRight,
}

/// Uma instrução de navegação derivada de um `RoutePlanFound`.
///
/// Modelo de domínio puro: sem texto, sem widget, sem distância física. O
/// texto é gerado por `RouteInstructionRenderer`, e a Fase 4 consegue
/// apresentar a instrução **sem recalcular geometria**.
///
/// Nunca carrega metros: `GraphEdge.weight` é custo geométrico relativo de
/// planta (`CLAUDE.md` §7.1).
class RouteInstruction {
  /// Posição da instrução na sequência, começando em 0.
  final int index;

  final RouteInstructionKind kind;

  /// Direção geométrica classificada no ponto de decisão.
  ///
  /// `null` apenas na [RouteInstructionKind.departure], que não tem trecho
  /// anterior de onde derivar uma curva.
  final TurnDirection? direction;

  /// Via seguida a partir desta ação.
  ///
  /// `null` quando o trecho é composto só de conectores sem via nomeada
  /// (ex.: uma rota que se resume à aresta de um portão).
  final String? via;

  /// Nó onde a ação acontece. Na partida, é a origem da rota.
  final GraphNode decisionNode;

  /// Arestas percorridas enquanto se segue por [via], na ordem.
  ///
  /// São os **objetos de aresta exatos** escolhidos pelo roteador, não
  /// arestas reencontradas por par de nós. Isso importa porque a base é um
  /// multigrafo: o mesmo par de nós pode estar ligado por arestas com vias
  /// e pesos diferentes.
  final List<GraphEdge> segmentEdges;

  /// Se este trecho termina no destino da rota.
  ///
  /// Quando `true`, a chegada é **parte desta instrução** — não existe uma
  /// instrução separada só para anunciar a chegada. É o que evita o par
  /// redundante "Siga pela Avenida Q." + "Você chegou ao destino.".
  ///
  /// A Fase 4 ainda tem o evento de chegada disponível: por este campo, por
  /// [destinationNode], e pelo checkpoint de chegada da rota.
  final bool endsAtDestination;

  /// Nó de destino, quando [endsAtDestination] é `true`.
  final GraphNode? destinationNode;

  /// Referências reconhecíveis do trecho — cruzamentos atravessados, onde
  /// o trecho termina e de que lado se chega ao fim dele.
  ///
  /// Derivado do plano pelo `RouteInstructionGenerator`, nunca recalculado
  /// na apresentação. É o que permite dizer "em direção à Rua 8" e "até o
  /// cruzamento com a Rua 9" em vez de apenas "Siga pela Avenida L", que
  /// não diz para que lado caminhar.
  ///
  /// `null` só em instruções construídas fora do gerador (fixtures de
  /// teste antigas): o texto então cai na redação simples, sem inventar
  /// referência nenhuma.
  final RouteSegmentGuidance? guidance;

  const RouteInstruction({
    required this.index,
    required this.kind,
    required this.direction,
    required this.via,
    required this.decisionNode,
    required this.segmentEdges,
    required this.endsAtDestination,
    required this.destinationNode,
    this.guidance,
  });

  /// Nó em que este trecho termina — o próximo ponto de decisão, ou o
  /// destino quando é o último trecho.
  bool get isTurn =>
      kind == RouteInstructionKind.turnLeft ||
      kind == RouteInstructionKind.turnRight;

  @override
  String toString() => 'RouteInstruction($index, $kind, via: $via, '
      'em ${decisionNode.id}${endsAtDestination ? ", chega" : ""})';
}
