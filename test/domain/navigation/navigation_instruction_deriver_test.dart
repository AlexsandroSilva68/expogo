import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/navigation/navigation_instruction_deriver.dart';
import 'package:expogo/domain/navigation/navigation_instruction_type.dart';

GraphNode _node(String id, double x, double y) => GraphNode(
      id: id,
      name: id,
      x: x,
      y: y,
      type: GraphNodeType.crossing,
    );

void main() {
  const deriver = NavigationInstructionDeriver();

  test('trecho reto gera instrução straight no nó intermediário', () {
    final path = [
      _node('a', 0, 0),
      _node('b', 10, 0),
      _node('c', 20, 0),
    ];

    final instructions = deriver.derive(path);

    expect(instructions.map((i) => i.type), [
      NavigationInstructionType.start,
      NavigationInstructionType.straight,
      NavigationInstructionType.arrived,
    ]);
    expect(instructions.map((i) => i.node.id), ['a', 'b', 'c']);
  });

  test('curva à esquerda gera instrução turnLeft no nó do cruzamento', () {
    // a -> b segue em +x (rumo 0°); b -> c segue em +y (rumo 90°):
    // aumento de ângulo = curva à esquerda, na convenção +x direita/+y cima.
    final path = [
      _node('a', 0, 0),
      _node('b', 10, 0),
      _node('c', 10, 10),
    ];

    final instructions = deriver.derive(path);

    expect(instructions.map((i) => i.type), [
      NavigationInstructionType.start,
      NavigationInstructionType.turnLeft,
      NavigationInstructionType.arrived,
    ]);
  });

  test('curva à direita gera instrução turnRight no nó do cruzamento', () {
    // a -> b segue em +x (rumo 0°); b -> c segue em -y (rumo -90°):
    // diminuição de ângulo = curva à direita.
    final path = [
      _node('a', 0, 0),
      _node('b', 10, 0),
      _node('c', 10, -10),
    ];

    final instructions = deriver.derive(path);

    expect(instructions.map((i) => i.type), [
      NavigationInstructionType.start,
      NavigationInstructionType.turnRight,
      NavigationInstructionType.arrived,
    ]);
  });

  test('rota mínima de dois nós gera [start, arrived], sem curva no meio', () {
    final path = [
      _node('origem', 0, 0),
      _node('destino', 10, 0),
    ];

    final instructions = deriver.derive(path);

    expect(instructions.map((i) => i.type), [
      NavigationInstructionType.start,
      NavigationInstructionType.arrived,
    ]);
    expect(instructions.map((i) => i.node.id), ['origem', 'destino']);
  });

  test('rota de um único nó (origem igual ao destino) não lança erro', () {
    final path = [_node('unico', 5, 5)];

    final instructions = deriver.derive(path);

    expect(instructions.map((i) => i.type), [
      NavigationInstructionType.start,
      NavigationInstructionType.arrived,
    ]);
  });

  test('caminho vazio retorna lista vazia sem lançar erro', () {
    expect(deriver.derive(const []), isEmpty);
  });
}
