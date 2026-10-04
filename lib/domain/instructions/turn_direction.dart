import 'dart:math' as math;

import '../graph/graph_node.dart';

/// Direção de uma ação em um ponto de decisão.
enum TurnDirection {
  left,
  right,

  /// Segue aproximadamente reto — inclui o caso em que a via muda de nome
  /// sem que haja curva geométrica.
  straight,
}

/// Parâmetros da classificação geométrica.
class TurnGeometryConstants {
  const TurnGeometryConstants._();

  /// Limiar do **seno** do ângulo entre o vetor de chegada e o de saída
  /// para classificar como curva em vez de trecho reto.
  ///
  /// O seno é usado em vez do produto vetorial cru porque o produto cru
  /// cresce com o comprimento dos vetores: um mesmo ângulo daria valores
  /// completamente diferentes em um trecho curto e em um longo. Normalizar
  /// torna o limiar independente de escala.
  ///
  /// Valor: `sin(15°) ≈ 0,2588`. A malha da ABCasa é um grid alinhado aos
  /// eixos — ruas correm em `y` constante e avenidas em `x` constante — então
  /// curvas reais são de ~90° (seno 1,0) e trechos retos têm seno 0,0. Um
  /// limiar de 15° separa os dois com folga enorme e ainda absorve o ruído
  /// de digitalização da planta.
  static final double turnSineThreshold = math.sin(15 * math.pi / 180);

  /// Comprimento mínimo de um vetor para que ele tenha direção confiável.
  ///
  /// Abaixo disso o trecho é degenerado: dois nós praticamente no mesmo
  /// ponto, onde o ângulo é dominado por erro de arredondamento das
  /// coordenadas da planta.
  static const double minVectorLength = 1e-6;
}

/// Classifica a ação geométrica em um ponto de decisão.
///
/// ## Convenção espacial
///
/// Usa **exclusivamente coordenadas do domínio**: `+x` para a direita e
/// `+y` para **cima** (`CLAUDE.md` §7.4). A inversão do eixo Y da planta já
/// aconteceu na fronteira de importação (`yDominio = maxImageY - yImagem`) —
/// aqui **não** se aplica nenhuma inversão nova, e coordenadas cruas de
/// imagem/CSV nunca entram.
///
/// ## Fórmula
///
/// Com `A` = ponto anterior, `B` = ponto de decisão e `C` = ponto seguinte:
///
/// ```
/// incoming = B - A
/// outgoing = C - B
/// cross    = incoming.x * outgoing.y - incoming.y * outgoing.x
/// ```
///
/// Com `+y` para cima, `cross > 0` é giro anti-horário, ou seja
/// **esquerda**; `cross < 0` é **direita**; `cross ≈ 0` é seguir reto.
///
/// > Se alguém reintroduzir a convenção de imagem (`+y` para baixo), o
/// > sinal inverte e todas as instruções trocam esquerda por direita de
/// > forma sistemática — erro consistente, e por isso difícil de notar.
/// > Há teste ancorado em um cruzamento real da planta justamente para
/// > barrar essa regressão.
///
/// ## Trechos degenerados
///
/// Quando um dos vetores é curto demais para ter direção confiável
/// ([TurnGeometryConstants.minVectorLength]), a função devolve
/// [TurnDirection.straight] em vez de inventar um lado. É a escolha
/// conservadora: uma instrução de "siga/continue" errada desorienta menos
/// que uma curva inexistente.
///
/// Uma inversão de sentido (~180°) também cai em `straight`, porque o seno
/// é ~0 nos dois extremos. Isso não ocorre nas rotas do ExpoGo: o roteador
/// minimiza peso e uma volta sobre o próprio caminho nunca é ótima.
TurnDirection classifyTurn({
  required GraphNode previous,
  required GraphNode decision,
  required GraphNode next,
}) =>
    _classifyVectors(
      decision.x - previous.x,
      decision.y - previous.y,
      next.x - decision.x,
      next.y - decision.y,
    );

/// [classifyTurn] a partir dos dois vetores já calculados: o de chegada
/// ao ponto de decisão e o de saída dele (coordenada de domínio). É o que o
/// percurso físico (`RoutePhysicalPath`) usa no ponto onde a curva
/// realmente acontece.
TurnDirection classifyTurnVectors(
  double incomingX,
  double incomingY,
  double outgoingX,
  double outgoingY,
) =>
    _classifyVectors(incomingX, incomingY, outgoingX, outgoingY);

TurnDirection _classifyVectors(
  double incomingX,
  double incomingY,
  double outgoingX,
  double outgoingY,
) {
  final incomingLength = math.sqrt(incomingX * incomingX + incomingY * incomingY);
  final outgoingLength = math.sqrt(outgoingX * outgoingX + outgoingY * outgoingY);

  if (incomingLength < TurnGeometryConstants.minVectorLength ||
      outgoingLength < TurnGeometryConstants.minVectorLength) {
    return TurnDirection.straight;
  }

  final cross = incomingX * outgoingY - incomingY * outgoingX;
  final sine = cross / (incomingLength * outgoingLength);

  if (sine.abs() < TurnGeometryConstants.turnSineThreshold) {
    return TurnDirection.straight;
  }
  return sine > 0 ? TurnDirection.left : TurnDirection.right;
}
