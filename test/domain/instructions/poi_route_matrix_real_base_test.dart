@Timeout(Duration(seconds: 180))
library;

import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';

/// Matriz de rotas reais até **todos** os POIs e banheiros com nó, a partir
/// de origens espalhadas pela feira (auditoria de 2026-11-15).
///
/// Invariantes conferidas para cada par origem × destino:
/// - a rota existe e termina exatamente no nó do POI;
/// - nenhum POI, banheiro ou controle de acesso aparece no meio do caminho
///   (são destino, não passagem — CLAUDE.md §7.3);
/// - a última instrução cita o destino; nenhuma instrução fala em metros,
///   minutos ou "perto de você".
///
/// Com `EXPOGO_AUDIT_PRINT=1` imprime as instruções, para revisão humana do
/// texto.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late List<List<String>> pois;
  const router = MulticriteriaRouter();
  const generator = RouteInstructionGenerator();
  const renderer = RouteInstructionRenderer();
  final printTexts = Platform.environment['EXPOGO_AUDIT_PRINT'] == '1';

  // Origens reais (pontos de aproximação), conferidas em nos.csv:
  // norte, centro, leste, oeste, sul e extremos.
  const origins = [
    'P|PA0001', // ZEEK — Rua 11 (leste)
    'P|PA0208', // 5L TREVISAN — Avenida L (centro-sul)
    'P|PA0005', // AD VELAS — Rua 9 (centro-oeste)
    'P|PA0746', // ESTRELA D'AGUA — Rua 2 (sudoeste)
  ];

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
    final rows = const CsvToListConverter(eol: '\n', shouldParseNumbers: false)
        .convert(File('assets/base_espacial/pois.csv')
            .readAsStringSync()
            .replaceAll('\r\n', '\n'));
    pois = rows.skip(1).where((r) => r.length > 2).map((r) => [
          for (final c in r) c.toString(),
        ]).toList();
  });

  tearDownAll(() async => db.close());

  String? nodeOf(String idPoi) {
    final id = (idPoi.startsWith('WC') ? 'W|' : 'I|') + idPoi;
    return graph.nodeById(id) == null ? null : id;
  }

  test('origens da matriz existem e são pontos de aproximação', () {
    for (final o in origins) {
      expect(graph.nodeById(o)?.type, GraphNodeType.exhibitorAccess, reason: o);
    }
  });

  test('toda rota até um POI/banheiro com nó termina nele, sem passar por '
      'outro POI, banheiro ou controle', () {
    const destinationOnly = {
      GraphNodeType.pointOfInterest,
      GraphNodeType.poiWc,
      GraphNodeType.accessControl,
    };
    var routes = 0;
    for (final poi in pois) {
      final node = nodeOf(poi[0]);
      if (node == null) continue;
      for (final origin in origins) {
        final result = router.findRoute(graph,
            originId: origin, destinationIds: {node});
        expect(result, isA<RoutePlanFound>(), reason: '$origin -> $node');
        final plan = result as RoutePlanFound;
        expect(plan.path.last.id, node, reason: '$origin -> $node termina no POI');
        for (final mid in plan.path.sublist(1, plan.path.length - 1)) {
          expect(destinationOnly.contains(mid.type), isFalse,
              reason: '$origin -> $node passa por ${mid.id}');
        }
        final texts = renderer.renderAll(
          generator.generate(plan).instructions,
          graph: graph,
          destinationLabel: poi[2],
        );
        expect(texts, isNotEmpty);
        expect(texts.last, contains(poi[2]), reason: '$origin -> $node: $texts');
        for (final t in texts) {
          expect(t, isNot(matches(RegExp(r'\bmetros?\b|\bminutos?\b|perto de você'))),
              reason: t);
        }
        if (printTexts && origin == origins.first) {
          // ignore: avoid_print
          print('${poi[0]} ${poi[2]}\n  ${texts.join('\n  ')}');
        }
        routes++;
      }
    }
    // 46 POIs/banheiros com nó (14 POIs + 32 banheiros) × 4 origens.
    expect(routes, 46 * origins.length);
  });

  List<String> textsTo(String origin, String node, String label) {
    final plan = router.findRoute(graph,
        originId: origin, destinationIds: {node}) as RoutePlanFound;
    return renderer.renderAll(generator.generate(plan).instructions,
        graph: graph, destinationLabel: label);
  }

  test('banheiro terminal: "até o fim" diz qual banheiro fica lá', () {
    expect(
      textsTo('P|PA0001', 'W|WC001', 'Banheiro — Rua 16 / Avenida K (oeste)'),
      [
        'Siga pela Rua 11 até a Avenida K.',
        'Vire à direita e siga pela Avenida K até o fim: '
            'Banheiro — Rua 16 / Avenida K (oeste).',
      ],
    );
  });

  test('acesso final em linha reta não nomeia a via perpendicular '
      'cadastrada no acesso (WC017 fica na própria Rua 11)', () {
    final texts =
        textsTo('P|PA0001', 'W|WC017', 'Banheiro — Rua 11 / Avenida J');
    expect(texts.last, 'Continue em frente até Banheiro — Rua 11 / Avenida J.');
    expect(texts.last, isNot(contains('Avenida K')));
  });
}
