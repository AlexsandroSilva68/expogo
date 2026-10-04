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
import 'package:expogo/domain/graph/edge_length.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/stand_side.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/routing/routing_constants.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/planta_oracle.dart';

/// Fase 5.1A (Anexo Oeste: Rua 4 e Rua 5 entre as Avenidas C e F) na base
/// operacional, pelo pipeline real do app. Coordenadas em IMAGEM (+y para
/// baixo), como na planta e no manifesto
/// `tool/geometry_campaign/lote_f51a.json`. As regiões vêm do oráculo
/// medido na planta (`test/support/planta_oracle.dart`) — a imagem não é
/// dependência deste teste.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late PlaceCatalog catalog;
  late MapFrame frame;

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

  /// A aresta como o app a desenha: pontas + traçado, na planta.
  List<MapPoint> linha(GraphEdge e) => [
    naPlanta(e.nodeAId),
    for (final p in e.geometry) frame.projectDomain(p.x, p.y),
    naPlanta(e.nodeBId),
  ];

  const avenidasX = {'C': 387.0, 'D': 510.0, 'E': 649.0, 'F': 800.0};

  /// Arestas da Rua 4 e da Rua 5 com as duas pontas entre as Avenidas C e F.
  List<GraphEdge> doRecorte() => graph.edges.where((e) {
    if (e.via != 'Rua 4' && e.via != 'Rua 5') return false;
    return [e.nodeAId, e.nodeBId].every((id) {
      final x = naPlanta(id).x;
      return x >= 387 && x <= 800;
    });
  }).toList();

  const pontosRua5 = {
    'PA0346': 417.8,
    'PA0348': 417.8,
    'PA0142': 479.2,
    'PA0562': 479.2,
    'PA0688': 544.8,
    'PA0440': 579.5,
    'PA0769': 614.2,
    'PA0178': 686.8,
    'PA0468': 686.8,
    'PA0190': 762.2,
    'PA0588': 762.2,
  };
  const pontosRua4 = {
    'PA0437': 448.5,
    'PA0830': 448.5,
    'PA0089': 544.8,
    'PA0107': 579.5,
    'PA0328': 614.2,
    'PA0168': 686.8,
    'PA0795': 686.8,
    'PA0353': 724.5,
    'PA0884': 724.5,
    'PA0058': 762.2,
    'PA0245': 762.2,
  };
  const tracadoF51a = {'E0267', 'E0647', 'E0672', 'E0921', 'E1226', 'E1466'};

  group('dados do lote', () {
    test('cruzamentos: Rua 5 em y 2230 (C, D, E) e Rua 4 em y 2434 (C a F); '
        'Rua 5 × F fica no nível do salão principal', () {
      for (final a in ['C', 'D', 'E']) {
        expect(
          naPlanta('X|Rua 5|Avenida $a'),
          MapPoint(avenidasX[a]!, 2230),
          reason: a,
        );
      }
      for (final a in ['C', 'D', 'E', 'F']) {
        expect(
          naPlanta('X|Rua 4|Avenida $a'),
          MapPoint(avenidasX[a]!, 2434),
          reason: a,
        );
      }
      expect(naPlanta('X|Rua 5|Avenida F'), const MapPoint(800, 2160));
      expect(
        PlantaOracle.rua5FG.contains(naPlanta('X|Rua 5|Avenida F')),
        isTrue,
      );
    });

    test('Rua 6 e Rua 3 do anexo, já certas na planta, não se movem', () {
      for (final a in ['C', 'D', 'E', 'F']) {
        expect(naPlanta('X|Rua 6|Avenida $a'), MapPoint(avenidasX[a]!, 2041));
        expect(naPlanta('X|Rua 3|Avenida $a'), MapPoint(avenidasX[a]!, 2552));
      }
    });

    test('as avenidas não se movem: todo cruzamento das Avenidas C a F '
        'continua no eixo x da avenida', () {
      for (final n in graph.nodes.where((n) => n.id.startsWith('X|'))) {
        final av = n.id.split('|').last;
        for (final entry in avenidasX.entries) {
          if (av == 'Avenida ${entry.key}') {
            expect(naPlanta(n.id).x, entry.value, reason: n.id);
          }
        }
      }
    });

    test('22 pontos de aproximação acompanham a via; x inalterado', () {
      pontosRua5.forEach(
        (p, x) => expect(naPlanta('P|$p'), MapPoint(x, 2230), reason: p),
      );
      pontosRua4.forEach(
        (p, x) => expect(naPlanta('P|$p'), MapPoint(x, 2434), reason: p),
      );
    });

    test('os pontos movidos continuam ligados à própria via', () {
      for (final (pontos, via) in [
        (pontosRua5, 'Rua 5'),
        (pontosRua4, 'Rua 4'),
      ]) {
        for (final p in pontos.keys) {
          final arestas = graph.edgesFrom('P|$p').toList();
          expect(arestas, isNotEmpty, reason: p);
          for (final e in arestas) {
            expect(e.via, via, reason: '${e.id} de $p');
          }
        }
      }
    });

    test('o Controle de acesso Sudoeste continua no cruzamento Rua 4 × '
        'Avenida F', () {
      expect(naPlanta('C|CTR003'), naPlanta('X|Rua 4|Avenida F'));
    });

    test('retidos e casos fora do escopo intactos', () {
      const intactos = {
        'P|PA0029': MapPoint(1169, 2041), // retido
        'P|PA0666': MapPoint(1538, 2041),
        'P|PA0786': MapPoint(1538, 2041),
        'P|PA0315': MapPoint(1538, 2380),
      };
      intactos.forEach((id, p) => expect(naPlanta(id), p, reason: id));
    });
  });

  group('geometria contra a planta (oráculo medido)', () {
    test('as arestas da Rua 4 e da Rua 5 do recorte ficam na circulação e não '
        'cruzam nenhum quarteirão de stands', () {
      final recorte = doRecorte();
      expect(recorte, hasLength(51));
      for (final e in recorte) {
        final l = linha(e);
        expect(
          PlantaOracle.linhaDentro(l, [
            PlantaOracle.rua5Anexo,
            PlantaOracle.rua4Anexo,
            PlantaOracle.avenidaFAnexo,
            PlantaOracle.avenidaCAnexo,
          ]),
          isTrue,
          reason: '${e.id} $l',
        );
        for (final q in PlantaOracle.quarteiroesAnexo) {
          expect(
            PlantaOracle.linhaCruza(l, q),
            isFalse,
            reason: '${e.id} × $q',
          );
        }
      }
    });

    test('o degrau da Rua 5 sobe pela Avenida F, não corta quarteirão', () {
      for (final id in tracadoF51a.difference({'E0921'})) {
        final e = graph.edges.singleWhere((e) => e.id == id);
        expect(e.geometry.map((p) => frame.projectDomain(p.x, p.y)), [
          const MapPoint(800, 2230),
        ], reason: id);
        expect(linha(e).last, const MapPoint(800, 2160), reason: id);
      }
      final e0921 = graph.edges.singleWhere((e) => e.id == 'E0921');
      expect(linha(e0921), const [
        MapPoint(1538, 2380),
        MapPoint(800, 2380),
        MapPoint(800, 2434),
      ]);
    });

    test('nenhuma aresta incidente aos nós do lote fica diagonal', () {
      final movidos = {
        for (final a in ['C', 'D', 'E']) 'X|Rua 5|Avenida $a',
        for (final a in ['C', 'D', 'E', 'F']) 'X|Rua 4|Avenida $a',
        for (final p in [...pontosRua5.keys, ...pontosRua4.keys]) 'P|$p',
        'C|CTR003',
      };
      final incidentes = graph.edges.where(
        (e) =>
            movidos.contains(e.nodeAId) ||
            movidos.contains(e.nodeBId) ||
            tracadoF51a.contains(e.id),
      );
      expect(incidentes, hasLength(108));
      for (final e in incidentes) {
        final l = linha(e);
        for (var i = 1; i < l.length; i++) {
          expect(
            l[i - 1].x == l[i].x || l[i - 1].y == l[i].y,
            isTrue,
            reason: '${e.id} $l',
          );
        }
      }
    });

    test('sem a correção (y 2160 / 2380), a Rua 5 e a Rua 4 cortariam os '
        'quarteirões — o oráculo detecta o defeito que o lote corrige', () {
      for (final y in [2160.0, 2380.0]) {
        final antiga = [MapPoint(387, y), MapPoint(800, y)];
        expect(
          PlantaOracle.quarteiroesAnexo.any(
            (q) => PlantaOracle.linhaCruza(antiga, q),
          ),
          isTrue,
          reason: 'y $y',
        );
      }
    });

    test('pesos: L1 do percurso físico nas arestas da campanha; os três fora '
        'da regra L1 mantêm o peso da baseline', () {
      const pesoMantido = {'E2059', 'E2117', 'E2118'};
      for (final e in doRecorte().where((e) => !pesoMantido.contains(e.id))) {
        expect(
          e.weight,
          closeTo(
            edgeL1Length(
              e,
              graph.nodeById(e.nodeAId)!,
              graph.nodeById(e.nodeBId)!,
            ),
            1e-9,
          ),
          reason: e.id,
        );
      }
      expect(
        {
          for (final id in [...tracadoF51a, 'E0189', 'E0190', 'E0129', 'E0128'])
            id: graph.edges.singleWhere((e) => e.id == id).weight,
        },
        {
          'E0267': 221.0,
          'E0647': 183.2,
          'E1226': 183.2,
          'E0672': 107.8,
          'E1466': 107.8,
          'E0921': 792.0,
          'E0189': 204.0,
          'E0190': 189.0,
          'E0129': 274.0,
          'E0128': 118.0,
        },
      );
      for (final id in pesoMantido) {
        expect(
          graph.edges.singleWhere((e) => e.id == id).weight,
          1.0,
          reason: id,
        );
      }
    });
  });

  // Oráculo do Anexo Oeste: o caso do teste físico ("Siga pela Avenida C até
  // a Rua 5."). BELA FLOR (Avenida C, entre a Rua 7 e a Rua 6) → HWJ. Antes
  // da F5.1A: mesmos nós, arestas, checkpoints e frases, custo 453,7 e a
  // linha em y 2160, por dentro dos stands; depois, custo 523,7 (+70: a Rua 5
  // está 70 unidades mais ao sul) e a linha no corredor.
  group('oráculo BELA FLOR (Avenida C) → HWJ', () {
    late RecommendedRouteFound r;
    setUpAll(() async {
      r = await const RecommendedRouteService().plan(
        graph: graph,
        catalog: catalog,
        origin: const Place(
          id: 'referencia:P|PA0023',
          type: PlaceType.referencePoint,
          displayName: 'P|PA0023',
          technicalId: 'P|PA0023',
        ),
        destination: const Place(
          id: 'expositor:EXP320',
          type: PlaceType.expositor,
          displayName: 'HWJ',
          technicalId: 'EXP320',
        ),
      ) as RecommendedRouteFound;
    });

    test('acesso, custo, nós, arestas e checkpoints', () {
      final p = r.plan;
      expect(p.destinationNodeId, 'P|PA0769');
      expect(p.totalWeight, closeTo(523.7, 1e-9));
      expect(p.path.map((n) => n.id), [
        'P|PA0023',
        'X|Rua 6|Avenida C',
        'X|Rua 5|Avenida C',
        'X|Rua 5|Avenida D',
        'P|PA0769',
      ]);
      expect(p.edges.map((e) => e.id), ['E0339', 'E0190', 'E0265', 'E1825']);
      expect(r.instructions.checkpoints.map((c) => c.node.id), [
        'P|PA0023',
        'X|Rua 5|Avenida C',
        'P|PA0769',
      ]);
    });

    test('frases exatas e lado do stand', () {
      expect(r.instructionTexts, [
        'Siga pela Avenida C até a Rua 5.',
        'Vire à esquerda e siga pela Rua 5 até HWJ. O stand fica à sua '
            'direita.',
      ]);
      expect(r.arrivalStandSide, StandSide.right);
    });

    test('a rota desenhada é a do corredor e não cruza quarteirão', () {
      final l = RouteMapGeometry.fromPlan(r.plan, frame).polyline;
      expect(l, const [
        MapPoint(387, 1933.5),
        MapPoint(387, 2041),
        MapPoint(387, 2230),
        MapPoint(510, 2230),
        MapPoint(614.2, 2230),
      ]);
      for (final q in PlantaOracle.quarteiroesAnexo) {
        expect(PlantaOracle.linhaCruza(l, q), isFalse, reason: '$q');
      }
    });

    test(
      'estável: o outro acesso de HWJ (Avenida E) fica fora da tolerância',
      () {
        // Custos REAIS, pelo roteador de produção sobre o mesmo grafo: Dmin
        // é o da rota escolhida; o outro acesso de HWJ (P|PA0770, Avenida
        // E) precisa passar do limite admissível do roteador — não há
        // empate com a outra entrada.
        final dmin = r.plan.totalWeight;
        final alternativo = const MulticriteriaRouter().findRoute(
          graph,
          originId: 'P|PA0023',
          destinationIds: {'P|PA0770'},
        );
        expect(alternativo, isA<RoutePlanFound>());
        final custoAlternativo = (alternativo as RoutePlanFound).totalWeight;
        expect(dmin, closeTo(523.7, 1e-9));
        expect(custoAlternativo, closeTo(598.5, 1e-9));
        expect(
          custoAlternativo,
          greaterThan(dmin * RoutingConstants.viaToleranceFactor),
        );
      },
    );
  });
}
