/// Regressão da Etapa B: os 7 pontos de aproximação M1 com "T real"
/// confirmado na planta, sobre a **base real**.
///
/// Causa (recuperada do `grafo.py` original): quando a âncora do ponto era um
/// cruzamento, o gerador escolhia sempre o trecho de coordenada menor (oeste
/// nas ruas, norte nas avenidas). Nestes 7 a via termina na âncora do lado do
/// estande — o estande fica de frente para o fim da via — e o ponto tinha sido
/// jogado para o trecho do outro lado, em frente a outro expositor.
///
/// Correção, mesmo princípio da GS INTERNACIONAL (`P|PA0302`): o ponto passa a
/// ocupar a coordenada do cruzamento, continua sendo um nó próprio, e ganha
/// uma aresta ACESSO de peso 1 para cada via do cruzamento. Chegar por
/// qualquer das duas vias já é chegar: nenhuma mudança de via artificial.
///
/// Rotas do `MulticriteriaRouter` real; textos do gerador e do renderer reais.
@Timeout(Duration(seconds: 180))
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

/// Um caso M1 aplicado: ponto, cruzamento e origens que chegam por cada via.
class _Caso {
  final String ponto;
  final String rotulo;
  final String cruzamento;

  /// origem -> via pela qual a rota deve chegar ao cruzamento.
  final Map<String, String> chegadas;

  const _Caso(this.ponto, this.rotulo, this.cruzamento, this.chegadas);
}

