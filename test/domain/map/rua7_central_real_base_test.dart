import 'dart:io';

import 'package:expogo/app/checkpoint_session.dart';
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
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Lote M3.2.3B (Rua 7 central, G→N, e transição N→O) na base operacional,
/// pelo pipeline real do app. Coordenadas em IMAGEM (+y para baixo), como na
/// planta e no manifesto `tool/geometry_campaign/lote_m323b.json`.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late PlaceCatalog catalog;
  late MapFrame frame;
  const service = RecommendedRouteService();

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
      SpatialCoordinateTransform(maxImageY: (await repository.readMaxImageY())!),
    );
  });

  tearDownAll(() async => db.close());

  MapPoint naPlanta(String id) => frame.project(graph.nodeById(id)!);

  Future<RecommendedRouteFound> rota(
          String origemId, String expositorId, String nome) async =>
      await service.plan(
        graph: graph,
        catalog: catalog,
        origin: Place(
          id: 'referencia:$origemId',
          type: PlaceType.referencePoint,
          displayName: origemId,
          technicalId: origemId,
        ),
        destination: Place(
          id: 'expositor:$expositorId',
          type: PlaceType.expositor,
          displayName: nome,
          technicalId: expositorId,
        ),
      ) as RecommendedRouteFound;

  const cruzamentosX = {
    'H': 1204.0, 'I': 1293.0, 'J': 1514.0, 'K': 1636.0,
    'L': 1818.0, 'M': 1969.0, 'N': 2135.0,
  };
  const pa17X = {
    'PA0260': 1117.0, 'PA0496': 1117.0, 'PA0060': 1248.5, 'PA0632': 1248.5,
    'PA0630': 1348.2, 'PA0049': 1403.5, 'PA0874': 1458.8, 'PA0559': 1575.0,
    'PA0602': 1575.0, 'PA0593': 1681.5, 'PA0155': 1727.0, 'PA0207': 1772.5,
    'PA0249': 1893.5, 'PA0263': 1893.5, 'PA0542': 2010.5, 'PA0433': 2052.0,
    'PA0628': 2093.5,
  };

  group('dados do lote', () {
    test('7 cruzamentos em y 1869, x preservado; G no nível antigo e O no '
        'nível da Rua 7 leste', () {
      cruzamentosX.forEach((a, x) {
        expect(naPlanta('X|Rua 7|Avenida $a'), MapPoint(x, 1869), reason: a);
      });
      expect(naPlanta('X|Rua 7|Avenida G'), const MapPoint(1030, 1826));
      // O ficou em 1826 na M3.2.3B; a F5.1B o levou à Rua 7 leste (1880).
      expect(naPlanta('X|Rua 7|Avenida O'), const MapPoint(2276, 1880));
    });

    test('19 pontos de aproximação: 17 em y 1869 e PA0216/PA0785 em y 1880',
        () {
      pa17X.forEach((p, x) {
        expect(naPlanta('P|$p'), MapPoint(x, 1869), reason: p);
      });
      expect(naPlanta('P|PA0216'), const MapPoint(2205.5, 1880));
      expect(naPlanta('P|PA0785'), const MapPoint(2205.5, 1880));
    });

    test('retidos, PA0668, GS INTERNACIONAL, ZEIN e INTERPONTE intactos', () {
      const protegidos = {
        'P|PA0029': MapPoint(1169, 2041), // retido
        'P|PA0309': MapPoint(2293.5, 2321), // retido; Rua 4 leste (F5.1B)
        'P|PA0391': MapPoint(2276, 1933.5), // retido
        'P|PA0790': MapPoint(649, 1618.5), // retido
        'P|PA0668': MapPoint(2205.5, 2160),
        'P|PA0302': MapPoint(1030, 1665), // GS INTERNACIONAL
        // ZEIN e INTERPONTE acompanham a Rua 4 leste desde a F5.1B (decisão
        // humana); posição relativa à rua e acessos preservados.
        'P|PA0205': MapPoint(2487.5, 2321), // ZEIN
        'P|PA0206': MapPoint(2594, 2321), // ZEIN
        'P|PA0778': MapPoint(2705.7, 2321), // INTERPONTE
        'P|PA0779': MapPoint(2728, 2321), // INTERPONTE
      };
      protegidos.forEach((id, p) => expect(naPlanta(id), p, reason: id));
      for (final id in protegidos.keys) {
        for (final e in graph.edgesFrom(id)) {
          expect(e.geometry, isEmpty, reason: '${e.id} de $id');
        }
      }
    });

    test('as 103 arestas da campanha: peso = L1 do percurso físico', () {
      final movidos = {
        for (final a in cruzamentosX.keys) 'X|Rua 7|Avenida $a',
        for (final p in pa17X.keys) 'P|$p',
        'P|PA0216', 'P|PA0785',
      };
      // Traçado desta campanha (a F5.1A e a F5.1B têm o seu; a F5.1B
      // redefiniu E0163 e removeu o de E0724/E1858 — a identidade das
      // arestas da campanha continua a mesma).
      const tracadoM323b = {
        'E0156', 'E0163', 'E0723', 'E0724', 'E0811', 'E1281', 'E1857', 'E1858',
      };
      final campanha = graph.edges
          .where((e) =>
              movidos.contains(e.nodeAId) ||
              movidos.contains(e.nodeBId) ||
              tracadoM323b.contains(e.id))
          .toList();
      expect(campanha, hasLength(103));
      for (final e in campanha) {
        final l1 = edgeL1Length(
            e, graph.nodeById(e.nodeAId)!, graph.nodeById(e.nodeBId)!);
        expect(e.weight, closeTo(l1, 1e-9), reason: e.id);
      }
      expect(
        {
          for (final id in ['E0156', 'E0163', 'E0811', 'E1281', 'E0723',
              'E0724', 'E1857', 'E1858'])
            id: graph.edges.singleWhere((e) => e.id == id).weight,
        },
        {
          // E0163 206 -> 152 e E0724/E1858 124,5 -> 70,5 desde a F5.1B: sem o
          // degrau de 54 na Avenida O.
          'E0156': 217.0, 'E0163': 152.0, 'E0811': 130.0, 'E1281': 130.0,
          'E0723': 81.5, 'E0724': 70.5, 'E1857': 81.5, 'E1858': 70.5,
        },
      );
    });
  });

  group('rotas reais pelas transições', () {
    void semPontoDeTracadoNaSessao(RecommendedRouteFound r) {
      final caminho = r.plan.path.map((n) => n.id).toSet();
      final cps = r.instructions.checkpoints.map((c) => c.node.id);
      expect(caminho.containsAll(cps), isTrue);
      final s = CheckpointSession.start(r);
      expect(s.checkpoints.map((c) => c.node.id), cps);
      expect(s.totalSteps, r.instructions.instructions.length);
    }

    /// Mapa, checkpoint e instrução descrevem a MESMA decisão: a linha não
    /// volta sobre perna de traçado; cada checkpoint de mudança de via tem
    /// ponto físico de decisão num vértice da linha; e a curva desse
    /// vértice, na linha desenhada, é a da instrução.
    void coerente(RecommendedRouteFound r) {
      final g = RouteMapGeometry.fromPlan(r.plan, frame);
      final l = g.polyline;
      for (var v = 1; v < l.length - 1; v++) {
        final ux = l[v].x - l[v - 1].x, uy = l[v].y - l[v - 1].y;
        final wx = l[v + 1].x - l[v].x, wy = l[v + 1].y - l[v].y;
        final retorno = ux * wx + uy * wy < 0 && (ux * wy - uy * wx).abs() < 1e-9;
        expect(retorno, isFalse, reason: 'vai-e-volta em ${l[v]}');
      }
      final cps = r.instructions.checkpoints;
      for (final i in r.instructions.instructions.skip(1)) {
        final cp = cps[i.index];
        final p = frame.projectDomain(cp.decisionPoint!.x, cp.decisionPoint!.y);
        final v = l.indexOf(p);
        expect(v, greaterThan(0), reason: '${cp.node.id}: $p fora da linha');
        // Imagem (+y para baixo): cross > 0 é DIREITA (CLAUDE.md §7.4).
        final cross = (l[v].x - l[v - 1].x) * (l[v + 1].y - l[v].y) -
            (l[v].y - l[v - 1].y) * (l[v + 1].x - l[v].x);
        expect(
          i.kind,
          cross > 0
              ? RouteInstructionKind.turnRight
              : cross < 0
                  ? RouteInstructionKind.turnLeft
                  : RouteInstructionKind.continueAhead,
          reason: cp.node.id,
        );
      }
    }

    /// O mesmo percurso no sentido inverso (mesmas arestas, ordem inversa):
    /// as mesmas decisões, no mesmo ponto físico, com a curva espelhada.
    void espelhado(RecommendedRouteFound r) {
      final p = r.plan;
      final inverso = RoutePlanFound(
        path: p.path.reversed.toList(),
        edges: p.edges.reversed.toList(),
        totalWeight: p.totalWeight,
        viaChanges: p.viaChanges,
        destinationNodeId: p.path.first.id,
        dminWeight: p.dminWeight,
        weightLimit: p.weightLimit,
      );
      final ida = r.instructions;
      final volta = const RouteInstructionGenerator().generate(inverso);
      final decIda = ida.checkpoints.skip(1).take(ida.checkpoints.length - 2).toList();
      final decVolta =
          volta.checkpoints.skip(1).take(volta.checkpoints.length - 2).toList();
      expect(decVolta.map((c) => c.node.id), decIda.reversed.map((c) => c.node.id));
      for (var k = 0; k < decIda.length; k++) {
        final a = decIda[k], b = decVolta[decIda.length - 1 - k];
        expect(b.decisionPoint, a.decisionPoint, reason: a.node.id);
        final ka = ida.instructions[a.instructionIndex!].kind;
        final kb = volta.instructions[b.instructionIndex!].kind;
        expect(kb, switch (ka) {
          RouteInstructionKind.turnLeft => RouteInstructionKind.turnRight,
          RouteInstructionKind.turnRight => RouteInstructionKind.turnLeft,
          _ => ka,
        }, reason: a.node.id);
      }
    }

    test('N→O pela Avenida O vindo do sul: a curva, o checkpoint e a linha '
        'são o mesmo ponto da faixa (sem subir até O e voltar)', () async {
      final r = await rota('P|PA0667', 'EXP227', 'HUB.ME');
      expect(r.instructions.checkpoints.map((c) => c.node.id),
          ['P|PA0667', 'X|Rua 7|Avenida O', 'P|PA0542']);
      expect(r.instructionTexts, [
        'Siga pela Avenida O até a Rua 7.',
        'Vire à esquerda e siga pela Rua 7 até HUB.ME. O stand fica à sua '
            'direita.',
      ]);
      final cp = r.instructions.checkpoints[1].decisionPoint!;
      expect(frame.projectDomain(cp.x, cp.y), const MapPoint(2276, 1880));
      final g = RouteMapGeometry.fromPlan(r.plan, frame);
      expect(g.polyline, isNot(contains(const MapPoint(2276, 1826))),
          reason: 'o nó lógico O (y 1826) não é visitado');
      expect(g.polyline, containsAllInOrder(const [
        MapPoint(2276, 2041), MapPoint(2276, 1880), MapPoint(2135, 1880),
      ]));
      expect(g.nodePoint(2), const MapPoint(2276, 1880),
          reason: 'no mapa, O fica no ponto da curva');
      coerente(r);
      espelhado(r);
      semPontoDeTracadoNaSessao(r);
    });

    test('Rua 7 → Avenida O para o sul (BONO HOME): vira à direita na faixa, '
        'sem subir até O e voltar', () async {
      final r = await rota('P|PA0593', 'EXP014', 'BONO HOME');
      expect(r.plan.edges.map((e) => e.id), contains('E0163'));
      expect(r.instructions.checkpoints.map((c) => c.node.id),
          ['P|PA0593', 'X|Rua 7|Avenida O', 'P|PA0030']);
      expect(r.instructionTexts, [
        'Siga pela Rua 7 até a Avenida O.',
        'Vire à direita e siga pela Avenida O até BONO HOME. O stand fica à '
            'sua esquerda.',
      ]);
      final cp = r.instructions.checkpoints[1].decisionPoint!;
      expect(frame.projectDomain(cp.x, cp.y), const MapPoint(2276, 1880));
      final g = RouteMapGeometry.fromPlan(r.plan, frame);
      expect(g.polyline, isNot(contains(const MapPoint(2276, 1826))));
      expect(g.polyline.last, const MapPoint(2276, 1933.5));
      coerente(r);
      espelhado(r);
      semPontoDeTracadoNaSessao(r);
    });

    test('coerência e espelhamento nas rotas das fronteiras e na 5L',
        () async {
      for (final (origem, exp, nome) in [
        ('P|PA0001', 'EXP094', '5L TREVISAN'),
        ('P|PA0002', 'EXP094', '5L TREVISAN'),
        ('P|PA0593', 'EXP083', 'TREES & CO'),
        ('P|PA0593', 'EXP010', 'AZZU'),
        ('P|PA0593', 'EXP313', 'X'), // Rua 7 → Avenida G para o sul
        ('P|PA0445', 'EXP097', 'ALUMÍNIO NACIONAL / THIKA'), // Av N do sul
        ('P|PA0667', 'EXP165', 'X'), // O → N → Avenida N
        ('P|PA0260', 'EXP083', 'TREES & CO'),
        ('P|PA0149', 'EXP327', 'LEHAVÍ'),
      ]) {
        final r = await rota(origem, exp, nome);
        coerente(r);
        espelhado(r);
      }
    });

    test('G→H: NATUARTE → TREES & CO numa só instrução, desviando pela '
        'Avenida G', () async {
      final r = await rota('P|PA0593', 'EXP083', 'TREES & CO');
      expect(r.plan.edges.map((e) => e.id), contains('E0156'));
      expect(r.instructions.checkpoints.map((c) => c.node.id),
          ['P|PA0593', 'P|PA0182']);
      expect(r.instructionTexts,
          ['Siga pela Rua 7 até TREES & CO. O stand fica à sua esquerda.']);
      final g = RouteMapGeometry.fromPlan(r.plan, frame);
      expect(g.polyline, containsAllInOrder(const [
        MapPoint(1204, 1869), MapPoint(1030, 1869), MapPoint(1030, 1826),
      ]));
      expect(g.nodePolylineIndices, hasLength(r.plan.path.length));
      semPontoDeTracadoNaSessao(r);
    });

    test('Rua 7 pela faixa N–O e depois Avenida O para o norte: vira à '
        'esquerda', () async {
      final r = await rota('P|PA0593', 'EXP010', 'AZZU');
      expect(r.plan.edges.map((e) => e.id), contains('E0163'));
      final i = r.instructions.instructions;
      expect(i[1].via, 'Avenida O');
      expect(i[1].kind, RouteInstructionKind.turnLeft);
      semPontoDeTracadoNaSessao(r);
    });

    test('CROMUS → TREES & CO pelo acesso com traçado', () async {
      final r = await rota('P|PA0260', 'EXP083', 'TREES & CO');
      expect(r.plan.edges.map((e) => e.id).first, 'E0811');
      expect(r.instructionTexts,
          ['Siga pela Rua 7 até TREES & CO. O stand fica à sua esquerda.']);
      expect(RouteMapGeometry.fromPlan(r.plan, frame).polyline.take(3), const [
        MapPoint(1117, 1869), MapPoint(1030, 1869), MapPoint(1030, 1826),
      ]);
      semPontoDeTracadoNaSessao(r);
    });

    test('ALUMÍNIO (PA0216): chega pela faixa vindo de N, stand à esquerda',
        () async {
      final r = await rota('P|PA0593', 'EXP097', 'ALUMÍNIO NACIONAL / THIKA');
      expect(r.plan.destinationNodeId, 'P|PA0216');
      expect(r.plan.edges.last.id, 'E0723');
      expect(r.instructionTexts.last,
          'Siga pela Rua 7 até ALUMÍNIO NACIONAL / THIKA. O stand fica à sua '
          'esquerda.');
      semPontoDeTracadoNaSessao(r);
    });

    test('LEHAVÍ (PA0785): chega pela faixa vindo de O, stand à esquerda',
        () async {
      final r = await rota('P|PA0149', 'EXP327', 'LEHAVÍ');
      expect(r.plan.destinationNodeId, 'P|PA0785');
      expect(r.plan.edges.last.id, 'E1858');
      expect(r.instructionTexts.last,
          'Vire à direita e siga pela Rua 7 até LEHAVÍ. O stand fica à sua '
          'esquerda.');
      semPontoDeTracadoNaSessao(r);
    });
  });
}
