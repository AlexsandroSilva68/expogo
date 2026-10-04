/// Progressão por checkpoints confirmados (Fase 4.5).
///
/// Duas frentes:
///
/// - **fixture sintética**, para exercitar limites e a ordem exata da
///   progressão com números escritos à mão;
/// - **rota real da ABCasa**, para provar que a relação entre instruções e
///   checkpoints assumida aqui é a que o gerador da Fase 3 realmente
///   produz.
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_checkpoint.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/route_plan.dart';

void main() {
  const origemPlace = Place(
    id: 'referencia:P|PA0001',
    type: PlaceType.referencePoint,
    displayName: 'Rua 11 — ao lado de ZEEK',
    technicalId: 'P|PA0001',
  );
  const destinoPlace = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    technicalId: 'EXP001',
  );

  GraphNode no(String id) =>
      GraphNode(id: id, name: id, x: 0, y: 0, type: GraphNodeType.crossing);

  GraphEdge aresta(String a, String b, String via) => GraphEdge(
    nodeAId: a,
    nodeBId: b,
    weight: 10,
    type: GraphEdgeType.corridor,
    via: via,
    direction: GraphEdgeDirection.bidirectional,
  );

  /// Rota sintética com [textos.length] trechos de via, montada com a
  /// mesma forma que o gerador produz: N instruções e N+1 checkpoints.
  RecommendedRouteFound rotaComEtapas(List<String> textos) {
    final nodes = [for (var i = 0; i <= textos.length; i++) no('N$i')];
    final edges = [
      for (var i = 0; i < textos.length; i++)
        aresta('N$i', 'N${i + 1}', 'Via $i'),
    ];
    final instrucoes = [
      for (var i = 0; i < textos.length; i++)
        RouteInstruction(
          index: i,
          kind: i == 0
              ? RouteInstructionKind.departure
              : RouteInstructionKind.turnRight,
          direction: null,
          via: 'Via $i',
          decisionNode: nodes[i],
          segmentEdges: [edges[i]],
          endsAtDestination: i == textos.length - 1,
          destinationNode: i == textos.length - 1 ? nodes.last : null,
        ),
    ];
    final checkpoints = <RouteCheckpoint>[
      for (var i = 0; i < textos.length; i++)
        RouteCheckpoint(
          index: i,
          kind: i == 0
              ? RouteCheckpointKind.origin
              : RouteCheckpointKind.viaChange,
          node: nodes[i],
          nextVia: 'Via $i',
          instructionIndex: i,
        ),
      RouteCheckpoint(
        index: textos.length,
        kind: RouteCheckpointKind.arrival,
        node: nodes.last,
        nextVia: null,
        instructionIndex: null,
      ),
    ];

    return RecommendedRouteFound(
      origin: origemPlace,
      destination: destinoPlace,
      plan: RoutePlanFound(
        path: nodes,
        edges: edges,
        totalWeight: 10.0 * textos.length,
        viaChanges: textos.length - 1,
        destinationNodeId: nodes.last.id,
        dminWeight: 10.0 * textos.length,
        weightLimit: 10.2 * textos.length,
      ),
      instructions: RouteInstructions(
        instructions: instrucoes,
        checkpoints: checkpoints,
      ),
      instructionTexts: textos,
    );
  }

  /// Rota de custo zero, como a Fase 4.4 produz quando origem e destino
  /// resolvem para o mesmo nó: nenhuma instrução, só o checkpoint de
  /// chegada.
  RecommendedRouteFound rotaCustoZero() {
    final ponto = no('N0');
    return RecommendedRouteFound(
      origin: origemPlace,
      destination: destinoPlace,
      plan: RoutePlanFound(
        path: [ponto],
        edges: const [],
        totalWeight: 0,
        viaChanges: 0,
        destinationNodeId: ponto.id,
        dminWeight: 0,
        weightLimit: 0,
      ),
      instructions: RouteInstructions(
        instructions: const [],
        checkpoints: [
          RouteCheckpoint(
            index: 0,
            kind: RouteCheckpointKind.arrival,
            node: ponto,
            nextVia: null,
            instructionIndex: null,
          ),
        ],
      ),
      instructionTexts: const [],
    );
  }

  group('Início da sessão', () {
    test('começa na origem, sem nada confirmado, na primeira instrução', () {
      final session = CheckpointSession.start(
        rotaComEtapas(const ['Siga pela Via 0.', 'Vire à direita na Via 1.']),
      );

      expect(session.confirmedSteps, 0);
      expect(session.hasArrived, isFalse);
      expect(session.totalSteps, 2);
      expect(session.currentStepNumber, 1);
      expect(session.currentInstructionText, 'Siga pela Via 0.');
      expect(session.currentInstruction!.index, 0);

      // Posição lógica = origem, pelo checkpoint de origem.
      expect(session.logicalPosition.kind, RouteCheckpointKind.origin);
      expect(session.logicalPosition.node.id, 'N0');
      expect(session.pendingCheckpoint!.index, 1);
    });

    test('total de etapas são os checkpoints confirmáveis, não o tamanho da '
        'lista de checkpoints', () {
      final route = rotaComEtapas(const ['a', 'b', 'c']);
      final session = CheckpointSession.start(route);

      // Contrato real do gerador: N instruções, N+1 checkpoints.
      expect(route.instructions.instructions, hasLength(3));
      expect(route.instructions.checkpoints, hasLength(4));
      // O "de Y" é 3, não 4: a origem não é confirmável.
      expect(session.totalSteps, 3);
    });
  });

  group('Avanço', () {
    test('confirmar avança exatamente uma etapa e move a posição lógica', () {
      var session = CheckpointSession.start(
        rotaComEtapas(const ['Siga pela Via 0.', 'Vire à direita na Via 1.']),
      );

      session = session.confirm(session.pendingCheckpoint!)!;

      expect(session.confirmedSteps, 1);
      expect(session.currentStepNumber, 2);
      expect(session.currentInstructionText, 'Vire à direita na Via 1.');
      expect(session.hasArrived, isFalse);
      // Posição lógica = checkpoint confirmado.
      expect(session.logicalPosition.index, 1);
      expect(session.logicalPosition.kind, RouteCheckpointKind.viaChange);
      expect(session.logicalPosition.node.id, 'N1');
    });

    test('percorrer todas as etapas segue a ordem dos checkpoints', () {
      final route = rotaComEtapas(const ['a', 'b', 'c']);
      var session = CheckpointSession.start(route);
      final confirmados = <int>[];

      while (!session.hasArrived) {
        final pendente = session.pendingCheckpoint!;
        confirmados.add(pendente.index);
        session = session.confirm(pendente)!;
      }

      expect(confirmados, [1, 2, 3]);
      expect(session.hasArrived, isTrue);
      expect(session.logicalPosition.kind, RouteCheckpointKind.arrival);
      expect(session.logicalPosition.index, 3);
      expect(session.currentInstructionText, isNull);
      expect(session.currentStepNumber, isNull);
    });

    test('confirmar um checkpoint que não é o pendente é ignorado — é o que '
        'torna toque repetido inofensivo', () {
      var session = CheckpointSession.start(
        rotaComEtapas(const ['a', 'b', 'c']),
      );
      final primeiro = session.pendingCheckpoint!;

      session = session.confirm(primeiro)!;
      expect(session.confirmedSteps, 1);

      // Segunda confirmação do MESMO checkpoint (como faria um segundo
      // toque no botão ainda não reconstruído).
      expect(session.confirm(primeiro), isNull);

      // E um checkpoint fora de ordem também não pula etapa.
      final futuro = session.checkpoints.last;
      expect(session.confirm(futuro), isNull);
      expect(session.confirmedSteps, 1);
    });
  });

  group('Pertencimento à sessão', () {
    test('checkpoint da rota A não confirma a sessão da rota B, mesmo com '
        'índice idêntico', () {
      final rotaA = rotaComEtapas(const ['a1', 'a2']);
      final rotaB = rotaComEtapas(const ['b1', 'b2']);

      final sessionA = CheckpointSession.start(rotaA);
      final sessionB = CheckpointSession.start(rotaB);

      final pendenteA = sessionA.pendingCheckpoint!;
      final pendenteB = sessionB.pendingCheckpoint!;

      // O cenário só é significativo se houver colisão estrutural: os
      // índices reiniciam em cada rota, então os dois são "1".
      expect(pendenteA.index, pendenteB.index);
      expect(pendenteA.kind, pendenteB.kind);
      expect(pendenteA.node.id, pendenteB.node.id);
      // ...mas são objetos distintos, de rotas distintas.
      expect(identical(pendenteA, pendenteB), isFalse);

      final resultado = sessionB.confirm(pendenteA);

      expect(
        resultado,
        isNull,
        reason:
            'índice igual não é credencial: o checkpoint é de outra '
            'rota e não pode avançar esta sessão',
      );
      // A sessão B segue intacta.
      expect(sessionB.confirmedSteps, 0);
      expect(sessionB.logicalPosition.kind, RouteCheckpointKind.origin);
      expect(identical(sessionB.pendingCheckpoint, pendenteB), isTrue);
      expect(sessionB.hasArrived, isFalse);
    });

    test('checkpoint fabricado fora da rota, com o mesmo índice do pendente, '
        'é rejeitado', () {
      final session = CheckpointSession.start(rotaComEtapas(const ['a', 'b']));
      final pendente = session.pendingCheckpoint!;

      final falsificado = RouteCheckpoint(
        index: pendente.index,
        kind: pendente.kind,
        node: pendente.node,
        nextVia: pendente.nextVia,
        instructionIndex: pendente.instructionIndex,
      );

      expect(session.confirm(falsificado), isNull);
      expect(session.confirmedSteps, 0);
      expect(identical(session.pendingCheckpoint, pendente), isTrue);
    });

    test('a confirmação válida usa a própria instância pendente da sessão', () {
      var session = CheckpointSession.start(rotaComEtapas(const ['a', 'b']));
      final pendente = session.pendingCheckpoint!;

      session = session.confirm(pendente)!;

      expect(session.confirmedSteps, 1);
      // A posição lógica passou a ser exatamente aquele objeto.
      expect(identical(session.logicalPosition, pendente), isTrue);
    });
  });

  group('Limites', () {
    test('não avança além da chegada', () {
      var session = CheckpointSession.start(rotaComEtapas(const ['a']));
      session = session.confirm(session.pendingCheckpoint!)!;

      expect(session.hasArrived, isTrue);
      expect(session.pendingCheckpoint, isNull);
      // Nem com o último checkpoint em mãos.
      expect(session.confirm(session.checkpoints.last), isNull);
      expect(session.confirmedSteps, 1);
    });

    test('origem igual ao destino: já nasce chegada, sem etapa fictícia', () {
      final session = CheckpointSession.start(rotaCustoZero());

      expect(session.totalSteps, 0);
      expect(session.hasArrived, isTrue);
      expect(session.currentStepNumber, isNull);
      expect(session.currentInstructionText, isNull);
      expect(session.pendingCheckpoint, isNull);
      expect(session.logicalPosition.kind, RouteCheckpointKind.arrival);
      expect(session.goBack(), isNull, reason: 'nunca antes da origem');
    });
  });

  group('Retrocesso', () {
    test('volta exatamente uma etapa e nunca antes da origem', () {
      var session = CheckpointSession.start(rotaComEtapas(const ['a', 'b']));
      expect(session.goBack(), isNull, reason: 'na origem não há para onde');

      session = session.confirm(session.pendingCheckpoint!)!;
      session = session.goBack()!;

      expect(session.confirmedSteps, 0);
      expect(session.logicalPosition.kind, RouteCheckpointKind.origin);
      expect(session.currentStepNumber, 1);
    });

    test('voltar da chegada desmarca o estado de chegada', () {
      var session = CheckpointSession.start(rotaComEtapas(const ['a']));
      session = session.confirm(session.pendingCheckpoint!)!;
      expect(session.hasArrived, isTrue);

      session = session.goBack()!;

      expect(session.hasArrived, isFalse);
      expect(session.currentStepNumber, 1);
      expect(session.logicalPosition.kind, RouteCheckpointKind.origin);
    });
  });

  group('Rota real da ABCasa', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    late Database db;
    late PlaceCatalog catalog;
    late RecommendedRouteFound rotaReal;

    String read(String name) =>
        File('assets/base_espacial/$name').readAsStringSync();

    setUpAll(() async {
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
      catalog = PlaceCatalog(CatalogoRepository(db));
      final graph = await GraphRepository(db).loadGraph();

      // Âncoras conhecidas da base: `P|PA0003` é o nó da referência PA0003
      // e EXP001 é "3UD PLASTIC".
      final result = await const RecommendedRouteService().plan(
        graph: graph,
        catalog: catalog,
        origin: (await catalog.placeById('referencia:P|PA0003'))!,
        destination: (await catalog.placeById('expositor:EXP001'))!,
      );
      rotaReal = result as RecommendedRouteFound;
    });

    tearDownAll(() async => db.close());

    test('o gerador real entrega N instruções e N+1 checkpoints — as listas '
        'não têm o mesmo tamanho', () {
      final instrucoes = rotaReal.instructions.instructions;
      final checkpoints = rotaReal.instructions.checkpoints;

      expect(instrucoes, isNotEmpty);
      expect(checkpoints, hasLength(instrucoes.length + 1));
      expect(checkpoints.first.kind, RouteCheckpointKind.origin);
      expect(checkpoints.last.kind, RouteCheckpointKind.arrival);
      expect(checkpoints.last.instructionIndex, isNull);

      // A sessão conta etapas pelos confirmáveis, não pela lista inteira.
      final session = CheckpointSession.start(rotaReal);
      expect(session.totalSteps, instrucoes.length);
      expect(session.totalSteps, checkpoints.length - 1);
    });

    test('percorrer a rota real termina na chegada, com posição lógica no '
        'destino e instrução de cada etapa vinda da estrutura', () {
      var session = CheckpointSession.start(rotaReal);
      final instrucoes = rotaReal.instructions.instructions;
      final textos = rotaReal.instructionTexts;

      expect(session.logicalPosition.node.id, 'P|PA0003');

      var etapa = 0;
      while (!session.hasArrived) {
        // A instrução da etapa corrente é a apontada pelo checkpoint em
        // que o usuário está — não um índice de lista de strings.
        expect(session.currentStepNumber, etapa + 1);
        expect(session.currentInstruction, same(instrucoes[etapa]));
        expect(session.currentInstructionText, textos[etapa]);
        expect(session.logicalPosition.instructionIndex, etapa);

        session = session.confirm(session.pendingCheckpoint!)!;
        etapa++;
      }

      expect(etapa, instrucoes.length);
      expect(session.logicalPosition.kind, RouteCheckpointKind.arrival);
      expect(session.logicalPosition.node.id, rotaReal.plan.destinationNodeId);
    });
  });
}