const _casos = [
  _Caso('P|PA0725', 'CORTBRÁS', 'X|Rua 13|Avenida G', {
    'X|Rua 13|Avenida I': 'Rua 13',
    'X|Rua 14|Avenida G': 'Avenida G',
  }),
  _Caso('P|PA0726', 'CORTBRÁS', 'X|Rua 12|Avenida G', {
    'X|Rua 12|Avenida I': 'Rua 12',
    'X|Rua 11|Avenida G': 'Avenida G',
  }),
  _Caso('P|PA0244', 'BY FABIO DIAS', 'X|Rua 10|Avenida G', {
    'X|Rua 10|Avenida I': 'Rua 10',
    'X|Rua 11|Avenida G': 'Avenida G',
    'X|Rua 9|Avenida G': 'Avenida G',
  }),
  _Caso('P|PA0381', 'ROZAC', 'X|Rua 16|Avenida L', {
    'X|Rua 14|Avenida L': 'Avenida L',
    'X|Rua 16|Avenida J': 'Rua 16',
    'X|Rua 16|Avenida N': 'Rua 16',
  }),
  _Caso('P|PA0538', 'GP6 UTILIDADES', 'X|Rua 16|Avenida O', {
    'X|Rua 14|Avenida O': 'Avenida O',
    'X|Rua 16|Avenida M': 'Rua 16',
    // Desde a F5.1C.1 a Rua 16 termina no JMD, antes da Avenida Q (o
    // "Rua 16 × Avenida Q" ficava fora da parede e saiu): quem vem do leste
    // pela Rua 16 parte da Rua 16 × P.
    'X|Rua 16|Avenida P': 'Rua 16',
  }),
  _Caso('P|PA0206', 'ZEIN IMPORTADORA / ART HOUSE', 'X|Rua 4|Avenida Q', {
    'X|Rua 6|Avenida Q': 'Avenida Q',
    'X|Rua 4|Avenida O': 'Rua 4',
  }),
  _Caso('P|PA0779', 'INTERPONTE COMERCIAL', 'X|Rua 4|Avenida R', {
    'X|Rua 6|Avenida R': 'Avenida R',
    'X|Rua 4|Avenida P': 'Rua 4',
  }),
];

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

  RoutePlanFound route(String originId, Set<String> destinationIds) {
    final result = router.findRoute(
      graph,
      originId: originId,
      destinationIds: destinationIds,
    );
    expect(result, isA<RoutePlanFound>(), reason: '$originId -> $destinationIds');
    return result as RoutePlanFound;
  }

  List<String> textsOf(RoutePlanFound plan, String label) => renderer.renderAll(
        generator.generate(plan).instructions,
        graph: graph,
        destinationLabel: label,
      );

  Set<String> vizinhos(String id) =>
      graph.edgesFrom(id).map((e) => e.otherNode(id)).toSet();

  group('topologia dos 7 pontos', () {
    for (final caso in _casos) {
      test('${caso.ponto} (${caso.rotulo}) no ${caso.cruzamento}', () {
        final ponto = graph.nodeById(caso.ponto)!;
        final cruzamento = graph.nodeById(caso.cruzamento)!;

        // A) mesma coordenada do cruzamento
        expect(ponto.x, cruzamento.x);
        expect(ponto.y, cruzamento.y);
        // B) nós distintos: o ponto continua sendo um ponto de aproximação
        expect(ponto.id, isNot(cruzamento.id));
        expect(ponto.type, GraphNodeType.exhibitorAccess);
        expect(cruzamento.type, GraphNodeType.crossing);

        // C) e D) duas arestas ACESSO de peso 1, uma por via do cruzamento
        final arestas = graph.edgesFrom(caso.ponto);
        expect(arestas, hasLength(2));
        for (final aresta in arestas) {
          expect(aresta.otherNode(caso.ponto), caso.cruzamento);
          expect(aresta.weight, 1);
          expect(aresta.type, GraphEdgeType.access);
          expect(aresta.direction, GraphEdgeDirection.bidirectional);
        }
        expect(
          arestas.map((e) => e.via).toSet(),
          {cruzamento.rua, cruzamento.avenida},
        );
      });
    }
  });

  group('chegada por cada via do cruzamento', () {
    for (final caso in _casos) {
      for (final entry in caso.chegadas.entries) {
        final origem = entry.key;
        final viaChegada = entry.value;
        test('${caso.rotulo}: $origem chega pela $viaChegada', () {
          final plan = route(origem, {caso.ponto});
          final ids = plan.path.map((n) => n.id).toList();

          expect(plan.destinationNodeId, caso.ponto);
          expect(plan.viaChanges, 0,
              reason: '${caso.rotulo}: $origem -> ${caso.ponto} '
                  '(${plan.viaSequence.join(' > ')})');
          // último trecho: cruzamento -> ponto, pela via de chegada
          expect(ids[ids.length - 2], caso.cruzamento);
          expect(plan.edges.last.via, viaChegada);
          expect(plan.edges[plan.edges.length - 2].via, viaChegada,
              reason: 'a aresta de acesso não pode mudar de via');
          // sem ciclo e sem o ponto como passagem
          expect(ids.toSet(), hasLength(ids.length));
          expect(ids.sublist(1, ids.length - 1), isNot(contains(caso.ponto)));

          final cruzamento = graph.nodeById(caso.cruzamento)!;
          final outraVia = viaChegada == cruzamento.rua
              ? cruzamento.avenida!
              : cruzamento.rua!;
          final texts = textsOf(plan, caso.rotulo);
          // ignore: avoid_print
          print('${caso.rotulo} <- $origem | ${plan.viaSequence.join(' > ')} '
              '| mudanças ${plan.viaChanges}\n  ${texts.join('\n  ')}');
          expect(texts.last, contains(caso.rotulo));
          expect(texts.last, contains('no cruzamento com a $outraVia'));
          expect(texts.last, isNot(contains('Continue pela $outraVia')));
        });
      }
    }
  });

  test('E/F) os 7 pontos (e a GS) nunca são atalho nem passagem', () {
    final pontos = {for (final c in _casos) c.ponto, 'P|PA0302'};
    // Estrutural: o único vizinho de cada ponto é o próprio cruzamento, então
    // entrar nele só volta ao mesmo nó — não liga vias diferentes.
    for (final c in _casos) {
      expect(vizinhos(c.ponto), {c.cruzamento});
    }
    // Comportamental: todos os cruzamentos até destinos em volta dos 7.
    final destinos = <Set<String>>[
      {'X|Rua 11|Avenida H'},
      {'X|Rua 15|Avenida M'},
      {'X|Rua 6|Avenida R'},
      {'X|Rua 9|Avenida H'},
    ];
    for (final destino in destinos) {
      expect(graph.nodeById(destino.single), isNotNull, reason: '$destino');
    }
    final origens = [
      for (final n in graph.nodes)
        if (n.type == GraphNodeType.crossing) n.id,
    ];
    var rotas = 0;
    for (final origem in origens) {
      for (final destino in destinos) {
        if (destino.contains(origem)) continue;
        final result = router.findRoute(graph, originId: origem, destinationIds: destino);
        if (result is! RoutePlanFound) continue;
        rotas++;
        final ids = result.path.map((n) => n.id).toSet();
        expect(ids.intersection(pontos), isEmpty, reason: '$origem -> $destino');
      }
    }
    // toda origem alcança todo destino (menos quando origem == destino)
    expect(rotas, origens.length * destinos.length - destinos.length);
  });

  test('G/H) GP6 PA0539 e GP INOX PA0299 não foram tocados', () {
    expect(vizinhos('P|PA0539'), {'X|Rua 16|Avenida P', 'X|Rua 15|Avenida P'});
    expect(vizinhos('P|PA0299'), {'X|Rua 16|Avenida N', 'X|Rua 15|Avenida N'});
    for (final id in ['P|PA0539', 'P|PA0299']) {
      final n = graph.nodeById(id)!;
      final noCruzamento = graph.nodes.any(
          (c) => c.type == GraphNodeType.crossing && c.x == n.x && c.y == n.y);
      expect(noCruzamento, isFalse, reason: id);
    }
  });

  test('I) GS PA0302 continua no cruzamento Rua 8 × Avenida G', () {
    expect(vizinhos('P|PA0302'), {'X|Rua 8|Avenida G'});
    expect(graph.edgesFrom('P|PA0302').map((e) => e.via).toSet(),
        {'Rua 8', 'Avenida G'});
  });

  test('J) os 11 M2 do L0 estão no trecho confirmado pela validação humana '
      '(base oficial pós-L0)', () {
    // Lote canário L0 da Etapa C: cada ponto saiu do trecho vizinho gerado pelo
    // desempate defeituoso e foi para o trecho conferido na planta. Continua
    // um ponto de aproximação no meio do trecho (duas ACESSO na própria via),
    // nunca no cruzamento.
    const confirmados = {
      'P|PA0001': {'X|Rua 11|Avenida P', 'X|Rua 11|Avenida Q'},
      'P|PA0445': {'X|Rua 2|Avenida E', 'X|Rua 2|Avenida F'},
      'P|PA0468': {'X|Rua 5|Avenida E', 'X|Rua 5|Avenida F'},
      'P|PA0280': {'X|Rua 12|Avenida H', 'X|Rua 12|Avenida I'},
      'P|PA0517': {'X|Rua 15|Avenida P', 'X|Rua 15|Avenida Q'},
      'P|PA0621': {'X|Rua 4|Avenida P', 'X|Rua 4|Avenida Q'},
      'P|PA0003': {'X|Rua 6|Avenida Q', 'X|Rua 6|Avenida R'},
      'P|PA0501': {'X|Rua 11|Avenida J', 'X|Rua 10|Avenida J'},
      'P|PA0854': {'X|Rua 11|Avenida M', 'X|Rua 10|Avenida M'},
      'P|PA0394': {'X|Rua 10|Avenida Q', 'X|Rua 9|Avenida Q'},
      'P|PA0591': {'X|Rua 9|Avenida L', 'X|Rua 8|Avenida L'},
    };
    confirmados.forEach((ponto, esperado) {
      expect(vizinhos(ponto), esperado, reason: ponto);
      final arestas = graph.edgesFrom(ponto).toList();
      expect(arestas, hasLength(2), reason: ponto);
      final no = graph.nodeById(ponto)!;
      final via = no.rua ?? no.avenida;
      expect(arestas.every((e) => e.via == via), isTrue, reason: ponto);
    });
  });
}
