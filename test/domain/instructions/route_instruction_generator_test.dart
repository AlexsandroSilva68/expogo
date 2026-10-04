import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_checkpoint.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/instructions/turn_direction.dart';
import 'package:expogo/domain/routing/route_plan.dart';

/// Geração de instruções a partir de um `RoutePlanFound`.
///
/// Os planos são montados à mão para isolar o gerador do roteador: aqui o
/// que se testa é a interpretação do plano, não como ele foi calculado.
/// As coordenadas são do domínio (`+y` para cima).
void main() {
  const generator = RouteInstructionGenerator();
  const renderer = RouteInstructionRenderer();

  GraphNode node(
    String id,
    double x,
    double y, {
    GraphNodeType type = GraphNodeType.crossing,
    String? name,
  }) =>
      GraphNode(id: id, name: name ?? id, x: x, y: y, type: type);

  GraphEdge edge(GraphNode a, GraphNode b, String? via, {double weight = 10}) =>
      GraphEdge(
        nodeAId: a.id,
        nodeBId: b.id,
        weight: weight,
        type: via == null ? GraphEdgeType.gate : GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      );

  /// Monta um plano a partir de nós e das vias de cada aresta consecutiva.
  RoutePlanFound planOf(List<GraphNode> path, List<String?> vias) {
    assert(vias.length == path.length - 1);
    final edges = <GraphEdge>[
      for (var i = 0; i < vias.length; i++) edge(path[i], path[i + 1], vias[i]),
    ];
    return RoutePlanFound(
      path: path,
      edges: edges,
      totalWeight: edges.fold(0, (s, e) => s + e.weight),
      viaChanges: 0, // não usado pelo gerador; a segmentação é própria
      destinationNodeId: path.last.id,
      dminWeight: 0,
      weightLimit: 0,
    );
  }

  group('Rota trivial', () {
    test('origem igual ao destino: nenhuma instrução, só checkpoint de chegada',
        () {
      final origin = node('o', 0, 0);
      final plan = RoutePlanFound(
        path: [origin],
        edges: const [],
        totalWeight: 0,
        viaChanges: 0,
        destinationNodeId: 'o',
        dminWeight: 0,
        weightLimit: 0,
      );

      final result = generator.generate(plan);

      expect(result.instructions, isEmpty);
      expect(result.checkpoints, hasLength(1));
      expect(result.checkpoints.single.kind, RouteCheckpointKind.arrival);
      expect(result.checkpoints.single.node.id, 'o');
    });
  });

  group('Via única: uma única instrução combinando progressão e chegada', () {
    test('exatamente 1 instrução textual, com o tipo e o texto certos', () {
      // Três nós em linha reta, todos na "Avenida J".
      final plan = planOf(
        [node('a', 0, 0), node('b', 0, 100), node('c', 0, 200)],
        ['Avenida J', 'Avenida J'],
      );

      final result = generator.generate(plan);
      final texts = renderer.renderAll(result.instructions);

      expect(result.instructions, hasLength(1));
      expect(texts, hasLength(1));
      expect(result.instructions.single.kind, RouteInstructionKind.departure);
      expect(result.instructions.single.via, 'Avenida J');
      expect(result.instructions.single.endsAtDestination, isTrue);
      expect(texts.single, 'Siga pela Avenida J até o destino.');
    });

    test('não gera frase separada de chegada nem "Continue" redundante', () {
      final plan = planOf(
        [node('a', 0, 0), node('b', 0, 100), node('c', 0, 200)],
        ['Avenida J', 'Avenida J'],
      );

      final texts = renderer.renderAll(generator.generate(plan).instructions);

      expect(texts.where((t) => t.contains('chegou')), isEmpty);
      expect(texts.where((t) => t.startsWith('Continue')), isEmpty);
    });

    test('o nome do destino aparece quando é um lugar citável', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('pa', 0, 100,
              type: GraphNodeType.exhibitorAccess, name: 'GIRA IMPORT'),
        ],
        ['Avenida Q'],
      );

      final texts = renderer.renderAll(generator.generate(plan).instructions);

      expect(texts.single, 'Siga pela Avenida Q até GIRA IMPORT.');
    });
  });

  group('Curvas em mudança real de via', () {
    test('norte e depois leste gera virar à direita', () {
      final plan = planOf(
        [node('a', 0, 0), node('b', 0, 100), node('c', 100, 100)],
        ['Avenida J', 'Rua 16'],
      );

      final result = generator.generate(plan);

      expect(result.instructions, hasLength(2));
      expect(result.instructions[1].kind, RouteInstructionKind.turnRight);
      expect(result.instructions[1].direction, TurnDirection.right);
      expect(result.instructions[1].via, 'Rua 16');
      expect(result.instructions[1].decisionNode.id, 'b');
    });

    test('norte e depois oeste gera virar à esquerda', () {
      final plan = planOf(
        [node('a', 0, 0), node('b', 0, 100), node('c', -100, 100)],
        ['Avenida J', 'Rua 16'],
      );

      final result = generator.generate(plan);

      expect(result.instructions[1].kind, RouteInstructionKind.turnLeft);
      expect(result.instructions[1].direction, TurnDirection.left);
    });

    test('o texto da curva cita a via de destino da curva', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100),
          node('c', 100, 100),
          node('d', 200, 100),
        ],
        ['Avenida J', 'Rua 16', 'Rua 16'],
      );

      final texts = renderer.renderAll(generator.generate(plan).instructions);

      expect(texts, [
        'Siga pela Avenida J.',
        'Vire à direita e siga pela Rua 16 até o destino.',
      ]);
    });
  });

  group('Mudança de via NÃO é necessariamente curva', () {
    test(
      'via muda de nome com trajetória reta: gera continueAhead, não curva',
      () {
        // Rua 9 -> Avenida E seguindo reto para leste.
        final plan = planOf(
          [node('a', 0, 0), node('b', 100, 0), node('c', 200, 0)],
          ['Rua 9', 'Avenida E'],
        );

        final result = generator.generate(plan);
        final texts = renderer.renderAll(result.instructions);

        expect(result.instructions, hasLength(2));
        expect(result.instructions[1].kind, RouteInstructionKind.continueAhead);
        expect(result.instructions[1].direction, TurnDirection.straight);
        expect(texts[1], 'Continue pela Avenida E até o destino.');
        expect(texts.any((t) => t.contains('Vire')), isFalse);
      },
    );

    test(
      'variação geométrica pequena DENTRO da mesma via não gera instrução',
      () {
        // Quatro nós com pequenos desvios, todos na mesma via: a rota tem um
        // único trecho, então nenhuma curva pode aparecer.
        final plan = planOf(
          [
            node('a', 0, 0),
            node('b', 100, 3),
            node('c', 200, -2),
            node('d', 300, 4),
          ],
          ['Rua 16', 'Rua 16', 'Rua 16'],
        );

        final result = generator.generate(plan);

        expect(result.instructions, hasLength(1));
        expect(result.instructions.single.kind, RouteInstructionKind.departure);
        expect(result.instructions.single.segmentEdges, hasLength(3));
      },
    );

    test('trecho curto na mudança de via não inventa direção', () {
      // O nó de decisão está praticamente sobre o anterior: sem evidência
      // geométrica, a regra determinística é "continuar", não uma curva.
      final plan = planOf(
        [node('a', 0, 0), node('b', 0, 0), node('c', 100, 0)],
        ['Rua 1', 'Rua 2'],
      );

      final result = generator.generate(plan);

      expect(result.instructions[1].direction, TurnDirection.straight);
      expect(result.instructions[1].kind, RouteInstructionKind.continueAhead);
    });
  });

  group('via == null é conector transparente', () {
    test('mesma via antes e depois do conector: um único trecho', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100),
          node('c', 0, 110),
          node('d', 0, 200),
        ],
        ['Avenida J', null, 'Avenida J'],
      );

      final result = generator.generate(plan);
      final texts = renderer.renderAll(result.instructions);

      expect(result.instructions, hasLength(1));
      expect(result.instructions.single.via, 'Avenida J');
      expect(
        result.instructions.single.segmentEdges,
        hasLength(3),
        reason: 'o conector pertence ao trecho',
      );
      expect(texts.single, 'Siga pela Avenida J até o destino.');
    });

    test('conector antes de mudança real: a mudança ainda é detectada', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100),
          node('c', 0, 110),
          node('d', 100, 110),
        ],
        ['Avenida J', null, 'Rua 16'],
      );

      final result = generator.generate(plan);

      expect(result.instructions, hasLength(2));
      expect(result.instructions[1].via, 'Rua 16');
      expect(result.instructions[1].kind, RouteInstructionKind.turnRight);
    });

    test('primeira via nomeada depois de conector não gera curva falsa', () {
      // Sai de um portão (via null) e entra na Rua 16: é a primeira via
      // nomeada, então é partida, não curva.
      final plan = planOf(
        [node('ctrl', 0, 0), node('b', 0, 10), node('c', 100, 10)],
        [null, 'Rua 16'],
      );

      final result = generator.generate(plan);
      final texts = renderer.renderAll(result.instructions);

      expect(result.instructions, hasLength(1));
      expect(result.instructions.single.kind, RouteInstructionKind.departure);
      expect(result.instructions.single.via, 'Rua 16');
      expect(texts.single, 'Siga pela Rua 16 até o destino.');
      expect(texts.any((t) => t.contains('Vire')), isFalse);
    });

    test('rota só de conectores não inventa nome de via', () {
      final plan = planOf(
        [node('ctrl', 0, 0), node('b', 0, 10)],
        [null],
      );

      final result = generator.generate(plan);
      final texts = renderer.renderAll(result.instructions);

      expect(result.instructions.single.via, isNull);
      expect(texts.single, 'Siga em frente até o destino.');
    });
  });

  group('Regra da última perna: N mudanças -> N+1 instruções', () {
    test('2 mudanças reais de via produzem 3 instruções, não 4', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100), // fim da Avenida J
          node('c', 100, 100), // fim da Rua 16
          node('d', 100, 200), // destino na Avenida K
        ],
        ['Avenida J', 'Rua 16', 'Avenida K'],
      );

      final result = generator.generate(plan);
      final texts = renderer.renderAll(result.instructions);

      expect(result.instructions, hasLength(3));
      expect(texts, hasLength(3));
      expect(texts, [
        'Siga pela Avenida J.',
        'Vire à direita e siga pela Rua 16.',
        'Vire à esquerda e siga pela Avenida K até o destino.',
      ]);
      expect(
        texts.where((t) => t.contains('chegou')),
        isEmpty,
        reason: 'nenhuma frase existe só para anunciar chegada',
      );
    });

    test('só a última instrução marca endsAtDestination', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100),
          node('c', 100, 100),
          node('d', 100, 200),
        ],
        ['Avenida J', 'Rua 16', 'Avenida K'],
      );

      final result = generator.generate(plan);

      expect(
        result.instructions.map((i) => i.endsAtDestination),
        [false, false, true],
      );
      expect(result.instructions.last.destinationNode?.id, 'd');
      expect(
        result.instructions.take(2).map((i) => i.destinationNode),
        everyElement(isNull),
      );
    });
  });

  group('Multigrafo: a instrução usa a aresta escolhida no plano', () {
    test(
      'com duas arestas paralelas de vias diferentes, a instrução nomeia a '
      'via da aresta do plano',
      () {
        final a = node('a', 0, 0);
        final b = node('b', 100, 0);
        final c = node('c', 200, 0);

        final escolhida = edge(a, b, 'Rua A', weight: 50);
        // Existe outra aresta entre os MESMOS nós, com via diferente. Se
        // alguém reconstruir a rota procurando "uma aresta entre a e b",
        // pode pegar esta e nomear a via errada.
        final paralelaNaoEscolhida = edge(a, b, 'Rua B', weight: 10);

        final plan = RoutePlanFound(
          path: [a, b, c],
          edges: [escolhida, edge(b, c, 'Rua A')],
          totalWeight: 60,
          viaChanges: 0,
          destinationNodeId: 'c',
          dminWeight: 0,
          weightLimit: 0,
        );

        final result = generator.generate(plan);
        final texts = renderer.renderAll(result.instructions);

        expect(result.instructions.single.via, 'Rua A');
        expect(texts.single, contains('Rua A'));
        expect(texts.single, isNot(contains('Rua B')));
        expect(
          result.instructions.single.segmentEdges.first,
          same(escolhida),
          reason: 'é o objeto de aresta do plano, não um equivalente',
        );
        expect(
          result.instructions.single.segmentEdges,
          isNot(contains(paralelaNaoEscolhida)),
        );
      },
    );

    test('a paralela mais barata não contamina a instrução', () {
      // Mesmo cenário, mas a aresta escolhida é a mais CARA. Uma
      // reconstrução por par de nós que preferisse a mais barata produziria
      // "Rua B" — este teste falha nesse caso.
      final a = node('a', 0, 0);
      final b = node('b', 100, 0);

      final plan = RoutePlanFound(
        path: [a, b],
        edges: [edge(a, b, 'Rua A', weight: 500)],
        totalWeight: 500,
        viaChanges: 0,
        destinationNodeId: 'b',
        dminWeight: 0,
        weightLimit: 0,
      );

      expect(generator.generate(plan).instructions.single.via, 'Rua A');
    });
  });

  group('Checkpoints', () {
    test('ordem, tipos e vinculação com as instruções', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100),
          node('c', 100, 100),
          node('d', 100, 200),
        ],
        ['Avenida J', 'Rua 16', 'Avenida K'],
      );

      final result = generator.generate(plan);

      // 3 trechos + chegada.
      expect(result.checkpoints, hasLength(4));
      expect(
        result.checkpoints.map((c) => c.kind),
        [
          RouteCheckpointKind.origin,
          RouteCheckpointKind.viaChange,
          RouteCheckpointKind.viaChange,
          RouteCheckpointKind.arrival,
        ],
      );
      expect(result.checkpoints.map((c) => c.node.id), ['a', 'b', 'c', 'd']);
      expect(result.checkpoints.map((c) => c.index), [0, 1, 2, 3]);
      expect(
        result.checkpoints.map((c) => c.instructionIndex),
        [0, 1, 2, null],
      );
      expect(result.checkpoints.last.nextVia, isNull);
    });

    test('cada checkpoint de trecho aponta para a via que se segue', () {
      final plan = planOf(
        [node('a', 0, 0), node('b', 0, 100), node('c', 100, 100)],
        ['Avenida J', 'Rua 16'],
      );

      final result = generator.generate(plan);

      expect(
        result.checkpoints.map((c) => c.nextVia),
        ['Avenida J', 'Rua 16', null],
      );
    });
  });

  group('Nenhum texto com distância física', () {
    test('as frases nunca mencionam metros', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100),
          node('c', 100, 100),
          node('d', 100, 200),
        ],
        ['Avenida J', 'Rua 16', 'Avenida K'],
      );

      final texts = renderer.renderAll(generator.generate(plan).instructions);

      // Atenção: dígito por si só é legítimo — "Rua 16" é nome de via. O
      // que não pode aparecer é unidade ou quantidade de distância.
      for (final text in texts) {
        final lower = text.toLowerCase();
        expect(lower, isNot(contains('metro')));
        expect(lower, isNot(contains('quilômetro')));
        expect(
          text,
          isNot(matches(RegExp(r'\d+\s*(m|km|metros?)\b'))),
          reason: 'quantidade com unidade de distância em: $text',
        );
        expect(lower, isNot(contains('faltam')));
        expect(lower, isNot(contains('em frente por')));
      }
    });
  });

  group('Ordem das instruções', () {
    test('os índices são sequenciais e o caminho é respeitado', () {
      final plan = planOf(
        [
          node('a', 0, 0),
          node('b', 0, 100),
          node('c', 100, 100),
          node('d', 100, 200),
        ],
        ['Avenida J', 'Rua 16', 'Avenida K'],
      );

      final result = generator.generate(plan);

      expect(result.instructions.map((i) => i.index), [0, 1, 2]);
      expect(
        result.instructions.map((i) => i.decisionNode.id),
        ['a', 'b', 'c'],
      );
      // As arestas dos trechos, concatenadas, reproduzem o plano inteiro.
      final concatenadas = [
        for (final instruction in result.instructions) ...instruction.segmentEdges,
      ];
      expect(concatenadas, hasLength(plan.edges.length));
      for (var i = 0; i < concatenadas.length; i++) {
        expect(concatenadas[i], same(plan.edges[i]));
      }
    });
  });
}
