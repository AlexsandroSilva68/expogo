import '../graph/graph_edge_type.dart';
import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';
import 'route_instruction.dart';
import 'route_reference.dart';
import 'spatial_evidence.dart';
import 'stand_side.dart';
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
/// ## Histórico: orientação por referências (Fase 4.6, substituída no M3.2)
///
/// "Siga pela Avenida L." não diz para que lado caminhar, e "Vire à
/// esquerda na Rua 9 e siga até AD VELAS." não diz onde parar. As duas
/// lacunas foram observadas no aparelho, na rota 5L TREVISAN → AD VELAS.
///
/// A correção é acrescentar **referências reconhecíveis** já derivadas do
/// plano (`RouteSegmentGuidance`):
///
/// ```
/// antes:  Siga pela Avenida L.
/// agora:  Siga pela Avenida L em direção à Rua 8 e continue até o
///         cruzamento com a Rua 9.
///
/// antes:  Vire à esquerda na Rua 9 e siga até AD VELAS.
/// agora:  Vire à esquerda na Rua 9 em direção à Avenida K e siga até
///         AD VELAS, que fica depois da Avenida I e antes da Avenida H.
/// ```
///
/// Três regras sustentam isso:
///
/// - **o sentido vem da ordem do caminho**, não de rótulo: o primeiro
///   cruzamento atravessado só pode estar à frente;
/// - **a referência-limite é anunciada como limite**, nunca como alvo — o
///   texto diz que o destino fica "antes da Avenida H", e em nenhuma
///   formulação manda alcançá-la, porque ela fica além do destino;
/// - **sem dados, sem frase**: faltando referência, sai a redação simples
///   de antes. Nada é inventado.
///
/// ## Instrução até o próximo ponto de decisão (M3.2, pós-teste físico)
///
/// No aparelho, "Siga pela Rua 11 em direção à Avenida P. Continue até o
/// cruzamento com a Avenida L." aparecia logo acima de "Confirme quando
/// chegar: Rua 11 × Avenida L". O cruzamento que importa já era a Avenida
/// L; a Avenida P é só um cruzamento por onde se passa. Cada instrução
/// agora diz o que fazer, por qual via, e **até o próximo checkpoint** —
/// o mesmo nó que a tela pede para confirmar:
///
/// ```
/// Siga pela Rua 11 até a Avenida L.
/// Vire à esquerda e siga pela Avenida L até a Rua 7.
/// Vire à direita e siga pela Rua 7 até 5L TREVISAN. O stand fica à sua
/// esquerda.
/// ```
///
/// Cruzamentos atravessados no meio do trecho não entram na frase. O lado
/// do stand só é dito quando a geometria e o cadastro sustentam
/// ([standSideOnArrival]); sem isso, e só então, a localização por
/// referências comprovadas ("Fica depois da…") continua como apoio.
///
/// ## Ordem no caminho não é relação espacial
///
/// Afirmar "depois da Avenida K" ou "antes da Avenida H" é afirmação
/// **geométrica**, e a ordem do caminho não a prova. Dois contraexemplos
/// reais fecham essa porta:
///
/// - o Água e Café (`I|POI003`) ocupa exatamente a coordenada do
///   cruzamento `X|Rua 11|Avenida K`; quem chega não ultrapassa cruzamento
///   nenhum, chega **no** cruzamento — "depois da Avenida K" seria falso;
/// - um vizinho do destino na mesma via pode estar **atrás** dele, ou
///   lateralmente num T; ser "o único que sobrou" não o põe adiante.
///
/// Por isso cada relação passa por [classifySpatialRelation], que só
/// responde "atrás"/"à frente" com separação mensurável e colinearidade
/// dentro de 15°. Sem evidência, a relação é omitida — a frase fica mais
/// curta, nunca mentirosa.
///
/// ## Nunca distância física
///
/// `GraphEdge.weight` é custo geométrico relativo de planta, não metro
/// (`CLAUDE.md` §7.1). O texto fala de vias e pontos de decisão — jamais
/// "siga por 120 metros" ou "em 30 metros vire à direita".
///
/// ## Também nunca lado físico do estande
///
/// O texto não diz que o expositor está à esquerda ou à direita do
/// visitante, nem indica porta ou entrada: a base cadastra o *lado da via*
/// a que o ponto de aproximação pertence, não de que lado ele fica para
/// quem caminha num sentido ou noutro.
///
/// ## Por que o texto vive no domínio
///
/// O Módulo 3 mantinha o texto fora do domínio de propósito. A Fase 3
/// diverge disso: as frases fazem parte do que esta fase precisa entregar e
/// ser testado. Segue sendo código puro — sem widget, sem dependência de
/// Flutter — e isolado neste arquivo. As duas telas (prévia da rota e
/// navegação por checkpoints) consomem o **mesmo** texto, então não existe
/// lógica geométrica duplicada na UI.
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
  ///
  /// [crossingBeyondDestination] é o cruzamento imediatamente **depois** do
  /// destino, na mesma via de aproximação. Entra na frase apenas como
  /// limite ("antes de chegar à Avenida H"); o visitante nunca é mandado
  /// até ele. Resolver esse vizinho exige o grafo, por isso ele chega por
  /// parâmetro — ver [renderAll].
  ///
  /// [unverifiedStandSideNodeIds]: pontos cujo lado do stand não é afirmado
  /// (regras locais do pacote; ver [standSideOnArrival]).
  String render(
    RouteInstruction instruction, {
    String? destinationLabel,
    bool destinationIsViaTerminal = false,
    CrossingReference? crossingBeyondDestination,
    String? destinationFacade,
    Set<String> unverifiedStandSideNodeIds = const {},
  }) {
    final action = _action(instruction);

    if (!instruction.endsAtDestination) {
      final end = instruction.guidance?.endCrossing;
      // Sem cruzamento no fim do trecho não há nome a citar: a ação sozinha
      // continua verdadeira.
      if (end == null) return '$action.';
      return '$action até ${_crossingTarget(end, instruction.via)}.';
    }

    return _final(
      instruction,
      action: action,
      destinationLabel: destinationLabel,
      destinationIsViaTerminal: destinationIsViaTerminal,
      crossingBeyondDestination: crossingBeyondDestination,
      destinationFacade: destinationFacade,
      unverifiedStandSideNodeIds: unverifiedStandSideNodeIds,
    );
  }

  /// O que fazer agora, e por qual via.
  ///
  /// Trecho final formado **só** por arestas de acesso (banheiro/POI) e
  /// seguindo reto: o visitante continua no mesmo corredor, e a via
  /// cadastrada nesse acesso não descreve o caminho — há acessos cujo
  /// `via` é a via perpendicular (ex.: WC017, ao longo da Rua 11, cadastrado
  /// como "Avenida K"). A frase fica "Continue em frente", sem nomear uma via
  /// que o visitante não vai percorrer (auditoria de 2026-11-15).
  static String _action(RouteInstruction instruction) {
    if (instruction.kind == RouteInstructionKind.continueAhead &&
        instruction.endsAtDestination &&
        instruction.segmentEdges.isNotEmpty &&
        instruction.segmentEdges.every((e) =>
            e.type == GraphEdgeType.accessWc ||
            e.type == GraphEdgeType.accessPoi)) {
      return 'Continue em frente';
    }
    final via = instruction.via;
    final pela = via == null ? '' : ' pela $via';
    return switch (instruction.kind) {
      RouteInstructionKind.departure =>
        via == null ? 'Siga em frente' : 'Siga$pela',
      RouteInstructionKind.continueAhead =>
        via == null ? 'Continue em frente' : 'Continue$pela',
      RouteInstructionKind.turnLeft => 'Vire à esquerda e siga$pela',
      RouteInstructionKind.turnRight => 'Vire à direita e siga$pela',
    };
  }

  /// O próximo ponto de decisão, pelo nome que o visitante procura: a via
  /// que cruza a atual ("a Avenida L"). Se a via atual não for uma das duas
  /// do cruzamento, o cruzamento inteiro é nomeado.
  static String _crossingTarget(CrossingReference end, String? via) {
    final name = end.nameAlong(via);
    if (name == end.fullName) {
      return 'o cruzamento da ${end.rua} com a ${end.avenida}';
    }
    return 'a $name';
  }

  /// Trecho final: ação, via, destino e — quando comprovado — o lado do
  /// stand.
  String _final(
    RouteInstruction instruction, {
    required String action,
    required String? destinationLabel,
    required bool destinationIsViaTerminal,
    required CrossingReference? crossingBeyondDestination,
    required String? destinationFacade,
    required Set<String> unverifiedStandSideNodeIds,
  }) {
    // Destino confirmado como fim da via: a informação útil é seguir até o
    // terminal, não o identificador técnico do módulo. Com o nome de
    // apresentação (ex.: "Banheiro — Rua 16 / Avenida K (oeste)"), ele
    // entra depois do "até o fim" — sem ele, quem nunca usou o app não sabe
    // que o destino fica ali (auditoria de 2026-11-15).
    if (destinationIsViaTerminal) {
      final label = destinationLabel?.trim();
      return label == null || label.isEmpty
          ? '$action até o fim.'
          : '$action até o fim: $label.';
    }

    final destino = _destinationSuffix(instruction, destinationLabel);
    final guidance = instruction.guidance;
    final destinationNode = instruction.destinationNode;
    final candidateBefore = guidance?.lastCrossingBeforeEnd;

    // A referência anterior só é usada depois de a geometria dizer **o
    // quê** ela é em relação ao destino: um cruzamento que o antecede no
    // caminho pode estar exatamente em cima dele.
    final relationBefore = (candidateBefore == null || destinationNode == null)
        ? SpatialRelation.undetermined
        : classifySpatialRelation(
            destination: destinationNode,
            reference: candidateBefore.node,
            approachFrom: guidance?.approachFrom,
          );

    // Destino em cima do cruzamento: "no cruzamento", nunca "depois dele".
    if (relationBefore == SpatialRelation.coincident) {
      return '$action até $destino, no cruzamento com a '
          '${candidateBefore!.nameAlong(instruction.via)}.';
    }

    final side =
        _standSide(instruction, destinationFacade, unverifiedStandSideNodeIds);
    if (side != null) {
      final lado = side == StandSide.left ? 'esquerda' : 'direita';
      return '$action até $destino. O stand fica à sua $lado.';
    }

    // Sem lado comprovado, e só então, as referências de localização já
    // comprovadas pela geometria entram como apoio — sem distância e sem
    // mandar alcançar o limite posterior.
    final via = instruction.via;
    final before = relationBefore == SpatialRelation.behindDestination
        ? candidateBefore
        : null;
    final beyond = crossingBeyondDestination;
    if (before != null && beyond != null) {
      return '$action até $destino. Fica depois da ${before.nameAlong(via)} '
          'e antes da ${beyond.nameAlong(via)}.';
    }
    if (before != null) {
      return '$action até $destino. Fica depois da ${before.nameAlong(via)}.';
    }
    if (beyond != null) {
      return '$action até $destino. Fica antes da ${beyond.nameAlong(via)}.';
    }
    return '$action até $destino.';
  }

  /// Todas as frases da rota, na ordem.
  ///
  /// Quando [graph] é informado, duas coisas a mais acontecem na última
  /// instrução: ela é avaliada por `isViaTerminalDestination` e, se
  /// confirmada, ganha a formulação do fim da via; e o cruzamento
  /// imediatamente após o destino é resolvido para entrar como limite.
  /// Sem [graph] nenhuma das duas é aplicada — fallback determinístico, já
  /// que as duas dependem de adjacência fora do caminho percorrido.
  ///
  /// [destinationFacade] é o `lado` cadastrado do ponto de aproximação em
  /// que a rota termina; quando confiável, a última frase diz de que lado
  /// de quem chega o stand fica ([standSideOnArrival]).
  List<String> renderAll(
    Iterable<RouteInstruction> instructions, {
    NavigableGraph? graph,
    String? destinationLabel,
    String? destinationFacade,
    Set<String> unverifiedStandSideNodeIds = const {},
  }) {
    final list = instructions.toList();
    return [
      for (final instruction in list)
        render(
          instruction,
          destinationLabel: destinationLabel,
          destinationIsViaTerminal: _isViaTerminal(instruction, graph: graph),
          crossingBeyondDestination: _crossingBeyond(instruction, graph: graph),
          destinationFacade: destinationFacade,
          unverifiedStandSideNodeIds: unverifiedStandSideNodeIds,
        ),
    ];
  }

  /// Cruzamento logo **depois** do destino, na via de aproximação.
  ///
  /// Serve como limite do trecho em que o destino está: "o destino fica
  /// antes da Avenida H". Nunca como alvo — o visitante não é mandado até
  /// ele.
  ///
  /// ## Cinco condições, todas obrigatórias
  ///
  /// Ser "o vizinho que sobrou" **não** prova que o candidato está adiante.
  /// Um vizinho pode estar atrás do destino, ou lateralmente num T, e a
  /// adjacência sozinha não distingue os casos. Por isso um candidato só é
  /// aceito quando:
  ///
  /// 1. **mesma via de aproximação** — a aresta que o liga ao destino tem a
  ///    via pela qual a rota chegou;
  /// 2. **identidade estrutural de cruzamento** — é um nó `crossing` com
  ///    `rua` e `avenida` cadastradas ([CrossingReference.of]);
  /// 3. **não é por onde se veio** — nem o predecessor imediato, nem
  ///    qualquer nó já atravessado no trecho;
  /// 4. **progressão no sentido de chegada, sem coincidência** — o vetor
  ///    destino→candidato aponta no mesmo sentido do vetor de aproximação,
  ///    com separação mensurável ([SpatialRelation.aheadOfDestination]);
  /// 5. **compatibilidade direcional** — o desvio angular entre os dois
  ///    vetores cabe na tolerância de 15° de
  ///    [classifySpatialRelation]; uma curva ou desvio relevante reprova o
  ///    candidato mesmo com projeção positiva.
  ///
  /// É a condição 4 que faz a referência trocar com o sentido: chegando ao
  /// AD VELAS pela Avenida I o limite é a Avenida H; chegando pela H, passa
  /// a ser a I.
  ///
  /// Devolve `null` quando restam zero ou mais de um candidato aprovado —
  /// na dúvida, nenhuma referência é afirmada.
  CrossingReference? _crossingBeyond(
    RouteInstruction instruction, {
    required NavigableGraph? graph,
  }) {
    if (graph == null) return null;
    if (!instruction.endsAtDestination) return null;

    final destination = instruction.destinationNode;
    final via = instruction.via;
    final guidance = instruction.guidance;
    final cameFrom = guidance?.nodeBeforeEnd;
    if (destination == null || via == null || cameFrom == null) return null;

    // Nós já percorridos neste trecho: nenhum deles está adiante.
    final behind = <String>{
      cameFrom.id,
      if (guidance?.approachFrom != null) guidance!.approachFrom!.id,
      for (final crossing in guidance?.passedCrossings ?? const [])
        crossing.node.id,
    };

    final candidates = <CrossingReference>[];
    for (final edge in graph.edgesFrom(destination.id)) {
      if (edge.via != via) continue;
      final neighborId = edge.otherNode(destination.id);
      if (behind.contains(neighborId)) continue;
      final crossing = CrossingReference.of(graph.nodeById(neighborId));
      if (crossing == null) continue;
      // Multigrafo: duas arestas paralelas para o mesmo vizinho não são
      // dois candidatos. As arestas do plano seguem intactas — isto só
      // deduplica a busca por vizinhos.
      if (candidates.any((c) => c.node.id == crossing.node.id)) continue;

      final relation = classifySpatialRelation(
        destination: destination,
        reference: crossing.node,
        approachFrom: guidance?.approachFrom,
      );
      if (relation != SpatialRelation.aheadOfDestination) continue;

      candidates.add(crossing);
    }

    return candidates.length == 1 ? candidates.single : null;
  }

  /// De que lado de quem chega o stand fica, **exatamente** quando a frase
  /// final de [instruction] o afirma ("O stand fica à sua …"): só no último
  /// trecho, nunca num destino de fim de via nem num destino em cima do
  /// cruzamento — as mesmas condições de [render]. `null` em todo o resto.
  ///
  /// Existe para a tela de chegada repetir o lado sem reler o texto.
  StandSide? arrivalStandSide(
    RouteInstruction instruction, {
    NavigableGraph? graph,
    String? destinationFacade,
    Set<String> unverifiedStandSideNodeIds = const {},
  }) {
    if (!instruction.endsAtDestination) return null;
    if (_isViaTerminal(instruction, graph: graph)) return null;
    final destinationNode = instruction.destinationNode;
    final candidateBefore = instruction.guidance?.lastCrossingBeforeEnd;
    if (candidateBefore != null && destinationNode != null) {
      final relation = classifySpatialRelation(
        destination: destinationNode,
        reference: candidateBefore.node,
        approachFrom: instruction.guidance?.approachFrom,
      );
      if (relation == SpatialRelation.coincident) return null;
    }
    return _standSide(instruction, destinationFacade, unverifiedStandSideNodeIds);
  }

  StandSide? _standSide(
    RouteInstruction instruction,
    String? facade,
    Set<String> unverifiedNodeIds,
  ) {
    final destinationNode = instruction.destinationNode;
    if (destinationNode == null) return null;
    final guidance = instruction.guidance;
    return standSideOnArrival(
      destination: destinationNode,
      approachFrom: guidance?.approachFrom,
      arrivalPoint: guidance?.arrivalPoint,
      facade: facade,
      unverifiedNodeIds: unverifiedNodeIds,
    );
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
