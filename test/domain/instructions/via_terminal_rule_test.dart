import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/instructions/via_terminal_rule.dart';
import 'package:expogo/domain/routing/route_plan.dart';

/// Regra de "até o fim": cadastro TERMINAL **mais** confirmação topológica.
///
/// Os cenários negativos são o ponto central: classificação cadastral
/// isolada não pode produzir uma afirmação espacial falsa.
void main() {
  const generator = RouteInstructionGenerator();
  const renderer = RouteInstructionRenderer();

  GraphNode node(
    String id,
    double x,
    double y, {
    GraphNodeType type = GraphNodeType.crossing,
    WcLayout? wcLayout,
    String? name,
  }) =>
      GraphNode(
        id: id,
        name: name ?? id,
        x: x,
        y: y,
        type: type,
        wcLayout: wcLayout,
      );

  GraphEdge edge(String a, String b, String? via, {double weight = 100}) =>
      GraphEdge(
        nodeAId: a,
        nodeBId: b,
        weight: weight,
        type: via == null ? GraphEdgeType.gate : GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      );

  /// Avenida K vertical, com dois cruzamentos, terminando num WC ao norte.
  ///
  ///   x1 (y=0) --Avenida K-- x2 (y=100) --Avenida K-- WC (y=200)
  ({NavigableGraph graph, RoutePlanFound plan}) terminalScenario({
    WcLayout? wcLayout = WcLayout.terminal,
    GraphNodeType wcType = GraphNodeType.poiWc,
    bool extraEdgeOnWc = false,
    bool wcOnTopOfNeighbor = false,
    bool crossingBeyondWc = false,
  }) {
    final x1 = node('x1', 0, 0);
    final x2 = node('x2', 0, 100);
    final wc = node(
      'wc',
      0,
      wcOnTopOfNeighbor ? 100 : 200,
      type: wcType,
      wcLayout: wcLayout,
      name: 'WC Rua 16 / Avenida K — módulo oeste, sobre TOPMAX',
    );

    final nodes = <GraphNode>[x1, x2, wc];
    final edges = <GraphEdge>[
      edge('x1', 'x2', 'Avenida K'),
      edge('x2', 'wc', 'Avenida K'),
    ];

    if (extraEdgeOnWc) {
      // Segundo acesso ao mesmo WC, por outra via: deixa de ser folha.
      final outro = node('x3', 100, 200);
      nodes.add(outro);
      edges.add(edge('wc', 'x3', 'Rua 4'));
    }

    if (crossingBeyondWc) {
      // Cruzamento navegável da MESMA via além do WC: o vizinho deixa de
      // ser o último ponto navegável.
      final alem = node('x9', 0, 300);
      nodes.add(alem);
      edges.add(edge('wc', 'x9', 'Avenida K'));
    }

    final graph = NavigableGraph(nodes: nodes, edges: edges);
    final plan = RoutePlanFound(
      path: [x1, x2, wc],
      edges: [edges[0], edges[1]],
      totalWeight: 200,
      viaChanges: 0,
      destinationNodeId: 'wc',
      dminWeight: 0,
      weightLimit: 0,
    );
    return (graph: graph, plan: plan);
  }

  group('A: WC TERMINAL válido na mesma via', () {
    test('a regra confirma e o texto fala do fim da via', () {
      final scenario = terminalScenario();
      final instructions = generator.generate(scenario.plan).instructions;

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida K',
        ),
        isTrue,
      );

      final texts = renderer.renderAll(instructions, graph: scenario.graph);
      expect(texts, hasLength(1));
      expect(texts.single, 'Siga pela Avenida K até o fim.');
      expect(texts.single, isNot(contains('TOPMAX')));
      expect(texts.single, isNot(contains('módulo')));
    });
  });

  group('B: WC TERMINAL válido depois de uma curva', () {
    test('a curva é preservada e a chegada vira o fim da via', () {
      // Rua 5 para leste, vira à esquerda na Avenida K (para o norte), e a
      // Avenida K termina no WC.
      final a = node('a', 0, 0);
      final b = node('b', 100, 0);
      final c = node('c', 100, 100);
      final wc = node('wc', 100, 200,
          type: GraphNodeType.poiWc,
          wcLayout: WcLayout.terminal,
          name: 'WC técnico longo');

      final e1 = edge('a', 'b', 'Rua 5');
      final e2 = edge('b', 'c', 'Avenida K');
      final e3 = edge('c', 'wc', 'Avenida K');

      final graph = NavigableGraph(
        nodes: [a, b, c, wc],
        edges: [e1, e2, e3],
      );
      final plan = RoutePlanFound(
        path: [a, b, c, wc],
        edges: [e1, e2, e3],
        totalWeight: 300,
        viaChanges: 1,
        destinationNodeId: 'wc',
        dminWeight: 0,
        weightLimit: 0,
      );

      final instructions = generator.generate(plan).instructions;
      final texts = renderer.renderAll(instructions, graph: graph);

      expect(instructions, hasLength(2));
      expect(instructions[1].kind, RouteInstructionKind.turnLeft);
      expect(texts, [
        'Siga pela Rua 5.',
        'Vire à esquerda e siga pela Avenida K até o fim.',
      ]);
    });
  });

  group('C: TERMINAL estruturalmente inválido não afirma o fim', () {
    test('grau > 1: cadastro TERMINAL não basta', () {
      final scenario = terminalScenario(extraEdgeOnWc: true);

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida K',
        ),
        isFalse,
        reason: 'o nó não é folha, então "o fim" não identifica lugar algum',
      );

      final texts = renderer.renderAll(
        generator.generate(scenario.plan).instructions,
        graph: scenario.graph,
      );
      expect(texts.single, isNot(contains('até o fim')));
    });

    test('destino em cima do vizinho: sem direção, sem afirmação', () {
      final scenario = terminalScenario(wcOnTopOfNeighbor: true);

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida K',
        ),
        isFalse,
      );
    });

    test('existe ponto navegável da via além do vizinho', () {
      final scenario = terminalScenario(crossingBeyondWc: true);

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida K',
        ),
        isFalse,
        reason: 'o vizinho não é o último ponto navegável da via',
      );
    });

    test('via de chegada diferente da via do acesso terminal', () {
      final scenario = terminalScenario();

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida Z',
        ),
        isFalse,
      );
    });

    test('sem grafo, a regra nunca é aplicada (fallback determinístico)', () {
      final scenario = terminalScenario();
      final texts =
          renderer.renderAll(generator.generate(scenario.plan).instructions);

      expect(texts.single, isNot(contains('até o fim')));
      expect(texts.single, contains('WC Rua 16'));
    });
  });

  group('D: WC INTERIOR não recebe "até o fim"', () {
    test('mesmo sendo folha e fim geométrico da via', () {
      final scenario = terminalScenario(wcLayout: WcLayout.interior);

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida K',
        ),
        isFalse,
      );

      final texts = renderer.renderAll(
        generator.generate(scenario.plan).instructions,
        graph: scenario.graph,
      );
      expect(texts.single, isNot(contains('até o fim')));
    });

    test('WC sem modelo_wc cadastrado também não recebe', () {
      final scenario = terminalScenario(wcLayout: null);

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida K',
        ),
        isFalse,
      );
    });
  });

  group('E/F/G: outros destinos folha não recebem "até o fim"', () {
    for (final entry in {
      'expositor (ponto de aproximação)': GraphNodeType.exhibitorAccess,
      'POI comum': GraphNodeType.pointOfInterest,
      'cruzamento folha': GraphNodeType.crossing,
      'porta': GraphNodeType.door,
    }.entries) {
      test('${entry.key}: degree == 1 sozinho não significa terminal', () {
        final scenario = terminalScenario(
          wcType: entry.value,
          wcLayout: null,
        );

        expect(
          isViaTerminalDestination(
            graph: scenario.graph,
            destination: scenario.plan.path.last,
            approachVia: 'Avenida K',
          ),
          isFalse,
        );

        final texts = renderer.renderAll(
          generator.generate(scenario.plan).instructions,
          graph: scenario.graph,
        );
        expect(texts.single, isNot(contains('até o fim')));
      });
    }

    test('expositor com wcLayout TERMINAL indevido NÃO é terminal', () {
      // Dado incoerente: `modelo_wc` só tem significado em POI_WC. A regra
      // exige o tipo do nó junto do campo, para que um ponto de aproximação
      // mal cadastrado não receba uma afirmação espacial falsa.
      final scenario = terminalScenario(
        wcType: GraphNodeType.exhibitorAccess,
        wcLayout: WcLayout.terminal,
      );

      expect(
        isViaTerminalDestination(
          graph: scenario.graph,
          destination: scenario.plan.path.last,
          approachVia: 'Avenida K',
        ),
        isFalse,
      );

      final texts = renderer.renderAll(
        generator.generate(scenario.plan).instructions,
        graph: scenario.graph,
      );
      expect(texts.single, isNot(contains('até o fim')));
    });
  });

  group('J/K: destinationLabel', () {
    test('quando fornecido, prevalece sobre o rótulo técnico', () {
      final scenario = terminalScenario(wcLayout: WcLayout.interior);

      final texts = renderer.renderAll(
        generator.generate(scenario.plan).instructions,
        graph: scenario.graph,
        destinationLabel: 'Banheiro',
      );

      expect(texts.single, 'Siga pela Avenida K até Banheiro.');
      expect(texts.single, isNot(contains('TOPMAX')));
    });

    test('label vazio ou em branco cai no fallback', () {
      final scenario = terminalScenario(wcLayout: WcLayout.interior);
      final instruction =
          generator.generate(scenario.plan).instructions.single;

      expect(
        renderer.render(instruction, destinationLabel: '   '),
        contains('WC Rua 16'),
      );
    });

    test('ausente, o fallback é determinístico por tipo de nó', () {
      // Cruzamento não é lugar citável: diz "o destino".
      final x1 = node('x1', 0, 0);
      final x2 = node('x2', 0, 100);
      final e = edge('x1', 'x2', 'Avenida K');
      final plan = RoutePlanFound(
        path: [x1, x2],
        edges: [e],
        totalWeight: 100,
        viaChanges: 0,
        destinationNodeId: 'x2',
        dminWeight: 0,
        weightLimit: 0,
      );

      final texts = renderer.renderAll(generator.generate(plan).instructions);
      expect(texts.single, 'Siga pela Avenida K até o destino.');
    });

    test('o label não vence a formulação do fim da via: entra depois dela', () {
      // Quando a regra confirma o terminal, a informação navegacional útil
      // continua sendo o fim da via. Desde a auditoria de 2026-11-15 o nome
      // de apresentação vem em seguida — sem ele, quem nunca usou o app não
      // sabe que o destino fica ali. O rótulo técnico do módulo continua
      // fora (ver o caso sem label, acima).
      final scenario = terminalScenario();

      final texts = renderer.renderAll(
        generator.generate(scenario.plan).instructions,
        graph: scenario.graph,
        destinationLabel: 'Banheiro',
      );

      expect(texts.single, 'Siga pela Avenida K até o fim: Banheiro.');
    });
  });

  group('H/I: garantias anteriores preservadas', () {
    test('via única continua produzindo uma única instrução', () {
      final scenario = terminalScenario();
      final result = generator.generate(scenario.plan);

      expect(result.instructions, hasLength(1));
      expect(
        renderer.renderAll(result.instructions, graph: scenario.graph),
        hasLength(1),
      );
    });

    test('a última perna continua fundida com a chegada', () {
      final scenario = terminalScenario();
      final texts = renderer.renderAll(
        generator.generate(scenario.plan).instructions,
        graph: scenario.graph,
      );

      expect(texts.where((t) => t.toLowerCase().contains('chegou')), isEmpty);
      expect(texts.single, contains('até'));
    });
  });

  group('WcLayout.fromCsv', () {
    test('mapeia os valores do cadastro', () {
      expect(WcLayout.fromCsv('TERMINAL'), WcLayout.terminal);
      expect(WcLayout.fromCsv('INTERIOR'), WcLayout.interior);
    });

    test('vazio e ausente viram null', () {
      expect(WcLayout.fromCsv(''), isNull);
      expect(WcLayout.fromCsv('   '), isNull);
      expect(WcLayout.fromCsv(null), isNull);
    });

    test('valor desconhecido é erro, nunca padrão silencioso', () {
      expect(() => WcLayout.fromCsv('SUSPENSO'), throwsArgumentError);
    });
  });
}
