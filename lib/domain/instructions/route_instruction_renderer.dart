import '../graph/graph_node.dart';
import '../graph/navigable_graph.dart';
import 'route_instruction.dart';
import 'route_reference.dart';
import 'spatial_evidence.dart';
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
/// ## Orientação por referências (correção pós-teste físico)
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
  String render(
    RouteInstruction instruction, {
    String? destinationLabel,
    bool destinationIsViaTerminal = false,
    CrossingReference? crossingBeyondDestination,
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

    if (!instruction.endsAtDestination) {
      return _intermediate(instruction, action: action, via: via);
    }

    return _final(
      instruction,
      action: action,
      via: via,
      destinationLabel: destinationLabel,
      destinationIsViaTerminal: destinationIsViaTerminal,
      crossingBeyondDestination: crossingBeyondDestination,
    );
  }

  /// Trecho intermediário: via, sentido e onde a etapa termina.
  ///
  /// O ponto onde a etapa termina é o mesmo nó do checkpoint que o
  /// visitante vai confirmar — dizer isso no texto é o que dá sentido ao
  /// "Cheguei aqui".
  String _intermediate(
    RouteInstruction instruction, {
    required String action,
    required String? via,
  }) {
    final guidance = instruction.guidance;
    final end = guidance?.endCrossing;
    // Sem referência de fim não há como dizer onde parar: volta à frase
    // simples, que continua verdadeira.
    if (end == null) return '$action.';

    final endName = end.nameAlong(via);
    final orientation = guidance?.orientationCrossing;

    // O primeiro cruzamento atravessado indica o sentido. Quando o trecho
    // não atravessa nenhum, o próprio fim já é a primeira referência e
    // repeti-la só alongaria a frase.
    if (orientation == null || identical(orientation, end)) {
      return '$action até o cruzamento com a $endName.';
    }

    final orientationName = orientation.nameAlong(via);
    if (orientationName == endName) {
      return '$action até o cruzamento com a $endName.';
    }
    return '$action em direção ${_toThe(orientationName)} e continue até o '
        'cruzamento com a $endName.';
  }

  /// Trecho final: manobra, via de aproximação, referência anterior ao
  /// destino e — só como limite — a referência posterior.
  String _final(
    RouteInstruction instruction, {
    required String action,
    required String? via,
    required String? destinationLabel,
    required bool destinationIsViaTerminal,
    required CrossingReference? crossingBeyondDestination,
  }) {
    // Destino confirmado como fim da via: a informação navegacional útil é
    // seguir até o terminal, não o identificador técnico do módulo. Regra
    // anterior, preservada — e nela não existe "cruzamento depois", porque
    // o destino é o próprio fim.
    if (destinationIsViaTerminal) {
      return instruction.isTurn
          ? '$action e siga até o fim.'
          : '$action até o fim.';
    }

    final destino = _destinationSuffix(instruction, destinationLabel);
    final guidance = instruction.guidance;
    final destinationNode = instruction.destinationNode;
    final candidateBefore = guidance?.lastCrossingBeforeEnd;
    final beyond = crossingBeyondDestination;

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

    final before = relationBefore == SpatialRelation.behindDestination
        ? candidateBefore
        : null;
    // Destino em cima do cruzamento: a relação certa é "no cruzamento",
    // não "depois dele".
    final at = relationBefore == SpatialRelation.coincident
        ? candidateBefore
        : null;

    // Nenhuma referência utilizável: mantém a redação da Fase 3.
    if (before == null && at == null && beyond == null) {
      return instruction.isTurn
          ? '$action e siga até $destino.'
          : '$action até $destino.';
    }

    final buffer = StringBuffer(action);

    // Sentido, quando há mais de um cruzamento no trecho: o primeiro
    // orienta a saída, o último localiza o destino. Com um só, ele já faz
    // os dois papéis e não é repetido.
    final orientation = guidance?.orientationCrossing;
    if (orientation != null &&
        candidateBefore != null &&
        !identical(orientation, candidateBefore)) {
      buffer.write(' em direção ${_toThe(orientation.nameAlong(via))}');
    }

    // O verbo de progressão continua: sem ele a frase diria onde o destino
    // está, mas não mandaria caminhar até ele.
    buffer.write(instruction.isTurn ? ' e siga até $destino' : ' até $destino');

    // Onde o destino está — sem distância, sem lado da via e sem mandar
    // alcançar o limite.
    if (at != null) {
      // Coincidência comprovada pelas coordenadas. O limite posterior não
      // entra aqui: não há trecho entre duas referências a delimitar.
      buffer.write(', no cruzamento com a ${at.nameAlong(via)}');
    } else if (before != null && beyond != null) {
      buffer.write(
        ', que fica depois da ${before.nameAlong(via)} e antes da '
        '${beyond.nameAlong(via)}',
      );
    } else if (before != null) {
      buffer.write(', que fica depois da ${before.nameAlong(via)}');
    } else {
      buffer.write(', que fica antes da ${beyond!.nameAlong(via)}');
    }
    buffer.write('.');
    return buffer.toString();
  }

  /// Crase só onde ela é correta.
  ///
  /// "Rua" e "Avenida" são femininos, então "à Rua 8"/"à Avenida H". Um
  /// nome fora desse padrão (um cruzamento citado pelo nome completo, por
  /// exemplo) recebe "a", que é sempre aceitável.
  static String _toThe(String name) {
    final feminine = name.startsWith('Rua ') || name.startsWith('Avenida ');
    return feminine ? 'à $name' : 'a $name';
  }

  /// Todas as frases da rota, na ordem.
  ///
  /// Quando [graph] é informado, duas coisas a mais acontecem na última
  /// instrução: ela é avaliada por `isViaTerminalDestination` e, se
  /// confirmada, ganha a formulação do fim da via; e o cruzamento
  /// imediatamente após o destino é resolvido para entrar como limite.
  /// Sem [graph] nenhuma das duas é aplicada — fallback determinístico, já
  /// que as duas dependem de adjacência fora do caminho percorrido.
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
          destinationIsViaTerminal: _isViaTerminal(instruction, graph: graph),
          crossingBeyondDestination: _crossingBeyond(instruction, graph: graph),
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
