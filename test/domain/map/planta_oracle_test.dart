import 'dart:io';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/planta_oracle.dart';

/// Oráculo independente da planta. As regiões vêm de medições fixadas na
/// planta oficial (`test/support/planta_oracle.dart`), nunca dos CSVs: o
/// que se confere aqui é a base operacional (pós-M2 + M3.2.3B) **contra**
/// a planta.
///
/// Até o M3.2.3A a sentinela confirmava o defeito (a rota da 5L cortava a
/// RIBEIRO E PAVANI); com o lote central da Rua 7 aplicado, a regressão é
/// exigida.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late MapFrame frame;

  setUpAll(() async {
    String read(String n) => File('assets/base_espacial/$n').readAsStringSync();
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      edgeGeometryCsv: read('arestas_geometria.csv'),
    );
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    final repo = GraphRepository(db);
    graph = await repo.loadGraph();
    frame = MapFrame.abcasa(
        SpatialCoordinateTransform(maxImageY: (await repo.readMaxImageY())!));
  });

  tearDownAll(() async => db.close());

  /// Linha de UMA aresta, na planta, pelo mesmo motor do mapa.
  List<MapPoint> linhaDaAresta(String id) {
    final e = graph.edges.singleWhere((e) => e.id == id);
    final a = graph.nodeById(e.nodeAId)!, b = graph.nodeById(e.nodeBId)!;
    return RouteMapGeometry.fromPlan(
      RoutePlanFound(
        path: [a, b],
        edges: [e],
        totalWeight: e.weight,
        viaChanges: 0,
        destinationNodeId: b.id,
        dminWeight: e.weight,
        weightLimit: e.weight * 1.02,
      ),
      frame,
    ).polyline;
  }

  MapPoint ponto(String nodeId) => frame.project(graph.nodeById(nodeId)!);

  test('as regiões do oráculo são coerentes entre si (planta + planilha)', () {
    const o = PlantaOracle.rua7Central;
    // RIBEIRO acima do corredor; 5L e NATUARTE abaixo dele.
    expect(PlantaOracle.ribeiro.maxY, lessThanOrEqualTo(o.minY));
    expect(PlantaOracle.cincoL.minY, greaterThanOrEqualTo(o.maxY));
    // Ordem da fileira (planilha validada): NATUARTE a oeste da 5L.
    expect(PlantaOracle.natuarte.maxX, lessThanOrEqualTo(PlantaOracle.cincoL.minX));
    // A 5L fica entre a Avenida K e a Avenida L.
    expect(PlantaOracle.cincoL.maxX, lessThanOrEqualTo(PlantaOracle.avenidaL.minX));
    // CROMUS dos dois lados do corredor central; ALUMÍNIO e LEHAVÍ dos dois
    // lados da faixa N–O.
    expect(PlantaOracle.cromusNorte.maxY, lessThan(o.minY));
    expect(PlantaOracle.cromusSul.minY, greaterThan(o.maxY));
    expect(PlantaOracle.aluminio.maxY, lessThan(PlantaOracle.rua7NO.minY));
    expect(PlantaOracle.lehavi.minY, greaterThan(PlantaOracle.rua7NO.maxY));
  });

  test('segmentoCruza / linhaCruza / linhaDentro', () {
    const r = PlantaRect('r', 10, 10, 20, 20);
    expect(PlantaOracle.segmentoCruza(const MapPoint(0, 15), const MapPoint(30, 15), r), isTrue);
    expect(PlantaOracle.segmentoCruza(const MapPoint(0, 25), const MapPoint(30, 25), r), isFalse);
    expect(PlantaOracle.linhaCruza(const [MapPoint(0, 0), MapPoint(0, 30), MapPoint(15, 30)], r), isFalse);
    expect(PlantaOracle.linhaCruza(const [MapPoint(15, 15)], r), isTrue);
    expect(PlantaOracle.linhaDentro(const [MapPoint(10, 12), MapPoint(20, 12)], [r]), isTrue);
    expect(PlantaOracle.linhaDentro(const [MapPoint(10, 12), MapPoint(25, 12)], [r]), isFalse);
  });

  group('5L TREVISAN (3UD, Rua 11)', () {
    late RoutePlanFound plan;
    late List<MapPoint> linha;
    setUpAll(() {
      plan = const MulticriteriaRouter().findRoute(graph,
          originId: 'P|PA0001',
          destinationIds: {'P|PA0207', 'P|PA0208'}) as RoutePlanFound;
      linha = RouteMapGeometry.fromPlan(plan, frame).polyline;
    });

    test('a rota não atravessa a RIBEIRO E PAVANI', () {
      expect(PlantaOracle.linhaCruza(linha, PlantaOracle.ribeiro), isFalse);
    });

    test('desce a Avenida L e segue pelo corredor real da Rua 7', () {
      final iL = plan.path.indexWhere((n) => n.id == 'X|Rua 7|Avenida L');
      final g = RouteMapGeometry.fromPlan(plan, frame);
      final trecho = g.polyline.sublist(g.nodePolylineIndices[iL - 1]);
      expect(
          PlantaOracle.linhaDentro(
              trecho, [PlantaOracle.avenidaL, PlantaOracle.rua7Central]),
          isTrue,
          reason: '$trecho');
    });

    test('termina no corredor, em frente à 5L (não à NATUARTE)', () {
      expect(PlantaOracle.rua7Central.contains(linha.last), isTrue);
      expect(linha.last.x,
          inInclusiveRange(PlantaOracle.cincoL.minX, PlantaOracle.cincoL.maxX));
      expect(linha.last.x, greaterThan(PlantaOracle.natuarte.maxX));
      expect(plan.destinationNodeId, 'P|PA0207');
    });
  });

  test('os 7 cruzamentos e os 17 PAs da Rua 7 central ficam no corredor', () {
    for (final a in 'HIJKLMN'.split('')) {
      expect(PlantaOracle.rua7Central.contains(ponto('X|Rua 7|Avenida $a')),
          isTrue,
          reason: a);
    }
    for (final p in const [
      'PA0260', 'PA0496', 'PA0060', 'PA0632', 'PA0630', 'PA0049', 'PA0874',
      'PA0559', 'PA0602', 'PA0593', 'PA0155', 'PA0207', 'PA0249', 'PA0263',
      'PA0542', 'PA0433', 'PA0628',
    ]) {
      expect(PlantaOracle.rua7Central.contains(ponto('P|$p')), isTrue, reason: p);
    }
  });

  test('G→H (E0156): desce pela Avenida G e segue no corredor, sem cortar '
      'a CROMUS', () {
    final l = linhaDaAresta('E0156');
    expect(
        PlantaOracle.linhaDentro(
            l, [PlantaOracle.avenidaG, PlantaOracle.rua7Central]),
        isTrue,
        reason: '$l');
    expect(PlantaOracle.linhaCruza(l, PlantaOracle.cromusNorte), isFalse);
    expect(PlantaOracle.linhaCruza(l, PlantaOracle.cromusSul), isFalse);
  });

  test('CROMUS → G (E0811, E1281): Rua 7 e depois Avenida G, sem cortar o '
      'stand', () {
    for (final id in ['E0811', 'E1281']) {
      final l = linhaDaAresta(id);
      expect(
          PlantaOracle.linhaDentro(
              l, [PlantaOracle.rua7Central, PlantaOracle.avenidaG]),
          isTrue,
          reason: '$id $l');
      expect(PlantaOracle.linhaCruza(l, PlantaOracle.cromusNorte), isFalse, reason: id);
      expect(PlantaOracle.linhaCruza(l, PlantaOracle.cromusSul), isFalse, reason: id);
      // A reta antiga (sem traçado) atravessaria o stand: o traçado é o que
      // evita isso.
      expect(l.length, 3, reason: id);
    }
  });

  test('N→O e acessos do ALUMÍNIO e da LEHAVÍ: só na circulação validada',
      () {
    for (final id in ['E0163', 'E0723', 'E0724', 'E1857', 'E1858']) {
      final l = linhaDaAresta(id);
      expect(
          PlantaOracle.linhaDentro(l, [
            PlantaOracle.rua7NO,
            PlantaOracle.avenidaN,
            PlantaOracle.avenidaO,
          ]),
          isTrue,
          reason: '$id $l');
      expect(PlantaOracle.linhaCruza(l, PlantaOracle.aluminio), isFalse, reason: id);
      expect(PlantaOracle.linhaCruza(l, PlantaOracle.lehavi), isFalse, reason: id);
    }
  });

  test('PA0216 e PA0785: na faixa N–O, em frente aos dois stands', () {
    for (final p in ['P|PA0216', 'P|PA0785']) {
      final q = ponto(p);
      expect(PlantaOracle.rua7NO.contains(q), isTrue, reason: p);
      expect(q.x, inInclusiveRange(PlantaOracle.aluminio.minX, PlantaOracle.aluminio.maxX));
      expect(q.x, inInclusiveRange(PlantaOracle.lehavi.minX, PlantaOracle.lehavi.maxX));
    }
  });

  test('nenhuma aresta com traçado corta os stands medidos', () {
    final stands = [
      PlantaOracle.ribeiro, PlantaOracle.cincoL, PlantaOracle.natuarte,
      PlantaOracle.cromusNorte, PlantaOracle.cromusSul,
      PlantaOracle.aluminio, PlantaOracle.lehavi,
    ];
    final comTracado =
        graph.edges.where((e) => e.geometry.isNotEmpty).map((e) => e.id!).toList();
    // F5.1C.2: + degraus da Rua 7 pela Avenida F (E0155, E0656, E0893,
    // E1983) e da Rua 9 pela Avenida G (E0024, E1874), e a E2142 (CORREIOS).
    expect(comTracado..sort(), [
      'E0024', 'E0091', 'E0155', 'E0156', 'E0163', 'E0267', 'E0647', 'E0656',
      'E0672', 'E0697', 'E0721', 'E0723', 'E0811', 'E0893', 'E0921', 'E1049',
      'E1102', 'E1103', 'E1226', 'E1281', 'E1466', 'E1652', 'E1653', 'E1857',
      'E1874', 'E1983', 'E2010', 'E2139', 'E2142',
    ]);
    for (final id in comTracado) {
      for (final s in stands) {
        expect(PlantaOracle.linhaCruza(linhaDaAresta(id), s), isFalse,
            reason: '$id × $s');
      }
    }
  });

  test('sem traçado, os acessos da CROMUS atravessariam o stand (o oráculo '
      'detecta o defeito que o traçado corrige)', () {
    for (final id in ['E0811', 'E1281']) {
      final e = graph.edges.singleWhere((e) => e.id == id);
      final reta = [
        frame.project(graph.nodeById(e.nodeAId)!),
        frame.project(graph.nodeById(e.nodeBId)!),
      ];
      expect(PlantaOracle.linhaCruza(reta, PlantaOracle.cromusNorte), isTrue,
          reason: id);
    }
  });

  test('o traçado chega ao domínio como EdgeGeometryPoint', () {
    // Desde a F5.1B.1 nenhum traçado da base tem mais de um ponto: a E0054
    // (dois pontos, F5.1B) terminava no falso cruzamento Rua 15 × R e saiu; a
    // passagem NIX/CLEAN é reta entre dois nós próprios. Exemplo: o gancho da
    // E2010 (TT BRASIL), do eixo da Rua 9 à fachada norte, um canto.
    final e = graph.edges.singleWhere((e) => e.id == 'E2010');
    expect(e.geometry, everyElement(isA<EdgeGeometryPoint>()));
    expect(e.geometry, hasLength(1));
  });
}
