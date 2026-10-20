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
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/stand_side.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/map/route_map_geometry.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Rotas do teste físico do M3.2, pelo **pipeline real** do app (serviço de
/// rota + catálogo, com o `lado` do ponto final): as frases exatas que o
/// aparelho mostra no modelo por ponto de decisão e a garantia de que a
/// redação não mexeu em caminho, checkpoints nem sessão.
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
      edgeGeometryCsv: read('arestas_geometria.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
    );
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

  // (nome, origem, expositor, rótulo, frases, checkpoints — estes últimos
  // registrados ANTES de qualquer mudança de redação e iguais desde então)
  final casos = <(String, String, String, String, List<String>, List<String>)>[
    (
      '3UD PLASTIC (Rua 11) → 5L TREVISAN',
      'P|PA0001',
      'EXP094',
      '5L TREVISAN',
      [
        'Siga pela Rua 11 até a Avenida L.',
        'Vire à esquerda e siga pela Avenida L até a Rua 7.',
        'Vire à direita e siga pela Rua 7 até 5L TREVISAN. O stand fica à '
            'sua esquerda.',
      ],
      ['P|PA0001', 'X|Rua 11|Avenida L', 'X|Rua 7|Avenida L', 'P|PA0207'],
    ),
    (
      '3UD PLASTIC (Avenida P) → 5L TREVISAN',
      'P|PA0002',
      'EXP094',
      '5L TREVISAN',
      [
        'Siga pela Avenida P até a Rua 7.',
        'Vire à direita e siga pela Rua 7 até 5L TREVISAN. O stand fica à '
            'sua esquerda.',
      ],
      ['P|PA0002', 'X|Rua 7|Avenida P', 'P|PA0207'],
    ),
    (
      'SHOW HOUSE (Rua 10) → SMO IMPORTADORA',
      'P|PA0393',
      'EXP170',
      'SMO IMPORTADORA',
      [
        'Siga pela Rua 10 até a Avenida G.',
        'Vire à esquerda e siga pela Avenida G até a Rua 7.',
        'Vire à direita e siga pela Rua 7 até SMO IMPORTADORA. O stand fica '
            'à sua esquerda.',
      ],
      ['P|PA0393', 'X|Rua 10|Avenida G', 'X|Rua 7|Avenida G', 'P|PA0395'],
    ),
    // M3.2.3B mudou ESTA rota (dado, não redação): pela Rua 7 ela custava
    // 2933 e passou a 3041 (+43 em G→H, +65 em N→O), fora de 1,02 × 2933;
    // a alternativa pela Rua 9 e Avenida D, que já empatava em 2933, fica.
    // Até o M3.2.3A: Avenida Q → Rua 7 (checkpoints PA0394, Rua 7 × Q,
    // PA0395).
    // F5.1C.2 mudou ESTA rota de novo (dado, não redação): com os eixos reais
    // do Anexo Oeste, o caminho pela Rua 9 do anexo e pela passagem do Food
    // Truck Park (Avenida D) passou de 2933 a 2977 (+31 na Rua 9 E→G, +13 na
    // Avenida D), e o pela Avenida G e Rua 7 de 2933 a 2951 (+18, degrau da
    // Rua 7 na Avenida F). Os dois têm 3 mudanças de via e cabem em 1,02 ×
    // 2951: vence o mais barato. Até a F5.1C.1: Rua 9 → Avenida D → Rua 7
    // (checkpoints PA0394, Rua 9 × Q, Rua 9 × D, Rua 7 × D, PA0395).
    (
      'SHOW HOUSE (Avenida Q) → SMO IMPORTADORA',
      'P|PA0394',
      'EXP170',
      'SMO IMPORTADORA',
      [
        'Siga pela Avenida Q até a Rua 9.',
        'Vire à direita e siga pela Rua 9 até a Avenida G.',
        'Vire à esquerda e siga pela Avenida G até a Rua 7.',
        'Vire à direita e siga pela Rua 7 até SMO IMPORTADORA. O stand fica '
            'à sua esquerda.',
      ],
      [
        'P|PA0394',
        'X|Rua 9|Avenida Q',
        'X|Rua 9|Avenida G',
        'X|Rua 7|Avenida G',
        'P|PA0395',
      ],
    ),
  ];

  for (final (nome, origem, expositor, rotulo, frases, checkpoints) in casos) {
    group(nome, () {
      late RecommendedRouteFound r;
      setUpAll(() async => r = await rota(origem, expositor, rotulo));

      test('frases exatas, uma por etapa', () {
        expect(r.instructionTexts, frases);
      });

      test('a tela de chegada repete exatamente o lado que a frase final '
          'afirma', () {
        final ultima = r.instructionTexts.last;
        expect(
          r.arrivalStandSide,
          ultima.contains('O stand fica à sua esquerda')
              ? StandSide.left
              : ultima.contains('O stand fica à sua direita')
                  ? StandSide.right
                  : null,
        );
      });

      test('cada frase termina no próximo checkpoint', () {
        final cps = r.instructions.checkpoints;
        for (var k = 0; k < r.instructionTexts.length - 1; k++) {
          // O checkpoint k+1 é um cruzamento; a frase k nomeia a via que
          // cruza a atual ali — o mesmo lugar que a tela pede para
          // confirmar.
          final alvo = cps[k + 1].node;
          final via = r.instructions.instructions[k].via;
          final cruzaCom = alvo.rua == via ? alvo.avenida : alvo.rua;
          expect(r.instructionTexts[k], endsWith('até a $cruzaCom.'),
              reason: 'etapa ${k + 1}');
        }
        expect(r.instructionTexts.last, contains('até $rotulo'));
      });

      test('checkpoints e sessão iguais aos de antes da redação', () {
        expect(r.instructions.checkpoints.map((c) => c.node.id).toList(),
            checkpoints);
        expect(r.plan.path.last.id, checkpoints.last);
        expect(r.plan.destinationNodeId, checkpoints.last);
        // N instruções ↔ N + 1 checkpoints, uma frase por instrução.
        expect(r.instructions.instructions, hasLength(checkpoints.length - 1));
        expect(r.instructionTexts, hasLength(checkpoints.length - 1));

        final inicio = CheckpointSession.start(r);
        expect(inicio.totalSteps, checkpoints.length - 1);
        expect(inicio.pendingCheckpoint!.node.id, checkpoints[1]);
        expect(inicio.currentInstructionText, frases.first);

        // Avanço e proteção contra toque duplo inalterados.
        final pendente = inicio.pendingCheckpoint!;
        final depois = inicio.confirm(pendente)!;
        expect(depois.confirmedSteps, 1);
        expect(depois.confirm(pendente), isNull,
            reason: 'o mesmo checkpoint não avança duas vezes');
        expect(depois.currentInstructionText, frases[1]);
      });
    });
  }

  group('3UD PLASTIC (Rua 11) → 5L: sem cruzamentos de passagem', () {
    test('1ª frase: Rua 11 e Avenida L, nunca Avenida P', () async {
      final r = await rota('P|PA0001', 'EXP094', '5L TREVISAN');
      expect(r.instructionTexts[0], contains('Rua 11'));
      expect(r.instructionTexts[0], contains('Avenida L'));
      expect(r.instructionTexts[0], isNot(contains('Avenida P')));
    });

    test('2ª frase: Avenida L e Rua 7, nunca Rua 10', () async {
      final r = await rota('P|PA0001', 'EXP094', '5L TREVISAN');
      expect(r.instructionTexts[1], contains('Avenida L'));
      expect(r.instructionTexts[1], contains('Rua 7'));
      expect(r.instructionTexts[1], isNot(contains('Rua 10')));
    });
  });

  /// Chegada à 5L TREVISAN conferida contra evidência **independente** da
  /// associação PA↔expositor da base (que seria circular):
  ///
  /// - planilha validada (`ExpoGo_ABCasa_Base_Espacial_VALIDADA.xlsx`,
  ///   aba ORDEM_QUARTEIRAO, Q121): quarteirão Rua 7 (norte) / Rua 5 (sul)
  ///   × Avenida K (oeste) / Avenida L (leste); fileira que margeia a
  ///   Rua 7, ordem oeste→leste "NATUARTE → 5L TREVISAN";
  /// - planta oficial (`PLANTA-ABCASA-2026.png`, medida em pixels da
  ///   imagem): NATUARTE ocupa x 1657–1709 e 5L TREVISAN x 1709–1799, no
  ///   quarteirão ao sul do corredor da Rua 7.
  group('5L TREVISAN: chegada contra evidência independente', () {
    const natuarteX = (1657.0, 1709.0);
    const cincoLX = (1709.0, 1799.0);

    test('a rota termina em frente à 5L, não em frente à NATUARTE', () async {
      final r = await rota('P|PA0001', 'EXP094', '5L TREVISAN');
      final fim = RouteMapGeometry.fromPlan(r.plan, frame).destination;

      expect(fim.x, inInclusiveRange(cincoLX.$1, cincoLX.$2));
      expect(fim.x, isNot(inInclusiveRange(natuarteX.$1, natuarteX.$2 - 1)));
      // Na via que a fileira margeia.
      expect(r.plan.path.last.rua, 'Rua 7');
    });

    test('a ordem da fileira bate: acesso da NATUARTE a oeste do da 5L',
        () async {
      final natuarte = (await catalog.approachNodeIdsOfExpositor('EXP245'))
          .map(graph.nodeById)
          .where((n) => n!.rua == 'Rua 7')
          .single!;
      final cincoL = graph.nodeById('P|PA0207')!;
      expect(natuarte.x, inInclusiveRange(natuarteX.$1, natuarteX.$2));
      expect(natuarte.x, lessThan(cincoL.x));
    });

    test('o stand fica ao sul da Rua 7: chegando para oeste, à esquerda',
        () async {
      final r = await rota('P|PA0001', 'EXP094', '5L TREVISAN');
      // Rua 7 é a borda NORTE do Q121: o stand está ao sul dela.
      expect(r.instructionTexts.last, endsWith('O stand fica à sua esquerda.'));
    });
  });
}
