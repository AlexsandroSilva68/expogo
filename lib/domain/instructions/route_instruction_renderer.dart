import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';
import 'route_instruction.dart';
import 'via_terminal_rule.dart';

/// Gera o texto em português de cada instrução.
///
/// ## Uma frase por ação útil
///
/// O renderer **funde a chegada na última perna**. Para uma rota com `N`
/// mudanças reais de via saem `N + 1` frases, nunca `N + 2`:
///
/// ```
/// evitado:   "Siga pela Avenida Q."  +  "Você chegou ao GIRA IMPORT."
/// produzido: "Siga pela Avenida Q até o GIRA IMPORT."
/// ```
///
/// No caso extremo de origem e destino na mesma via, sai **uma única**
/// frase: "Siga pela Avenida J até o destino."
///
/// ## Nunca distância física
///
/// `GraphEdge.weight` é custo geométrico relativo de planta, não metro
/// (`CLAUDE.md` §7.1). O texto fala de vias e pontos de decisão — jamais
/// "siga por 120 metros" ou "em 30 metros vire à direita".
///
/// ## Por que o texto vive no domínio
///
/// O Módulo 3 mantinha o texto fora do domínio de propósito. A Fase 3
/// diverge disso: as frases fazem parte do que esta fase precisa entregar e
/// ser testado. Segue sendo código puro — sem widget, sem dependência de
/// Flutter — e isolado neste arquivo, de modo que a Fase 4 possa substituir
/// a redação sem tocar no gerador.
class RouteInstructionRenderer {
  const RouteInstructionRenderer();

  /// Tipos de nó cujo nome é um lugar que faz sentido citar no texto.
  ///
  /// Um cruzamento tem nome técnico ("Rua 16 × Avenida J"), que soa mal como
  /// destino de frase; nesses casos o texto diz "o destino".
  static const Set<GraphNodeType> _namedDestinationTypes = {
    GraphNodeType.exhibitorAccess,
    GraphNodeType.pointOfInterest,
    GraphNodeType.poiWc,
  };

  /// Texto de uma instrução.
  ///
  /// [destinationLabel] é o **nome de apresentação** do destino e prevalece
  /// sobre o rótulo técnico do nó. Serve para não mostrar ao visitante algo
  /// como "WC Rua 16 / Avenida K — módulo oeste, sobre TOPMAX" quando
  /// "Banheiro" comunica melhor. Ausente, o comportamento continua
  /// determinístico: nome do nó quando é lugar citável, senão "o destino".
  ///
  /// [destinationIsViaTerminal] só deve vir `true` quando
  /// `isViaTerminalDestination` confirmou a condição — cadastro **mais**
  /// topologia. Nesse caso o texto fala do fim da via em vez de nomear o
  /// módulo.
  String render(
    RouteInstruction instruction, {
    String? destinationLabel,
    bool destinationIsViaTerminal = false,
  }) {
    final via = instruction.via;
    final action = switch (instruction.kind) {
      RouteInstructionKind.departure =>
        via == null ? 'Siga em frente' : 'Siga pela $via',
      RouteInstructionKind.continueAhead =>
        via == null ? 'Continue em frente' : 'Continue pela $via',
      RouteInstructionKind.turnLeft =>
        via == null ? 'Vire à esquerda' : 'Vire à esquerda na $via',
      RouteInstructionKind.turnRight =>
        via == null ? 'Vire à direita' : 'Vire à direita na $via',
    };

    if (!instruction.endsAtDestination) return '$action.';

    // Destino confirmado como fim da via: a informação navegacional útil é
    // seguir até o terminal, não o identificador técnico do módulo.
    final suffix = destinationIsViaTerminal
        ? 'o fim'
        : _destinationSuffix(instruction, destinationLabel);

    // Numa curva, "Vire à direita na Rua 16 até o destino" fica estranho:
    // o "até" precisa de um verbo de progressão.
    if (instruction.isTurn) return '$action e siga até $suffix.';
    return '$action até $suffix.';
  }

  /// Todas as frases da rota, na ordem.
  ///
  /// Quando [graph] é informado, a última instrução é avaliada por
  /// `isViaTerminalDestination` e, se confirmada, ganha a formulação do fim
  /// da via. Sem [graph] a regra nunca é aplicada — fallback determinístico,
  /// já que a confirmação topológica é impossível sem o grafo.
  List<String> renderAll(
    Iterable<RouteInstruction> instructions, {
    NavigableGraph? graph,
    String? destinationLabel,
  }) {
    final list = instructions.toList();
    return [
      for (final instruction in list)
        render(
          instruction,
          destinationLabel: destinationLabel,
          destinationIsViaTerminal:
              _isViaTerminal(instruction, graph: graph),
        ),
    ];
  }

  bool _isViaTerminal(
    RouteInstruction instruction, {
    required NavigableGraph? graph,
  }) {
    if (graph == null) return false;
    final destination = instruction.destinationNode;
    if (!instruction.endsAtDestination || destination == null) return false;
    return isViaTerminalDestination(
      graph: graph,
      destination: destination,
      approachVia: instruction.via,
    );
  }

  String _destinationSuffix(
    RouteInstruction instruction,
    String? destinationLabel,
  ) {
    // Nome de apresentação vence o rótulo técnico.
    if (destinationLabel != null && destinationLabel.trim().isNotEmpty) {
      return destinationLabel.trim();
    }
    final destination = instruction.destinationNode;
    if (destination == null) return 'o destino';
    if (_namedDestinationTypes.contains(destination.type) &&
        destination.name.trim().isNotEmpty) {
      return destination.name;
    }
    return 'o destino';
  }
}
