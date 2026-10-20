import 'dart:io';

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
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/planta_oracle.dart';

/// Fase 5.1C.2 — eixos do Anexo Oeste (`tool/geometry_campaign/lote_f51c2.json`),
/// pelo pipeline real do app. Coordenadas em IMAGEM (+y para baixo), como na
/// planta e no manifesto; as faixas de piso vêm de medidas na planta
/// (registradas no manifesto) — a imagem não é dependência deste teste.
///
/// NÃO VALIDADO fisicamente: pendente de revisão, APK certificado e teste no
/// Android.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late BaseEspacialLoadResult load;
  late NavigableGraph graph;
  late PlaceCatalog catalog;
  late MapFrame frame;
  const router = MulticriteriaRouter();

  setUpAll(() async {
    String read(String n) => File('assets/base_espacial/$n').readAsStringSync();
    load = const BaseEspacialLoader().loadFromContents(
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
  List<MapPoint> geo(String id) =>
      [for (final p in aresta(id).geometry) frame.projectDomain(p.x, p.y)];

  // Nós de cada eixo e o y novo (imagem).
  const rua1 = [
    'X|Rua 1|Avenida D', 'X|Rua 1|Avenida E', 'X|Rua 1|Avenida F',
    'P|PA0287', 'P|PA0704', 'P|PA0747', 'P|PA0872',
  ];
  const rua7 = [
    'X|Rua 7|Avenida A', 'X|Rua 7|Avenida B', 'X|Rua 7|Avenida C',
    'X|Rua 7|Avenida D', 'X|Rua 7|Avenida E', 'X|Rua 7|Avenida F',
    'I|POI031',
    'P|PA0395', 'P|PA0706', 'P|PA0486', 'P|PA0021', 'P|PA0698', 'P|PA0068',
    'P|PA0426', 'P|PA0200', 'P|PA0788', 'P|PA0524', 'P|PA0763', 'P|PA0078',
  ];
  const rua9 = [
    'X|Rua 9|Avenida D', 'X|Rua 9|Avenida E', 'I|POI009', 'I|POI010',
    'P|PA0794',
  ];
  final eixos = {
    for (final id in rua1) id: 2795.0,
    for (final id in rua7) id: 1808.0,
    for (final id in rua9) id: 1380.0,
  };

  /// Bloco sul do Food Truck Park (branco na planta).
  const foodTruck = PlantaRect('Food Truck Park', 280, 1406, 663, 1571);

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

  bool ortogonal(List<MapPoint> pts) {
    for (var i = 1; i < pts.length; i++) {
      if (pts[i].x != pts[i - 1].x && pts[i].y != pts[i - 1].y) return false;
    }
    return true;
  }

  double l1(List<MapPoint> pts) {
    var s = 0.0;
    for (var i = 1; i < pts.length; i++) {
      s += (pts[i].x - pts[i - 1].x).abs() + (pts[i].y - pts[i - 1].y).abs();
    }
    return s;
  }

  group('A. três eixos no centro do piso real', () {
    test('Rua 1 em 2795, Rua 7 em 1808, Rua 9 do anexo em 1380 (só y muda)',
        () {
      for (final MapEntry(key: id, value: y) in eixos.entries) {
        expect(naPlanta(id).y, y, reason: id);
      }
      // x preservado nos cruzamentos.
      expect(naPlanta('X|Rua 1|Avenida E').x, 649);
      expect(naPlanta('X|Rua 7|Avenida A').x, 110);
      expect(naPlanta('X|Rua 9|Avenida D').x, 510);
    });

    test('fronteiras com o pavilhão e eixos corretos ficam onde estavam', () {
      expect(naPlanta('X|Rua 7|Avenida G'), const MapPoint(1030, 1826));
      expect(naPlanta('X|Rua 9|Avenida G'), const MapPoint(1030, 1411));
      expect(naPlanta('X|Rua 9|Avenida H'), const MapPoint(1204, 1411));
      expect(naPlanta('X|Rua 7|Avenida H').y, 1869);
      expect(naPlanta('X|Rua 2|Avenida D').y, 2730);
      expect(naPlanta('X|Rua 6|Avenida D').y, 2041);
      // Pontos fora do eixo (C.3/C.4) não acompanham.
      for (final id in [
        'P|PA0069', 'P|PA0202', 'P|PA0764', 'P|PA0790', // y 1618,5
        'P|PA0182', 'P|PA0301', 'P|PA0849', // Rua 7 F–G, y 1826
      ]) {
        expect(naPlanta(id).y, anyOf(1618.5, 1826), reason: id);
      }
      expect(naPlanta('I|POI029'), const MapPoint(387, 2775));
    });

    test('nenhum nó abaixo da Rua 1 corrigida: maxImageY = 2795', () {
      expect(frame.transform.maxImageY, 2795);
    });
  });

  group('B. degraus e pesos', () {
    test('Rua 7: degrau pela Avenida F; Rua 9: degrau pela Avenida G', () {
      for (final id in ['E0155', 'E0656', 'E0893', 'E1983']) {
        expect(geo(id), const [MapPoint(800, 1826)], reason: id);
      }
      for (final id in ['E0024', 'E1874']) {
        expect(geo(id), const [MapPoint(1030, 1380)], reason: id);
      }
      expect(aresta('E0155').weight, 248);
      expect(aresta('E0024').weight, 412);
    });

    test('toda aresta que toca um eixo é ortogonal e tem peso = L1 do '
        'percurso (exceto acessos de POI de peso 1, mantidos)', () {
      const pesoUm = {'E2103', 'E2104', 'E2105', 'E2106', 'E2125', 'E2126', 'E2127'};
      final tocadas = graph.edges.where((e) =>
          eixos.containsKey(e.nodeAId) || eixos.containsKey(e.nodeBId));
      expect(tocadas.length, greaterThan(90));
      for (final e in tocadas) {
        final pts = linha(e);
        expect(ortogonal(pts), isTrue, reason: '${e.id} $pts');
        if (pesoUm.contains(e.id)) {
          expect(e.weight, 1, reason: e.id);
        } else {
          expect(e.weight, closeTo(l1(pts), 1e-9), reason: e.id);
        }
      }
    });

    test('CORREIOS: E2122 sai, E2142 pela Avenida C (peso L1 143)', () {
      expect(graph.edges.map((e) => e.id), isNot(contains('E2122')));
      final e = aresta('E2142');
      expect({e.nodeAId, e.nodeBId}, {'I|POI029', 'X|Rua 1|Avenida D'});
      expect(e.type, GraphEdgeType.accessPoi);
      expect(e.weight, 143);
      expect(geo('E2142'), const [MapPoint(387, 2795)]);
    });

    test('LILY DESIGN (E1866): só o peso muda; o ponto fica', () {
      final e = aresta('E1866');
      expect({e.nodeAId, e.nodeBId}, {'P|PA0790', 'X|Rua 9|Avenida E'});
      expect(e.weight, 238.5);
      expect(naPlanta('P|PA0790'), const MapPoint(649, 1618.5));
    });
  });

  group('C. Food Truck Park: só a passagem Rua 9 ↔ Avenida D', () {
    test('E0186 preservada: reta pela Avenida D, peso 428', () {
      final e = aresta('E0186');
      expect({e.nodeAId, e.nodeBId}, {'X|Rua 7|Avenida D', 'X|Rua 9|Avenida D'});
      expect(e.weight, 428);
      expect(e.type, GraphEdgeType.corridor);
      expect(e.via, 'Avenida D');
      expect(e.geometry, isEmpty);
      expect(linha(e).map((p) => p.x).toSet(), {510});
      // Rua 9 × D fica no piso da Rua 9, diante da face norte do bloco.
      expect(naPlanta('X|Rua 9|Avenida D').y, lessThan(foodTruck.minY));
    });

    test('o bloco só é atravessado pela reta da Avenida D (x 510) — a E0186 e '
        'os acessos de EMPÓRIO/WINMAX pela mesma passagem — e pelas duas '
        'entradas fantasmas pela "Avenida E", já existentes (F5.1C.3)', () {
      final cruzam = {
        for (final e in graph.edges)
          if (PlantaOracle.linhaCruza(linha(e), foodTruck)) e.id!,
      };
      expect(cruzam, {'E0186', 'E0429', 'E0695', 'E1816', 'E1866'});
      for (final id in ['E0186', 'E0429', 'E0695']) {
        expect(linha(aresta(id)).map((p) => p.x).toSet(), {510}, reason: id);
      }
      // As fantasmas (GRILLO, LILY) descem por x 649: pendência da F5.1C.3.
      for (final id in ['E1816', 'E1866']) {
        expect(linha(aresta(id)).map((p) => p.x).toSet(), {649}, reason: id);
      }
    });
  });

  group('D. invariantes e conectividade', () {
    test('1.100 nós, 2.112 arestas, 163 cruzamentos selecionáveis', () {
      expect(graph.nodes, hasLength(1100));
      expect(graph.edges, hasLength(2112));
      final selecionaveis = graph.nodes.where((n) =>
          n.type == GraphNodeType.crossing &&
          (n.rua ?? '').isNotEmpty &&
          (n.avenida ?? '').isNotEmpty);
      expect(selecionaveis, hasLength(163));
      for (final e in graph.edges) {
        expect(e.direction, GraphEdgeDirection.bidirectional, reason: e.id);
      }
    });

    test('dos cruzamentos dos eixos e das fronteiras, todo expositor é '
        'alcançável', () {
      final expositorDe = {
        for (final r in load.nodes)
          if (r.idExpositor != null) r.id: r.idExpositor!,
      };
      final porExpositor = <String, Set<String>>{};
      for (final n in graph.nodes) {
        if (n.type == GraphNodeType.exhibitorAccess) {
          porExpositor.putIfAbsent(expositorDe[n.id]!, () => {}).add(n.id);
        }
      }
      expect(porExpositor, hasLength(372));
      final origens = [
        for (final id in eixos.keys)
          if (id.startsWith('X|')) id,
        'X|Rua 7|Avenida G', 'X|Rua 9|Avenida G',
      ];
      expect(origens, hasLength(13));
      for (final o in origens) {
        for (final destinos in porExpositor.values) {
          expect(
            router.findRoute(graph, originId: o, destinationIds: destinos),
            isA<RoutePlanFound>(),
            reason: '$o → $destinos',
          );
        }
      }
    });
  });

  group('E. casos do teste no Android (pelo serviço real)', () {
    test('Rua 9 × H → Rua 9 × D: entra no anexo pela abertura (y 1380) e '
        'desce pela Avenida G', () async {
      final r = await planeja(
        await cruzamento('Rua 9', 'Avenida H'),
        await cruzamento('Rua 9', 'Avenida D'),
      );
      expect(r.plan.edges.map((e) => e.id), containsAll(['E0024', 'E0023']));
      for (final e in r.plan.edges) {
        expect(PlantaOracle.linhaCruza(linha(e), foodTruck), isFalse, reason: e.id);
      }
    });

    test('Rua 7 × D → LUNNE IMPORT: atravessa o Food Truck Park pela E0186',
        () async {
      final r = await planeja(
        await cruzamento('Rua 7', 'Avenida D'),
        expositor('EXP330', 'LUNNE IMPORT'),
      );
      expect(r.plan.edges.map((e) => e.id).first, 'E0186');
      expect(r.plan.destinationNodeId, 'P|PA0794');
    });

    test('Rua 7 × H → SMO IMPORTADORA: Rua 7 do anexo com degrau na '
        'Avenida F', () async {
      final r = await planeja(
        await cruzamento('Rua 7', 'Avenida H'),
        expositor('EXP170', 'SMO IMPORTADORA'),
      );
      expect(r.plan.edges.map((e) => e.id), containsAll(['E0155', 'E0154']));
      expect(r.plan.destinationNodeId, 'P|PA0395');
      expect(r.plan.totalWeight, 1082);
    });

    test('Rua 1 × D → ESTRELA D\'AGUA: Rua 1 fora da Sala VIP', () async {
      final r = await planeja(
        await cruzamento('Rua 1', 'Avenida D'),
        expositor('EXP311', "ESTRELA D'AGUA"),
      );
      expect(r.plan.destinationNodeId, 'P|PA0747');
      for (final e in r.plan.edges) {
        expect(linha(e).every((p) => p.y == 2795), isTrue, reason: e.id);
      }
    });

    test('Rua 10 × G → BONATTO PRESENTES: chega ao PA0704 — ponto em trecho '
        'errado JÁ EXISTENTE, prioridade da F5.1C.3; NÃO é chegada validada',
        () async {
      // Sentinela da exposição prevista no planejamento: este teste deve
      // mudar quando a F5.1C.3 corrigir o PA0704.
      final r = await planeja(
        await cruzamento('Rua 10', 'Avenida G'),
        expositor('EXP292', 'BONATTO PRESENTES'),
      );
      expect(r.plan.destinationNodeId, 'P|PA0704');
      expect(naPlanta('P|PA0704'), const MapPoint(579.5, 2795));
    });
  });
}
