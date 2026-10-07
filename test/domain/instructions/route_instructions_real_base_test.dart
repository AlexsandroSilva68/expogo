/// Instruções geradas sobre a **base real persistida** da ABCasa.
///
/// O teste central deste arquivo é a âncora semântica do eixo Y: um
/// cruzamento real da planta onde se sabe, fisicamente, para que lado o
/// visitante vira. Se alguém reintroduzir a convenção de imagem
/// (`+y` para baixo), esquerda e direita se invertem em toda a navegação, e
/// é este teste que barra a regressão.
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_checkpoint.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/instructions/turn_direction.dart';
import 'package:expogo/domain/instructions/via_terminal_rule.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  const router = MulticriteriaRouter();
  const generator = RouteInstructionGenerator();
  const renderer = RouteInstructionRenderer();

  setUpAll(() async {
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: File('assets/base_espacial/nos.csv').readAsStringSync(),
      edgesCsv: File('assets/base_espacial/arestas.csv').readAsStringSync(),
      edgeGeometryCsv: File('assets/base_espacial/arestas_geometria.csv')
          .readAsStringSync(),
    );
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    graph = await GraphRepository(db).loadGraph();
  });

  tearDownAll(() async => db.close());

  /// Monta um plano percorrendo nós reais na ordem dada, usando as arestas
  /// reais do grafo com a via pedida.
  ///
  /// Recebe a via explicitamente porque a base é multigrafo: pedir "a
  /// aresta entre A e B" seria ambíguo.
  RoutePlanFound realPlan(List<String> nodeIds, List<String?> vias) {
    final path = [for (final id in nodeIds) graph.nodeById(id)!];
    final edges = <GraphEdge>[];
    for (var i = 0; i < vias.length; i++) {
      final from = nodeIds[i];
      final to = nodeIds[i + 1];
      final matches = graph
          .edgesFrom(from)
          .where((e) => e.otherNode(from) == to && e.via == vias[i])
          .toList();
      expect(matches, hasLength(1),
          reason: 'aresta $from -> $to na via ${vias[i]}');
      edges.add(matches.single);
    }
    return RoutePlanFound(
      path: path,
      edges: edges,
      totalWeight: edges.fold(0, (s, e) => s + e.weight),
      viaChanges: 0,
      destinationNodeId: nodeIds.last,
      dminWeight: 0,
      weightLimit: 0,
    );
  }

  group('Âncora semântica do eixo Y na planta real', () {
    // Geometria conferida na base (coordenadas de domínio, +y para cima):
    //
    //   Avenida J é VERTICAL : todos os nós em x = 1514,0
    //     X|Rua 15|Avenida J = (1514,0 ; 2407,0)
    //     X|Rua 16|Avenida J = (1514,0 ; 2529,0)   <- extremo norte
    //   Rua 16 é HORIZONTAL  : todos os nós em y = 2529,0
    //     X|Rua 16|Avenida I = (1293,0 ; 2529,0)   <- a oeste
    //     X|Rua 16|Avenida K = (1636,0 ; 2529,0)   <- a leste
    //
    // Subir a Avenida J é ir de y menor para y maior (para o norte).
    // Entrar na Rua 16 para leste é ir de x menor para x maior.

    test('a geometria pressuposta confere com os dados da base', () {
      final r15j = graph.nodeById('X|Rua 15|Avenida J')!;
      final r16j = graph.nodeById('X|Rua 16|Avenida J')!;
      final r16i = graph.nodeById('X|Rua 16|Avenida I')!;
      final r16k = graph.nodeById('X|Rua 16|Avenida K')!;

      // Avenida J vertical, e a Rua 16 está ao norte da Rua 15.
      expect(r15j.x, r16j.x);
      expect(r16j.y, greaterThan(r15j.y));

      // Rua 16 horizontal, com a Avenida K a leste e a Avenida I a oeste.
      expect(r16i.y, r16j.y);
      expect(r16k.y, r16j.y);
      expect(r16k.x, greaterThan(r16j.x));
      expect(r16i.x, lessThan(r16j.x));
    });

    test(
      'subindo a Avenida J e entrando na Rua 16 para LESTE: vire à DIREITA',
      () {
        final plan = realPlan(
          ['X|Rua 15|Avenida J', 'X|Rua 16|Avenida J', 'X|Rua 16|Avenida K'],
          ['Avenida J', 'Rua 16'],
        );

        final result = generator.generate(plan);
        final texts = renderer.renderAll(result.instructions);

        // Expectativa escrita explicitamente, não calculada pela fórmula da
        // implementação: quem anda para o norte e passa a andar para o
        // leste virou à direita.
        expect(result.instructions[1].direction, TurnDirection.right);
        expect(result.instructions[1].kind, RouteInstructionKind.turnRight);
        expect(result.instructions[1].via, 'Rua 16');
        expect(texts[1], 'Vire à direita e siga pela Rua 16 até o destino.');
      },
    );

    test(
      'espelho: subindo a Avenida J e entrando na Rua 16 para OESTE: '
      'vire à ESQUERDA',
      () {
        final plan = realPlan(
          ['X|Rua 15|Avenida J', 'X|Rua 16|Avenida J', 'X|Rua 16|Avenida I'],
          ['Avenida J', 'Rua 16'],
        );

        final result = generator.generate(plan);
        final texts = renderer.renderAll(result.instructions);

        expect(result.instructions[1].direction, TurnDirection.left);
        expect(result.instructions[1].kind, RouteInstructionKind.turnLeft);
        expect(texts[1], 'Vire à esquerda e siga pela Rua 16 até o destino.');
      },
    );

    test('seguir reto pela Avenida J não gera curva nem instrução extra', () {
      final plan = realPlan(
        ['X|Rua 14|Avenida J', 'X|Rua 15|Avenida J', 'X|Rua 16|Avenida J'],
        ['Avenida J', 'Avenida J'],
      );

      final result = generator.generate(plan);
      final texts = renderer.renderAll(result.instructions);

      expect(result.instructions, hasLength(1));
      // O que este teste protege é a ausência de curva/instrução extra —
      // nenhum verbo de manobra aparece. A frase ganhou a referência de
      // sentido da correção pós-teste físico (a rota atravessa a Rua 15),
      // e isso não muda a contagem de instruções. (M3.2.1: a localização
      // virou frase própria — mesma referência, mesma relação.)
      expect(texts.single, isNot(contains('Vire')));
      expect(texts.single, isNot(contains('Continue')));
      expect(texts.single, 'Siga pela Avenida J até o destino. Fica '
          'depois da Rua 15.');
    });
  });

  group('Multigrafo na base real', () {
    test(
      'as duas arestas paralelas POI002 <-> Rua 14/Avenida H geram '
      'instruções com vias diferentes',
      () {
        const poi = 'I|POI002';
        const crossing = 'X|Rua 14|Avenida H';

        final parallels = graph
            .edgesFrom(poi)
            .where((e) => e.otherNode(poi) == crossing)
            .toList();
        expect(parallels, hasLength(2));
        expect(parallels.map((e) => e.via).toSet(), {'Avenida H', 'Rua 14'});

        // Um plano por cada alternativa: a instrução tem de refletir a
        // aresta do plano, não uma recuperada pelo par de nós.
        for (final edge in parallels) {
          final plan = RoutePlanFound(
            path: [graph.nodeById(crossing)!, graph.nodeById(poi)!],
            edges: [edge],
            totalWeight: edge.weight,
            viaChanges: 0,
            destinationNodeId: poi,
            dminWeight: 0,
            weightLimit: 0,
          );

          final result = generator.generate(plan);
          expect(result.instructions.single.via, edge.via);
          expect(result.instructions.single.segmentEdges.single, same(edge));
          expect(
            renderer.render(result.instructions.single),
            contains(edge.via!),
          );
        }
      },
    );
  });

  group('Rotas reais completas', () {
    final casos = <String, List<String>>{
      'X|Rua 16|Avenida I -> X|Rua 4|Avenida F': [
        'X|Rua 16|Avenida I',
        'X|Rua 4|Avenida F',
      ],
      'C|CTR001 -> I|POI002': ['C|CTR001', 'I|POI002'],
      'C|CTR002 -> W|WC001': ['C|CTR002', 'W|WC001'],
      'X|Rua 10|Avenida G -> P|PA0001': ['X|Rua 10|Avenida G', 'P|PA0001'],
    };

    test('geram instruções coerentes, sem exceção e sem metros', () {
      for (final entry in casos.entries) {
        final result = router.findRoute(
          graph,
          originId: entry.value.first,
          destinationIds: {entry.value.last},
        );
        expect(result, isA<RoutePlanFound>(), reason: entry.key);
        final plan = result as RoutePlanFound;

        final derived = generator.generate(plan);
        final instructions = derived.instructions;
        final texts = renderer.renderAll(instructions);

        // Regra da última perna: N mudanças -> N+1 instruções.
        expect(
          instructions,
          hasLength(plan.viaChanges + 1),
          reason: '${entry.key}: ${plan.viaChanges} mudanças',
        );

        // A primeira é partida; só a última fecha no destino.
        expect(instructions.first.kind, RouteInstructionKind.departure);
        expect(instructions.first.decisionNode.id, entry.value.first);
        expect(instructions.last.endsAtDestination, isTrue);
        expect(instructions.last.destinationNode?.id, plan.destinationNodeId);
        expect(
          instructions.take(instructions.length - 1).map((i) => i.endsAtDestination),
          everyElement(isFalse),
        );

        // Índices e checkpoints em ordem.
        expect(
          instructions.map((i) => i.index),
          List.generate(instructions.length, (i) => i),
        );
        expect(
          derived.checkpoints.map((c) => c.index),
          List.generate(derived.checkpoints.length, (i) => i),
        );
        expect(derived.checkpoints.first.kind, RouteCheckpointKind.origin);
        expect(derived.checkpoints.last.kind, RouteCheckpointKind.arrival);
        expect(derived.checkpoints.last.node.id, plan.destinationNodeId);
        expect(derived.checkpoints, hasLength(instructions.length + 1));

        // As arestas dos trechos reproduzem exatamente o plano, na ordem, e
        // por identidade — nenhuma aresta de fora do RoutePlan.
        final concatenadas = [
          for (final instruction in instructions) ...instruction.segmentEdges,
        ];
        expect(concatenadas, hasLength(plan.edges.length), reason: entry.key);
        for (var i = 0; i < concatenadas.length; i++) {
          expect(concatenadas[i], same(plan.edges[i]), reason: entry.key);
        }

        // As vias das instruções seguem a sequência de vias da rota.
        expect(
          instructions.map((i) => i.via).whereType<String>().toList(),
          plan.viaSequence,
          reason: entry.key,
        );

        // Nenhum texto com distância física, nenhuma frase redundante.
        for (final text in texts) {
          expect(text.toLowerCase(), isNot(contains('metro')), reason: text);
          expect(text, isNot(matches(RegExp(r'\d+\s*(m|km|metros?)\b'))),
              reason: text);
          expect(text, endsWith('.'));
        }
        expect(texts.where((t) => t.toLowerCase().contains('chegou')), isEmpty);
        expect(texts.last, contains('até'));
      }
    });

    test('inspeção: imprime as instruções das rotas reais', () {
      final buffer = StringBuffer('\n=== Instruções de rotas reais (Fase 3) ===\n');
      for (final entry in casos.entries) {
        final result = router.findRoute(
          graph,
          originId: entry.value.first,
          destinationIds: {entry.value.last},
        );
        if (result is! RoutePlanFound) continue;
        final derived = generator.generate(result);

        buffer.writeln('\n${entry.key}');
        buffer.writeln('  mudanças de via: ${result.viaChanges} · '
            'instruções: ${derived.instructions.length} · '
            'checkpoints: ${derived.checkpoints.length}');
        for (final text in renderer.renderAll(derived.instructions)) {
          buffer.writeln('    $text');
        }
        buffer.writeln('  checkpoints: '
            '${derived.checkpoints.map((c) => "${c.kind.name}@${c.node.id}").join(" | ")}');
      }
      // ignore: avoid_print
      print(buffer);

      expect(casos, isNotEmpty);
    });
  });

  group('WC TERMINAL na base real', () {
    // W|WC001 conferido diretamente nos dados:
    //   modelo_wc   = TERMINAL
    //   coordenadas = (1636,0 ; 2649,0)  [domínio, +y para cima]
    //   grau        = 1
    //   aresta      = ACESSO_WC, via "Avenida K", peso 120
    //   vizinho     = X|Rua 16|Avenida K = (1636,0 ; 2529,0), CRUZAMENTO
    // A Rua 16 é a Rua de maior y da malha, então esse cruzamento é o
    // último ponto navegável da Avenida K, e o WC fica além dele.
    test('W|WC001: cadastro e topologia conferem nos dados do grafo', () {
      final wc = graph.nodeById('W|WC001')!;

      expect(wc.type, GraphNodeType.poiWc);
      expect(wc.wcLayout, WcLayout.terminal, reason: 'cadastro');

      final incident = graph.edgesFrom(wc.id);
      expect(incident, hasLength(1), reason: 'grau navegável == 1');
      expect(incident.single.via, 'Avenida K', reason: 'via esperada');
      expect(incident.single.type, GraphEdgeType.accessWc);

      final neighbor = graph.nodeById(incident.single.otherNode(wc.id))!;
      expect(neighbor.id, 'X|Rua 16|Avenida K');
      expect(neighbor.type, GraphNodeType.crossing);

      // O vizinho é o último ponto navegável da Avenida K: nenhum outro
      // cruzamento da via fica além dele na direção do WC.
      final cruzamentosDaAvenidaK = <GraphNode>[
        for (final e in graph.edges)
          if (e.via == 'Avenida K')
            for (final id in [e.nodeAId, e.nodeBId])
              if (graph.nodeById(id) case final n?)
                if (n.type == GraphNodeType.crossing) n,
      ];
      expect(cruzamentosDaAvenidaK, isNotEmpty);
      for (final n in cruzamentosDaAvenidaK) {
        expect(n.y, lessThanOrEqualTo(neighbor.y),
            reason: '${n.id} está além do vizinho na Avenida K');
      }
      expect(wc.y, greaterThan(neighbor.y), reason: 'o WC fica além');
    });

    test('W|WC001: a instrução diz "até o fim", não o rótulo técnico', () {
      final result = router.findRoute(
        graph,
        originId: 'X|Rua 16|Avenida I',
        destinationIds: {'W|WC001'},
      );
      expect(result, isA<RoutePlanFound>());
      final plan = result as RoutePlanFound;

      final derived = generator.generate(plan);
      final texts = renderer.renderAll(derived.instructions, graph: graph);

      // Expectativa explícita.
      expect(texts.last, endsWith('até o fim.'));
      expect(texts.last, contains('Avenida K'));
      expect(texts.last, isNot(contains('TOPMAX')));
      expect(texts.last, isNot(contains('módulo')));
      expect(texts.where((t) => t.toLowerCase().contains('chegou')), isEmpty);
    });

    test('sem grafo, o mesmo caso NÃO afirma o fim (fallback)', () {
      final plan = router.findRoute(
        graph,
        originId: 'X|Rua 16|Avenida I',
        destinationIds: {'W|WC001'},
      ) as RoutePlanFound;

      final texts = renderer.renderAll(generator.generate(plan).instructions);
      expect(texts.last, isNot(contains('até o fim')));
    });

    test('auditoria dos TERMINAL: quantos satisfazem a regra completa', () {
      // Base regenerada: dos 24 TERMINAL anteriores, WC023/WC024/WC027
      // foram reclassificados como INTERIOR após revisão espacial; os
      // outros 21 foram auditados individualmente e mantidos.
      final terminais =
          graph.nodes.where((n) => n.wcLayout == WcLayout.terminal).toList();
      expect(terminais, hasLength(21), reason: 'característica da base atual');

      final validos = <String>[];
      final invalidos = <String, String>{};

      for (final wc in terminais) {
        final incident = graph.edgesFrom(wc.id);
        if (incident.length != 1) {
          invalidos[wc.id] = 'grau ${incident.length}';
          continue;
        }
        if (isViaTerminalDestination(
          graph: graph,
          destination: wc,
          approachVia: incident.single.via,
        )) {
          validos.add(wc.id);
        } else {
          final neighbor = graph.nodeById(incident.single.otherNode(wc.id));
          invalidos[wc.id] =
              (neighbor != null && neighbor.x == wc.x && neighbor.y == wc.y)
                  ? 'coincide com o vizinho'
                  : 'vizinho não é o último ponto navegável';
        }
      }

      // Propriedade desta versão da base, não invariante do sistema.
      // Depois da regeneração os três casos incoerentes saíram de TERMINAL
      // na própria fonte, então a recusa passou a vir do cadastro e não da
      // topologia. Desde a F5.1B.1 os pontos de aproximação da coluna a leste
      // da Avenida R ficam no próprio trecho entre o cruzamento e o banheiro
      // (Rua 11: FU XING; Rua 9: MAXEB e TT BRASIL; Rua 7: SAKÕES), então o
      // cruzamento deixou de ser o último ponto navegável da via e a regra,
      // inalterada, recusa afirmar "o fim da via" para esses três: a frase cai
      // no texto normal, sem afirmação falsa. Desde a F5.1C.1 o WC007/WC008
      // (externos, além da parede diagonal) ligam-se ao fim norte da Avenida
      // Q, e o acesso da JMD pela Avenida Q fica além dele, no triângulo sob a
      // parede: pela mesma regra, sem "até o fim".
      expect(validos, hasLength(16));
      expect(invalidos, {
        'W|WC007': 'vizinho não é o último ponto navegável',
        'W|WC008': 'vizinho não é o último ponto navegável',
        'W|WC014': 'vizinho não é o último ponto navegável',
        'W|WC025': 'vizinho não é o último ponto navegável',
        'W|WC026': 'vizinho não é o último ponto navegável',
      });
    });

    test('os 3 WC reclassificados não recebem "até o fim"', () {
      for (final id in ['W|WC023', 'W|WC024', 'W|WC027']) {
        final wc = graph.nodeById(id)!;
        for (final e in graph.edgesFrom(id)) {
          expect(
            isViaTerminalDestination(
              graph: graph,
              destination: wc,
              approachVia: e.via,
            ),
            isFalse,
            reason: '$id pela via ${e.via}',
          );
        }
      }
    });

    test('os WC INTERIOR nunca recebem "até o fim"', () {
      // 8 originais + WC023/WC024/WC027 reclassificados = 11.
      final interiores =
          graph.nodes.where((n) => n.wcLayout == WcLayout.interior).toList();
      expect(interiores, hasLength(11), reason: 'característica da base atual');

      for (final wc in interiores) {
        for (final e in graph.edgesFrom(wc.id)) {
          expect(
            isViaTerminalDestination(
              graph: graph,
              destination: wc,
              approachVia: e.via,
            ),
            isFalse,
            reason: wc.id,
          );
        }
      }
    });

    test('nenhuma folha não-WC da base recebe "até o fim"', () {
      // Pontos de aproximação são todos folhas, e nenhum é "o fim de uma
      // via" — prova que degree == 1 sozinho não basta.
      final folhasNaoWc = graph.nodes
          .where((n) =>
              n.type != GraphNodeType.poiWc &&
              graph.edgesFrom(n.id).length == 1)
          .take(200)
          .toList();
      expect(folhasNaoWc, isNotEmpty);

      for (final n in folhasNaoWc) {
        expect(
          isViaTerminalDestination(
            graph: graph,
            destination: n,
            approachVia: graph.edgesFrom(n.id).single.via,
          ),
          isFalse,
          reason: '${n.id} (${n.type.name})',
        );
      }
    });

    test('destinationLabel prevalece sobre rótulo técnico em WC real', () {
      final plan = router.findRoute(
        graph,
        originId: 'X|Rua 16|Avenida I',
        destinationIds: {'W|WC023'},
      ) as RoutePlanFound;
      final instructions = generator.generate(plan).instructions;

      final comLabel = renderer.renderAll(
        instructions,
        graph: graph,
        destinationLabel: 'Banheiro',
      );
      expect(comLabel.last, contains('Banheiro'));
      expect(comLabel.last, isNot(contains('WC ')));
    });
  });
}
