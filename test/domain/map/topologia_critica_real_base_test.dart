import 'dart:io';

import 'package:csv/csv.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/recommended_route_service.dart';
import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/catalogo_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/data/repositories/place_catalog.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/edge_length.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/planta_oracle.dart';

/// Fase 5.1C.1 — topologia crítica (`tool/geometry_campaign/lote_f51c1.json`),
/// pelo pipeline real do app. Coordenadas em IMAGEM (+y para baixo), como na
/// planta e no manifesto. As regiões vêm de medidas na planta (registradas no
/// manifesto); a imagem não é dependência deste teste.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late PlaceCatalog catalog;
  late MapFrame frame;
  const router = MulticriteriaRouter();

  setUpAll(() async {
    String read(String n) => File('assets/base_espacial/$n').readAsStringSync();
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
      edgeGeometryCsv: read('arestas_geometria.csv'),
    );
    expect(load.isValid, isTrue, reason: load.report.format());
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    final repository = GraphRepository(db);
    graph = await repository.loadGraph();
    catalog = PlaceCatalog(CatalogoRepository(db));
    frame = MapFrame.abcasa(
      SpatialCoordinateTransform(
        maxImageY: (await repository.readMaxImageY())!,
      ),
    );
  });

  tearDownAll(() async => db.close());

  MapPoint naPlanta(String id) => frame.project(graph.nodeById(id)!);
  GraphEdge aresta(String id) => graph.edges.singleWhere((e) => e.id == id);
  List<MapPoint> linha(GraphEdge e) => [
    naPlanta(e.nodeAId),
    for (final p in e.geometry) frame.projectDomain(p.x, p.y),
    naPlanta(e.nodeBId),
  ];

  /// Bloco do WC entre as Avenidas J e K (branco de x 1532 a 1615, y 736 a 911).
  const wcJK = PlantaRect('WC entre J e K', 1532, 736, 1615, 911);

  /// JMD IMPORTS: coluna estreita sob a parede diagonal.
  const jmd = PlantaRect('JMD IMPORTS', 2505, 34, 2533, 295);

  const fimQ = 'X|Avenida Q|Fim norte';

  Future<RecommendedRouteFound> planeja(Place origem, Place destino) async =>
      await const RecommendedRouteService().plan(
        graph: graph,
        catalog: catalog,
        origin: origem,
        destination: destino,
      ) as RecommendedRouteFound;

  Place expositor(String id, String nome) => Place(
    id: 'expositor:$id',
    type: PlaceType.expositor,
    displayName: nome,
    technicalId: id,
  );

  Future<Place> cruzamento(String rua, String avenida) async =>
      (await catalog.crossingOf(rua: rua, avenida: avenida))!.asOriginPlace;

  group('A–C. Rua 12 entre J e K (o WC ocupa o quarteirão)', () {
    test('A. não há mais passagem direta Rua 12 × J – Rua 12 × K', () {
      const j = 'X|Rua 12|Avenida J', k = 'X|Rua 12|Avenida K';
      expect(graph.edges.map((e) => e.id), isNot(contains('E0068')));
      expect(
        graph.edges.where((e) => {e.nodeAId, e.nodeBId}.containsAll({j, k})),
        isEmpty,
      );
      // Os dois cruzamentos continuam válidos e selecionáveis.
      expect(graph.nodeById(j), isNotNull);
      expect(graph.nodeById(k), isNotNull);
      // Nenhuma linha da base atravessa o bloco do WC.
      for (final e in graph.edges) {
        expect(PlantaOracle.linhaCruza(linha(e), wcJK), isFalse, reason: e.id);
      }
    });

    test('B. de J a K a rota contorna pela Rua 13 ou pela Rua 11', () async {
      final r = await planeja(
        await cruzamento('Rua 12', 'Avenida J'),
        await cruzamento('Rua 12', 'Avenida K'),
      );
      final vias = r.plan.edges.map((e) => e.via).toSet();
      expect(vias.intersection({'Rua 13', 'Rua 11'}), hasLength(1));
      for (final e in r.plan.edges) {
        expect(PlantaOracle.linhaCruza(linha(e), wcJK), isFalse, reason: e.id);
      }
      // Contorno mínimo físico: sobe ou desce pela avenida, cruza o
      // quarteirão pela rua vizinha e volta pela outra avenida.
      expect(r.plan.totalWeight, 116 + 122 + 116);
    });

    test('C. ninguém fica desconectado: dos dois lados, todo expositor é '
        'alcançável', () {
      final expositores = <String, Set<String>>{};
      final linhas =
          const CsvToListConverter(
            eol: '\n',
            shouldParseNumbers: false,
          ).convert(
            File('assets/base_espacial/referencias_ponto.csv')
                .readAsStringSync()
                .replaceAll('\r\n', '\n')
                .trim(),
          );
      for (final c in linhas.skip(1)) {
        // id_no, id_ponto, id_expositor, ...
        expositores.putIfAbsent(c[2] as String, () => {}).add(c[0] as String);
      }
      expect(expositores, hasLength(372));
      for (final origem in ['X|Rua 12|Avenida J', 'X|Rua 12|Avenida K']) {
        for (final MapEntry(key: exp, value: pas) in expositores.entries) {
          expect(
            router.findRoute(graph, originId: origem, destinationIds: pas),
            isA<RoutePlanFound>(),
            reason: '$origem → $exp',
          );
        }
      }
    });
  });

  group('D–F. Rua 16, fim da Avenida Q e JMD', () {
    test('D. a Rua 16 não atravessa o JMD', () {
      for (final e in graph.edges) {
        expect(PlantaOracle.linhaCruza(linha(e), jmd), isFalse, reason: e.id);
      }
      for (final e in graph.edges.where((e) => e.via == 'Rua 16')) {
        for (final p in linha(e)) {
          expect(p.x, lessThan(jmd.minX), reason: '${e.id} $p');
        }
      }
      expect(
        graph.edges.map((e) => e.id).toSet().intersection({
          'E0139',
          'E0464',
          'E1503',
          'E1850',
        }),
        isEmpty,
      );
    });

    test('E. não existe mais o falso cruzamento Rua 16 × Avenida Q', () async {
      expect(graph.nodeById('X|Rua 16|Avenida Q'), isNull);
      expect(
        graph.nodes.where((n) => n.rua == 'Rua 16' && n.avenida == 'Avenida Q'),
        isEmpty,
      );
      expect(
        await catalog.crossingOf(rua: 'Rua 16', avenida: 'Avenida Q'),
        isNull,
      );
      // No lugar: o fim norte da Avenida Q, dentro do piso, só com a avenida
      // — não é cruzamento oferecido nem nomeado.
      final fim = graph.nodeById(fimQ)!;
      expect(fim.type, GraphNodeType.crossing);
      expect(fim.rua, isNull);
      expect(fim.avenida, 'Avenida Q');
      expect(naPlanta(fimQ), const MapPoint(2594, 320));
      final porRua = await catalog.crossingsByRua();
      final ids = {for (final l in porRua.values) ...l.map((c) => c.nodeId)};
      expect(ids, isNot(contains(fimQ)));
      expect(ids, hasLength(163));
      expect(graph.edgesFrom(fimQ).map((e) => e.id).toSet(), {
        'E2137', // Avenida Q desde a Rua 15
        'E2138', // GRUPO MB (Avenida Q), ponto não movido
        'E2139', // JMD pela Avenida Q
        'E2140', // WC007 (externo)
        'E2141', // WC008 (externo)
      });
      expect(aresta('E2137').via, 'Avenida Q');
      expect(aresta('E2137').weight, 413 - 320);
    });

    test('F. JMD pela Avenida Q: chega à face leste do próprio JMD', () async {
      final r = await planeja(
        await cruzamento('Rua 15', 'Avenida Q'),
        expositor('EXP324', 'JMD IMPORTS'),
      );
      expect(r.plan.destinationNodeId, 'P|PA0780');
      expect(r.plan.edges.map((e) => e.id), ['E2137', 'E2139']);
      final pa = naPlanta('P|PA0780');
      expect(pa, const MapPoint(2540, 285));
      expect(pa.x - jmd.maxX, 7); // a 7 px da face leste
      expect(pa.y, inInclusiveRange(jmd.minY, jmd.maxY));
      expect(
        await catalog.approachFacadeOf('P|PA0780'),
        'Leste (voltado para a Avenida Q)',
      );
      // O último trecho aponta para a face: frase neutra, sem lado.
      expect(r.instructionTexts, ['Siga pela Avenida Q até JMD IMPORTS.']);
      // Gancho ortogonal pelo triângulo de piso, sem atravessar stand.
      final l = linha(aresta('E2139'));
      expect(l, const [
        MapPoint(2540, 285),
        MapPoint(2560, 285),
        MapPoint(2560, 320),
        MapPoint(2594, 320),
      ]);
      expect(PlantaOracle.linhaCruza(l, jmd), isFalse);
      expect(
        aresta('E2139').weight,
        edgeL1Length(
          aresta('E2139'),
          graph.nodeById('P|PA0780')!,
          graph.nodeById(fimQ)!,
        ),
      );
    });

    test(
      'F. JMD pela Rua 16: chega a oeste do JMD, no fim da Rua 16',
      () async {
        final r = await planeja(
          await cruzamento('Rua 16', 'Avenida P'),
          expositor('EXP324', 'JMD IMPORTS'),
        );
        expect(r.plan.destinationNodeId, 'P|PA0781');
        expect(r.plan.edges.map((e) => e.id), ['E1849']);
        expect(naPlanta('P|PA0781').x, lessThan(jmd.minX));
        expect(graph.edgesFrom('P|PA0781').map((e) => e.id), ['E1849']);
      },
    );
  });

  group('G–H. CLINK IMPORT', () {
    test(
      'G. continua roteável de todos os cruzamentos selecionáveis',
      () async {
        final porRua = await catalog.crossingsByRua();
        var n = 0;
        for (final l in porRua.values) {
          for (final c in l) {
            final r = await planeja(
              c.asOriginPlace,
              expositor('EXP207', 'CLINK IMPORT'),
            );
            expect(r.plan.destinationNodeId, 'P|PA0490', reason: c.nodeId);
            n++;
          }
        }
        expect(n, 163);
      },
    );

    test('H. o acesso respeita a Rua 13 × R e a Rua 12 × R', () {
      expect(graph.edges.map((e) => e.id), isNot(contains('E1270')));
      expect(
        {
          for (final e in graph.edgesFrom('P|PA0490'))
            e.id: e.otherNode('P|PA0490'),
        },
        {'E2135': 'X|Rua 13|Avenida R', 'E2136': 'X|Rua 12|Avenida R'},
      );
      expect(aresta('E2135').weight, 740.5 - 681);
      expect(aresta('E2136').weight, 797 - 740.5);
      // Da Rua 14 × R, a rota passa pelo cruzamento da Rua 13 × R.
      final r = router.findRoute(
        graph,
        originId: 'X|Rua 14|Avenida R',
        destinationIds: {'P|PA0490'},
      ) as RoutePlanFound;
      expect(r.path.map((n) => n.id), contains('X|Rua 13|Avenida R'));
    });

    test('nenhuma aresta passa por cima de um cruzamento sem ligar a ele', () {
      final cruzamentos = graph.nodes
          .where((n) => n.type == GraphNodeType.crossing)
          .toList();
      final achadas = <String>{};
      for (final e in graph.edges) {
        final l = linha(e);
        for (var i = 1; i < l.length; i++) {
          final a = l[i - 1], b = l[i];
          for (final c in cruzamentos) {
            if (c.id == e.nodeAId || c.id == e.nodeBId) continue;
            final p = naPlanta(c.id);
            final dentro =
                (a.x == b.x &&
                    p.x == a.x &&
                    p.y > (a.y < b.y ? a.y : b.y) &&
                    p.y < (a.y > b.y ? a.y : b.y)) ||
                (a.y == b.y &&
                    p.y == a.y &&
                    p.x > (a.x < b.x ? a.x : b.x) &&
                    p.x < (a.x > b.x ? a.x : b.x));
            if (dentro) achadas.add('${e.id} ${c.id}');
          }
        }
      }
      // A E1270 (CLINK, por cima da Rua 13 × R) era a única.
      expect(achadas, isEmpty);
    });
  });
}
