import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';

/// Cenários sintéticos, pequenos e determinísticos, para provar as
/// propriedades do critério oficial da Fase 2.
///
/// Cada grafo aqui foi construído com valores calculáveis à mão, e as
/// asserções conferem rota, peso e número de mudanças — não apenas "achou
/// alguma rota".
void main() {
  const router = MulticriteriaRouter();

  GraphNode node(String id, [GraphNodeType type = GraphNodeType.crossing]) =>
      GraphNode(id: id, name: id, x: 0, y: 0, type: type);

  GraphEdge edge(String a, String b, double weight, String? via) => GraphEdge(
        nodeAId: a,
        nodeBId: b,
        weight: weight,
        type: via == null ? GraphEdgeType.gate : GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      );

  RoutePlanFound planFor(
    NavigableGraph graph, {
    required String origin,
    required Set<String> destinations,
    MulticriteriaRouter withRouter = router,
  }) {
    final result = withRouter.findRoute(
      graph,
      originId: origin,
      destinationIds: destinations,
    );
    expect(
      result,
      isA<RoutePlanFound>(),
      reason: 'esperava rota admissível, veio: $result',
    );
    return result as RoutePlanFound;
  }

  List<String> idsOf(RoutePlanFound plan) =>
      plan.path.map((n) => n.id).toList();

  group('Critério: empate em mudanças decide pelo menor peso', () {
    test('duas rotas com 0 mudanças — vence a mais barata', () {
      // Ambas percorrem só a "Rua 1", então ambas têm 0 mudanças.
      final graph = NavigableGraph(
        nodes: [node('O'), node('M1'), node('M2'), node('D')],
        edges: [
          edge('O', 'M1', 10, 'Rua 1'),
          edge('M1', 'D', 10, 'Rua 1'), // total 20 -> Dmin
          edge('O', 'M2', 10, 'Rua 1'),
          edge('M2', 'D', 10.2, 'Rua 1'), // total 20.2, dentro de 20.4
        ],
      );

      final plan = planFor(graph, origin: 'O', destinations: {'D'});

      expect(plan.viaChanges, 0);
      expect(plan.totalWeight, 20);
      expect(idsOf(plan), ['O', 'M1', 'D']);
      expect(plan.dminWeight, 20);
    });
  });

  group('Critério: menos mudanças vence dentro da tolerância', () {
    test('rota 1% mais cara, porém sem mudança de via, é a escolhida', () {
      final graph = NavigableGraph(
        nodes: [node('O'), node('A'), node('B'), node('D')],
        edges: [
          // 100, 1 mudança (Rua 1 -> Rua 2) — é o Dmin
          edge('O', 'A', 50, 'Rua 1'),
          edge('A', 'D', 50, 'Rua 2'),
          // 101, 0 mudanças (só Rua 3) — dentro do limite de 102
          edge('O', 'B', 50, 'Rua 3'),
          edge('B', 'D', 51, 'Rua 3'),
        ],
      );

      final plan = planFor(graph, origin: 'O', destinations: {'D'});

      expect(plan.dminWeight, 100);
      expect(plan.weightLimit, closeTo(102, 1e-9));
      expect(plan.viaChanges, 0, reason: 'a rota sem mudança vence');
      expect(plan.totalWeight, 101);
      expect(idsOf(plan), ['O', 'B', 'D']);
      expect(plan.viaSequence, ['Rua 3']);
    });
  });

  group('Critério: alternativa com menos mudanças FORA da tolerância', () {
    test(
      'rejeita a rota de 0 mudanças acima de 1.02*Dmin e devolve a melhor '
      'admissível — nunca RouteNotFound',
      () {
        final graph = NavigableGraph(
          nodes: [node('O'), node('A'), node('B'), node('D')],
          edges: [
            // 100, 1 mudança — Dmin, e única admissível
            edge('O', 'A', 50, 'Rua 1'),
            edge('A', 'D', 50, 'Rua 2'),
            // 110, 0 mudanças — fora do limite de 102
            edge('O', 'B', 55, 'Rua 3'),
            edge('B', 'D', 55, 'Rua 3'),
          ],
        );

        final result =
            router.findRoute(graph, originId: 'O', destinationIds: {'D'});

        // Existe solução admissível: o resultado não pode ser "sem rota".
        expect(result, isA<RoutePlanFound>());
        final plan = result as RoutePlanFound;

        expect(plan.dminWeight, 100);
        expect(plan.weightLimit, closeTo(102, 1e-9));
        expect(idsOf(plan), ['O', 'A', 'D'], reason: 'rota retornada');
        expect(plan.totalWeight, 100, reason: 'peso retornado');
        expect(plan.viaChanges, 1, reason: 'mudanças retornadas');
        expect(plan.viaSequence, ['Rua 1', 'Rua 2']);
      },
    );
  });

  group('Tolerância: limite exato e imediatamente acima', () {
    NavigableGraph graphWithAlternative(double alternativeHalfWeight) {
      return NavigableGraph(
        nodes: [node('O'), node('A'), node('B'), node('D')],
        edges: [
          // 100, 1 mudança — Dmin
          edge('O', 'A', 50, 'Rua 1'),
          edge('A', 'D', 50, 'Rua 2'),
          // alternativa de 0 mudanças, peso 2*alternativeHalfWeight
          edge('O', 'B', alternativeHalfWeight, 'Rua 3'),
          edge('B', 'D', alternativeHalfWeight, 'Rua 3'),
        ],
      );
    }

    test('rota exatamente em 1.02 * Dmin é aceita', () {
      // 51 + 51 = 102 = 1.02 * 100
      final plan = planFor(
        graphWithAlternative(51),
        origin: 'O',
        destinations: {'D'},
      );

      expect(plan.totalWeight, 102);
      expect(plan.viaChanges, 0);
      expect(idsOf(plan), ['O', 'B', 'D']);
    });

    test('rota imediatamente acima de 1.02 * Dmin é rejeitada', () {
      // 51.005 + 51.005 = 102.01, apenas 0,01 acima do limite
      final plan = planFor(
        graphWithAlternative(51.005),
        origin: 'O',
        destinations: {'D'},
      );

      expect(plan.totalWeight, 100, reason: 'volta para a rota do Dmin');
      expect(plan.viaChanges, 1);
      expect(idsOf(plan), ['O', 'A', 'D']);
    });

    test('a tolerância é configurável', () {
      // Com 10% de tolerância, a rota de 110 e 0 mudanças passa a caber.
      const tolerante = MulticriteriaRouter(toleranceFactor: 1.10);
      final graph = graphWithAlternative(55); // 110

      final plan = planFor(
        graph,
        origin: 'O',
        destinations: {'D'},
        withRouter: tolerante,
      );

      expect(plan.totalWeight, 110);
      expect(plan.viaChanges, 0);
      expect(plan.weightLimit, closeTo(110, 1e-9));
    });
  });

  group('Estado e dominância: podar só por nodeId é incorreto', () {
    // Dois caminhos chegam em M:
    //   - pela Rua 1, peso 10   (mais caro, mas já na via que segue adiante)
    //   - pela Rua 2, peso 9.9  (mais barato, mas vai exigir mudança depois)
    //
    // De M para D só existe a Rua 1. Então:
    //   - chegando pela Rua 1: total 20,   0 mudanças
    //   - chegando pela Rua 2: total 19.9, 1 mudança
    //
    // Dmin = 19.9, limite = 20.298 -> a rota de 20 é admissível e ganha por
    // ter menos mudanças. Uma poda que guardasse apenas o melhor peso por
    // nó descartaria a chegada pela Rua 1 e devolveria a rota errada.
    NavigableGraph buildGraph() => NavigableGraph(
          nodes: [node('O'), node('M'), node('D')],
          edges: [
            edge('O', 'M', 10, 'Rua 1'),
            edge('O', 'M', 9.9, 'Rua 2'),
            edge('M', 'D', 10, 'Rua 1'),
          ],
        );

    test('escolhe a chegada mais cara porque ela evita a mudança de via', () {
      final plan = planFor(buildGraph(), origin: 'O', destinations: {'D'});

      expect(plan.dminWeight, closeTo(19.9, 1e-9));
      expect(plan.viaChanges, 0);
      expect(plan.totalWeight, 20);
      expect(plan.viaSequence, ['Rua 1']);
      expect(
        plan.edges.first.via,
        'Rua 1',
        reason: 'usou a aresta mais cara entre O e M, de propósito',
      );
    });

    test(
      'o resultado difere do que a poda só por nó produziria (19.9 com 1 '
      'mudança), provando que o estado precisa incluir a via',
      () {
        final plan = planFor(buildGraph(), origin: 'O', destinations: {'D'});

        // 19.9 é o caminho mais barato e é admissível — mas não é o escolhido.
        expect(plan.totalWeight, isNot(closeTo(19.9, 1e-9)));
        expect(plan.viaChanges, isNot(1));
      },
    );
  });

  group('Multigrafo: arestas paralelas são alternativas independentes', () {
    test(
      'a paralela mais cara não é descartada só por existir outra mais '
      'barata entre o mesmo par de nós',
      () {
        final graph = NavigableGraph(
          nodes: [node('O'), node('M'), node('D')],
          edges: [
            edge('O', 'M', 9.9, 'Rua 2'), // mais barata
            edge('O', 'M', 10, 'Rua 1'), // mais cara, porém melhor no total
            edge('M', 'D', 10, 'Rua 1'),
          ],
        );

        final plan = planFor(graph, origin: 'O', destinations: {'D'});

        expect(plan.edges.first.weight, 10);
        expect(plan.edges.first.via, 'Rua 1');
        expect(plan.viaChanges, 0);
      },
    );

    test('a paralela mais barata vence quando as vias não penalizam', () {
      // Mesmo grafo, mas agora a continuação é pela Rua 2 — inverte a
      // escolha. Prova que as duas paralelas são realmente avaliadas, e não
      // que uma delas é sempre preferida.
      final graph = NavigableGraph(
        nodes: [node('O'), node('M'), node('D')],
        edges: [
          edge('O', 'M', 9.9, 'Rua 2'),
          edge('O', 'M', 10, 'Rua 1'),
          edge('M', 'D', 10, 'Rua 2'),
        ],
      );

      final plan = planFor(graph, origin: 'O', destinations: {'D'});

      expect(plan.edges.first.weight, 9.9);
      expect(plan.edges.first.via, 'Rua 2');
      expect(plan.viaChanges, 0);
      expect(plan.totalWeight, closeTo(19.9, 1e-9));
    });
  });

  group('Múltiplos pontos de aproximação: Dmin e escolha globais', () {
    test('ponto mais caro vence por ter menos mudanças, dentro do limite', () {
      // PA1: 100, 3 mudanças | PA2: 101, 1 mudança | Dmin = 100, limite 102
      final graph = NavigableGraph(
        nodes: [
          node('O'),
          node('A'),
          node('B'),
          node('C'),
          node('E'),
          node('PA1', GraphNodeType.exhibitorAccess),
          node('PA2', GraphNodeType.exhibitorAccess),
        ],
        edges: [
          edge('O', 'A', 25, 'Rua 1'),
          edge('A', 'B', 25, 'Rua 2'),
          edge('B', 'C', 25, 'Rua 3'),
          edge('C', 'PA1', 25, 'Rua 4'),
          edge('O', 'E', 50, 'Rua 5'),
          edge('E', 'PA2', 51, 'Rua 6'),
        ],
      );

      final plan =
          planFor(graph, origin: 'O', destinations: {'PA1', 'PA2'});

      expect(plan.dminWeight, 100, reason: 'Dmin é global, vindo de PA1');
      expect(plan.destinationNodeId, 'PA2');
      expect(plan.totalWeight, 101);
      expect(plan.viaChanges, 1);
    });

    test('um ponto fora da tolerância não participa da decisão', () {
      // A:100 (2 mudanças) | B:101 (1 mudança) | C:110 (0 mudanças, fora)
      final graph = NavigableGraph(
        nodes: [
          node('O'),
          node('X'),
          node('Y'),
          node('PA_A', GraphNodeType.exhibitorAccess),
          node('PA_B', GraphNodeType.exhibitorAccess),
          node('PA_C', GraphNodeType.exhibitorAccess),
        ],
        edges: [
          edge('O', 'X', 50, 'Rua 1'),
          edge('X', 'PA_A', 50, 'Rua 2'),
          edge('O', 'Y', 50, 'Rua 3'),
          edge('Y', 'PA_B', 51, 'Rua 3'),
          edge('O', 'PA_C', 110, 'Rua 4'),
        ],
      );

      final plan = planFor(
        graph,
        origin: 'O',
        destinations: {'PA_A', 'PA_B', 'PA_C'},
      );

      expect(plan.dminWeight, 100);
      expect(plan.destinationNodeId, 'PA_B');
      expect(plan.totalWeight, 101);
      expect(plan.viaChanges, 0);
    });
  });

  group('Nós não-transitáveis não viram atalho (efeito observável)', () {
    // A e B ligados por: uma via legítima de peso 100, e um "atalho"
    // passando pelo nó restrito com duas arestas de peso 1 (o piso usado na
    // base real). Sem a regra, o atalho custaria 2 e venceria sempre.
    NavigableGraph shortcutGraph(GraphNodeType restrictedType) =>
        NavigableGraph(
          nodes: [
            node('A'),
            node('B'),
            node('R', restrictedType),
          ],
          edges: [
            edge('A', 'B', 100, 'Rua 1'),
            edge('A', 'R', 1, 'Rua 1'),
            edge('R', 'B', 1, 'Rua 2'),
          ],
        );

    for (final entry in {
      'POI': GraphNodeType.pointOfInterest,
      'POI_WC': GraphNodeType.poiWc,
      'CONTROLE': GraphNodeType.accessControl,
    }.entries) {
      test('${entry.key} não é usado como trânsito entre dois cruzamentos', () {
        final plan = planFor(
          shortcutGraph(entry.value),
          origin: 'A',
          destinations: {'B'},
        );

        expect(idsOf(plan), ['A', 'B'], reason: 'não passa pelo nó restrito');
        expect(plan.path.map((n) => n.id), isNot(contains('R')));
        expect(plan.totalWeight, 100);
        expect(
          plan.dminWeight,
          100,
          reason: 'o Dmin também não pode usar o atalho de custo 2 — se '
              'usasse, o limite de 2% sairia errado para todo o cálculo',
        );
      });
    }

    test('o atalho seria realmente mais barato se fosse permitido', () {
      // Garante que o cenário é significativo: sem a regra, 2 < 100.
      final graph = shortcutGraph(GraphNodeType.crossing);
      final plan = planFor(graph, origin: 'A', destinations: {'B'});

      expect(plan.totalWeight, 2);
      expect(idsOf(plan), ['A', 'R', 'B']);
    });
  });

  group('Nós restritos como origem e destino', () {
    test('POI pode ser destino', () {
      final graph = NavigableGraph(
        nodes: [node('A'), node('POI', GraphNodeType.pointOfInterest)],
        edges: [edge('A', 'POI', 1, 'Rua 1')],
      );

      final plan = planFor(graph, origin: 'A', destinations: {'POI'});

      expect(idsOf(plan), ['A', 'POI']);
      expect(plan.destinationNodeId, 'POI');
      expect(plan.totalWeight, 1);
    });

    test('POI_WC pode ser destino', () {
      final graph = NavigableGraph(
        nodes: [node('A'), node('WC', GraphNodeType.poiWc)],
        edges: [edge('A', 'WC', 1, 'Rua 1')],
      );

      final plan = planFor(graph, origin: 'A', destinations: {'WC'});

      expect(idsOf(plan), ['A', 'WC']);
      expect(plan.destinationNodeId, 'WC');
    });

    test('CONTROLE pode ser origem e sair normalmente', () {
      final graph = NavigableGraph(
        nodes: [
          node('CTRL', GraphNodeType.accessControl),
          node('X'),
          node('D'),
        ],
        edges: [
          edge('CTRL', 'X', 1, null), // portão: aresta sem via
          edge('X', 'D', 10, 'Rua 1'),
        ],
      );

      final plan = planFor(graph, origin: 'CTRL', destinations: {'D'});

      expect(idsOf(plan), ['CTRL', 'X', 'D']);
      expect(plan.totalWeight, 11);
      expect(plan.viaChanges, 0, reason: 'Rua 1 é a primeira via nomeada');
    });

    test('CONTROLE continua bloqueado como intermediário mesmo sendo origem '
        'de outra rota', () {
      final graph = NavigableGraph(
        nodes: [
          node('A'),
          node('B'),
          node('CTRL', GraphNodeType.accessControl),
        ],
        edges: [
          edge('A', 'B', 100, 'Rua 1'),
          edge('A', 'CTRL', 1, 'Rua 1'),
          edge('CTRL', 'B', 1, 'Rua 2'),
        ],
      );

      // Partindo de A, o controle não pode ser atravessado.
      final plan = planFor(graph, origin: 'A', destinations: {'B'});
      expect(idsOf(plan), ['A', 'B']);

      // Mas partindo dele, a saída funciona.
      final saida = planFor(graph, origin: 'CTRL', destinations: {'B'});
      expect(idsOf(saida), ['CTRL', 'B']);
      expect(saida.totalWeight, 1);
    });
  });

  group('Semântica de via == null no resultado da rota', () {
    test('Rua A → null → Rua B contabiliza 1 mudança', () {
      final graph = NavigableGraph(
        nodes: [node('O'), node('P'), node('Q'), node('D')],
        edges: [
          edge('O', 'P', 10, 'Rua A'),
          edge('P', 'Q', 1, null),
          edge('Q', 'D', 10, 'Rua B'),
        ],
      );

      final plan = planFor(graph, origin: 'O', destinations: {'D'});

      expect(plan.viaChanges, 1);
      expect(plan.viaSequence, ['Rua A', 'Rua B']);
      expect(plan.totalWeight, 21);
    });

    test('Rua A → null → Rua A não adiciona mudança', () {
      final graph = NavigableGraph(
        nodes: [node('O'), node('P'), node('Q'), node('D')],
        edges: [
          edge('O', 'P', 10, 'Rua A'),
          edge('P', 'Q', 1, null),
          edge('Q', 'D', 10, 'Rua A'),
        ],
      );

      final plan = planFor(graph, origin: 'O', destinations: {'D'});

      expect(plan.viaChanges, 0);
      expect(plan.viaSequence, ['Rua A']);
    });

    test('a primeira via nomeada depois de um conector não conta', () {
      final graph = NavigableGraph(
        nodes: [node('O'), node('P'), node('D')],
        edges: [
          edge('O', 'P', 1, null),
          edge('P', 'D', 10, 'Rua A'),
        ],
      );

      final plan = planFor(graph, origin: 'O', destinations: {'D'});

      expect(plan.viaChanges, 0);
      expect(plan.viaSequence, ['Rua A']);
    });
  });

  group('Ausência de rota', () {
    test('componentes desconexos devolvem RoutePlanNotFound', () {
      final graph = NavigableGraph(
        nodes: [node('O'), node('A'), node('D'), node('B')],
        edges: [
          edge('O', 'A', 10, 'Rua 1'),
          edge('D', 'B', 10, 'Rua 2'),
        ],
      );

      final result =
          router.findRoute(graph, originId: 'O', destinationIds: {'D'});

      expect(result, isA<RoutePlanNotFound>());
    });

    test('destino alcançável apenas através de nó restrito não tem rota', () {
      // D só existe atrás de um POI: como o POI não pode ser trânsito e D
      // não é o POI, não há caminho legítimo.
      final graph = NavigableGraph(
        nodes: [
          node('O'),
          node('POI', GraphNodeType.pointOfInterest),
          node('D'),
        ],
        edges: [
          edge('O', 'POI', 1, 'Rua 1'),
          edge('POI', 'D', 1, 'Rua 2'),
        ],
      );

      final result =
          router.findRoute(graph, originId: 'O', destinationIds: {'D'});

      expect(result, isA<RoutePlanNotFound>());
    });

    test('origem inexistente não lança exceção', () {
      final graph = NavigableGraph(nodes: [node('A')], edges: const []);

      expect(
        router.findRoute(graph, originId: 'fantasma', destinationIds: {'A'}),
        isA<RoutePlanNotFound>(),
      );
    });

    test('lista de destinos vazia não lança exceção', () {
      final graph = NavigableGraph(nodes: [node('A')], edges: const []);

      expect(
        router.findRoute(graph, originId: 'A', destinationIds: const {}),
        isA<RoutePlanNotFound>(),
      );
    });
  });
}
