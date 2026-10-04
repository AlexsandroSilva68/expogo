/// Quanto a ordem do caminho **não** prova sobre a geometria.
///
/// Precedência topológica e separação física são coisas diferentes. Um nó
/// pode vir antes de outro no caminho e ocupar exatamente a mesma
/// coordenada — a base da ABCasa tem **17 pares assim**, todos POI ou
/// banheiro sentados em cima de um cruzamento (por exemplo `I|POI003`,
/// o Água e Café, em `(1636, 930)`, a mesma coordenada de
/// `X|Rua 11|Avenida K`).
///
/// Dizer "o Água e Café fica depois da Avenida K" nesse caso é falso: o
/// visitante não ultrapassa cruzamento nenhum, ele chega **no** cruzamento.
/// Este arquivo existe para que a redação só afirme relação espacial
/// quando a geometria sustentar, e cale quando não sustentar.
///
/// Todas as coordenadas aqui são **de domínio** (+y para cima,
/// `CLAUDE.md` §7.4). A conversão já aconteceu na importação; nada aqui
/// aplica inversão nova.
library;

import 'dart:math' as math;

import '../graph/graph_node.dart';
import 'turn_direction.dart';

/// Separação mínima, em unidades de planta, para considerar dois nós
/// espacialmente distintos.
///
/// Escolhido a partir da própria base, não por gosto: as 1.831 adjacências
/// entre um destino (aproximação/POI/banheiro) e um cruzamento da mesma via
/// se dividem em duas populações sem zona cinzenta — **27 arestas com
/// separação exatamente 0** (17 pares de nós distintos) e, entre as demais,
/// **nenhuma abaixo de 17,5**. Qualquer limiar dentro desse vão separa as
/// duas; 1,0 fica duas ordens de grandeza abaixo da menor separação real e
/// muito acima do ruído de ponto flutuante da transformação de eixo.
///
/// Não é distância física e não vira metro: serve só para decidir se há ou
/// não deslocamento a afirmar (`CLAUDE.md` §7.1).
const double kCoincidentPositionTolerance = 1.0;

/// Relação espacial entre o destino e uma referência do percurso.
enum SpatialRelation {
  /// A referência ficou para trás: o destino está adiante dela no sentido
  /// de chegada, com separação mensurável.
  behindDestination,

  /// A referência está adiante do destino no sentido de chegada — serve
  /// como limite ("o destino fica antes dela"), nunca como alvo.
  aheadOfDestination,

  /// Referência e destino ocupam a mesma posição: o destino **é** ali.
  coincident,

  /// A geometria não sustenta nenhuma das afirmações acima — direção
  /// indeterminada, desvio angular relevante, ou vetor curto demais para
  /// ter direção confiável.
  undetermined,
}

/// Classifica [reference] em relação a [destination], para quem chega
/// vindo de [approachFrom].
///
/// ## Critério conservador
///
/// Uma referência só é classificada como atrás ou à frente quando **todas**
/// estas condições valem:
///
/// 1. o vetor de aproximação (`destination - approachFrom`) tem
///    comprimento utilizável — senão não existe "sentido de chegada";
/// 2. referência e destino estão separados por mais de
///    [kCoincidentPositionTolerance];
/// 3. o vetor entre referência e destino tem comprimento utilizável;
/// 4. esse vetor é **aproximadamente colinear** com o de aproximação — o
///    desvio angular fica dentro da mesma tolerância de 15° que a Fase 3 já
///    usa para separar "seguir reto" de "virar"
///    (`TurnGeometryConstants.turnSineThreshold`).
///
/// A condição 4 é o que impede tratar qualquer produto escalar positivo
/// como prova de corredor contínuo: um vizinho lateral, num cruzamento em
/// T, tem projeção positiva e mesmo assim não está "adiante" no corredor
/// por onde o visitante caminha. Fora do cone de 15°, a resposta é
/// [SpatialRelation.undetermined] e a frase omite a relação.
///
/// [approachFrom] igual a [destination] (ou coincidente com ele) devolve
/// [SpatialRelation.undetermined] para qualquer referência: sem vetor de
/// aproximação não se inventa direção.
SpatialRelation classifySpatialRelation({
  required GraphNode destination,
  required GraphNode reference,
  required GraphNode? approachFrom,
}) {
  final referenceOffsetX = reference.x - destination.x;
  final referenceOffsetY = reference.y - destination.y;
  final referenceDistance = math.sqrt(
    referenceOffsetX * referenceOffsetX + referenceOffsetY * referenceOffsetY,
  );

  // Coincidência é uma resposta útil por si só, e independe do sentido de
  // chegada: o destino está **no** ponto da referência.
  if (referenceDistance <= kCoincidentPositionTolerance) {
    return SpatialRelation.coincident;
  }

  if (approachFrom == null) return SpatialRelation.undetermined;

  final approachX = destination.x - approachFrom.x;
  final approachY = destination.y - approachFrom.y;
  final approachLength = math.sqrt(
    approachX * approachX + approachY * approachY,
  );

  // Sem sentido de chegada confiável, nada de "antes"/"depois".
  if (approachLength < TurnGeometryConstants.minVectorLength) {
    return SpatialRelation.undetermined;
  }
  if (referenceDistance < TurnGeometryConstants.minVectorLength) {
    return SpatialRelation.undetermined;
  }

  // Colinearidade: o seno do ângulo entre os dois vetores precisa ficar
  // abaixo da tolerância de 15°. Normalizado, para não depender do
  // comprimento dos trechos.
  final cross = approachX * referenceOffsetY - approachY * referenceOffsetX;
  final sine = (cross / (approachLength * referenceDistance)).abs();
  if (sine >= TurnGeometryConstants.turnSineThreshold) {
    return SpatialRelation.undetermined;
  }

  // Mesmo dentro do cone, o sinal decide de que lado do destino a
  // referência está.
  final dot = approachX * referenceOffsetX + approachY * referenceOffsetY;
  if (dot > 0) return SpatialRelation.aheadOfDestination;
  if (dot < 0) return SpatialRelation.behindDestination;
  return SpatialRelation.undetermined;
}

/// Classifica [reference] para quem **sai** de [start] caminhando em
/// direção a [next] — o sentido de saída de um trecho (M3.2.1).
///
/// Não é uma segunda regra geométrica: é [classifySpatialRelation] com o
/// sentido de saída no lugar do de chegada. Um ponto espelhado de [next]
/// em torno de [start] faz o papel de "de onde se veio", então valem os
/// mesmos critérios — separação mínima, colinearidade dentro de 15° e sinal
/// do produto escalar. [SpatialRelation.aheadOfDestination] aqui quer dizer
/// "à frente de [start] no sentido da caminhada".
///
/// [next] no mesmo lugar que [start] não dá sentido nenhum e devolve
/// [SpatialRelation.undetermined] (ou [SpatialRelation.coincident], se a
/// própria referência estiver em [start]).
SpatialRelation classifyAlongHeading({
  required GraphNode start,
  required GraphNode next,
  required GraphNode reference,
}) {
  final cameFrom = GraphNode(
    id: '${start.id}#sentido-de-saida',
    name: '',
    x: 2 * start.x - next.x,
    y: 2 * start.y - next.y,
    type: start.type,
  );
  return classifySpatialRelation(
    destination: start,
    reference: reference,
    approachFrom: cameFrom,
  );
}
