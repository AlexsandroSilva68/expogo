import 'dart:math' as math;

import '../graph/graph_edge.dart';
import '../graph/graph_node.dart';
import 'turn_direction.dart';

/// De que lado de quem chega o stand fica.
enum StandSide { left, right }

/// Lado do stand para quem chega a [destination] vindo de [approachFrom],
/// ou `null` quando não há como afirmar.
///
/// ## De onde vem
///
/// [facade] é o `lado` cadastrado do ponto de aproximação: a **fachada** do
/// stand voltada para a via. "Norte (voltado para a Rua 7)" é a face norte
/// dando para a Rua 7 — o stand fica **ao sul** da via. Não é "direita" nem
/// "esquerda" de ninguém; isso depende do sentido de chegada. A leitura foi
/// conferida contra o quarteirão da planilha validada (788 de 789 pontos).
///
/// Em coordenada de **domínio** (+y para cima, `CLAUDE.md` §7.4), o stand
/// fica em:
///
/// ```
/// fachada Norte → (0, -1)    fachada Sul   → (0, +1)
/// fachada Leste → (-1, 0)    fachada Oeste → (+1, 0)
/// ```
///
/// e o produto vetorial entre o sentido de chegada e esse vetor decide:
/// no domínio, `cross > 0` é **esquerda**.
///
/// ## Quando devolve `null`
///
/// - ponto em [unverifiedNodeIds], ou que não é ponto de aproximação;
/// - `lado` ausente, vazio ou com cardinal desconhecido;
/// - fachada incompatível com a via do ponto (em Rua só Norte/Sul; em
///   Avenida só Leste/Oeste), ou via indeterminada;
/// - sem sentido de chegada (sem [arrivalPoint] nem [approachFrom], ou
///   coincidente);
/// - chegada que não corre ao longo da via: o stand ficaria à frente ou
///   atrás, não ao lado. Mesma tolerância de 15° que separa "seguir reto"
///   de "virar" (`TurnGeometryConstants.turnSineThreshold`).
///
/// [unverifiedNodeIds] são os pontos cujo lado **não** pode ser afirmado sem
/// validação humana. É dado do pacote (`regrasLocais.pontosLadoNaoConfirmado`
/// do manifesto, ADR-F53-001), não do código; na revisão 1 da edição da
/// ABCasa:
///
/// - `P|PA0668`: único dos 789 pontos verificáveis cujo `lado` não
///   concordou com o quarteirão da planilha validada;
/// - `P|PA0029`, `P|PA0309`, `P|PA0391`, `P|PA0790`: os quatro casos M2
///   retidos para análise excepcional.
StandSide? standSideOnArrival({
  required GraphNode destination,
  required GraphNode? approachFrom,
  required String? facade,
  EdgeGeometryPoint? arrivalPoint,
  Set<String> unverifiedNodeIds = const {},
}) {
  if (unverifiedNodeIds.contains(destination.id)) return null;
  if (destination.type != GraphNodeType.exhibitorAccess) return null;
  // O sentido de chegada sai do último segmento físico quando ele é
  // conhecido ([arrivalPoint], M3.2.3B); senão, do nó [approachFrom].
  final (double, double)? from = arrivalPoint != null
      ? (arrivalPoint.x, arrivalPoint.y)
      : approachFrom != null
          ? (approachFrom.x, approachFrom.y)
          : null;
  if (from == null) return null;

  final onRua = (destination.rua ?? '').trim().isNotEmpty;
  final onAvenida = (destination.avenida ?? '').trim().isNotEmpty;
  if (onRua == onAvenida) return null;

  final cardinal = facade?.trim().split(RegExp(r'\s+')).first;
  final (double sx, double sy)? stand = switch ((cardinal, onRua)) {
    ('Norte', true) => (0, -1),
    ('Sul', true) => (0, 1),
    ('Leste', false) => (-1, 0),
    ('Oeste', false) => (1, 0),
    _ => null,
  };
  if (stand == null) return null;

  final hx = destination.x - from.$1;
  final hy = destination.y - from.$2;
  final length = math.sqrt(hx * hx + hy * hy);
  if (length < TurnGeometryConstants.minVectorLength) return null;

  final (sx, sy) = stand;
  // O stand precisa estar ao lado: o sentido de chegada, perpendicular à
  // direção do stand, dentro de 15°.
  final along = (hx * sx + hy * sy).abs() / length;
  if (along >= TurnGeometryConstants.turnSineThreshold) return null;

  final cross = hx * sy - hy * sx;
  return cross > 0 ? StandSide.left : StandSide.right;
}
