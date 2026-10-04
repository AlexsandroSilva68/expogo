/// Regressão da correção do acesso da GS INTERNACIONAL pela Rua 8
/// (`P|PA0302`), sobre a **base real**.
///
/// Problema reproduzido no aparelho: pela Rua 8 a rota parava no meio do
/// quarteirão entre a Avenida H e a Avenida G, em frente à TUUT, e o texto
/// dizia que a GS ficava "antes da Avenida G". A validação humana da planta
/// fechou a localização: o acesso fica no fim da Rua 8, no encontro com a
/// Avenida G, com a GS de frente para quem chega, do outro lado da avenida.
///
/// Correção (só de base espacial): o PA0302 passou a ocupar a coordenada do
/// cruzamento `X|Rua 8|Avenida G`, ligado a ele por duas arestas de peso 1 —
/// uma na Rua 8 e outra na Avenida G —, o mesmo padrão dos POIs sentados em
/// cruzamentos (o Água e Café, `I|POI003`). Chegar pela Rua 8 ou pela
/// Avenida G já é chegar: nenhuma das duas cria mudança de via artificial.
///
/// As rotas saem do `MulticriteriaRouter` de verdade; os textos, do gerador
/// e do renderer reais.
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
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

  const gsRua8 = 'P|PA0302';
  const gsRua7 = 'P|PA0301';
  const gsAvenidaG = 'P|PA0300';
  const rua8AvenidaG = 'X|Rua 8|Avenida G';
  const gs = 'GS INTERNACIONAL';

  /// Todos os pontos de aproximação da GS, lidos do grafo — o destino é o
  /// expositor inteiro, como na tela, e quem escolhe o ponto é o roteador.
  Set<String> gsApproaches() => {
        for (final node in graph.nodes)
          if (node.type == GraphNodeType.exhibitorAccess && node.name == gs)
            node.id,
      };

  RoutePlanFound route(String originId, Set<String> destinationIds) {
    final result = router.findRoute(
      graph,
      originId: originId,
      destinationIds: destinationIds,
    );
    expect(result, isA<RoutePlanFound>(), reason: '$originId -> $destinationIds');
    return result as RoutePlanFound;
  }

  List<String> textsOf(RoutePlanFound plan) => renderer.renderAll(
        generator.generate(plan).instructions,
        graph: graph,
        destinationLabel: gs,
      );

  void printRoute(String title, RoutePlanFound plan, List<String> texts) {
    // ignore: avoid_print
    print('\n=== $title ===');
    // ignore: avoid_print
    print('destino: ${plan.destinationNodeId} | mudanças: ${plan.viaChanges}');
    // ignore: avoid_print
    print('caminho: ${plan.path.map((n) => n.id).join(' -> ')}');
    // ignore: avoid_print
    print('vias: ${plan.edges.map((e) => e.via).join(' -> ')}');
    for (var i = 0; i < texts.length; i++) {
      // ignore: avoid_print
      print('  ${i + 1}. ${texts[i]}');
    }
  }

  test('a GS tem exatamente os três pontos conhecidos', () {
    expect(gsApproaches(), {gsAvenidaG, gsRua7, gsRua8});
  });

  group('topologia do PA0302', () {
    test('ocupa a coordenada do cruzamento Rua 8 × Avenida G', () {
      final ponto = graph.nodeById(gsRua8)!;
      final cruzamento = graph.nodeById(rua8AvenidaG)!;

      expect(ponto.x, cruzamento.x);
      expect(ponto.y, cruzamento.y);
      // O conceito do ponto não mudou: continua sendo o acesso pela Rua 8.
      expect(ponto.type, GraphNodeType.exhibitorAccess);
      expect(ponto.rua, 'Rua 8');
    });

    test('duas arestas de peso 1 para o cruzamento, uma por via', () {
      final arestas = graph.edgesFrom(gsRua8);

      expect(arestas, hasLength(2));
      for (final aresta in arestas) {
        expect(aresta.otherNode(gsRua8), rua8AvenidaG);
        expect(aresta.weight, 1);
        expect(aresta.type, GraphEdgeType.access);
        expect(aresta.direction, GraphEdgeDirection.bidirectional);
      }
      expect(arestas.map((e) => e.via).toSet(), {'Rua 8', 'Avenida G'});
    });

    test('não existe mais ligação com a Avenida H', () {
      final vizinhos =
          graph.edgesFrom(gsRua8).map((e) => e.otherNode(gsRua8)).toSet();
      expect(vizinhos, isNot(contains('X|Rua 8|Avenida H')));
    });
  });

  group('chegada pela Rua 8', () {
    test('Rua 8 × Avenida I: para no cruzamento com a Avenida G, sem '
        'continuação falsa', () {
      final plan = route('X|Rua 8|Avenida I', gsApproaches());
      final texts = textsOf(plan);
      printRoute('Rua 8 × Avenida I -> GS', plan, texts);

      expect(plan.destinationNodeId, gsRua8);
      expect(plan.path.map((n) => n.id), contains(rua8AvenidaG));
      expect(plan.path.last.id, gsRua8);
      // Rua 8 do começo ao fim: a chegada não inventa mudança de via.
      expect(plan.viaChanges, 0);
      expect(plan.viaSequence, ['Rua 8']);

      expect(texts, hasLength(1));
      final texto = texts.single;
      expect(texto, contains(gs));
      expect(texto, contains('no cruzamento com a Avenida G'));
      // A GS não fica no quarteirão H–G nem além da Avenida G pela Rua 8.
      expect(texto, isNot(contains('antes da Avenida G')));
      expect(texto, isNot(contains('depois da Avenida G')));
      expect(texto, isNot(contains('Continue pela Rua 8')));
    });

    test('Rua 8 × Avenida H: mesma chegada, no cruzamento', () {
      final plan = route('X|Rua 8|Avenida H', gsApproaches());
      final texts = textsOf(plan);
      printRoute('Rua 8 × Avenida H -> GS', plan, texts);

      expect(plan.destinationNodeId, gsRua8);
      expect(plan.viaChanges, 0);
      expect(texts.single, contains('no cruzamento com a Avenida G'));
      expect(texts.single, isNot(contains('antes da Avenida G')));
    });
  });

  test('chegada pela Avenida G (Rua 9 × Avenida G): nenhuma mudança '
      'artificial para a Rua 8', () {
    final plan = route('X|Rua 9|Avenida G', gsApproaches());
    final texts = textsOf(plan);
    printRoute('Rua 9 × Avenida G -> GS', plan, texts);

    expect(plan.destinationNodeId, gsRua8);
    // A última aresta percorrida é a da Avenida G, não a da Rua 8.
    expect(plan.edges.last.via, 'Avenida G');
    expect(plan.viaChanges, 0);
    expect(plan.viaSequence, ['Avenida G']);

    // Um único trecho: nada de "Continue pela Rua 8" num passo de
    // comprimento zero depois de já ter chegado.
    expect(texts, hasLength(1));
    final texto = texts.single;
    expect(texto, contains(gs));
    expect(texto, contains('no cruzamento com a Rua 8'));
    expect(texto, isNot(contains('pela Rua 8')));
    expect(texto, isNot(contains('na Rua 8')));
  });

  group('acessos pela Rua 7 e pela Avenida G continuam intactos', () {
    test('Rua 7 × Avenida F → PA0301 (acesso pela Rua 7)', () {
      final plan = route('X|Rua 7|Avenida F', gsApproaches());
      final texts = textsOf(plan);
      printRoute('Rua 7 × Avenida F -> GS', plan, texts);

      expect(plan.destinationNodeId, gsRua7);
      expect(plan.viaSequence, ['Rua 7']);
    });

    test('Rua 7 × Avenida G → PA0300 (acesso pela Avenida G)', () {
      final plan = route('X|Rua 7|Avenida G', gsApproaches());
      final texts = textsOf(plan);
      printRoute('Rua 7 × Avenida G -> GS', plan, texts);

      expect(plan.destinationNodeId, gsAvenidaG);
      expect(plan.viaSequence, ['Avenida G']);
    });

    test('Rua 7 × Avenida H → PA0300, sem desviar pela Rua 8', () {
      final plan = route('X|Rua 7|Avenida H', gsApproaches());
      final texts = textsOf(plan);
      printRoute('Rua 7 × Avenida H -> GS', plan, texts);

      expect(plan.destinationNodeId, gsAvenidaG);
      expect(plan.viaSequence, ['Rua 7', 'Avenida G']);
      expect(plan.path.map((n) => n.id), isNot(contains(gsRua8)));
      expect(texts, hasLength(2));
      // Modelo por ponto de decisão (M3.2): a etapa termina na Avenida G.
      expect(texts.first, contains('até a Avenida G'));
      expect(texts.last, contains(gs));
      expect(texts.last, isNot(contains('pela Rua 8')));
    });
  });

  test('PA0302 nunca é nó intermediário de rota para outro destino', () {
    // Estrutural: o único vizinho é o próprio cruzamento. Qualquer caminho
    // que entrasse no PA0302 teria de voltar ao mesmo nó — nunca é atalho
    // entre vias, apesar das duas arestas.
    final vizinhos =
        graph.edgesFrom(gsRua8).map((e) => e.otherNode(gsRua8)).toSet();
    expect(vizinhos, {rua8AvenidaG});

    // Comportamental: de todos os cruzamentos até destinos cuja rota passa
    // pela região do cruzamento Rua 8 × Avenida G.
    final destinos = <Set<String>>[
      {'P|PA0184', 'P|PA0185'}, // TUUT, Rua 8 e Avenida G
      {'P|PA0701', 'P|PA0702'}, // BIASA HOME, Rua 8 e Avenida G
      {'X|Rua 7|Avenida F'},
      {'X|Rua 9|Avenida G'},
    ];
    final origens = [
      for (final node in graph.nodes)
        if (node.type == GraphNodeType.crossing) node.id,
    ];
    expect(origens, isNotEmpty);

    var rotas = 0;
    for (final origem in origens) {
      for (final destino in destinos) {
        if (destino.contains(origem)) continue;
        final result = router.findRoute(
          graph,
          originId: origem,
          destinationIds: destino,
        );
        if (result is! RoutePlanFound) continue;
        rotas++;
        final ids = result.path.map((n) => n.id).toList();
        expect(
          ids,
          isNot(contains(gsRua8)),
          reason: '$origem -> $destino passou pelo PA0302',
        );
      }
    }
    expect(rotas, greaterThan(origens.length * 3));
  });
}
