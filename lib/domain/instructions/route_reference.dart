import '../graph/graph_edge.dart';
import '../graph/graph_node.dart';
import 'spatial_evidence.dart';

/// Um cruzamento reconhecível pelo visitante, derivado dos **campos
/// estruturados** do nó (`rua`/`avenida`), nunca do rótulo.
///
/// ## Por que não usar o rótulo
///
/// A auditoria independente encontrou rótulos cadastrais que contradizem a
/// geometria da planta. O caso concreto: `P|PA0208` (5L TREVISAN) tem
/// `rotulo_app` "Avenida L — entre a Rua 7 e a Rua 5", mas a coordenada o
/// coloca entre a Rua 8 e a Rua 7. Orientar por esse texto mandaria o
/// visitante para o lado errado. `rua`/`avenida` vêm de colunas próprias e
/// concordam com a malha.
///
/// Um nó só vira [CrossingReference] quando é [GraphNodeType.crossing] e
/// tem as duas vias preenchidas — ver [CrossingReference.of]. Sem isso não
/// há referência, e o texto simplesmente não a menciona: nada é inventado.
class CrossingReference {
  final GraphNode node;

  /// Vias que se cruzam aqui. Ambas não-nulas por construção.
  final String rua;
  final String avenida;

  const CrossingReference._({
    required this.node,
    required this.rua,
    required this.avenida,
  });

  /// Devolve a referência de [node], ou `null` quando ele não é um
  /// cruzamento com as duas vias cadastradas.
  ///
  /// `null` é resposta legítima e frequente: pontos de aproximação,
  /// banheiros, portões e conectores não são cruzamentos.
  static CrossingReference? of(GraphNode? node) {
    if (node == null) return null;
    if (node.type != GraphNodeType.crossing) return null;
    final rua = node.rua?.trim();
    final avenida = node.avenida?.trim();
    if (rua == null || rua.isEmpty) return null;
    if (avenida == null || avenida.isEmpty) return null;
    return CrossingReference._(node: node, rua: rua, avenida: avenida);
  }

  /// Nome completo do cruzamento, ex.: `Rua 9 × Avenida L`. Usado quando
  /// não há via de referência (ou quando ela não é nenhuma das duas).
  String get fullName => '$rua × $avenida';

  /// Como chamar este cruzamento para quem está andando por [alongVia].
  ///
  /// Quem segue pela Avenida L reconhece o cruzamento `Rua 9 × Avenida L`
  /// como "a Rua 9" — repetir a via em que a pessoa já está não ajuda. Se
  /// [alongVia] não for nenhuma das duas vias (ou for nula), devolve o
  /// [fullName], que continua correto.
  String nameAlong(String? alongVia) {
    if (alongVia == null) return fullName;
    final via = alongVia.trim();
    if (via == rua) return avenida;
    if (via == avenida) return rua;
    return fullName;
  }

  @override
  String toString() => 'CrossingReference(${node.id}, $fullName)';
}

/// Contexto espacial de um trecho da rota, derivado **do plano** — da
/// sequência ordenada de nós e das arestas exatas que o roteador escolheu.
///
/// Existe porque "Siga pela Avenida L" não diz ao visitante para que lado
/// caminhar, e "Vire à esquerda na Rua 9 e siga até AD VELAS" não diz onde
/// parar. As duas lacunas foram observadas no teste físico. O que falta nos
/// dois casos é o mesmo: **referências reconhecíveis ao longo do trecho**.
///
/// Tudo aqui sai da ordem do caminho, então o sentido é uma consequência da
/// estrutura, não de uma estimativa: o primeiro cruzamento atravessado só
/// pode estar à frente de quem parte da origem do trecho.
///
/// Nada aqui vira checkpoint. Referências entram no texto; a confirmação
/// continua sendo só nos checkpoints que a Fase 3 já produzia (N instruções
/// ↔ N+1 checkpoints).
class RouteSegmentGuidance {
  /// Cruzamentos efetivamente atravessados **dentro** do trecho, na ordem
  /// do percurso — sem o nó inicial e sem o nó final.
  ///
  /// Para o trecho final, são os cruzamentos por que se passa antes de
  /// chegar ao destino.
  final List<CrossingReference> passedCrossings;

