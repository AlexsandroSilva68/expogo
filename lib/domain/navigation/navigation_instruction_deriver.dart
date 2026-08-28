import 'dart:math' as math;

import '../graph/graph_node.dart';
import 'navigation_constants.dart';
import 'navigation_instruction.dart';
import 'navigation_instruction_type.dart';

/// Deriva a lista ordenada de instruções de navegação a partir do caminho
/// de nós já calculado pelo A* (Módulo 1). Função pura de domínio, sem
/// dependência de widgets.
///
/// Convenção de coordenadas: os Módulos 1/2 definem `GraphNode.x`/`y` como
/// "um plano local em metros", sem fixar o sentido dos eixos. Não havendo
/// convenção explícita anterior, este módulo adota plano cartesiano local
/// com `+x` para a direita e `+y` para cima (conforme
/// docs/prompts/03_camera_hud.md, item 2) e mede o rumo de cada trecho com
/// `atan2(dy, dx)`: um aumento do ângulo (sentido anti-horário) corresponde
/// a uma curva à esquerda; uma diminuição corresponde a uma curva à
/// direita.
class NavigationInstructionDeriver {
  const NavigationInstructionDeriver({
    this.turnAngleThresholdDegrees =
        NavigationConstants.turnAngleThresholdDegrees,
  });

  /// Ângulo mínimo (graus) para classificar uma mudança de direção como
  /// curva em vez de trecho reto (ver [NavigationConstants]).
  final double turnAngleThresholdDegrees;

  /// Deriva as instruções a partir de [path] (saída de
  /// `AStarRouter.findRoute`, já ordenada da origem ao destino).
  ///
  /// Nunca acessa índice inexistente: caminhos vazios retornam lista vazia,
  /// caminhos de 1 ou 2 nós não geram instrução de curva no meio.
  List<NavigationInstruction> derive(List<GraphNode> path) {
    if (path.isEmpty) {
      return const [];
    }

    if (path.length == 1) {
      return [
        NavigationInstruction(
          type: NavigationInstructionType.start,
          node: path.first,
        ),
        NavigationInstruction(
          type: NavigationInstructionType.arrived,
          node: path.first,
        ),
      ];
    }

    final instructions = <NavigationInstruction>[
      NavigationInstruction(
        type: NavigationInstructionType.start,
        node: path.first,
      ),
    ];

    for (var i = 1; i < path.length - 1; i++) {
      final previous = path[i - 1];
      final current = path[i];
      final next = path[i + 1];

      final incomingBearing = _bearingDegrees(previous, current);
      final outgoingBearing = _bearingDegrees(current, next);
      final turnAngle = _normalizeAngle(outgoingBearing - incomingBearing);

      final NavigationInstructionType type;
      if (turnAngle.abs() < turnAngleThresholdDegrees) {
        type = NavigationInstructionType.straight;
      } else if (turnAngle > 0) {
        type = NavigationInstructionType.turnLeft;
      } else {
        type = NavigationInstructionType.turnRight;
      }

      instructions.add(NavigationInstruction(type: type, node: current));
    }

    instructions.add(
      NavigationInstruction(
        type: NavigationInstructionType.arrived,
        node: path.last,
      ),
    );

    return instructions;
  }

  double _bearingDegrees(GraphNode from, GraphNode to) {
    final dx = to.x - from.x;
    final dy = to.y - from.y;
    return math.atan2(dy, dx) * 180 / math.pi;
  }

  /// Normaliza um ângulo em graus para o intervalo (-180, 180].
  double _normalizeAngle(double angleDegrees) {
    var normalized = angleDegrees % 360;
    if (normalized <= -180) normalized += 360;
    if (normalized > 180) normalized -= 360;
    return normalized;
  }
}
