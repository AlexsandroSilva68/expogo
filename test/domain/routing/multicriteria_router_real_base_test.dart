/// Regressões do roteador multicritério sobre a **base real persistida**.
///
/// Roda sobre o grafo lido do SQLite, depois do ciclo completo de
/// importação — não sobre os DTOs nem sobre um grafo montado à mão.
///
/// > **Timeout curto de propósito.** Uma versão anterior da poda usava
/// > dominância estrita e mantinha rótulos empatados em `(mudanças, peso)`
/// > no mesmo estado. Nos cenários sintéticos isso passava; nesta base a
/// > fronteira de um único estado passou de 45 mil rótulos e a busca não
/// > terminava. Com o timeout, uma regressão desse tipo falha rápido em vez
/// > de travar a suíte. Hoje cada rota resolve em poucos milissegundos.
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/routing/routing_constants.dart';
import 'package:expogo/domain/routing/transit_policy.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  const router = MulticriteriaRouter();

  setUpAll(() async {
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: File('assets/base_espacial/nos.csv').readAsStringSync(),
      edgesCsv: File('assets/base_espacial/arestas.csv').readAsStringSync(),
    );
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    graph = await GraphRepository(db).loadGraph();
  });

  tearDownAll(() async => db.close());

  /// Ids dos pontos de aproximação de um expositor.
  Future<Set<String>> approachPointsOf(String expositorId) async {
    final rows = await db.query(
      'nodes',
      columns: ['id'],
      where: 'id_expositor = ?',
      whereArgs: [expositorId],
    );
    return rows.map((r) => r['id'] as String).toSet();
  }

  bool usesNonTransitIntermediate(RoutePlanFound plan) {
    // Primeiro e último nó podem ser restritos (origem/destino); os do meio
    // não.
    for (var i = 1; i < plan.path.length - 1; i++) {
      if (!TransitPolicy.isTransitable(plan.path[i].type)) return true;
    }
    return false;
  }

  group('Base carregada', () {
    test('o grafo roteado tem 1.100 nós e 2.117 arestas', () {
      expect(graph.nodes, hasLength(1100));
      expect(graph.edges, hasLength(2117));
    });

    test('as arestas paralelas da base não foram colapsadas', () {
      // Propriedade permanente: toda aresta paralela existente na base
      // carregada continua disponível como alternativa independente.
      // Os números abaixo descrevem ESTA versão da base, não invariantes
      // arquiteturais do ExpoGo.
      final byUnorderedPair = <String, int>{};
      for (final edge in graph.edges) {
        final pair = ([edge.nodeAId, edge.nodeBId]..sort()).join('||');
        byUnorderedPair[pair] = (byUnorderedPair[pair] ?? 0) + 1;
      }
      final parallelPairs =
          byUnorderedPair.values.where((count) => count > 1).length;
      final parallelEdges = byUnorderedPair.values
          .where((count) => count > 1)
          .fold(0, (sum, count) => sum + count);

      // Oito pares são intencionais: cada ponto de aproximação que ocupa a
      // coordenada de um cruzamento tem uma aresta de peso 1 para cada via
      // dele — P|PA0302 (GS INTERNACIONAL) e os 7 M1 com T real confirmado
      // aplicados na Etapa B (PA0725, PA0726, PA0244, PA0381, PA0538, PA0206,
      // PA0779). 15 pares anteriores + 1 (GS) + 7 (Etapa B) = 23.
      expect(parallelPairs, 23, reason: 'característica da base atual');
      expect(parallelEdges, 46, reason: 'característica da base atual');

      // O que o roteador precisa: cada alternativa continua acessível a
      // partir dos dois extremos.
      final fromPoi = graph
          .edgesFrom('I|POI002')
          .where((e) => e.otherNode('I|POI002') == 'X|Rua 14|Avenida H')
          .toList();
      expect(fromPoi, hasLength(2));
      expect(fromPoi.map((e) => e.via).toSet(), {'Avenida H', 'Rua 14'});
    });
  });

  group('Rotas reais — critério oficial', () {
    test('rota entre dois cruzamentos respeita o limite e conta as vias', () {
      const origin = 'X|Rua 16|Avenida I';
      const destination = 'X|Rua 4|Avenida F';

      final result = router.findRoute(
        graph,
        originId: origin,
        destinationIds: {destination},
      );
      expect(result, isA<RoutePlanFound>());
      final plan = result as RoutePlanFound;

      expect(plan.destinationNodeId, destination);
      expect(plan.path.first.id, origin);
      expect(plan.path.last.id, destination);

      // Admissibilidade: dentro da tolerância global de 2%.
      expect(
        RoutingConstants.withinLimit(plan.totalWeight, plan.weightLimit),
        isTrue,
        reason: 'peso ${plan.totalWeight} > limite ${plan.weightLimit}',
      );
      expect(plan.weightLimit, closeTo(plan.dminWeight * 1.02, 1e-9));
      expect(plan.totalWeight, greaterThanOrEqualTo(plan.dminWeight));

      // Coerência interna: a contagem de mudanças bate com a sequência.
      expect(plan.viaChanges, plan.viaSequence.length - 1);

      // Não usa nó restrito como passagem.
      expect(usesNonTransitIntermediate(plan), isFalse);

      // O caminho é contíguo: cada aresta liga os nós consecutivos.
      for (var i = 0; i < plan.edges.length; i++) {
        final a = plan.path[i].id;
        final b = plan.path[i + 1].id;
        expect(
          {plan.edges[i].nodeAId, plan.edges[i].nodeBId},
          {a, b},
          reason: 'aresta $i não liga $a a $b',
        );
      }

      // A soma das arestas confere com o peso reportado.
      final soma = plan.edges.fold<double>(0, (s, e) => s + e.weight);
      expect(plan.totalWeight, closeTo(soma, 1e-9));
    });

    test('expositor com múltiplos pontos: Dmin e escolha são globais', () async {
      const origin = 'C|CTR001';
      final approachPoints = await approachPointsOf('EXP001');
      expect(approachPoints.length, greaterThan(1),
          reason: 'este expositor precisa ter mais de um ponto');

      final result = router.findRoute(
        graph,
        originId: origin,
        destinationIds: approachPoints,
      );
      expect(result, isA<RoutePlanFound>());
      final plan = result as RoutePlanFound;

      expect(approachPoints, contains(plan.destinationNodeId));

      // Dmin é o menor peso até QUALQUER ponto candidato — nunca o peso
      // até o ponto escolhido, quando esse não é o mais barato.
      final weights = const MinWeightSearchProbe().weightsTo(
        graph,
        originId: origin,
        targets: approachPoints,
      );
      final menorEntreCandidatos =
          weights.values.reduce((a, b) => a < b ? a : b);
      expect(plan.dminWeight, closeTo(menorEntreCandidatos, 1e-9));

      expect(
        RoutingConstants.withinLimit(plan.totalWeight, plan.weightLimit),
        isTrue,
      );
      expect(usesNonTransitIntermediate(plan), isFalse);
    });

    test('CONTROLE funciona como origem em rota real', () {
      final result = router.findRoute(
        graph,
        originId: 'C|CTR001',
        destinationIds: {'X|Rua 4|Avenida F'},
      );

      expect(result, isA<RoutePlanFound>());
      final plan = result as RoutePlanFound;
      expect(plan.path.first.id, 'C|CTR001');
      expect(plan.path.first.type, GraphNodeType.accessControl);
      expect(usesNonTransitIntermediate(plan), isFalse);
    });

    test('POI e POI_WC funcionam como destino em rota real', () {
      for (final destination in ['I|POI002', 'W|WC001']) {
        final result = router.findRoute(
          graph,
          originId: 'X|Rua 16|Avenida I',
          destinationIds: {destination},
        );

        expect(result, isA<RoutePlanFound>(), reason: destination);
        final plan = result as RoutePlanFound;
        expect(plan.path.last.id, destination);
        expect(
          TransitPolicy.isTransitable(plan.path.last.type),
          isFalse,
          reason: '$destination é restrito e ainda assim pôde ser destino',
        );
        expect(usesNonTransitIntermediate(plan), isFalse);
      }
    });
  });

  group('Propriedades globais sobre uma amostra ampla de rotas', () {
    test(
      'em muitas rotas reais: nenhum nó restrito como passagem, nenhum '
      'estouro do limite de 2%, contagem de vias coerente',
      () {
        // Amostra determinística de cruzamentos, para a verificação valer
        // como propriedade e não como caso isolado.
        final crossings = graph.nodes
            .where((n) => n.type == GraphNodeType.crossing)
            .map((n) => n.id)
            .toList()
          ..sort();

        final violacoesTransito = <String>[];
        final violacoesLimite = <String>[];
        final violacoesContagem = <String>[];
        var rotasEncontradas = 0;

        for (var i = 0; i < 40; i++) {
          final origin = crossings[(i * 7) % crossings.length];
          final destination = crossings[(i * 31 + 13) % crossings.length];
          if (origin == destination) continue;

          final result = router.findRoute(
            graph,
            originId: origin,
            destinationIds: {destination},
          );
          if (result is! RoutePlanFound) continue;
          rotasEncontradas++;

          if (usesNonTransitIntermediate(result)) {
            violacoesTransito.add('$origin -> $destination');
          }
          if (!RoutingConstants.withinLimit(
              result.totalWeight, result.weightLimit)) {
            violacoesLimite.add(
              '$origin -> $destination: ${result.totalWeight} > '
              '${result.weightLimit}',
            );
          }

          final esperado = result.viaSequence.isEmpty
              ? 0
              : result.viaSequence.length - 1;
          if (result.viaChanges != esperado) {
            violacoesContagem.add(
              '$origin -> $destination: ${result.viaChanges} != $esperado',
            );
          }
        }

        expect(rotasEncontradas, greaterThan(30),
            reason: 'a amostra precisa ter rotas de verdade');
        expect(violacoesTransito, isEmpty);
        expect(violacoesLimite, isEmpty);
        expect(violacoesContagem, isEmpty);
      },
    );

    test(
      'acessos de peso 1 não criam atalho: rotas entre cruzamentos vizinhos '
      'de um POI não passam por ele',
      () {
        // I|POI002 liga-se a 4 cruzamentos por arestas de peso baixo. Sem a
        // regra de não-trânsito, ele seria atalho entre todos eles.
        final vizinhos = graph
            .edgesFrom('I|POI002')
            .map((e) => e.otherNode('I|POI002'))
            .toSet()
            .toList()
          ..sort();
        expect(vizinhos.length, greaterThanOrEqualTo(2));

        for (final origin in vizinhos) {
          for (final destination in vizinhos) {
            if (origin == destination) continue;

            final result = router.findRoute(
              graph,
              originId: origin,
              destinationIds: {destination},
            );
            if (result is! RoutePlanFound) continue;

            expect(
              result.path.map((n) => n.id),
              isNot(contains('I|POI002')),
              reason: '$origin -> $destination passou pelo POI',
            );
          }
        }
      },
    );
  });

  group('Relatório de rotas reais', () {
    test('imprime os casos usados na validação da Fase 2', () async {
      final casos = <String, Set<String>>{
        'X|Rua 16|Avenida I -> X|Rua 4|Avenida F': {'X|Rua 4|Avenida F'},
        'C|CTR001 -> I|POI002': {'I|POI002'},
        'C|CTR001 -> EXP001 (múltiplos pontos)': await approachPointsOf('EXP001'),
      };
      final origens = <String, String>{
        'X|Rua 16|Avenida I -> X|Rua 4|Avenida F': 'X|Rua 16|Avenida I',
        'C|CTR001 -> I|POI002': 'C|CTR001',
        'C|CTR001 -> EXP001 (múltiplos pontos)': 'C|CTR001',
      };

      final buffer = StringBuffer('\n=== Rotas reais (Fase 2) ===\n');
      for (final entry in casos.entries) {
        final result = router.findRoute(
          graph,
          originId: origens[entry.key]!,
          destinationIds: entry.value,
        );
        buffer.writeln('\n${entry.key}');
        if (result is! RoutePlanFound) {
          buffer.writeln('  SEM ROTA: $result');
          continue;
        }
        buffer
          ..writeln('  origem            : ${origens[entry.key]}')
          ..writeln('  destinos candidatos: ${entry.value.length}')
          ..writeln('  Dmin              : ${result.dminWeight}')
          ..writeln('  limite (1.02*Dmin): ${result.weightLimit}')
          ..writeln('  weight escolhido  : ${result.totalWeight}')
          ..writeln('  mudanças de via   : ${result.viaChanges}')
          ..writeln('  ponto escolhido   : ${result.destinationNodeId}')
          ..writeln('  nós no caminho    : ${result.path.length}')
          ..writeln('  sequência de vias : ${result.viaSequence.join(" -> ")}');
      }
      // ignore: avoid_print
      print(buffer);

      expect(casos, isNotEmpty);
    });
  });
}

/// Acesso ao Stage A para conferir `Dmin` de forma independente do
/// roteador — evita validar o cálculo com o próprio número que ele produziu.
class MinWeightSearchProbe {
  const MinWeightSearchProbe();

  Map<String, double> weightsTo(
    NavigableGraph graph, {
    required String originId,
    required Set<String> targets,
  }) {
    const search = MulticriteriaRouter();
    final all = search.minWeightSearch.shortestWeightsFrom(
      graph,
      originId: originId,
    );
    return {
      for (final target in targets)
        if (all[target] != null) target: all[target]!,
    };
  }
}