  /// Nó em que o trecho termina: o ponto de decisão seguinte, ou o destino
  /// no último trecho.
  final GraphNode endNode;

  /// [endNode] como cruzamento, quando ele é um. `null` no trecho final
  /// (que termina no destino) e em qualquer trecho que termine num nó sem
  /// as duas vias cadastradas.
  final CrossingReference? endCrossing;

  /// Nó imediatamente anterior a [endNode] no caminho.
  ///
  /// Identidade **estrutural** da chegada: é o nó de onde o visitante
  /// efetivamente veio, e é ele que precisa ser descartado ao procurar o
  /// que fica além do destino. Não serve como origem de vetor: pode ser
  /// coincidente com [endNode] — ver [approachFrom].
  final GraphNode? nodeBeforeEnd;

  /// Nó do trecho, o mais próximo do fim possível, que está **espacialmente
  /// separado** de [endNode].
  ///
  /// Existe porque [nodeBeforeEnd] nem sempre dá um vetor utilizável: a
  /// base tem 17 destinos sentados exatamente sobre um cruzamento, e nesses
  /// casos `endNode - nodeBeforeEnd` é o vetor nulo. Recuar no caminho até
  /// achar um nó distinto recupera o sentido de chegada sem reconstruir
  /// rota nenhuma — é leitura de `plan.path`, na ordem em que o roteador o
  /// entregou, e não toca na identidade das arestas.
  ///
  /// A busca **não sai do trecho**: atravessar uma mudança de via traria um
  /// vetor de outro corredor, com outra direção. `null` quando todo o
  /// trecho é degenerado — e aí nenhuma direção é afirmada.
  final GraphNode? approachFrom;

  /// Primeiro nó depois do início do trecho, no caminho do plano — dá o
  /// sentido de saída (M3.2.1). `null` quando não informado.
  final GraphNode? firstStep;

  /// Ponto **físico**, em coordenada de domínio, de onde se chega a
  /// [endNode] (M3.2.3B): o último ponto do traçado da aresta de chegada
  /// ou, sem traçado, a posição de [approachFrom]. Dá o sentido local de
  /// chegada para o lado do stand. Nunca é nó, checkpoint nem instrução.
  /// `null` quando não informado ou quando o trecho é degenerado.
  final EdgeGeometryPoint? arrivalPoint;

  const RouteSegmentGuidance({
    required this.passedCrossings,
    required this.endNode,
    required this.endCrossing,
    required this.nodeBeforeEnd,
    required this.approachFrom,
    this.arrivalPoint,
    this.firstStep,
  });

  /// Cruzamento que indica o **sentido** do percurso: o primeiro
  /// atravessado dentro do trecho.
  ///
  /// `null` quando o trecho não atravessa nenhum cruzamento — aí o próprio
  /// fim do trecho já é a única referência, e mencioná-la duas vezes só
  /// alongaria a frase.
  CrossingReference? get orientationCrossing =>
      passedCrossings.isEmpty ? null : passedCrossings.first;

  /// Último cruzamento antes de [endNode] **na ordem do caminho**.
  ///
  /// Atenção: precedência no caminho não prova separação física. Para
  /// afirmar "o destino fica depois dela" é preciso confirmar a geometria
  /// com [classifySpatialRelation] — há destinos que coincidem com o
  /// cruzamento que os antecede.
  CrossingReference? get lastCrossingBeforeEnd =>
      passedCrossings.isEmpty ? null : passedCrossings.last;

  @override
  String toString() =>
      'RouteSegmentGuidance(${passedCrossings.length} cruzamentos, '
      'fim: ${endNode.id})';
}
