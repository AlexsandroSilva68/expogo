/// Integração da Fase 4.4: `Place` (origem/destino) -> nós candidatos ->
/// `MulticriteriaRouter` -> `RoutePlanFound` -> instruções da Fase 3.
///
/// Combina dois tipos de cenário de propósito:
///
/// - **sintéticos**, montados para que uma implementação errada produza
///   resultado diferente do correto (menor distância pura, "primeiro
///   approach", tolerância de 2% aplicada por approach, aresta paralela
///   trocada);
/// - **base real da ABCasa**, para garantir que o pipeline inteiro roda
///   sobre os dados de verdade.
///
/// Nenhuma expectativa é descoberta chamando a própria função sob teste: as
/// âncoras da base real (`P|PA0001` -> EXP001, `W|WC001`, `WC033`
/// catalog-only, `I|POI002` com arestas paralelas) vêm da inspeção dos CSVs
/// e dos testes já aprovados das Fases 2 e 3.
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/recommended_route_service.dart';
import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/catalogo_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/data/repositories/place_catalog.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const service = RecommendedRouteService();

  Place origem(String nodeId, {String nome = 'Ponto de referência'}) => Place(
    id: 'referencia:$nodeId',
    type: PlaceType.referencePoint,
    displayName: nome,
    technicalId: nodeId,
  );

  // ------------------------------------------------------------------
  // Cenários sintéticos: detectam implementações erradas de integração
  // ------------------------------------------------------------------
  group('Critério global com múltiplos approaches (grafo sintético)', () {
    late Database db;
    late PlaceCatalog catalog;
    late NavigableGraph graph;

    GraphNode crossing(String id, double x, double y) =>
        GraphNode(id: id, name: id, x: x, y: y, type: GraphNodeType.crossing);

    GraphNode approach(String id, double x, double y) => GraphNode(
      id: id,
      name: id,
      x: x,
      y: y,
      type: GraphNodeType.exhibitorAccess,
    );

    GraphEdge edge(String a, String b, double weight, String via) => GraphEdge(
      nodeAId: a,
      nodeBId: b,
      weight: weight,
      type: GraphEdgeType.corridor,
      via: via,
      direction: GraphEdgeDirection.bidirectional,
    );

    setUpAll(() async {
      // Cenário 1 (EXP_T1): a rota correta NÃO é a mais curta.
      //   O -> M1 -> A1 : peso 100, 1 mudança de via
      //   O -> A2       : peso 101, 0 mudanças
      //   Dmin global = 100, limite = 102 -> as duas são admissíveis.
      //   Critério oficial: menos mudanças vence -> A2 (101).
      //   "Menor distância" ou "primeiro approach" escolheriam A1.
      //
      // Cenário 2 (EXP_T2): a tolerância é sobre o mínimo GLOBAL.
      //   O -> M2 -> B1 : peso 100, 1 mudança
      //   O -> B2       : peso 110, 0 mudanças
      //   Dmin global = 100, limite = 102 -> B2 fica FORA.
      //   Critério oficial: B1 (100).
      //   Aplicar 2% por approach admitiria B2 (110 <= 1,02*110) e,
      //   com 0 mudanças, escolheria B2.
      graph = NavigableGraph(
        nodes: [
          crossing('O', 0, 0),
          crossing('M1', 50, 0),
          crossing('M2', -50, 0),
          approach('A1', 50, 50),
          approach('A2', 101, 0),
          approach('B1', -50, 50),
          approach('B2', -110, 0),
        ],
        edges: [
          edge('O', 'M1', 50, 'Rua 1'),
          edge('M1', 'A1', 50, 'Avenida A'),
          edge('O', 'A2', 101, 'Rua 1'),
          edge('O', 'M2', 50, 'Rua 1'),
          edge('M2', 'B1', 50, 'Avenida A'),
          edge('O', 'B2', 110, 'Rua 1'),
        ],
      );

      db = await AppDatabase.open(inMemoryDatabasePath);
      final repository = GraphRepository(db);
      for (final node in graph.nodes) {
        final idExpositor = switch (node.id) {
          'A1' || 'A2' => 'EXP_T1',
          'B1' || 'B2' => 'EXP_T2',
          _ => null,
        };
        await repository.insertNode(node, idExpositor: idExpositor);
      }
      catalog = PlaceCatalog(CatalogoRepository(db));
    });

    tearDownAll(() async => db.close());

    Place expositor(String id) => Place(
      id: 'expositor:$id',
      type: PlaceType.expositor,
      displayName: 'Estande $id',
      technicalId: id,
    );

    test(
      'todos os approaches vão para o roteador — nenhuma pré-seleção',
      () async {
        final spy = _CapturingRouter();
        final result = await RecommendedRouteService(router: spy).plan(
          graph: graph,
          catalog: catalog,
          origin: origem('O'),
          destination: expositor('EXP_T1'),
        );

        expect(result, isA<RecommendedRouteFound>());
        expect(spy.calls, 1, reason: 'uma única chamada, com todos juntos');
        expect(spy.lastDestinationIds, {
          'A1',
          'A2',
        }, reason: 'o roteador precisa receber os dois pontos de uma vez');
        expect(spy.lastOriginId, 'O');
      },
    );

    test('a rota correta não é a mais curta: menos mudanças de via vence '
        'dentro do limite global (detecta "menor distância" e "primeiro '
        'approach")', () async {
      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origem('O'),
        destination: expositor('EXP_T1'),
      );

      final found = result as RecommendedRouteFound;
      final plan = found.plan;

      // Expectativa escrita à mão a partir do desenho do grafo.
      expect(plan.destinationNodeId, 'A2');
      expect(plan.totalWeight, closeTo(101, 1e-9));
      expect(plan.viaChanges, 0);
      expect(plan.dminWeight, closeTo(100, 1e-9));
      expect(
        plan.destinationNodeId,
        isNot('A1'),
        reason:
            'A1 é o mais curto (100) e o primeiro na ordem — se ele '
            'foi escolhido, o critério multicritério não está sendo '
            'aplicado na integração',
      );
    });

    test('a tolerância de 2% é sobre o Dmin GLOBAL, não por approach '
        '(detecta 2% aplicado individualmente)', () async {
      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origem('O'),
        destination: expositor('EXP_T2'),
      );

      final found = result as RecommendedRouteFound;
      final plan = found.plan;

      expect(plan.dminWeight, closeTo(100, 1e-9));
      expect(plan.weightLimit, closeTo(102, 1e-9));
      expect(plan.destinationNodeId, 'B1');
      expect(plan.totalWeight, closeTo(100, 1e-9));
      expect(plan.viaChanges, 1);
      expect(
        plan.destinationNodeId,
        isNot('B2'),
        reason:
            'B2 (110) só seria admissível com tolerância calculada '
            'sobre o próprio approach, não sobre o mínimo global',
      );
    });

    test('expositor sem nenhum ponto de aproximação não gera rota', () async {
      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origem('O'),
        destination: expositor('EXP_INEXISTENTE'),
      );

      expect(
        result,
        isA<RecommendedRouteUnavailable>().having(
          (r) => r.reason,
          'reason',
          RecommendedRouteUnavailableReason.destinationNotRoutable,
        ),
      );
    });

    test('origem cujo nó não existe no grafo não gera rota', () async {
      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origem('NAO|EXISTE'),
        destination: expositor('EXP_T1'),
      );

      expect(
        result,
        isA<RecommendedRouteUnavailable>().having(
          (r) => r.reason,
          'reason',
          RecommendedRouteUnavailableReason.originNotInGraph,
        ),
      );
    });

    test('origem de tipo errado é erro de programação, não estado de UI', () {
      expect(
        () => service.plan(
          graph: graph,
          catalog: catalog,
          origin: expositor('EXP_T1'),
          destination: expositor('EXP_T2'),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('Multigrafo: a aresta exata do plano chega às instruções', () {
    late Database db;
    late PlaceCatalog catalog;
    late NavigableGraph graph;

    setUpAll(() async {
      // Duas arestas paralelas entre O e o destino, com vias diferentes e
      // pesos diferentes: só a de peso 10 é admissível (limite 10,2).
      graph = NavigableGraph(
        nodes: [
          const GraphNode(
            id: 'O',
            name: 'O',
            x: 0,
            y: 0,
            type: GraphNodeType.crossing,
          ),
          const GraphNode(
            id: 'D',
            name: 'Estande paralelo',
            x: 10,
            y: 0,
            type: GraphNodeType.exhibitorAccess,
          ),
        ],
        edges: [
          // A PRIMEIRA aresta paralela é deliberadamente a ERRADA: quem
          // reconstruísse a rota pegando "a primeira aresta entre O e D"
          // acabaria com a Avenida A (peso 12), que está fora do limite.
          const GraphEdge(
            nodeAId: 'O',
            nodeBId: 'D',
            weight: 12,
            type: GraphEdgeType.corridor,
            via: 'Avenida A',
            direction: GraphEdgeDirection.bidirectional,
          ),
          const GraphEdge(
            nodeAId: 'O',
            nodeBId: 'D',
            weight: 10,
            type: GraphEdgeType.corridor,
            via: 'Rua 1',
            direction: GraphEdgeDirection.bidirectional,
          ),
        ],
      );

      db = await AppDatabase.open(inMemoryDatabasePath);
      final repository = GraphRepository(db);
      for (final node in graph.nodes) {
        await repository.insertNode(
          node,
          idExpositor: node.id == 'D' ? 'EXP_P' : null,
        );
      }
      catalog = PlaceCatalog(CatalogoRepository(db));
    });

    tearDownAll(() async => db.close());

    test('a instrução nomeia a via da aresta escolhida, não a da primeira '
        'paralela disponível', () async {
      // O cenário só é significativo se as paralelas existirem mesmo — e
      // se a primeira delas NÃO for a que o roteador deve escolher.
      final paralelas = graph.edgesFrom('O').toList();
      expect(paralelas, hasLength(2));
      expect(paralelas.map((e) => e.via).toSet(), {'Rua 1', 'Avenida A'});
      expect(
        paralelas.first.via,
        'Avenida A',
        reason: 'a armadilha do teste: a primeira aresta é a errada',
      );
      expect(paralelas.first.weight, 12);

      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origem('O'),
        destination: const Place(
          id: 'expositor:EXP_P',
          type: PlaceType.expositor,
          displayName: 'Estande Paralelo',
          technicalId: 'EXP_P',
        ),
      );

      final found = result as RecommendedRouteFound;

      // Expectativas explícitas sobre a aresta escolhida, escritas a
      // partir do desenho do grafo: Dmin = 10 (Rua 1), limite = 10,2 —
      // a Avenida A (12) está fora.
      expect(found.plan.edges, hasLength(1));
      expect(found.plan.edges.single.via, 'Rua 1');
      expect(found.plan.edges.single.weight, 10);
      expect(found.plan.totalWeight, closeTo(10, 1e-9));

      // A aresta que chega ao gerador é estruturalmente a escolhida...
      final segmento = found.instructions.instructions.single.segmentEdges;
      expect(segmento, hasLength(1));
      expect(segmento.single.via, 'Rua 1');
      expect(segmento.single.weight, 10);
      // ...e, como verificação complementar, é o MESMO objeto — não uma
      // aresta reencontrada por par de nós.
      expect(
        identical(segmento.single, found.plan.edges.single),
        isTrue,
        reason: 'a instrução precisa usar a instância exata do plano',
      );

      // E o texto depende dessa via: pegar "a primeira aresta entre O e
      // D" nomearia "Avenida A" aqui e este teste falharia.
      expect(found.instructionTexts.single, contains('Rua 1'));
      expect(found.instructionTexts.single, isNot(contains('Avenida A')));
    });
  });

  // ------------------------------------------------------------------
  // Base real da ABCasa
  // ------------------------------------------------------------------
  group('Base real da ABCasa', () {
    late Database db;
    late PlaceCatalog catalog;
    late NavigableGraph graph;

    String read(String name) =>
        File('assets/base_espacial/$name').readAsStringSync();

    setUpAll(() async {
      final load = const BaseEspacialLoader().loadFromContents(
        nodesCsv: read('nos.csv'),
        edgesCsv: read('arestas.csv'),
        edgeGeometryCsv: read('arestas_geometria.csv'),
        expositoresCsv: read('expositores.csv'),
        poisCsv: read('pois.csv'),
        referenciasCsv: read('referencias_ponto.csv'),
      );
      expect(load.isValid, isTrue, reason: load.report.format());

      db = await AppDatabase.open(inMemoryDatabasePath);
      await BaseEspacialImporter(db).import(load);
      catalog = PlaceCatalog(CatalogoRepository(db));
      graph = await GraphRepository(db).loadGraph();
    });

    tearDownAll(() async => db.close());

    test('a referência escolhida pelo usuário resolve para o nó de origem — '
        'a UI nunca fornece id técnico', () async {
      // `P|PA0001` é o nó da referência PA0001 (EXP001), conhecido da
      // inspeção de referencias_ponto.csv/nos.csv.
      final origin = await catalog.placeById('referencia:P|PA0001');
      final destination = await catalog.placeById('wc:WC001');
      expect(origin, isNotNull);
      expect(destination, isNotNull);

      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origin!,
        destination: destination!,
      );

      final found = result as RecommendedRouteFound;
      expect(found.plan.path.first.id, 'P|PA0001');
      // O que o usuário vê é o rótulo amigável, não o id do nó.
      expect(origin.displayName, isNot(contains('|')));
      expect(origin.displayName, isNot(contains('PA0001')));
    });

    test('POI/banheiro roteável produz rota até o nó do catálogo', () async {
      final origin = await catalog.placeById('referencia:P|PA0003');
      final destination = await catalog.placeById('wc:WC001');

      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origin!,
        destination: destination!,
      );

      final found = result as RecommendedRouteFound;
      // `W|WC001` é o nó do WC001 em nos.csv — âncora independente.
      expect(found.plan.destinationNodeId, 'W|WC001');
      expect(found.plan.path.last.id, 'W|WC001');
      expect(found.instructionTexts, isNotEmpty);
    });

    test('POI catalog-only (WC033) não fabrica nó nem rota', () async {
      final origin = await catalog.placeById('referencia:P|PA0001');
      final destination = await catalog.placeById('wc:WC033');
      expect(destination, isNotNull, reason: 'existe no catálogo');

      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origin!,
        destination: destination!,
      );

      expect(
        result,
        isA<RecommendedRouteUnavailable>().having(
          (r) => r.reason,
          'reason',
          RecommendedRouteUnavailableReason.destinationNotRoutable,
        ),
      );
    });

    test('expositor com vários approaches: todos entram na busca e o ponto '
        'final vem do resultado global', () async {
      // EXP201 tem 7 pontos de aproximação em nos.csv — o maior número
      // da base atual (característica desta edição, não invariante).
      final approaches = await catalog.approachNodeIdsOfExpositor('EXP201');
      expect(approaches, hasLength(7));

      final spy = _CapturingRouter();
      final origin = await catalog.placeById('referencia:P|PA0001');
      final destination = await catalog.placeById('expositor:EXP201');

      final result = await RecommendedRouteService(router: spy).plan(
        graph: graph,
        catalog: catalog,
        origin: origin!,
        destination: destination!,
      );

      expect(spy.calls, 1);
      expect(spy.lastDestinationIds, approaches);

      final found = result as RecommendedRouteFound;
      expect(approaches, contains(found.plan.destinationNodeId));

      // O ponto escolhido é admissível sob o limite global, e o limite
      // é 2% sobre o Dmin global — não sobre o approach escolhido.
      expect(
        found.plan.weightLimit,
        closeTo(found.plan.dminWeight * 1.02, 1e-9),
      );
      expect(found.plan.totalWeight, lessThanOrEqualTo(found.plan.weightLimit));

      // Dmin global conferido de forma independente: o menor peso entre
      // as rotas ótimas para cada approach isolado.
      const router = MulticriteriaRouter();
      final pesosIndividuais = <double>[];
      for (final approach in approaches) {
        final individual = router.findRoute(
          graph,
          originId: 'P|PA0001',
          destinationIds: {approach},
        );
        if (individual is RoutePlanFound) {
          pesosIndividuais.add(individual.dminWeight);
        }
      }
      expect(pesosIndividuais, isNotEmpty);
      final menorGlobal = pesosIndividuais.reduce((a, b) => a < b ? a : b);
      expect(found.plan.dminWeight, closeTo(menorGlobal, 1e-6));
    });

    test('rota real produz instruções pelo pipeline da Fase 3, com nome '
        'amigável e sem id técnico', () async {
      final origin = await catalog.placeById('referencia:P|PA0003');
      final destination = await catalog.placeById('expositor:EXP001');
      expect(destination!.displayName, '3UD PLASTIC');

      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origin!,
        destination: destination,
      );

      final found = result as RecommendedRouteFound;
      final plan = found.plan;
      final instructions = found.instructions.instructions;

      // Invariante estrutural da Fase 3, escrita de forma independente:
      // uma instrução por trecho de via.
      expect(instructions, hasLength(plan.viaChanges + 1));
      expect(found.instructionTexts, hasLength(instructions.length));

      // A primeira frase nomeia a via da PRIMEIRA aresta do plano — dado
      // que vem do plano, não do renderer.
      expect(
        found.instructionTexts.first,
        startsWith('Siga pela ${plan.edges.first.via}'),
      );

      // A última frase fecha no nome amigável do destino.
      expect(found.instructionTexts.last, contains('3UD PLASTIC'));
      expect(instructions.last.endsAtDestination, isTrue);

      // Nenhum id técnico e nenhuma distância física no texto.
      for (final text in found.instructionTexts) {
        expect(text, isNot(contains('|')));
        expect(text, isNot(contains('EXP001')));
        expect(text, isNot(contains('PA0')));
        expect(text.toLowerCase(), isNot(contains('metro')));
        expect(text.toLowerCase(), isNot(contains(' km')));
      }

      // Cada aresta que chega às instruções é a instância exata do
      // plano, na ordem — sem reconstrução por par de nós.
      final doPlano = plan.edges;
      final dasInstrucoes = [
        for (final instruction in instructions) ...instruction.segmentEdges,
      ];
      expect(dasInstrucoes, hasLength(doPlano.length));
      for (var i = 0; i < doPlano.length; i++) {
        expect(
          identical(dasInstrucoes[i], doPlano[i]),
          isTrue,
          reason: 'aresta $i',
        );
      }
    });

    test('origem e destino no mesmo ponto: rota de custo zero, sem instruções '
        'inventadas', () async {
      // PA0001 é um dos pontos de aproximação do próprio EXP001: a
      // origem já está no destino.
      final approaches = await catalog.approachNodeIdsOfExpositor('EXP001');
      expect(approaches, contains('P|PA0001'));

      final origin = await catalog.placeById('referencia:P|PA0001');
      final destination = await catalog.placeById('expositor:EXP001');

      final result = await service.plan(
        graph: graph,
        catalog: catalog,
        origin: origin!,
        destination: destination!,
      );

      final found = result as RecommendedRouteFound;
      expect(found.arrivesWithoutMoving, isTrue);
      expect(found.plan.totalWeight, 0);
      expect(found.plan.edges, isEmpty);
      expect(found.plan.destinationNodeId, 'P|PA0001');
      expect(found.instructionTexts, isEmpty);
    });
  });
}

/// Espia os argumentos entregues ao roteador e delega para o roteador real.
///
/// Serve para provar *o que* a orquestração manda para a Fase 2 — nunca
/// para substituir o algoritmo.
class _CapturingRouter extends MulticriteriaRouter {
  int calls = 0;
  String? lastOriginId;
  Set<String>? lastDestinationIds;

  @override
  RoutePlanResult findRoute(
    NavigableGraph graph, {
    required String originId,
    required Set<String> destinationIds,
  }) {
    calls++;
    lastOriginId = originId;
    lastDestinationIds = destinationIds;
    return super.findRoute(
      graph,
      originId: originId,
      destinationIds: destinationIds,
    );
  }
}
