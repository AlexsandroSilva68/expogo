import 'dart:io';
import 'dart:math' as math;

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
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/routing/routing_constants.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/planta_oracle.dart';

/// Fase 5.1B (Ala Leste: Ruas 8, 7 e 4 entre as Avenidas O e R; Rua 15 entre
/// as Avenidas Q e R pelo vão NIX/CLEAN) na base operacional, pelo pipeline
/// real do app. Coordenadas em IMAGEM (+y para baixo), como na planta e no
/// manifesto `tool/geometry_campaign/lote_f51b.json` (e `lote_f51b1.json`,
/// as correções da validação física). As regiões vêm do
/// oráculo medido na planta (`test/support/planta_oracle.dart`) — a imagem
/// não é dependência deste teste.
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

  /// A aresta como o app a desenha: pontas + traçado, na planta.
  List<MapPoint> linha(GraphEdge e) => [
    naPlanta(e.nodeAId),
    for (final p in e.geometry) frame.projectDomain(p.x, p.y),
    naPlanta(e.nodeBId),
  ];

  bool ortogonal(List<MapPoint> l) {
    for (var i = 1; i < l.length; i++) {
      if (l[i - 1].x != l[i].x && l[i - 1].y != l[i].y) return false;
    }
    return true;
  }

  const avenidasX = {
    'N': 2135.0,
    'O': 2276.0,
    'P': 2381.0,
    'Q': 2594.0,
    'R': 2728.0,
  };
  const eixos = {'Rua 8': 1727.0, 'Rua 7': 1880.0, 'Rua 4': 2321.0};

  /// Arestas da Ala Leste entre a Rua 9 e a Rua 4 (as duas pontas a leste da
  /// Avenida N, inclusive).
  List<GraphEdge> daAlaLeste() => graph.edges.where((e) {
    return [e.nodeAId, e.nodeBId].every((id) {
      final p = naPlanta(id);
      return p.x >= 2135 && p.y >= 1411 && p.y <= 2342;
    });
  }).toList();

  Future<RecommendedRouteFound> rota(
    String origem,
    String expositor,
    String nome,
  ) async => await const RecommendedRouteService().plan(
    graph: graph,
    catalog: catalog,
    origin: Place(
      id: 'referencia:$origem',
      type: PlaceType.referencePoint,
      displayName: origem,
      technicalId: origem,
    ),
    destination: Place(
      id: 'expositor:$expositor',
      type: PlaceType.expositor,
      displayName: nome,
      technicalId: expositor,
    ),
  ) as RecommendedRouteFound;

  group('dados do lote', () {
    test('12 cruzamentos nos eixos medidos; x das avenidas preservado', () {
      eixos.forEach((rua, y) {
        for (final a in ['O', 'P', 'Q', 'R']) {
          expect(
            naPlanta('X|$rua|Avenida $a'),
            MapPoint(avenidasX[a]!, y),
            reason: '$rua × $a',
          );
        }
      });
    });

    test('fronteiras da Avenida N não se movem', () {
      expect(naPlanta('X|Rua 8|Avenida N'), const MapPoint(2135, 1665));
      expect(naPlanta('X|Rua 7|Avenida N'), const MapPoint(2135, 1869));
    });

    test(
      'todo cruzamento das Avenidas N a R continua no eixo x da avenida',
      () {
        for (final n in graph.nodes.where((n) => n.id.startsWith('X|'))) {
          final av = n.id.split('|').last;
          avenidasX.forEach((a, x) {
            if (av == 'Avenida $a') expect(naPlanta(n.id).x, x, reason: n.id);
          });
        }
      },
    );

    test('13 pontos de avenida da quadra Rua 8–Rua 7 no novo ponto médio', () {
      const quadra = {
        'PA0013',
        'PA0072',
        'PA0104',
        'PA0217',
        'PA0324',
        'PA0337',
        'PA0450',
        'PA0493',
        'PA0617',
        'PA0784',
        'PA0811',
        'PA0840',
        'PA0842',
      };
      for (final p in quadra) {
        final y = (eixos['Rua 8']! + eixos['Rua 7']!) / 2;
        // PA0784 (L&T) caía na fachada da SAKÕES; a F5.1B.1 o levou ao centro
        // da fachada da L&T ao sul da Rua 8 (1727–1760).
        if (p == 'PA0784') {
          expect(naPlanta('P|$p').y, 1743.5, reason: p);
          continue;
        }
        expect(naPlanta('P|$p').y, y, reason: p);
        expect(avenidasX.values, contains(naPlanta('P|$p').x), reason: p);
      }
    });

    test('pontos das ruas e o WC026 acompanham o eixo da rua', () {
      expect(naPlanta('W|WC026'), const MapPoint(2848, 1880));
      for (final n in graph.nodes.where((n) => n.id.startsWith('P|'))) {
        final p = naPlanta(n.id);
        if (p.x < 2135) continue;
        for (final antigo in [1665.0, 1826.0, 2380.0]) {
          expect(p.y, isNot(antigo), reason: '${n.id} ficou no nível antigo');
        }
      }
    });
  });

  group('acessos de esquina preservados (validação humana)', () {
    test('ZEIN: acesso pela Rua 4 e pela Avenida Q', () {
      expect(naPlanta('P|PA0206'), naPlanta('X|Rua 4|Avenida Q'));
      final vias = graph.edgesFrom('P|PA0206').map((e) => e.via).toSet();
      expect(vias, {'Rua 4', 'Avenida Q'});
      // Vindo do norte pela Avenida Q, o roteador chega pela própria avenida.
      final r = router.findRoute(
        graph,
        originId: 'X|Rua 6|Avenida Q',
        destinationIds: {'P|PA0205', 'P|PA0206'},
      ) as RoutePlanFound;
      expect(r.destinationNodeId, 'P|PA0206');
      expect(r.edges.map((e) => e.via).toSet(), {'Avenida Q'});
    });

    test('INTERPONTE: acesso pela Rua 4 e direto pela Avenida R', () {
      expect(naPlanta('P|PA0779'), naPlanta('X|Rua 4|Avenida R'));
      final vias = graph.edgesFrom('P|PA0779').map((e) => e.via).toSet();
      expect(vias, {'Rua 4', 'Avenida R'});
      final r = router.findRoute(
        graph,
        originId: 'X|Rua 6|Avenida R',
        destinationIds: {'P|PA0778', 'P|PA0779'},
      ) as RoutePlanFound;
      expect(r.destinationNodeId, 'P|PA0779');
      expect(r.edges.map((e) => e.via).toSet(), {'Avenida R'});
    });

    test('os quatro acessos empilhados mantêm o peso 1', () {
      for (final id in ['E0703', 'E0704', 'E1845', 'E1846']) {
        expect(aresta(id).weight, 1.0, reason: id);
      }
    });
  });

  group('geometria contra a planta (oráculo medido)', () {
    test('nenhuma aresta da Ala Leste cruza um quarteirão de stands', () {
      final leste = daAlaLeste();
      expect(leste.length, greaterThan(150));
      for (final e in leste) {
        for (final q in PlantaOracle.quarteiroesLeste) {
          expect(
            PlantaOracle.linhaCruza(linha(e), q),
            isFalse,
            reason: '${e.id} × $q',
          );
        }
      }
    });

    test('Ruas 8, 7 e 4 leste ficam na circulação medida', () {
      final ruas = daAlaLeste().where((e) => eixos.containsKey(e.via));
      expect(ruas, isNotEmpty);
      for (final e in ruas) {
        expect(
          PlantaOracle.linhaDentro(linha(e), [
            PlantaOracle.rua8Leste,
            PlantaOracle.rua8NO,
            PlantaOracle.rua7Leste,
            PlantaOracle.rua4Leste,
            PlantaOracle.rua7AlemR,
            PlantaOracle.rua4AlemR,
            PlantaOracle.avenidaNLeste,
            PlantaOracle.avenidaOLeste,
            PlantaOracle.avenidaPLeste,
            PlantaOracle.avenidaQLeste,
            PlantaOracle.avenidaRLeste,
          ]),
          isTrue,
          reason: '${e.id} ${linha(e)}',
        );
      }
    });

    test('avenidas O a R ficam dentro das colunas livres', () {
      for (final (a, r) in [
        ('O', PlantaOracle.avenidaOLeste),
        ('P', PlantaOracle.avenidaPLeste),
        ('Q', PlantaOracle.avenidaQLeste),
        ('R', PlantaOracle.avenidaRLeste),
      ]) {
        expect(
          r.minX <= avenidasX[a]! && avenidasX[a]! <= r.maxX,
          isTrue,
          reason: a,
        );
      }
    });

    test('transições N–O ortogonais, pela Avenida N', () {
      for (final id in ['E0091', 'E0697', 'E0721', 'E0163']) {
        final l = linha(aresta(id));
        expect(ortogonal(l), isTrue, reason: '$id $l');
        expect(l.any((p) => p.x == avenidasX['N']), isTrue, reason: id);
      }
      expect(
        aresta('E0091').geometry.map((p) => frame.projectDomain(p.x, p.y)),
        [const MapPoint(2135, 1727)],
      );
      expect(
        aresta('E0163').geometry.map((p) => frame.projectDomain(p.x, p.y)),
        [const MapPoint(2135, 1880)],
      );
      // O cruzamento O passou a ser o canto: os acessos PA0216/PA0785 a O
      // são retas e não têm mais traçado.
      expect(aresta('E0724').geometry, isEmpty);
      expect(aresta('E1858').geometry, isEmpty);
    });

    test('sem a correção (1665 / 1826 / 2380), as ruas cortariam os '
        'quarteirões — o oráculo detecta o defeito que o lote corrige', () {
      for (final y in [1665.0, 1826.0, 2380.0]) {
        final antiga = [MapPoint(2276, y), MapPoint(2728, y)];
        expect(
          PlantaOracle.quarteiroesLeste.any(
            (q) => PlantaOracle.linhaCruza(antiga, q),
          ),
          isTrue,
          reason: 'y $y',
        );
      }
    });

    test('pesos: L1 do percurso físico nas Ruas 8, 7 e 4 leste e nas '
        'transições', () {
      // Peso 1 com comprimento 0: os quatro acessos empilhados de ZEIN e
      // INTERPONTE (mantidos pelo lote), o WC027, empilhado em Rua 6 × R
      // desde antes do lote (exceção pré-existente, fora da F5.1B), e o
      // ponto Rua 8 da L&T no fim da Rua 8 (esquina da F5.1B.1, E1854).
      const pesoMantido = {
        'E0703',
        'E0704',
        'E1845',
        'E1846',
        'E2088',
        'E1854',
      };
      for (final e in daAlaLeste().where((e) => !pesoMantido.contains(e.id))) {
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
    });
  });

  // F5.1B (vão NIX/CLEAN) corrigida pela F5.1B.1 depois do teste no Android e
  // da reauditoria: na planta a Rua 15 termina na CLEAN TECH e NÃO cruza a
  // Avenida R. O falso cruzamento "Rua 15 × Avenida R" sai da base. A
  // passagem tem identidade própria — via "Passagem entre NIX HOUSE e CLEAN
  // TECH" — entre dois nós estruturais de circulação, sem avenida (não são
  // oferecidos como cruzamento nem nomeados nas instruções): a entrada, no
  // fim da Rua 15, e a saída, na Rua 14, ligada a oeste e a leste. A Avenida
  // R ao norte da Rua 14 é faixa sem saída (só o PA0254).
  group('Rua 15, passagem NIX/CLEAN e junção da Rua 14 (F5.1B.1)', () {
    const entrada = 'X|Rua 15|Passagem NIX-CLEAN';
    const juncao = 'X|Rua 14|Passagem NIX-CLEAN';
    const passagem = 'Passagem entre NIX HOUSE e CLEAN TECH';

    test('"Rua 15 × Avenida R" não existe no grafo', () {
      expect(graph.nodeById('X|Rua 15|Avenida R'), isNull);
      expect(
        graph.nodes.where((n) => n.rua == 'Rua 15' && n.avenida == 'Avenida R'),
        isEmpty,
      );
      // A Rua 15 continua representada até a Avenida Q.
      expect(naPlanta('X|Rua 15|Avenida Q'), const MapPoint(2594, 413));
    });

    test('seleção: "Rua 15 × Avenida R", a entrada e a saída da passagem não '
        'são cruzamentos oferecidos; os reais continuam', () async {
      final porRua = await catalog.crossingsByRua();
      final ids = {for (final l in porRua.values) ...l.map((c) => c.nodeId)};
      expect(ids, isNot(contains('X|Rua 15|Avenida R')));
      expect(ids, isNot(contains(entrada)));
      expect(ids, isNot(contains(juncao)));
      expect(
        await catalog.crossingOf(rua: 'Rua 15', avenida: 'Avenida R'),
        isNull,
      );
      expect(
        porRua['Rua 15']!.map((c) => c.avenida),
        isNot(contains('Avenida R')),
      );
      // Os cruzamentos reais vizinhos seguem selecionáveis.
      for (final (rua, av) in [
        ('Rua 15', 'Avenida Q'),
        ('Rua 14', 'Avenida Q'),
        ('Rua 14', 'Avenida R'),
        ('Rua 13', 'Avenida R'),
      ]) {
        expect(
          await catalog.crossingOf(rua: rua, avenida: av),
          isNotNull,
          reason: '$rua × $av',
        );
      }
      expect(ids, hasLength(163));  // F5.1C.1: sai Rua 16 × Avenida Q
    });

    test('entrada e saída: nós de circulação mínimos, sem avenida', () {
      for (final (id, rua, p) in [
        (entrada, 'Rua 15', const MapPoint(2681, 413)),
        (juncao, 'Rua 14', const MapPoint(2681, 551)),
      ]) {
        final n = graph.nodeById(id)!;
        expect(naPlanta(id), p, reason: id);
        expect(n.rua, rua, reason: id);
        expect(n.avenida, isNull, reason: id);
      }
      expect(PlantaOracle.vaoNixClean.contains(naPlanta(entrada)), isTrue);
      expect(PlantaOracle.rua15QVao.contains(naPlanta(entrada)), isTrue);
      expect(PlantaOracle.rua14VaoR.contains(naPlanta(juncao)), isTrue);
      expect(PlantaOracle.vaoNixClean.contains(naPlanta(juncao)), isFalse);
      expect(graph.edgesFrom(entrada).map((e) => e.id).toSet(), {
        'E2128',
        'E2129',
        'E2134',
      });
      expect(graph.edgesFrom(juncao).map((e) => e.id).toSet(), {
        'E2129',
        'E2130',
        'E2131',
        'E2132',
        'E2133',
      });
      // A Rua 14 Q–R continua inteira, agora em duas metades pela junção.
      expect(aresta('E2130').weight + aresta('E2131').weight, 2728 - 2594);
      expect(graph.edges.map((e) => e.id), isNot(contains('E0115')));
    });

    test('a passagem: via própria, reta, da entrada à saída', () {
      final e = aresta('E2129');
      expect((e.nodeAId, e.nodeBId), (entrada, juncao));
      expect(e.via, passagem);
      expect(e.geometry, isEmpty);
      expect(linha(e), const [MapPoint(2681, 413), MapPoint(2681, 551)]);
      expect(e.weight, 551 - 413);
      // Desce o vão e termina no piso da Rua 14 (o vão vai até y 545).
      expect(
        PlantaOracle.linhaDentro(linha(e), [
          PlantaOracle.vaoNixClean,
          PlantaOracle.rua14VaoR,
        ]),
        isTrue,
      );
      // A Rua 15 vai da Avenida Q à entrada, reta, e continua sendo Rua 15.
      final r15 = aresta('E2128');
      expect((r15.nodeAId, r15.nodeBId), ('X|Rua 15|Avenida Q', entrada));
      expect(r15.via, 'Rua 15');
      expect(linha(r15), const [MapPoint(2594, 413), MapPoint(2681, 413)]);
    });

    test('PA0255: ponto sem saída na entrada, sem empate frágil de custo', () {
      expect(naPlanta('P|PA0255'), const MapPoint(2686, 413));
      expect(graph.edgesFrom('P|PA0255').map((e) => e.id), ['E2134']);
      expect(aresta('E2134').otherNode('P|PA0255'), entrada);
      expect(aresta('E2134').weight, 5);
      // A ligação direta com a Rua 15 × Q (E0801) passava pela entrada sem se
      // ligar a ela e empatava com E2128 (E0801 + E2129 = E2128 + E2129).
      expect(graph.edges.map((e) => e.id), isNot(contains('E0801')));
      // Entre a entrada (2681) e a fachada oeste da CLEAN TECH (2692), no piso.
      expect(PlantaOracle.rua15QVao.contains(naPlanta('P|PA0255')), isTrue);
      expect(PlantaOracle.cleanTech.contains(naPlanta('P|PA0255')), isFalse);
      // Atravessar a Rua 15 nunca passa pelo PA0255 (não é atalho).
      for (final destino in [juncao, 'X|Rua 14|Avenida R']) {
        final r = router.findRoute(
          graph,
          originId: 'X|Rua 15|Avenida Q',
          destinationIds: {destino},
        ) as RoutePlanFound;
        expect(r.path.map((n) => n.id), isNot(contains('P|PA0255')));
      }
    });

    test('Avenida R ao norte da Rua 14: faixa sem saída, só o PA0254', () {
      expect(graph.edgesFrom('P|PA0254').map((e) => e.id), ['E0800']);
      expect(aresta('E0800').nodeBId, 'X|Rua 14|Avenida R');
      expect(PlantaOracle.avenidaRNorte.contains(naPlanta('P|PA0254')), isTrue);
      expect(
        graph.edges.map((e) => e.id).toSet().intersection({
          'E0054',
          'E0802',
          'E0286',
          'E0799',
        }),
        isEmpty,
      );
    });

    test('nenhuma aresta da região atravessa stand nem sai do piso', () {
      final regiao = {
        ...graph.edgesFrom(entrada),
        ...graph.edgesFrom(juncao),
        ...graph.edgesFrom('P|PA0254'),
        ...graph.edgesFrom('P|PA0255'),
        ...graph.edgesFrom('P|PA0256'),
        ...graph.edgesFrom('P|PA0416'),
      };
      for (final e in regiao) {
        expect(ortogonal(linha(e)), isTrue, reason: e.id);
        expect(
          PlantaOracle.linhaDentro(linha(e), [
            PlantaOracle.rua15QVao,
            PlantaOracle.vaoNixClean,
            PlantaOracle.rua14VaoR,
            PlantaOracle.avenidaRNorte,
            const PlantaRect('Rua 14 Q–vão', 2570, 531, 2691, 573),
          ]),
          isTrue,
          reason: '${e.id} ${linha(e)}',
        );
        for (final s in [
          PlantaOracle.nixHouse,
          PlantaOracle.cleanTech,
          PlantaOracle.topUtil,
        ]) {
          expect(
            PlantaOracle.linhaCruza(linha(e), s),
            isFalse,
            reason: '${e.id} × $s',
          );
        }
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
    });
  });

  // Casos do teste no Android (F5.1B.1 final), pelo serviço do app: rota,
  // instruções reais (gerador + renderer, sem frase fixada no código) e
  // associação visual do ponto de chegada ao stand.
  group('casos A–I da validação física (F5.1B.1 final)', () {
    const passagem = 'Passagem entre NIX HOUSE e CLEAN TECH';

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

    /// Origens da CLEAN TECH como o app as oferece: "Por qual lado você
    /// está?" (`approachPointsOfExpositor`), cada lado como origem.
    Future<List<Place>> origensCleanTech() async => [
      for (final p in await catalog.approachPointsOfExpositor('EXP114'))
        p.asOriginPlace('CLEAN TECH'),
    ];

    /// Distância (unidades da planta) de [p] ao retângulo [s].
    double dist(MapPoint p, PlantaRect s) {
      final dx = math.max(0.0, math.max(s.minX - p.x, p.x - s.maxX));
      final dy = math.max(0.0, math.max(s.minY - p.y, p.y - s.maxY));
      return math.sqrt(dx * dx + dy * dy);
    }

    const medidos = [
      ...PlantaOracle.colunaLesteDeR,
      PlantaOracle.amigold,
      PlantaOracle.cascavel,
      PlantaOracle.topUtil,
      PlantaOracle.allmix,
      PlantaOracle.keHome,
      PlantaOracle.cleanTech,
      PlantaOracle.nixHouse,
      ...PlantaOracle.quarteiroesLeste,
    ];

    /// O pin parece do próprio stand: ele é o stand medido mais próximo do
    /// ponto de chegada, e a no máximo 30 unidades (meia avenida larga).
    void associado(String pa, PlantaRect proprio) {
      final p = naPlanta(pa);
      final d = dist(p, proprio);
      for (final s in medidos) {
        if (s == proprio) continue;
        expect(
          dist(p, s),
          greaterThan(d),
          reason: '$pa: $s mais perto que $proprio',
        );
      }
      expect(d, lessThanOrEqualTo(30), reason: '$pa a $d de $proprio');
    }

    test(
      'A. Rua 15 × Q → Rua 14 × R: o roteador escolhe Avenida Q + Rua 14, '
      'que empata em custo com a passagem e tem menos mudanças de via',
      () async {
        final r = await planeja(
          await cruzamento('Rua 15', 'Avenida Q'),
          await cruzamento('Rua 14', 'Avenida R'),
        );
        expect(r.plan.edges.map((e) => e.id), ['E0021', 'E2130', 'E2131']);
        expect((r.plan.totalWeight, r.plan.viaChanges), (272.0, 1));
        // Pela passagem: E2128 + E2129 + E2131 = 272, mas Rua 15 → passagem →
        // Rua 14 são duas mudanças de via. Empate geométrico legítimo (simetria
        // de Manhattan); o critério de menos mudanças de via decide — não é
        // forçado.
        expect(
          aresta('E2128').weight +
              aresta('E2129').weight +
              aresta('E2131').weight,
          r.plan.totalWeight,
        );
        expect(r.instructionTexts, [
          'Siga pela Avenida Q até a Rua 14.',
          'Vire à esquerda e siga pela Rua 14 até Rua 14 × Avenida R.',
        ]);
      },
    );

    test('A. pela passagem (origem na Rua 15, PA0255 → Rua 14 × R): troca '
        'explícita Rua 15 → passagem → Rua 14', () async {
      final origem = (await origensCleanTech()).singleWhere(
        (p) => p.technicalId == 'P|PA0255',
      );
      final r = await planeja(origem, await cruzamento('Rua 14', 'Avenida R'));
      expect(r.plan.edges.map((e) => e.id), ['E2134', 'E2129', 'E2131']);
      expect(r.plan.edges.map((e) => e.via), ['Rua 15', passagem, 'Rua 14']);
      expect(r.instructionTexts, [
        'Siga pela Rua 15.',
        'Vire à esquerda e siga pela $passagem.',
        'Vire à esquerda e siga pela Rua 14 até Rua 14 × Avenida R.',
      ]);
      // Nenhum texto se passa por cruzamento de rua com avenida na passagem.
      expect(
        r.instructionTexts.join(' '),
        isNot(contains('Passagem NIX-CLEAN')),
      );
    });

    test(
      'B. Rua 15 × Q → CLEAN TECH: chega pela Rua 15, stand à frente',
      () async {
        final r = await planeja(
          await cruzamento('Rua 15', 'Avenida Q'),
          expositor('EXP114', 'CLEAN TECH'),
        );
        expect(r.plan.destinationNodeId, 'P|PA0255');
        expect(r.plan.edges.map((e) => e.id), ['E2128', 'E2134']);
        expect(r.plan.totalWeight, 92);
        expect(r.instructionTexts, ['Siga pela Rua 15 até CLEAN TECH.']);
        associado('P|PA0255', PlantaOracle.cleanTech);
      },
    );

    test('C. PA0255 → USUAL UTILIDADES: entra na passagem, sai na Rua 14, '
        'percurso físico', () async {
      final origem = (await origensCleanTech()).singleWhere(
        (p) => p.technicalId == 'P|PA0255',
      );
      final r = await planeja(origem, expositor('EXP179', 'USUAL UTILIDADES'));
      expect(r.plan.destinationNodeId, 'P|PA0416');
      expect(r.plan.path.map((n) => n.id), [
        'P|PA0255',
        'X|Rua 15|Passagem NIX-CLEAN',
        'X|Rua 14|Passagem NIX-CLEAN',
        'P|PA0416',
      ]);
      // Custo = percurso na planta: 5 até a entrada, 138 de passagem, 20 na
      // Rua 14 — sem desvio pela Avenida R nem atalho.
      expect(r.plan.totalWeight, 5 + 138 + 20);
      for (final e in r.plan.edges) {
        expect(
          PlantaOracle.linhaDentro(linha(e), [
            PlantaOracle.rua15QVao,
            PlantaOracle.vaoNixClean,
            PlantaOracle.rua14VaoR,
            const PlantaRect('Rua 14 Q–vão', 2570, 531, 2691, 573),
          ]),
          isTrue,
          reason: e.id,
        );
      }
      expect(r.instructionTexts, [
        'Siga pela Rua 15.',
        'Vire à esquerda e siga pela $passagem.',
        'Vire à direita e siga pela Rua 14 até USUAL UTILIDADES. '
            'O stand fica à sua esquerda.',
      ]);
    });

    test('D. CLEAN TECH (origem escolhida no app) → USUAL UTILIDADES, por '
        'cada lado oferecido', () async {
      final origens = await origensCleanTech();
      expect(origens.map((p) => p.technicalId), [
        'P|PA0254',
        'P|PA0255',
        'P|PA0256',
      ]);
      final porOrigem = <String, (String, double, String)>{};
      for (final o in origens) {
        expect(o.displayName, 'CLEAN TECH');
        final r = await planeja(o, expositor('EXP179', 'USUAL UTILIDADES'));
        porOrigem[o.technicalId] = (
          r.plan.destinationNodeId,
          r.plan.totalWeight,
          r.instructionTexts.last,
        );
      }
      expect(porOrigem, {
        'P|PA0254': (
          'P|PA0419',
          134.0,
          'Siga pela Avenida R até USUAL UTILIDADES. O stand fica à sua direita.',
        ),
        'P|PA0255': (
          'P|PA0416',
          163.0,
          'Vire à direita e siga pela Rua 14 até USUAL UTILIDADES. '
              'O stand fica à sua esquerda.',
        ),
        'P|PA0256': (
          'P|PA0416',
          45.0,
          'Siga pela Rua 14 até USUAL UTILIDADES. O stand fica à sua esquerda.',
        ),
      });
    });

    /// E–I: de cada lado da CLEAN TECH até o expositor; o ponto de chegada
    /// fica junto ao próprio stand e mais perto dele que de qualquer outro.
    Future<Map<String, String>> deCleanTech(
      String exp,
      String nome,
      PlantaRect stand,
    ) async {
      final destinos = <String, String>{};
      for (final o in await origensCleanTech()) {
        final r = await planeja(o, expositor(exp, nome));
        associado(r.plan.destinationNodeId, stand);
        expect(r.instructionTexts.last, contains(nome));
        destinos[o.technicalId] = r.plan.destinationNodeId;
      }
      return destinos;
    }

    test('E. CLEAN TECH → TT BRASIL: chega junto à TT BRASIL', () async {
      expect(naPlanta('P|PA0862'), const MapPoint(2772, 1462));
      expect(await deCleanTech('EXP362', 'TT BRASIL', PlantaOracle.ttBrasil), {
        'P|PA0254': 'P|PA0862',
        'P|PA0255': 'P|PA0862',
        'P|PA0256': 'P|PA0862',
      });
      // No eixo da Rua 9 (1411) o ponto ficava a 58 da TT BRASIL e a 55 da
      // MAXEB; a 7 da própria fachada, ainda no piso da Rua 9.
      expect(PlantaOracle.rua9AlemR.contains(naPlanta('P|PA0862')), isTrue);
      expect(PlantaOracle.ttBrasil.minY - naPlanta('P|PA0862').y, 7);
      associado('P|PA0863', PlantaOracle.ttBrasil);
      final r = await planeja(
        (await origensCleanTech()).singleWhere(
          (p) => p.technicalId == 'P|PA0256',
        ),
        expositor('EXP362', 'TT BRASIL'),
      );
      expect(r.instructionTexts, [
        'Siga pela Rua 14 até a Avenida R.',
        'Vire à direita e siga pela Avenida R até a Rua 9.',
        'Vire à esquerda e siga pela Rua 9 até TT BRASIL.',
      ]);
    });

    test(
      'F. CLEAN TECH → TOP ÚTIL: chega junto à TOP ÚTIL, não à LP HOUSE',
      () async {
        expect(naPlanta('P|PA0406'), const MapPoint(2705, 1251));
        expect(await deCleanTech('EXP174', 'TOP ÚTIL', PlantaOracle.topUtil), {
          'P|PA0254': 'P|PA0406',
          'P|PA0255': 'P|PA0406',
          'P|PA0256': 'P|PA0406',
        });
        // No eixo (2728) ficava a 7 da LP HOUSE e a 30 da TOP ÚTIL.
        expect(naPlanta('P|PA0406').x - PlantaOracle.topUtil.maxX, 7);
        expect(PlantaOracle.lpHouse.minX - naPlanta('P|PA0406').x, 30);
        expect(PlantaOracle.avenidaRLeste.minX, lessThanOrEqualTo(2705));
        for (final pa in ['P|PA0405', 'P|PA0406']) {
          associado(pa, PlantaOracle.topUtil);
        }
      },
    );

    test('G. CLEAN TECH → ALLMIX: chega junto à ALLMIX, não à MAXEB', () async {
      expect(naPlanta('P|PA0682'), const MapPoint(2705, 1343));
      expect(await deCleanTech('EXP282', 'ALLMIX', PlantaOracle.allmix), {
        'P|PA0254': 'P|PA0682',
        // Do fim da Rua 15, a Avenida Q (1 mudança de via) fica dentro de
        // 1,02 × Dmin do ponto da Avenida R (3 mudanças): critério do roteador.
        'P|PA0255': 'P|PA0681',
        'P|PA0256': 'P|PA0682',
      });
      expect(naPlanta('P|PA0682').x - PlantaOracle.allmix.maxX, 7);
      expect(PlantaOracle.maxeb.minX - naPlanta('P|PA0682').x, 30);
      for (final pa in ['P|PA0681', 'P|PA0682']) {
        associado(pa, PlantaOracle.allmix);
      }
    });

    test('H. CLEAN TECH → LP HOUSE (controle): pontos inalterados', () async {
      expect(naPlanta('P|PA0112'), const MapPoint(2772, 1197));
      expect(naPlanta('P|PA0113'), const MapPoint(2728, 1251));
      expect(await deCleanTech('EXP051', 'LP HOUSE', PlantaOracle.lpHouse), {
        'P|PA0254': 'P|PA0113',
        'P|PA0255': 'P|PA0113',
        'P|PA0256': 'P|PA0113',
      });
      associado('P|PA0112', PlantaOracle.lpHouse);
    });

    test('I. CLEAN TECH → MAXEB (controle): pontos inalterados', () async {
      expect(naPlanta('P|PA0123'), const MapPoint(2772, 1411));
      expect(naPlanta('P|PA0124'), const MapPoint(2728, 1322));
      expect(await deCleanTech('EXP055', 'MAXEB', PlantaOracle.maxeb), {
        'P|PA0254': 'P|PA0124',
        'P|PA0255': 'P|PA0124',
        'P|PA0256': 'P|PA0124',
      });
    });
  });

  group('pontos junto ao stand certo (F5.1B.1)', () {
    const stands = {
      'EXP207': [PlantaOracle.clink],
      'EXP037': [PlantaOracle.fuXing],
      'EXP051': [PlantaOracle.lpHouse],
      'EXP055': [PlantaOracle.maxeb],
      'EXP362': [PlantaOracle.ttBrasil],
      'EXP326': [PlantaOracle.lt],
      'EXP350': [PlantaOracle.sakoes],
      'EXP163': [PlantaOracle.rioOuroNorte, PlantaOracle.rioOuroSul],
      'EXP114': [PlantaOracle.cleanTech],
      'EXP174': [PlantaOracle.topUtil],
      'EXP282': [PlantaOracle.allmix],
    };
    const colunaLeste = {
      'EXP207',
      'EXP037',
      'EXP051',
      'EXP055',
      'EXP362',
      'EXP326',
      'EXP350',
      'EXP163',
    };
    const todosOsStands = [
      ...PlantaOracle.colunaLesteDeR,
      PlantaOracle.amigold,
      PlantaOracle.cascavel,
      PlantaOracle.topUtil,
      PlantaOracle.allmix,
      PlantaOracle.keHome,
      PlantaOracle.cleanTech,
      PlantaOracle.nixHouse,
      ...PlantaOracle.quarteiroesLeste,
    ];

    /// [p] no corredor em frente a uma face de [s]: fora dele, projeção dentro
    /// da face e a no máximo [max] unidades.
    bool emFrente(MapPoint p, PlantaRect s, {double max = 60}) {
      if (s.contains(p)) return false;
      if (p.x >= s.minX && p.x <= s.maxX) {
        return math.min((p.y - s.minY).abs(), (p.y - s.maxY).abs()) <= max;
      }
      if (p.y >= s.minY && p.y <= s.maxY) {
        return math.min((p.x - s.minX).abs(), (p.x - s.maxX).abs()) <= max;
      }
      return false;
    }

    /// Primeiro stand medido na direção da fachada cadastrada (`lado`).
    PlantaRect? fachada(MapPoint p, String lado, {int alcance = 80}) {
      final (dx, dy) = switch (lado.split(' ').first) {
        'Norte' => (0, 1), // fachada norte: o stand fica ao sul do ponto
        'Sul' => (0, -1),
        'Leste' => (-1, 0),
        'Oeste' => (1, 0),
        _ => (0, 0),
      };
      for (var k = 0; k <= alcance; k++) {
        final q = MapPoint(p.x + dx * k, p.y + dy * k);
        for (final s in todosOsStands) {
          if (s.contains(q)) return s;
        }
      }
      return null;
    }

    // PA0783 é ponto de esquina, empilhado no cruzamento Rua 8 × R (a Rua 8
    // termina na L&T): a fachada não é sondável dali; o texto de chegada de
    // todos os pontos é conferido no grupo seguinte.
    const esquina = {'P|PA0783'};

    test('cada ponto fica em frente ao próprio stand', () async {
      for (final MapEntry(key: exp, value: rects) in stands.entries) {
        final pas = await catalog.approachNodeIdsOfExpositor(exp);
        expect(pas, isNotEmpty, reason: exp);
        for (final pa in pas) {
          final p = naPlanta(pa);
          expect(
            rects.any((s) => emFrente(p, s)),
            isTrue,
            reason: '$exp $pa $p',
          );
          if (esquina.contains(pa)) continue;
          final lado = (await catalog.approachFacadeOf(pa))!;
          expect(
            rects,
            contains(fachada(p, lado)),
            reason: '$exp $pa $p $lado',
          );
        }
      }
    });

    test('coluna a leste da Avenida R: pontos do lado certo, sem ligação com a '
        'Avenida Q', () async {
      for (final exp in colunaLeste) {
        for (final pa in await catalog.approachNodeIdsOfExpositor(exp)) {
          expect(
            naPlanta(pa).x,
            greaterThanOrEqualTo(avenidasX['R']!),
            reason: '$exp $pa',
          );
          for (final e in graph.edgesFrom(pa)) {
            expect(
              e.otherNode(pa),
              isNot(endsWith('|Avenida Q')),
              reason: '$exp $pa ${e.id}',
            );
            expect(ortogonal(linha(e)), isTrue, reason: e.id);
            for (final s in todosOsStands) {
              expect(
                PlantaOracle.linhaCruza(linha(e), s),
                isFalse,
                reason: '${e.id} × $s',
              );
            }
          }
        }
      }
      // Rua 8 não continua a leste de R: o ponto Rua 8 da L&T é o fim dela.
      expect(naPlanta('P|PA0783'), naPlanta('X|Rua 8|Avenida R'));
      expect(graph.edgesFrom('P|PA0783').map((e) => e.id), ['E1854']);
      expect(aresta('E1854').weight, 1.0);
    });

    test('o oráculo detecta os pontos antigos (trecho Q–R, x 2661)', () {
      // (ponto, lado, y antigo, stand certo): na posição antiga, a fachada
      // cadastrada encara outro stand do quarteirão Q–R.
      for (final (pa, lado, y, certo) in [
        ('PA0080', 'Norte', 930.0, PlantaOracle.fuXing),
        ('PA0081', 'Sul', 1197.0, PlantaOracle.fuXing),
        ('PA0112', 'Norte', 1197.0, PlantaOracle.lpHouse),
        ('PA0123', 'Sul', 1411.0, PlantaOracle.maxeb),
        ('PA0862', 'Norte', 1411.0, PlantaOracle.ttBrasil),
      ]) {
        final s = fachada(MapPoint(2661, y), lado);
        expect(s, isNotNull, reason: pa);
        expect(s, isNot(certo), reason: '$pa encarava $s');
      }
      // Pontos de avenida no meio do quarteirão (y 1304): na fachada vizinha.
      expect(
        fachada(const MapPoint(2728, 1304), 'Oeste'),
        PlantaOracle.maxeb,
        reason: 'PA0113 (LP HOUSE) caía na MAXEB',
      );
      expect(
        fachada(const MapPoint(2728, 1304), 'Leste'),
        PlantaOracle.allmix,
        reason: 'PA0406 (TOP ÚTIL) caía na ALLMIX',
      );
      expect(
        fachada(const MapPoint(2728, 1803.5), 'Oeste'),
        PlantaOracle.sakoes,
        reason: 'PA0784 (L&T) caía na SAKÕES',
      );
    });

    Future<void> todasAsRotasJunto(String exp, PlantaRect stand) async {
      final destinos = await catalog.approachNodeIdsOfExpositor(exp);
      final cruzamentos = graph.nodes
          .where((n) => n.id.startsWith('X|'))
          .map((n) => n.id);
      var n = 0;
      for (final o in cruzamentos) {
        final r = router.findRoute(
          graph,
          originId: o,
          destinationIds: destinos,
        ) as RoutePlanFound;
        expect(
          emFrente(naPlanta(r.destinationNodeId), stand),
          isTrue,
          reason: '$o → ${r.destinationNodeId}',
        );
        n++;
      }
      expect(n, 166);
    }

    test(
      'LP HOUSE: rotas dos 166 cruzamentos terminam junto à LP HOUSE',
      () async {
        expect(naPlanta('P|PA0112'), const MapPoint(2772, 1197));
        expect(naPlanta('P|PA0113'), const MapPoint(2728, 1251));
        await todasAsRotasJunto('EXP051', PlantaOracle.lpHouse);
      },
    );

    test('MAXEB: rotas dos 166 cruzamentos terminam junto à MAXEB', () async {
      expect(naPlanta('P|PA0123'), const MapPoint(2772, 1411));
      expect(naPlanta('P|PA0124'), const MapPoint(2728, 1322));
      await todasAsRotasJunto('EXP055', PlantaOracle.maxeb);
    });

    test(
      'TT BRASIL: rotas dos 166 cruzamentos terminam junto à TT BRASIL',
      () async {
        expect(naPlanta('P|PA0862'), const MapPoint(2772, 1462));
        expect(
          naPlanta('P|PA0863'),
          const MapPoint(2728, 1538),
          reason: 'mantido',
        );
        await todasAsRotasJunto('EXP362', PlantaOracle.ttBrasil);
      },
    );

    test('TOP ÚTIL: os três pontos nas fachadas dela, nenhum na altura da '
        'MAXEB', () async {
      expect(
        naPlanta('P|PA0404'),
        const MapPoint(2661, 1197),
        reason: 'mantido',
      );
      expect(naPlanta('P|PA0405'), const MapPoint(2594, 1251));
      expect(naPlanta('P|PA0406'), const MapPoint(2705, 1251));
      for (final pa in ['P|PA0404', 'P|PA0405', 'P|PA0406']) {
        expect(
          emFrente(naPlanta(pa), PlantaOracle.topUtil),
          isTrue,
          reason: pa,
        );
        final y = naPlanta(pa).y;
        expect(
          y < PlantaOracle.maxeb.minY,
          isTrue,
          reason: '$pa fora da MAXEB',
        );
      }
      await todasAsRotasJunto('EXP174', PlantaOracle.topUtil);
    });

    test('ALLMIX: pontos de avenida na fachada dela, sem coincidir com os da '
        'TOP ÚTIL', () {
      for (final (allmix, top) in [
        ('P|PA0681', 'P|PA0405'),
        ('P|PA0682', 'P|PA0406'),
      ]) {
        expect(naPlanta(allmix).y, 1343, reason: allmix);
        expect(naPlanta(allmix), isNot(naPlanta(top)));
        expect(emFrente(naPlanta(allmix), PlantaOracle.allmix), isTrue);
        expect(emFrente(naPlanta(allmix), PlantaOracle.topUtil), isFalse);
      }
    });
  });

  // A frase de chegada lê o `lado` cadastrado (referencias_ponto.csv). A
  // reauditoria reproduziu "à sua direita" falso para a CLEAN TECH. Aqui o
  // TEXTO real (roteador + renderer) é conferido contra a posição real do
  // stand na planta: o lado afirmado precisa ser o verdadeiro, e stand à
  // frente (ou atrás) de quem chega exige frase sem lado.
  group('texto de chegada sem lado falso (F5.1B.1)', () {
    const generator = RouteInstructionGenerator();
    const renderer = RouteInstructionRenderer();

    /// Lado do stand [s] para quem chega a [destino] vindo de [de] (planta,
    /// +y para baixo): 'esquerda', 'direita', ou null quando ele fica à
    /// frente/atrás (não há lado verdadeiro a afirmar).
    String? ladoReal(MapPoint de, MapPoint destino, PlantaRect s) {
      final hx = destino.x - de.x, hy = destino.y - de.y;
      final sx = destino.x.clamp(s.minX, s.maxX) - destino.x;
      final sy = destino.y.clamp(s.minY, s.maxY) - destino.y;
      final hn = math.sqrt(hx * hx + hy * hy),
          sn = math.sqrt(sx * sx + sy * sy);
      if (hn == 0 || sn == 0) return null;
      if (((hx * sx + hy * sy) / (hn * sn)).abs() > 0.5) return null;
      return hx * sy - hy * sx > 0 ? 'direita' : 'esquerda';
    }

    String? ladoAfirmado(String texto) => texto.contains('à sua esquerda')
        ? 'esquerda'
        : texto.contains('à sua direita')
        ? 'direita'
        : null;

    /// Penúltimo ponto distinto do traçado desenhado: de onde se chega.
    MapPoint chegandoDe(RoutePlanFound plan) {
      final g = RouteMapGeometry.fromPlan(plan, frame);
      final fim = g.destination;
      return g.polyline.lastWhere((p) => p != fim);
    }

    void confere(
      RoutePlanFound plan,
      String ultimo,
      PlantaRect stand,
      String caso,
    ) {
      final real = ladoReal(
        chegandoDe(plan),
        naPlanta(plan.destinationNodeId),
        stand,
      );
      final dito = ladoAfirmado(ultimo);
      if (dito != null) expect(dito, real, reason: '$caso: "$ultimo"');
    }

    Future<String> textoAte(String origem, String pa, String nome) async {
      final plan = router.findRoute(
        graph,
        originId: origem,
        destinationIds: {pa},
      ) as RoutePlanFound;
      final textos = renderer.renderAll(
        generator.generate(plan).instructions,
        graph: graph,
        destinationLabel: nome,
        destinationFacade: await catalog.approachFacadeOf(pa),
      );
      confere(plan, textos.last, PlantaOracle.cleanTech, '$origem → $pa');
      return textos.last;
    }

    test('Rua 15 × Q → CLEAN TECH: stand à frente, frase neutra', () async {
      final r = await rota('X|Rua 15|Avenida Q', 'EXP114', 'CLEAN TECH');
      expect(r.plan.destinationNodeId, 'P|PA0255');
      expect(r.instructionTexts.last, 'Siga pela Rua 15 até CLEAN TECH.');
      expect(ladoAfirmado(r.instructionTexts.last), isNull);
    });

    test('Rua 14 × R → PA0254: quem sobe a Avenida R tem a CLEAN TECH à '
        'esquerda', () async {
      expect(
        await catalog.approachFacadeOf('P|PA0254'),
        'Leste (voltado para a Avenida R)',
      );
      final texto = await textoAte(
        'X|Rua 14|Avenida R',
        'P|PA0254',
        'CLEAN TECH',
      );
      expect(texto, endsWith('O stand fica à sua esquerda.'));
    });

    test('Rua 14 × R → CLEAN TECH (expositor): chega pela Rua 14, stand à '
        'direita', () async {
      final r = await rota('X|Rua 14|Avenida R', 'EXP114', 'CLEAN TECH');
      expect(r.plan.destinationNodeId, 'P|PA0256');
      expect(r.instructionTexts.last, endsWith('O stand fica à sua direita.'));
      confere(
        r.plan,
        r.instructionTexts.last,
        PlantaOracle.cleanTech,
        'Rua 14 × R',
      );
    });

    test('PA0519 → CLEAN TECH: chega pela Rua 15, sem lado afirmado', () async {
      final r = await rota('P|PA0519', 'EXP114', 'CLEAN TECH');
      expect(r.plan.destinationNodeId, 'P|PA0255');
      expect(ladoAfirmado(r.instructionTexts.last), isNull);
      expect(r.instructionTexts.last, contains('CLEAN TECH'));
    });

    test(
      'PA0255 pela passagem: lado cadastrado "Oeste" não afirma lado',
      () async {
        expect(
          await catalog.approachFacadeOf('P|PA0255'),
          'Oeste (voltado para a Rua 15)',
        );
        final texto = await textoAte(
          'X|Rua 14|Avenida R',
          'P|PA0255',
          'CLEAN TECH',
        );
        expect(ladoAfirmado(texto), isNull);
      },
    );

    test('de cada cruzamento selecionável, nenhum lado falso nos expositores '
        'do lote', () async {
      const stands = {
        'EXP114': [PlantaOracle.cleanTech],
        'EXP051': [PlantaOracle.lpHouse],
        'EXP055': [PlantaOracle.maxeb],
        'EXP362': [PlantaOracle.ttBrasil],
        'EXP174': [PlantaOracle.topUtil],
        'EXP282': [PlantaOracle.allmix],
        'EXP037': [PlantaOracle.fuXing],
        'EXP350': [PlantaOracle.sakoes],
        'EXP163': [PlantaOracle.rioOuroNorte, PlantaOracle.rioOuroSul],
      };
      final porRua = await catalog.crossingsByRua();
      var conferidas = 0;
      for (final l in porRua.values) {
        for (final c in l) {
          for (final MapEntry(key: exp, value: rects) in stands.entries) {
            final r = await const RecommendedRouteService().plan(
              graph: graph,
              catalog: catalog,
              origin: c.asOriginPlace,
              destination: Place(
                id: 'expositor:$exp',
                type: PlaceType.expositor,
                displayName: exp,
                technicalId: exp,
              ),
            ) as RecommendedRouteFound;
            final destino = naPlanta(r.plan.destinationNodeId);
            final stand = rects.reduce(
              (a, b) =>
                  (destino.y.clamp(a.minY, a.maxY) - destino.y).abs() <=
                      (destino.y.clamp(b.minY, b.maxY) - destino.y).abs()
                  ? a
                  : b,
            );
            confere(
              r.plan,
              r.instructionTexts.last,
              stand,
              '${c.nodeId} → $exp',
            );
            conferidas++;
          }
        }
      }
      expect(conferidas, 163 * 9);
    });
  });

  // Oráculos da Ala Leste (casos representativos da auditoria). Custos
  // obtidos do grafo corrigido; antes da F5.1B a linha cortava os stands.
  group('oráculo A: PA0593 (Rua 7 central) → MIMO STYLE', () {
    late RecommendedRouteFound r;
    setUpAll(() async => r = await rota('P|PA0593', 'EXP150', 'MIMO STYLE'));

    test('segue a Rua 7 em y 1880 até a Avenida P e chega pela Avenida P', () {
      expect(r.plan.path.map((n) => n.id), [
        'P|PA0593',
        'X|Rua 7|Avenida L',
        'X|Rua 7|Avenida M',
        'X|Rua 7|Avenida N',
        'X|Rua 7|Avenida O',
        'X|Rua 7|Avenida P',
        'P|PA0344',
      ]);
      expect(r.plan.totalWeight, closeTo(764.0, 1e-9));
      expect(r.instructionTexts, [
        'Siga pela Rua 7 até a Avenida P.',
        'Vire à direita e siga pela Avenida P até MIMO STYLE. O stand fica à '
            'sua esquerda.',
      ]);
      final l = RouteMapGeometry.fromPlan(r.plan, frame).polyline;
      expect(l.where((p) => p.x > 2135).map((p) => p.y).toSet(), {
        1880.0,
        1933.5,
      });
      for (final q in PlantaOracle.quarteiroesLeste) {
        expect(PlantaOracle.linhaCruza(l, q), isFalse, reason: '$q');
      }
    });

    test('o acesso pela Rua 7 (PA0342) fica fora da tolerância', () {
      final dmin = r.plan.totalWeight;
      final alternativo = router.findRoute(
        graph,
        originId: 'P|PA0593',
        destinationIds: {'P|PA0342'},
      ) as RoutePlanFound;
      expect(
        alternativo.totalWeight,
        greaterThan(dmin * RoutingConstants.viaToleranceFactor),
      );
    });
  });

  group('oráculo B: PA0075 (Rua 10) → MARÍLIA DE OLIVEIRA', () {
    test(
      'Rua 10 → Avenida O → Rua 8, virada e trecho final em y 1727',
      () async {
        final r = await rota('P|PA0075', 'EXP147', 'MARÍLIA DE OLIVEIRA');
        expect(r.plan.destinationNodeId, 'P|PA0336');
        expect(r.plan.totalWeight, closeTo(791.3, 1e-9));
        expect(r.instructions.checkpoints.map((c) => c.node.id), [
          'P|PA0075',
          'X|Rua 10|Avenida O',
          'X|Rua 8|Avenida O',
          'P|PA0336',
        ]);
        expect(naPlanta('X|Rua 8|Avenida O'), const MapPoint(2276, 1727));
        final l = RouteMapGeometry.fromPlan(r.plan, frame).polyline;
        expect(l.last, const MapPoint(2354.8, 1727));
        for (final q in PlantaOracle.quarteiroesLeste) {
          expect(PlantaOracle.linhaCruza(l, q), isFalse, reason: '$q');
        }
      },
    );
  });

  group('oráculo C: PA0667 (XDX, Avenida O) → PLASTSU', () {
    test(
      'Avenida O → Rua 4 em y 2321, sem cortar DOLCE HOME/IMPORIENTE',
      () async {
        final r = await rota('P|PA0667', 'EXP252', 'PLASTSU');
        expect(r.plan.destinationNodeId, 'P|PA0610');
        expect(r.plan.totalWeight, closeTo(485.3, 1e-9));
        expect(r.instructionTexts, [
          'Siga pela Avenida O até a Rua 4.',
          'Vire à esquerda e siga pela Rua 4 até PLASTSU. O stand fica à sua '
              'esquerda.',
        ]);
        final l = RouteMapGeometry.fromPlan(r.plan, frame).polyline;
        expect(l.sublist(2), const [
          MapPoint(2276, 2321),
          MapPoint(2381, 2321),
          MapPoint(2540.8, 2321),
        ]);
        for (final q in PlantaOracle.quarteiroesLeste) {
          expect(PlantaOracle.linhaCruza(l, q), isFalse, reason: '$q');
        }
      },
    );
  });

  group('oráculo D: PA0667 → FULL FIT (sai da Ala Leste pela Rua 8)', () {
    test('degrau ortogonal pela Avenida N, sem diagonal', () async {
      final r = await rota('P|PA0667', 'EXP130', 'FULL FIT');
      expect(r.plan.destinationNodeId, 'P|PA0293');
      expect(r.plan.edges.map((e) => e.id), contains('E0091'));
      final l = RouteMapGeometry.fromPlan(r.plan, frame).polyline;
      expect(ortogonal(l), isTrue, reason: '$l');
      expect(
        l,
        containsAllInOrder(const [
          MapPoint(2276, 1727),
          MapPoint(2135, 1727),
          MapPoint(2135, 1665),
        ]),
      );
      for (final q in PlantaOracle.quarteiroesLeste) {
        expect(PlantaOracle.linhaCruza(l, q), isFalse, reason: '$q');
      }
    });
  });
}
