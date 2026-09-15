import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/turn_direction.dart';

/// Classificação geométrica esquerda/direita/reto.
///
/// Convenção do domínio: `+x` para a direita, `+y` para **cima**. As
/// expectativas abaixo estão escritas explicitamente, nunca calculadas pela
/// mesma fórmula da implementação.
void main() {
  GraphNode at(String id, double x, double y) =>
      GraphNode(id: id, name: id, x: x, y: y, type: GraphNodeType.crossing);

  TurnDirection turnAt({
    required List<double> previous,
    required List<double> decision,
    required List<double> next,
  }) =>
      classifyTurn(
        previous: at('a', previous[0], previous[1]),
        decision: at('b', decision[0], decision[1]),
        next: at('c', next[0], next[1]),
      );

  group('Direções cardinais (+y para cima)', () {
    test('indo para o norte e virando para leste = direita', () {
      // Sobe (+y) e passa a ir para a direita (+x).
      expect(
        turnAt(previous: [0, 0], decision: [0, 10], next: [10, 10]),
        TurnDirection.right,
      );
    });

    test('indo para o norte e virando para oeste = esquerda', () {
      expect(
        turnAt(previous: [0, 0], decision: [0, 10], next: [-10, 10]),
        TurnDirection.left,
      );
    });

    test('indo para leste e virando para norte = esquerda', () {
      expect(
        turnAt(previous: [0, 0], decision: [10, 0], next: [10, 10]),
        TurnDirection.left,
      );
    });

    test('indo para leste e virando para sul = direita', () {
      expect(
        turnAt(previous: [0, 0], decision: [10, 0], next: [10, -10]),
        TurnDirection.right,
      );
    });

    test('indo para o sul e virando para leste = esquerda', () {
      expect(
        turnAt(previous: [0, 10], decision: [0, 0], next: [10, 0]),
        TurnDirection.left,
      );
    });
  });

  group('Trecho reto', () {
    test('seguir na mesma direção = reto', () {
      expect(
        turnAt(previous: [0, 0], decision: [10, 0], next: [20, 0]),
        TurnDirection.straight,
      );
    });

    test('desvio angular pequeno continua sendo reto', () {
      // ~5,7° de desvio: variação típica de digitalização da planta.
      expect(
        turnAt(previous: [0, 0], decision: [100, 0], next: [200, 10]),
        TurnDirection.straight,
      );
    });

    test('desvio de 45° já é curva', () {
      expect(
        turnAt(previous: [0, 0], decision: [100, 0], next: [200, 100]),
        TurnDirection.left,
      );
    });
  });

  group('Limiar de 15°', () {
    test('logo abaixo do limiar é reto', () {
      // tan(14°) ≈ 0,2493 -> dy = 24,93 para dx = 100.
      expect(
        turnAt(previous: [0, 0], decision: [100, 0], next: [200, 24.93]),
        TurnDirection.straight,
      );
    });

    test('logo acima do limiar é curva', () {
      // tan(16°) ≈ 0,2867 -> dy = 28,67 para dx = 100.
      expect(
        turnAt(previous: [0, 0], decision: [100, 0], next: [200, 28.67]),
        TurnDirection.left,
      );
    });
  });

  group('Trechos degenerados não inventam direção', () {
    test('vetor de chegada praticamente nulo cai em reto', () {
      expect(
        turnAt(previous: [0, 0], decision: [0, 0], next: [10, 10]),
        TurnDirection.straight,
      );
    });

    test('vetor de saída praticamente nulo cai em reto', () {
      expect(
        turnAt(previous: [0, 0], decision: [10, 0], next: [10, 0]),
        TurnDirection.straight,
      );
    });

    test('nós coincidentes não produzem curva', () {
      final direction = turnAt(
        previous: [5, 5],
        decision: [5, 5],
        next: [5, 5],
      );
      expect(direction, TurnDirection.straight);
    });
  });

  group('Independência de escala', () {
    test('o mesmo ângulo dá a mesma direção em trecho curto e longo', () {
      // O produto vetorial cru mudaria de ordem de grandeza aqui; o seno
      // normalizado não.
      final curto = turnAt(previous: [0, 0], decision: [0, 1], next: [1, 1]);
      final longo =
          turnAt(previous: [0, 0], decision: [0, 1000], next: [1000, 1000]);

      expect(curto, TurnDirection.right);
      expect(longo, TurnDirection.right);
    });
  });
}
