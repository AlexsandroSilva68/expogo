import 'dart:async';
import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/recommended_route_service.dart';
import 'package:expogo/app/route_request_status.dart';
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
import 'package:expogo/domain/instructions/route_checkpoint.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Database, Sqflite, databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Testes da fundação do boot (Fase 4.1): estados, assincronicidade,
/// idempotência, erro e retry.
///
/// ## Por que os testes "válidos" usam a base real, não um grafo minúsculo
///
/// `BaseEspacialValidator` (Fase 1) compara contagens **fixas** da base da
/// ABCasa — 885 APROXIMACAO, 165 CRUZAMENTO, 3 CONTROLE etc. Um grafo
/// sintético de 2 nós reprova essa validação só pelas contagens, mesmo
/// sendo estruturalmente correto. Como esta fase não pode alterar
/// algoritmos das Fases 1–3, os cenários que precisam chegar a `ready`
/// usam a base real — parseada **uma única vez** em [setUpAll] e reusada
/// por um loader que só devolve o resultado já pronto, para não repetir o
/// custo de parsing a cada teste (a importação em si, por banco isolado,
/// continua rodando uma vez por teste).
///
/// O caminho de erro não tem essa restrição: um cabeçalho de CSV errado já
/// reprova a validação imediatamente, sem depender de nenhuma contagem.
///
/// Cada teste que precisa de banco usa um **arquivo temporário próprio**
/// (nunca `inMemoryDatabasePath` compartilhado, que já causou falso
/// isolamento numa fase anterior do projeto).
void main() {
  // O boot lê o pacote espacial embutido (manifesto e planta) pelo
  // `rootBundle`, como no app (ADR-F53-001, Fase 2).
  TestWidgetsFlutterBinding.ensureInitialized();
  late BaseEspacialLoadResult realLoad;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    String read(String name) =>
        File('assets/base_espacial/$name').readAsStringSync();

    realLoad = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      edgeGeometryCsv: read('arestas_geometria.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
    );
    // Falha aqui, e não em cada teste, se a base do repositório regredir.
    expect(realLoad.isValid, isTrue, reason: realLoad.report.format());
  });

  Future<String> newTempDbPath() async {
    final tempDir = await Directory.systemTemp.createTemp('expogo_nsc_test_');
    addTearDown(() => tempDir.delete(recursive: true));
    return p.join(tempDir.path, 'expogo.db');
  }

  Future<int> countRows(Database db, String table) async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')) ??
      0;

  group('Estados do boot — base real', () {
    test('idle antes de initialize()', () async {
      final dbPath = await newTempDbPath();
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: _PrebuiltLoader(realLoad),
      );
      addTearDown(() => controller.database?.close());

      expect(controller.status, NavigationSessionStatus.idle);
      expect(controller.graph, isNull);

      await controller.initialize();
    });

    test(
      'initialize() entra em loading antes de terminar — não bloqueia',
      () async {
        final dbPath = await newTempDbPath();
        final controller = NavigationSessionController(
          openDatabase: () async => AppDatabase.open(dbPath),
          loader: _PrebuiltLoader(realLoad),
        );
        addTearDown(() => controller.database?.close());

        final future = controller.initialize();
        // Observável SEM esperar: a função roda sincronamente até o
        // primeiro `await` interno, e `status` já é `loading` ali.
        expect(controller.status, NavigationSessionStatus.loading);

        await future;
        expect(controller.status, NavigationSessionStatus.ready);
      },
    );

    test('ready expõe o grafo real carregado', () async {
      final dbPath = await newTempDbPath();
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: _PrebuiltLoader(realLoad),
      );
      addTearDown(() => controller.database?.close());

      await controller.initialize();

      expect(controller.status, NavigationSessionStatus.ready);
      expect(controller.graph, isNotNull);
      expect(controller.graph!.nodes, hasLength(1100));
      expect(controller.graph!.edges, hasLength(2112));
      // Explicitamente não é o corredor fictício de 7 nós.
      expect(controller.graph!.nodes.length, isNot(7));
      expect(controller.error, isNull);
    });

    test(
      'ready expõe a transformação de eixo persistida na importação (M3.1)',
      () async {
        final dbPath = await newTempDbPath();
        final controller = NavigationSessionController(
          openDatabase: () async => AppDatabase.open(dbPath),
          loader: _PrebuiltLoader(realLoad),
        );
        addTearDown(() => controller.database?.close());

        expect(controller.spatialTransform, isNull);

        await controller.initialize();

        final transform = controller.spatialTransform!;
        // Eixo de reflexão = maior y da base (2795 desde a F5.1C.2, a Rua 1
        // corrigida; era 2820), não a altura da planta.
        expect(transform.maxImageY, 2795);
        expect(
          transform.maxImageY,
          await GraphRepository(controller.database!).readMaxImageY(),
        );
        // Voltar à coordenada da planta devolve o y do CSV.
        final node = controller.graph!.nodeById('X|Rua 10|Avenida G')!;
        expect(node.x, 1030);
        expect(transform.toImageY(node.y), 1197);
      },
    );
  });

  group('Erro', () {
    test(
      'base reprovada na validação cai em error, nunca em ready parcial',
      () async {
        final dbPath = await newTempDbPath();
        final controller = NavigationSessionController(
          openDatabase: () async => AppDatabase.open(dbPath),
          loader: const _InvalidHeaderLoader(),
        );
        addTearDown(() => controller.database?.close());

        await controller.initialize();

        expect(controller.status, NavigationSessionStatus.error);
        expect(controller.graph, isNull);
        expect(controller.errorMessage, contains('reprovada'));

        // Nada foi gravado: a importação nunca chega a rodar quando a
        // validação já reprovou.
        final db = controller.database!;
        expect(await countRows(db, 'nodes'), 0);
      },
    );

    test('erro de abertura de banco também cai em error', () async {
      final controller = NavigationSessionController(
        openDatabase: () async => throw StateError('disco cheio'),
        loader: _PrebuiltLoader(realLoad),
      );

      await controller.initialize();

      expect(controller.status, NavigationSessionStatus.error);
      expect(controller.graph, isNull);
      expect(controller.spatialTransform, isNull);
      expect(controller.errorMessage, contains('disco cheio'));
    });
  });

  group('Retry', () {
    test(
      'retry() recupera de uma falha transitória de abertura de banco',
      () async {
        final dbPath = await newTempDbPath();
        var attempts = 0;
        final controller = NavigationSessionController(
          openDatabase: () async {
            attempts++;
            if (attempts == 1) {
              throw StateError('falha simulada, tente de novo');
            }
            return AppDatabase.open(dbPath);
          },
          loader: _PrebuiltLoader(realLoad),
        );
        addTearDown(() => controller.database?.close());

        await controller.initialize();
        expect(controller.status, NavigationSessionStatus.error);

        await controller.retry();

        expect(controller.status, NavigationSessionStatus.ready);
        expect(attempts, 2);
        expect(controller.graph!.nodes, hasLength(1100));
      },
    );
  });

  group('Freshness do dataset (fingerprint)', () {
    test('instalação nova: fingerprint ausente -> importa -> fingerprint '
        'persistido -> ready', () async {
      final dbPath = await newTempDbPath();
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: _PrebuiltLoader(realLoad),
      );
      addTearDown(() => controller.database?.close());

      await controller.initialize();

      expect(controller.status, NavigationSessionStatus.ready);
      final repository = GraphRepository(controller.database!);
      expect(await repository.readDatasetFingerprint(), 'fp-real-base');
    });

    test('dataset atual (fingerprint persistido == fingerprint dos assets): '
        'NÃO reimporta', () async {
      final dbPath = await newTempDbPath();
      final counting = _CountingLoader(_PrebuiltLoader(realLoad));

      final first = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: counting,
      );
      await first.initialize();
      expect(first.status, NavigationSessionStatus.ready);
      expect(counting.calls, 1);
      await first.database!.close();

      final second = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: counting,
      );
      addTearDown(() => second.database?.close());
      await second.initialize();

      expect(second.status, NavigationSessionStatus.ready);
      expect(
        counting.calls,
        1,
        reason: 'fingerprint bateu — não deveria reimportar',
      );
    });

    test('dataset antigo (fingerprint persistido != fingerprint dos assets): '
        'reimporta e atualiza o fingerprint', () async {
      final dbPath = await newTempDbPath();

      final oldVersion = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: _PrebuiltLoader(realLoad, fingerprint: 'fp-v1'),
      );
      await oldVersion.initialize();
      expect(oldVersion.status, NavigationSessionStatus.ready);
      final repoV1 = GraphRepository(oldVersion.database!);
      expect(await repoV1.readDatasetFingerprint(), 'fp-v1');
      await oldVersion.database!.close();

      // Simula uma regeneração dos CSVs sem bump de schemaVersion: mesmo
      // grafo de teste, fingerprint diferente.
      final counting = _CountingLoader(
        _PrebuiltLoader(realLoad, fingerprint: 'fp-v2'),
      );
      final newVersion = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: counting,
      );
      addTearDown(() => newVersion.database?.close());
      await newVersion.initialize();

      expect(newVersion.status, NavigationSessionStatus.ready);
      expect(
        counting.calls,
        1,
        reason: 'fingerprint mudou — deveria reimportar exatamente uma vez',
      );
      final repoV2 = GraphRepository(newVersion.database!);
      expect(await repoV2.readDatasetFingerprint(), 'fp-v2');
    });

    test('banco da Fase 4.1 anterior (maxImageY presente, fingerprint '
        'ausente): reimporta uma vez para adquirir o fingerprint', () async {
      final dbPath = await newTempDbPath();

      // Simula um banco criado antes deste fechamento: só `max_image_y`
      // gravado, sem `dataset_fingerprint` (chave que ainda não existia).
      final legacyDb = await AppDatabase.open(dbPath);
      await GraphRepository(legacyDb).writeMaxImageY(2820.0);
      await legacyDb.close();

      final counting = _CountingLoader(_PrebuiltLoader(realLoad));
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: counting,
      );
      addTearDown(() => controller.database?.close());

      await controller.initialize();

      expect(controller.status, NavigationSessionStatus.ready);
      expect(
        counting.calls,
        1,
        reason: 'maxImageY sozinho não prova freshness — reimportou',
      );
      final repository = GraphRepository(controller.database!);
      expect(await repository.readDatasetFingerprint(), isNotNull);
    });

    test('falha de importação: o banco não fica marcado como correspondente '
        'ao novo dataset', () async {
      final dbPath = await newTempDbPath();
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: const _InvalidHeaderLoader(),
      );
      addTearDown(() => controller.database?.close());

      await controller.initialize();

      expect(controller.status, NavigationSessionStatus.error);
      final repository = GraphRepository(controller.database!);
      expect(
        await repository.readDatasetFingerprint(),
        isNull,
        reason: 'importação falhou — banco não pode parecer atualizado',
      );
    });
  });

  group('Idempotência', () {
    test(
      'chamar initialize() duas vezes na mesma instância não reimporta',
      () async {
        final dbPath = await newTempDbPath();
        final counting = _CountingLoader(_PrebuiltLoader(realLoad));
        final controller = NavigationSessionController(
          openDatabase: () async => AppDatabase.open(dbPath),
          loader: counting,
        );
        addTearDown(() => controller.database?.close());

        await controller.initialize();
        expect(controller.status, NavigationSessionStatus.ready);
        expect(counting.calls, 1);

        await controller.initialize();
        expect(controller.status, NavigationSessionStatus.ready);
        expect(
          counting.calls,
          1,
          reason: 'a base já importada não deve ser lida/gravada de novo',
        );

        final db = controller.database!;
        expect(await countRows(db, 'nodes'), 1100, reason: 'sem duplicação');
        expect(await countRows(db, 'edges'), 2112, reason: 'sem duplicação');
      },
    );

    test('reabrir o mesmo arquivo de banco numa NOVA instância não reimporta '
        '(simula o app sendo relançado)', () async {
      final dbPath = await newTempDbPath();
      final counting = _CountingLoader(_PrebuiltLoader(realLoad));

      final first = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: counting,
      );
      addTearDown(() => first.database?.close());
      await first.initialize();
      expect(first.status, NavigationSessionStatus.ready);
      await first.database!.close();

      final second = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: counting,
      );
      addTearDown(() => second.database?.close());
      await second.initialize();

      expect(second.status, NavigationSessionStatus.ready);
      expect(
        counting.calls,
        1,
        reason: 'a segunda instância encontrou a base já importada',
      );
      expect(second.graph!.nodes, hasLength(1100));

      final db = second.database!;
      expect(await countRows(db, 'nodes'), 1100);
      expect(await countRows(db, 'edges'), 2112);
    });
  });

  group('Seleção de origem e destino (Fase 4.3)', () {
    Future<NavigationSessionController> readyController() async {
      final dbPath = await newTempDbPath();
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: _PrebuiltLoader(realLoad),
      );
      addTearDown(() => controller.database?.close());
      await controller.initialize();
      expect(controller.status, NavigationSessionStatus.ready);
      return controller;
    }

    test('placeCatalog é null antes do boot abrir o banco', () {
      final controller = NavigationSessionController(
        openDatabase: () async => throw StateError('não deveria abrir'),
      );
      expect(controller.placeCatalog, isNull);
    });

    test('origem aceita ponto de referência, cruzamento e POI roteável', () async {
      final controller = await readyController();
      final catalog = controller.placeCatalog!;

      final referencia = await catalog.placeById('referencia:P|PA0883');
      expect(referencia, isNotNull);
      await controller.selectOrigin(referencia!);
      expect(controller.origin, referencia);

      // Cruzamento (Fase 4.6A.1): vem do grafo, não de
      // `referencias_ponto.csv`, e o `technicalId` já é o nó.
      final cruzamento = await catalog.crossingOf(
        rua: 'Rua 11',
        avenida: 'Avenida Q',
      );
      expect(cruzamento, isNotNull);
      await controller.selectOrigin(cruzamento!.asOriginPlace);
      expect(controller.origin!.type, PlaceType.crossing);
      expect(controller.origin!.technicalId, 'X|Rua 11|Avenida Q');

      // POI roteável.
      final poi = await catalog.placeById('poi:POI003');
      await controller.selectOrigin(poi!);
      expect(controller.origin, poi);
    });

    test('origem recusa expositor: escolher o lado é do usuário, não do '
        'controller', () async {
      final controller = await readyController();
      final origem = await controller.placeCatalog!.placeById(
        'referencia:P|PA0001',
      );
      await controller.selectOrigin(origem!);

      final expositor = await controller.placeCatalog!.placeById(
        'expositor:EXP001',
      );
      // `expectLater` sobre o Future: `selectOrigin` é assíncrono, e um
      // lançamento síncrono dentro de um corpo `async` chega como Future
      // rejeitado — `expect(() => ..., throwsA(...))` não o veria.
      await expectLater(
        controller.selectOrigin(expositor!),
        throwsA(isA<ArgumentError>()),
      );
      // A tentativa inválida não substitui a origem já escolhida.
      expect(controller.origin, origem);
    });

    test('origem recusa POI catalog-only com PlaceNotRoutableException, sem '
        'fabricar nó', () async {
      final controller = await readyController();
      final origem = await controller.placeCatalog!.placeById(
        'referencia:P|PA0001',
      );
      await controller.selectOrigin(origem!);

      // WC033 é catalog-only — confirmado por inspeção direta dos CSVs em
      // fases anteriores, não pela resposta do método em teste.
      final catalogOnly = await controller.placeCatalog!.placeById('wc:WC033');
      expect(catalogOnly, isNotNull);
      await expectLater(
        controller.selectOrigin(catalogOnly!),
        throwsA(isA<PlaceNotRoutableException>()),
      );
      expect(controller.origin, origem);
    });

    test('destino expositor preserva o Place — não escolhe approach '
        'prematuramente', () async {
      final controller = await readyController();
      final expositor = await controller.placeCatalog!.placeById(
        'expositor:EXP001',
      );
      expect(expositor, isNotNull);

      await controller.selectDestination(expositor!);

      expect(controller.destination, expositor);
      expect(controller.destination!.technicalId, 'EXP001');
      // Nome amigável exibido, nunca o id técnico.
      expect(controller.destination!.displayName, isNot('EXP001'));
    });

    test('POI roteável (WC001) pode ser selecionado como destino', () async {
      final controller = await readyController();
      final wc = await controller.placeCatalog!.placeById('wc:WC001');
      expect(wc, isNotNull);

      await controller.selectDestination(wc!);

      expect(controller.destination, wc);
    });

    test(
      'POI catalog-only (WC033) não pode prosseguir como destino roteável',
      () async {
        final controller = await readyController();
        final wc = await controller.placeCatalog!.placeById('wc:WC033');
        expect(wc, isNotNull);

        // Aguarda efetivamente a conclusão da falha antes de verificar o
        // destino — `expect(() => ..., throwsA(...))` sozinho não espera
        // a Future terminar, então a checagem seguinte poderia rodar
        // enquanto a seleção ainda está pendente.
        await expectLater(
          controller.selectDestination(wc!),
          throwsA(isA<PlaceNotRoutableException>()),
        );

        // Só agora, com a falha já concluída: a tentativa reprovada não
        // altera o destino.
        expect(controller.destination, isNull);
      },
    );

    test(
      'troca de origem e de destino atualiza corretamente o estado',
      () async {
        final controller = await readyController();
        final origemA = await controller.placeCatalog!.placeById(
          'referencia:P|PA0001',
        );
        final origemB = await controller.placeCatalog!.placeById(
          'referencia:P|PA0003',
        );
        final destinoA = await controller.placeCatalog!.placeById(
          'expositor:EXP001',
        );
        final destinoB = await controller.placeCatalog!.placeById('wc:WC001');

        await controller.selectOrigin(origemA!);
        await controller.selectDestination(destinoA!);
        expect(controller.origin, origemA);
        expect(controller.destination, destinoA);

        await controller.selectOrigin(origemB!);
        await controller.selectDestination(destinoB!);
        expect(controller.origin, origemB);
        expect(controller.destination, destinoB);
      },
    );

    test('selecionar origem/destino não altera o status do boot', () async {
      final controller = await readyController();
      final origem = await controller.placeCatalog!.placeById(
        'referencia:P|PA0001',
      );
      final destino = await controller.placeCatalog!.placeById(
        'expositor:EXP001',
      );

      await controller.selectOrigin(origem!);
      await controller.selectDestination(destino!);

      expect(controller.status, NavigationSessionStatus.ready);
      expect(controller.graph, isNotNull);
    });

    test('hasOriginAndDestination só é true quando os dois existem', () async {
      final controller = await readyController();
      expect(controller.hasOriginAndDestination, isFalse);

      final origem = await controller.placeCatalog!.placeById(
        'referencia:P|PA0001',
      );
      await controller.selectOrigin(origem!);
      expect(controller.hasOriginAndDestination, isFalse);

      final destino = await controller.placeCatalog!.placeById(
        'expositor:EXP001',
      );
      await controller.selectDestination(destino!);
      expect(controller.hasOriginAndDestination, isTrue);
    });

    test('uma seleção de destino que falha (PlaceNotRoutableException) não '
        'substitui o destino já escolhido', () async {
      final controller = await readyController();
      final destinoValido = await controller.placeCatalog!.placeById(
        'expositor:EXP001',
      );
      await controller.selectDestination(destinoValido!);
      expect(controller.destination, destinoValido);

      // WC033 é catalog-only (confirmado por inspeção direta dos CSVs,
      // não pela resposta do próprio método testado).
      final wcCatalogOnly = await controller.placeCatalog!.placeById(
        'wc:WC033',
      );
      // Aguarda efetivamente a conclusão da falha antes de verificar o
      // destino anterior — ordem que o teste precisa comprovar: destino
      // definido -> nova tentativa -> operação termina em erro -> destino
      // anterior continua definido.
      await expectLater(
        controller.selectDestination(wcCatalogOnly!),
        throwsA(isA<PlaceNotRoutableException>()),
      );

      // Só agora, com a falha já concluída: o destino válido anterior
      // continua intacto — a tentativa reprovada não o sobrescreve.
      expect(controller.destination, destinoValido);
    });

    test('destino não muda quando selectDestination falha antes mesmo de '
        'resolver roteabilidade (placeCatalog indisponível)', () async {
      final controller = NavigationSessionController(
        openDatabase: () async => throw StateError('não deveria abrir'),
      );
      const wc = Place(
        id: 'wc:WC001',
        type: PlaceType.wc,
        displayName: 'Banheiro de teste',
        technicalId: 'WC001',
      );

      // Aguarda efetivamente a conclusão da falha antes de verificar o
      // destino.
      await expectLater(
        controller.selectDestination(wc),
        throwsA(isA<StateError>()),
      );
      expect(controller.destination, isNull);
    });
  });

  group('Cálculo da rota recomendada (Fase 4.4)', () {
    Future<NavigationSessionController> readyController({
      RecommendedRouteService? routeService,
    }) async {
      final dbPath = await newTempDbPath();
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: _PrebuiltLoader(realLoad),
        routeService: routeService ?? const RecommendedRouteService(),
      );
      addTearDown(() => controller.database?.close());
      await controller.initialize();
      expect(controller.status, NavigationSessionStatus.ready);
      return controller;
    }

    /// Seleciona origem e destino reais e devolve o controller pronto para
    /// calcular.
    Future<NavigationSessionController> withSelection(
      NavigationSessionController controller, {
      String originId = 'referencia:P|PA0003',
      String destinationId = 'expositor:EXP001',
    }) async {
      final catalog = controller.placeCatalog!;
      await controller.selectOrigin((await catalog.placeById(originId))!);
      await controller.selectDestination(
        (await catalog.placeById(destinationId))!,
      );
      return controller;
    }

    test('estado inicial: idle, sem rota', () async {
      final controller = await readyController();
      expect(controller.routeStatus, RouteRequestStatus.idle);
      expect(controller.route, isNull);
      expect(controller.routeUnavailableReason, isNull);
    });

    test(
      'calculateRoute() sobre a base real entrega rota com instruções',
      () async {
        final controller = await withSelection(await readyController());

        await controller.calculateRoute();

        expect(controller.routeStatus, RouteRequestStatus.ready);
        final route = controller.route!;
        // Nome amigável do destino, nunca o id cadastral.
        expect(route.destination.displayName, '3UD PLASTIC');
        expect(route.instructionTexts, isNotEmpty);
        // O ponto de aproximação escolhido veio do roteador.
        final approaches = await controller.placeCatalog!
            .approachNodeIdsOfExpositor('EXP001');
        expect(approaches, contains(route.plan.destinationNodeId));
      },
    );

    test(
      'calculateRoute() sem origem e destino é erro de programação',
      () async {
        final controller = await readyController();
        await expectLater(
          controller.calculateRoute(),
          throwsA(isA<StateError>()),
        );
        expect(controller.routeStatus, RouteRequestStatus.idle);
      },
    );

    test('destino sem nó roteável: unavailable, sem rota inventada', () async {
      final stub = _StubRouteService(
        (_, _) async => const RecommendedRouteUnavailable(
          RecommendedRouteUnavailableReason.destinationNotRoutable,
        ),
      );
      final controller = await withSelection(
        await readyController(routeService: stub),
      );

      await controller.calculateRoute();

      expect(controller.routeStatus, RouteRequestStatus.unavailable);
      expect(
        controller.routeUnavailableReason,
        RecommendedRouteUnavailableReason.destinationNotRoutable,
      );
      expect(controller.route, isNull);
    });

    test('o cálculo recebe as regras locais do manifesto do pacote', () async {
      final stub = _StubRouteService(
        (_, _) async => const RecommendedRouteUnavailable(
          RecommendedRouteUnavailableReason.destinationNotRoutable,
        ),
      );
      final controller = await withSelection(
        await readyController(routeService: stub),
      );
      await controller.calculateRoute();
      expect(stub.lastUnverifiedStandSideNodeIds, {
        'P|PA0668', 'P|PA0029', 'P|PA0309', 'P|PA0391', 'P|PA0790',
      });
      expect(controller.standSideUnverifiedNodeIds,
          stub.lastUnverifiedStandSideNodeIds);
    });

    test('falha inesperada do cálculo cai em error, nunca em ready', () async {
      final stub = _StubRouteService(
        (_, _) async => throw StateError('falha simulada de roteamento'),
      );
      final controller = await withSelection(
        await readyController(routeService: stub),
      );

      await controller.calculateRoute();

      expect(controller.routeStatus, RouteRequestStatus.error);
      expect(controller.route, isNull);
      expect(controller.routeError, isA<StateError>());
    });

    test('cálculo concorrente: um segundo pedido durante o primeiro é '
        'ignorado', () async {
      final completer = Completer<RecommendedRouteResult>();
      final stub = _StubRouteService((_, _) => completer.future);
      final controller = await withSelection(
        await readyController(routeService: stub),
      );

      final primeiro = controller.calculateRoute();
      // `calculateRoute` chega a `calculating` de forma síncrona, antes
      // do primeiro await interno.
      expect(controller.routeStatus, RouteRequestStatus.calculating);
      expect(stub.calls, 1);

      await controller.calculateRoute();
      expect(
        stub.calls,
        1,
        reason: 'o segundo pedido não deveria iniciar outro cálculo',
      );

      completer.complete(
        const RecommendedRouteUnavailable(
          RecommendedRouteUnavailableReason.noRouteFound,
        ),
      );
      await primeiro;

      expect(controller.routeStatus, RouteRequestStatus.unavailable);
      expect(stub.calls, 1);
    });

    test('requisição obsoleta: a seleção muda antes do fim e o resultado '
        'antigo NÃO é publicado', () async {
      final completer = Completer<RecommendedRouteResult>();
      final stub = _StubRouteService((_, _) => completer.future);
      final controller = await withSelection(
        await readyController(routeService: stub),
      );
      final catalog = controller.placeCatalog!;
      final rotaAntiga = _fakeRoute(
        origin: (await catalog.placeById('referencia:P|PA0003'))!,
        destination: (await catalog.placeById('expositor:EXP001'))!,
      );

      final calculoA = controller.calculateRoute();
      expect(controller.routeStatus, RouteRequestStatus.calculating);

      // A seleção muda no meio do caminho.
      final outro = await catalog.placeById('expositor:EXP002');
      await controller.selectDestination(outro!);
      expect(controller.routeStatus, RouteRequestStatus.idle);

      // Só agora o cálculo antigo termina.
      completer.complete(rotaAntiga);
      await calculoA;

      expect(
        controller.routeStatus,
        RouteRequestStatus.idle,
        reason: 'o resultado obsoleto não pode reabrir o estado ready',
      );
      expect(controller.route, isNull);
    });

    test('cálculo obsoleto não publica o TEXTO de instrução antigo', () async {
      // A orientação por referências vive dentro de `instructionTexts`, e
      // um resultado vencido carrega o texto da viagem anterior. Publicá-lo
      // mostraria ao visitante uma frase com cruzamentos de outra rota.
      final completer = Completer<RecommendedRouteResult>();
      final stub = _StubRouteService((_, _) => completer.future);
      final controller = await withSelection(
        await readyController(routeService: stub),
      );
      final catalog = controller.placeCatalog!;
      const textoAntigo = 'Siga pela Avenida OBSOLETA em direção à Rua 99.';
      final rotaAntiga = _fakeRoute(
        origin: (await catalog.placeById('referencia:P|PA0003'))!,
        destination: (await catalog.placeById('expositor:EXP001'))!,
        texts: const [textoAntigo],
      );

      final calculo = controller.calculateRoute();
      await controller.selectDestination(
        (await catalog.placeById('expositor:EXP002'))!,
      );

      completer.complete(rotaAntiga);
      await calculo;

      expect(controller.route, isNull);
      expect(
        controller.route?.instructionTexts ?? const <String>[],
        isNot(contains(textoAntigo)),
      );
    });

    test(
      'requisição obsoleta: A termina DEPOIS de B e não sobrescreve B',
      () async {
        final completerA = Completer<RecommendedRouteResult>();
        final completerB = Completer<RecommendedRouteResult>();
        final gates = <Completer<RecommendedRouteResult>>[
          completerA,
          completerB,
        ];
        var chamada = 0;
        final stub = _StubRouteService((_, _) => gates[chamada++].future);

        final controller = await withSelection(
          await readyController(routeService: stub),
        );
        final catalog = controller.placeCatalog!;
        final origem = (await catalog.placeById('referencia:P|PA0003'))!;
        final destinoA = (await catalog.placeById('expositor:EXP001'))!;
        final destinoB = (await catalog.placeById('expositor:EXP002'))!;

        // A começa.
        final calculoA = controller.calculateRoute();
        expect(chamada, 1);

        // Seleção muda e B começa.
        await controller.selectDestination(destinoB);
        final calculoB = controller.calculateRoute();
        expect(chamada, 2);

        // B termina primeiro e publica.
        completerB.complete(_fakeRoute(origin: origem, destination: destinoB));
        await calculoB;
        expect(controller.routeStatus, RouteRequestStatus.ready);
        expect(controller.route!.destination, destinoB);

        // A termina depois — obsoleta.
        completerA.complete(_fakeRoute(origin: origem, destination: destinoA));
        await calculoA;

        expect(controller.routeStatus, RouteRequestStatus.ready);
        expect(
          controller.route!.destination,
          destinoB,
          reason: 'A terminou por último, mas B é a requisição corrente',
        );
      },
    );

    test(
      'erro tardio de requisição obsoleta não substitui o resultado atual',
      () async {
        final completerA = Completer<RecommendedRouteResult>();
        final completerB = Completer<RecommendedRouteResult>();
        final gates = <Completer<RecommendedRouteResult>>[
          completerA,
          completerB,
        ];
        var chamada = 0;
        final stub = _StubRouteService((_, _) => gates[chamada++].future);

        final controller = await withSelection(
          await readyController(routeService: stub),
        );
        final catalog = controller.placeCatalog!;
        final origem = (await catalog.placeById('referencia:P|PA0003'))!;
        final destinoB = (await catalog.placeById('expositor:EXP002'))!;

        final calculoA = controller.calculateRoute();
        await controller.selectDestination(destinoB);
        final calculoB = controller.calculateRoute();

        completerB.complete(_fakeRoute(origin: origem, destination: destinoB));
        await calculoB;
        expect(controller.routeStatus, RouteRequestStatus.ready);

        // A falha depois que B já publicou.
        completerA.completeError(StateError('falha tardia de A'));
        await calculoA;

        expect(
          controller.routeStatus,
          RouteRequestStatus.ready,
          reason: 'um erro obsoleto não pode derrubar a rota corrente',
        );
        expect(controller.route!.destination, destinoB);
        expect(controller.routeError, isNull);
      },
    );

    test('trocar o destino invalida a rota já calculada', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      expect(controller.routeStatus, RouteRequestStatus.ready);

      final outro = await controller.placeCatalog!.placeById(
        'expositor:EXP002',
      );
      await controller.selectDestination(outro!);

      expect(controller.routeStatus, RouteRequestStatus.idle);
      expect(
        controller.route,
        isNull,
        reason: 'exibir a rota anterior seria mostrar outro destino',
      );
    });

    test('navegação por checkpoints (Fase 4.5): inicia na origem, avança uma '
        'etapa por confirmação e chega ao fim', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      expect(controller.checkpointSession, isNull, reason: 'antes de iniciar');

      controller.startNavigation();
      var session = controller.checkpointSession!;
      expect(session.confirmedSteps, 0);
      expect(session.logicalPosition.kind, RouteCheckpointKind.origin);
      expect(session.logicalPosition.node.id, 'P|PA0003');
      expect(session.totalSteps, controller.route!.instructionTexts.length);

      // Avança uma etapa por confirmação, sempre pelo checkpoint pendente.
      final pendente = session.pendingCheckpoint!;
      controller.confirmCheckpoint(pendente);
      session = controller.checkpointSession!;
      expect(session.confirmedSteps, 1);
      expect(session.logicalPosition.index, pendente.index);

      // Repetir a confirmação do mesmo checkpoint não avança de novo.
      controller.confirmCheckpoint(pendente);
      expect(controller.checkpointSession!.confirmedSteps, 1);

      // Até a chegada.
      while (!controller.checkpointSession!.hasArrived) {
        controller.confirmCheckpoint(
          controller.checkpointSession!.pendingCheckpoint!,
        );
      }
      final finalSession = controller.checkpointSession!;
      expect(finalSession.hasArrived, isTrue);
      expect(finalSession.logicalPosition.kind, RouteCheckpointKind.arrival);
      expect(
        finalSession.logicalPosition.node.id,
        controller.route!.plan.destinationNodeId,
      );

      // Não passa da chegada.
      controller.confirmCheckpoint(finalSession.checkpoints.last);
      expect(
        controller.checkpointSession!.confirmedSteps,
        finalSession.confirmedSteps,
      );
    });

    test('sem rota pronta não há navegação para iniciar nem avançar', () async {
      final controller = await withSelection(await readyController());

      controller.startNavigation();
      expect(controller.checkpointSession, isNull);

      // Confirmar sem sessão é inofensivo.
      controller.confirmCheckpoint(
        const RouteCheckpoint(
          index: 1,
          kind: RouteCheckpointKind.arrival,
          node: GraphNode(
            id: 'X',
            name: 'X',
            x: 0,
            y: 0,
            type: GraphNodeType.crossing,
          ),
          nextVia: null,
          instructionIndex: null,
        ),
      );
      expect(controller.checkpointSession, isNull);
    });

    test('trocar o destino descarta o progresso da navegação', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();
      controller.confirmCheckpoint(
        controller.checkpointSession!.pendingCheckpoint!,
      );
      expect(controller.checkpointSession!.confirmedSteps, 1);

      final outro = await controller.placeCatalog!.placeById(
        'expositor:EXP002',
      );
      await controller.selectDestination(outro!);

      expect(
        controller.checkpointSession,
        isNull,
        reason: 'progresso de uma rota não sobrevive à troca de destino',
      );
    });

    test('trocar a origem descarta o progresso da navegação', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();
      controller.confirmCheckpoint(
        controller.checkpointSession!.pendingCheckpoint!,
      );

      final outra = await controller.placeCatalog!.placeById(
        'referencia:P|PA0001',
      );
      await controller.selectOrigin(outra!);

      expect(controller.checkpointSession, isNull);
    });

    test('rota nova começa com sessão limpa e não reaproveita etapa da '
        'anterior', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();
      controller.confirmCheckpoint(
        controller.checkpointSession!.pendingCheckpoint!,
      );
      expect(controller.checkpointSession!.confirmedSteps, 1);
      final destinoAntigo = controller.destination!;

      // Nova seleção + novo cálculo.
      final outro = await controller.placeCatalog!.placeById(
        'expositor:EXP002',
      );
      await controller.selectDestination(outro!);
      await controller.calculateRoute();
      expect(controller.routeStatus, RouteRequestStatus.ready);
      expect(controller.checkpointSession, isNull);

      controller.startNavigation();
      final nova = controller.checkpointSession!;
      expect(nova.confirmedSteps, 0, reason: 'sessão limpa');
      expect(nova.route.destination, outro);
      expect(nova.route.destination, isNot(destinoAntigo));
    });

    test('checkpoint guardado da rota A não avança a sessão da rota B — '
        'índice igual não autoriza', () async {
      final controller = await withSelection(await readyController());

      // Rota A e sua sessão.
      await controller.calculateRoute();
      controller.startNavigation();
      final checkpointDaRotaA =
          controller.checkpointSession!.pendingCheckpoint!;

      // Troca de destino + rota B, com sessão nova.
      //
      // EXP003, e não EXP002: `P|PA0003` é um dos pontos de aproximação do
      // próprio EXP002, então aquela rota teria custo zero (já chegada) e
      // nenhum checkpoint pendente para o cenário exercitar.
      final outro = await controller.placeCatalog!.placeById(
        'expositor:EXP003',
      );
      await controller.selectDestination(outro!);
      await controller.calculateRoute();
      expect(controller.routeStatus, RouteRequestStatus.ready);
      controller.startNavigation();

      final sessaoB = controller.checkpointSession!;
      expect(
        sessaoB.totalSteps,
        greaterThan(0),
        reason: 'a rota B precisa ter etapa a confirmar',
      );
      final pendenteB = sessaoB.pendingCheckpoint!;

      // A colisão de índice é real: os dois checkpoints pendentes são o
      // de índice 1 das respectivas rotas.
      expect(checkpointDaRotaA.index, pendenteB.index);
      expect(identical(checkpointDaRotaA, pendenteB), isFalse);

      controller.confirmCheckpoint(checkpointDaRotaA);

      // Nada da rota A é aplicado à sessão B.
      final depois = controller.checkpointSession!;
      expect(depois.confirmedSteps, 0);
      expect(depois.logicalPosition.kind, RouteCheckpointKind.origin);
      expect(
        depois.logicalPosition.node.id,
        sessaoB.logicalPosition.node.id,
        reason: 'a posição lógica continua na origem da rota B',
      );
      expect(identical(depois.pendingCheckpoint, pendenteB), isTrue);
      expect(depois.hasArrived, isFalse);
      expect(depois.route.destination, outro);

      // E a sessão B continua avançando normalmente com o SEU pendente.
      controller.confirmCheckpoint(pendenteB);
      expect(controller.checkpointSession!.confirmedSteps, 1);
    });

    test(
      'recalcular a mesma seleção (retry) também zera o progresso',
      () async {
        final controller = await withSelection(await readyController());
        await controller.calculateRoute();
        controller.startNavigation();
        controller.confirmCheckpoint(
          controller.checkpointSession!.pendingCheckpoint!,
        );
        expect(controller.checkpointSession!.confirmedSteps, 1);

        await controller.calculateRoute();

        expect(controller.routeStatus, RouteRequestStatus.ready);
        expect(controller.checkpointSession, isNull);
        controller.startNavigation();
        expect(controller.checkpointSession!.confirmedSteps, 0);
      },
    );

    test('trocar a origem invalida a rota já calculada', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      expect(controller.routeStatus, RouteRequestStatus.ready);

      final outra = await controller.placeCatalog!.placeById(
        'referencia:P|PA0001',
      );
      await controller.selectOrigin(outra!);

      expect(controller.routeStatus, RouteRequestStatus.idle);
      expect(controller.route, isNull);
    });

    // ------------------------------------------------------------------
    // Fase 4.6A.1 — encerramento explícito da viagem
    // ------------------------------------------------------------------

    test('finishNavigation limpa a viagem inteira: sessão, rota, origem e '
        'destino', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();

      // Anda até a chegada, o estado em que o problema aparecia.
      while (!controller.checkpointSession!.hasArrived) {
        controller.confirmCheckpoint(
          controller.checkpointSession!.pendingCheckpoint!,
        );
      }
      expect(controller.checkpointSession!.hasArrived, isTrue);
      expect(controller.routeStatus, RouteRequestStatus.ready);

      controller.finishNavigation();

      expect(controller.checkpointSession, isNull);
      expect(controller.route, isNull);
      expect(controller.routeStatus, RouteRequestStatus.idle);
      expect(controller.routeUnavailableReason, isNull);
      expect(controller.routeError, isNull);
      expect(controller.origin, isNull);
      expect(controller.destination, isNull);
      expect(controller.hasOriginAndDestination, isFalse);
    });

    test('finishNavigation notifica a UI uma vez', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();

      var notificacoes = 0;
      controller.addListener(() => notificacoes++);

      controller.finishNavigation();

      expect(notificacoes, 1);
    });

    test('depois de finalizar, a sessão concluída não pode ser reaproveitada',
        () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();
      while (!controller.checkpointSession!.hasArrived) {
        controller.confirmCheckpoint(
          controller.checkpointSession!.pendingCheckpoint!,
        );
      }
      final sessaoConcluida = controller.checkpointSession!;

      controller.finishNavigation();

      // `startNavigation` sem rota não ressuscita nada.
      controller.startNavigation();
      expect(controller.checkpointSession, isNull);

      // Nem confirmar um checkpoint da rota encerrada.
      controller.confirmCheckpoint(sessaoConcluida.checkpoints.last);
      expect(controller.checkpointSession, isNull);

      // Nem voltar uma etapa.
      controller.goBackOneCheckpoint();
      expect(controller.checkpointSession, isNull);
    });

    test('depois de finalizar, calcular rota exige nova origem e destino',
        () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();
      controller.finishNavigation();

      // Sem origem/destino, calcular é erro de programação — a UI não
      // oferece a ação. O importante é que a viagem antiga não recomece
      // sozinha.
      expect(() => controller.calculateRoute(), throwsStateError);
      expect(controller.route, isNull);
    });

    test('uma nova viagem depois de finalizar começa limpa e funciona',
        () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();
      controller.startNavigation();
      final rotaAntiga = controller.route!;
      controller.finishNavigation();

      // Segunda viagem, destino diferente.
      await withSelection(controller, destinationId: 'expositor:EXP002');
      await controller.calculateRoute();

      expect(controller.routeStatus, RouteRequestStatus.ready);
      expect(controller.route, isNotNull);
      expect(controller.route, isNot(same(rotaAntiga)));
      expect(controller.destination!.technicalId, 'EXP002');
      expect(
        controller.checkpointSession,
        isNull,
        reason: 'a nova viagem começa sem progresso',
      );

      controller.startNavigation();
      expect(controller.checkpointSession!.confirmedSteps, 0);
    });

    test('um cálculo em voo da viagem encerrada não aterrissa depois de '
        'finishNavigation', () async {
      // Reproduz a corrida real: o cálculo é liberado só depois de a
      // viagem ter sido encerrada.
      final gate = Completer<RecommendedRouteResult>();
      final stub = _StubRouteService((_, _) => gate.future);
      final controller = await withSelection(
        await readyController(routeService: stub),
      );

      final calculo = controller.calculateRoute();
      expect(controller.routeStatus, RouteRequestStatus.calculating);

      controller.finishNavigation();
      gate.complete(
        const RecommendedRouteUnavailable(
          RecommendedRouteUnavailableReason.noRouteFound,
        ),
      );
      await calculo;

      expect(controller.routeStatus, RouteRequestStatus.idle);
      expect(controller.route, isNull);
      expect(controller.origin, isNull);
      expect(controller.destination, isNull);
    });

    test('finishNavigation não desfaz o boot: base e grafo continuam '
        'carregados', () async {
      final controller = await withSelection(await readyController());
      await controller.calculateRoute();

      controller.finishNavigation();

      expect(controller.status, NavigationSessionStatus.ready);
      expect(controller.graph, isNotNull);
      expect(controller.placeCatalog, isNotNull);
    });

    test('rota de custo zero: finalizar também limpa, sem etapa fictícia',
        () async {
      // `P|PA0003` é, ele mesmo, ponto de aproximação de EXP002 — origem e
      // destino resolvem para o mesmo nó. Constatação da base real, não
      // dado alterado para o teste.
      final controller = await withSelection(
        await readyController(),
        originId: 'referencia:P|PA0003',
        destinationId: 'expositor:EXP002',
      );
      await controller.calculateRoute();
      expect(controller.route!.arrivesWithoutMoving, isTrue);

      controller.startNavigation();
      final session = controller.checkpointSession!;
      expect(session.totalSteps, 0);
      expect(session.hasArrived, isTrue);
      expect(
        session.pendingCheckpoint,
        isNull,
        reason: 'nenhuma etapa fictícia é criada',
      );

      controller.finishNavigation();

      expect(controller.checkpointSession, isNull);
      expect(controller.route, isNull);
      expect(controller.origin, isNull);
      expect(controller.destination, isNull);
    });
  });

  group('Seleção assíncrona obsoleta (Fase 4.6A.1, pós-review)', () {
    /// Controller pronto cujo catálogo tem a resolução de POI **sob
    /// controle do teste**: `originNodeIdOf`/`routableNodeIdOfPoi` só
    /// terminam quando o teste libera.
    ///
    /// A proteção verificada aqui é a do **controller**, não a de
    /// `mounted` de uma tela: nenhum widget participa destes testes.
    Future<_GatedSelectionController> gatedController() async {
      final dbPath = await newTempDbPath();
      final controller = _GatedSelectionController(
        openDatabase: () async => AppDatabase.open(dbPath),
        loader: _PrebuiltLoader(realLoad),
      );
      addTearDown(() => controller.database?.close());
      await controller.initialize();
      expect(controller.status, NavigationSessionStatus.ready);
      // Só agora existe banco para o catálogo controlado envolver.
      controller.installGate();
      return controller;
    }

    /// Lugares reais da base, resolvidos pelo catálogo de verdade (fora do
    /// portão) antes de o teste começar.
    Future<Place> placeOf(
      _GatedSelectionController controller,
      String id,
    ) async => (await controller.realPlaceCatalog.placeById(id))!;

    test('CASO A — POI A pendente; origem B conclui; A termina depois e NÃO '
        'sobrescreve B', () async {
      final controller = await gatedController();
      final poiA = await placeOf(controller, 'poi:POI003');
      // Ponto de referência: resolve de forma síncrona, sem passar pelo
      // portão — é a seleção "B" que conclui primeiro.
      final origemB = await placeOf(controller, 'referencia:P|PA0883');

      // 1. A começa e fica pendente.
      final selecaoA = controller.selectOrigin(poiA);
      expect(controller.gate.pendingOrigins, 1);
      expect(controller.origin, isNull);

      // 2. B conclui.
      await controller.selectOrigin(origemB);
      expect(controller.origin, origemB);

      // 3. A termina depois.
      controller.gate.completeOrigin('N|QUALQUER');
      await selecaoA;

      // 4. A origem final continua sendo B.
      expect(
        controller.origin,
        origemB,
        reason: 'resolução vencida não pode publicar origem',
      );
    });

    test('CASO A (variação) — a resolução vencida também não zera a rota da '
        'seleção mais nova', () async {
      final controller = await gatedController();
      final poiA = await placeOf(controller, 'poi:POI003');
      final origemB = await placeOf(controller, 'referencia:P|PA0003');
      final destino = await placeOf(controller, 'expositor:EXP001');

      final selecaoA = controller.selectOrigin(poiA);

      await controller.selectOrigin(origemB);
      await controller.selectDestination(destino);
      await controller.calculateRoute();
      expect(controller.routeStatus, RouteRequestStatus.ready);
      final rotaDeB = controller.route;
      expect(rotaDeB, isNotNull);

      // A resolução vencida volta agora: se ela chamasse
      // `_resetRouteState()`, derrubaria a rota que pertence a B.
      controller.gate.completeOrigin('N|QUALQUER');
      await selecaoA;

      expect(controller.origin, origemB);
      expect(controller.routeStatus, RouteRequestStatus.ready);
      expect(controller.route, same(rotaDeB));
    });

    test('CASO B — POI A pendente; finishNavigation(); A termina e NÃO '
        'ressuscita a viagem encerrada', () async {
      final controller = await gatedController();
      final poiA = await placeOf(controller, 'poi:POI003');
      final origem = await placeOf(controller, 'referencia:P|PA0003');
      final destino = await placeOf(controller, 'expositor:EXP001');

      // Uma viagem completa, para haver o que encerrar.
      await controller.selectOrigin(origem);
      await controller.selectDestination(destino);
      await controller.calculateRoute();
      controller.startNavigation();
      expect(controller.checkpointSession, isNotNull);

      // 1. Nova seleção de origem começa e fica pendente.
      final selecaoA = controller.selectOrigin(poiA);
      expect(controller.gate.pendingOrigins, 1);

      // 2. A viagem é encerrada.
      controller.finishNavigation();
      expect(controller.origin, isNull);

      // 3. A resolução pendente volta.
      controller.gate.completeOrigin('N|QUALQUER');
      await selecaoA;

      // 4/5. Nada ressuscitou.
      expect(
        controller.origin,
        isNull,
        reason: 'seleção pendente não pode reviver origem após finalizar',
      );
      expect(controller.destination, isNull);
      expect(controller.route, isNull);
      expect(controller.routeStatus, RouteRequestStatus.idle);
      expect(controller.checkpointSession, isNull);
      expect(controller.hasOriginAndDestination, isFalse);
    });

    test('CASO C — duas seleções assíncronas: B conclui, A termina depois e '
        'B permanece', () async {
      final controller = await gatedController();
      final poiA = await placeOf(controller, 'poi:POI003');
      final poiB = await placeOf(controller, 'poi:POI002');

      // 1 e 2: as duas ficam pendentes no portão.
      final selecaoA = controller.selectOrigin(poiA);
      final selecaoB = controller.selectOrigin(poiB);
      expect(controller.gate.pendingOrigins, 2);

      // 3. B (a mais nova) termina primeiro.
      controller.gate.completeOrigin('N|B', index: 1);
      await selecaoB;
      expect(controller.origin, poiB);

      // 4. A (a mais antiga) termina depois.
      controller.gate.completeOrigin('N|A', index: 0);
      await selecaoA;

      // 5. B permanece.
      expect(
        controller.origin,
        poiB,
        reason: 'a seleção mais nova é a que vale, qualquer que seja a ordem '
            'de conclusão',
      );
    });

    test('uma resolução obsoleta descartada não notifica a UI', () async {
      final controller = await gatedController();
      final poiA = await placeOf(controller, 'poi:POI003');
      final origemB = await placeOf(controller, 'referencia:P|PA0883');

      final selecaoA = controller.selectOrigin(poiA);
      await controller.selectOrigin(origemB);

      var notificacoes = 0;
      controller.addListener(() => notificacoes++);

      controller.gate.completeOrigin('N|QUALQUER');
      await selecaoA;

      expect(
        notificacoes,
        0,
        reason: 'descartar uma operação vencida não muda estado nenhum',
      );
    });

    test('o destino tem a mesma proteção: POI pendente não sobrescreve um '
        'destino mais novo', () async {
      final controller = await gatedController();
      final poiA = await placeOf(controller, 'poi:POI003');
      final destinoB = await placeOf(controller, 'expositor:EXP001');

      final selecaoA = controller.selectDestination(poiA);
      expect(controller.gate.pendingDestinations, 1);

      await controller.selectDestination(destinoB);
      expect(controller.destination, destinoB);

      controller.gate.completeDestination('N|QUALQUER');
      await selecaoA;

      expect(controller.destination, destinoB);
    });

    test('um recálculo de rota NÃO invalida uma seleção pendente — as duas '
        'proteções são independentes', () async {
      final controller = await gatedController();
      final origem = await placeOf(controller, 'referencia:P|PA0003');
      final destino = await placeOf(controller, 'expositor:EXP001');
      final poiNovo = await placeOf(controller, 'poi:POI003');

      await controller.selectOrigin(origem);
      await controller.selectDestination(destino);

      // Seleção de origem em voo...
      final selecaoPendente = controller.selectOrigin(poiNovo);
      // ...e um cálculo de rota acontecendo no meio (que chama
      // `_resetRouteState`, incrementando a geração **de rota**).
      await controller.calculateRoute();

      controller.gate.completeOrigin(
        (await controller.realPlaceCatalog.routableNodeIdOfPoi('POI003'))!,
      );
      await selecaoPendente;

      expect(
        controller.origin,
        poiNovo,
        reason: 'o cálculo de rota não pode descartar a seleção do usuário',
      );
    });
  });
}

/// Portão das resoluções assíncronas de catálogo usadas pela seleção.
///
/// Mantém a primeira resolução **realmente pendente** até o teste liberar,
/// em vez de confiar em ordenação de microtasks — é o que permite
/// reproduzir a janela entre o `await` e a publicação.
class _SelectionGate {
  final List<Completer<String?>> _origins = [];
  final List<Completer<String?>> _destinations = [];

  int get pendingOrigins => _origins.where((c) => !c.isCompleted).length;
  int get pendingDestinations =>
      _destinations.where((c) => !c.isCompleted).length;

  /// Conclui a i-ésima resolução de origem registrada (ordem de chamada).
  void completeOrigin(String? nodeId, {int index = 0}) =>
      _origins[index].complete(nodeId);

  void completeDestination(String? nodeId, {int index = 0}) =>
      _destinations[index].complete(nodeId);
}

/// Catálogo real cujas resoluções de POI passam pelo [_SelectionGate].
///
/// Só as consultas que a seleção usa são interceptadas; todo o resto
/// continua sendo o catálogo de verdade sobre a base importada.
class _GatedCatalog extends PlaceCatalog {
  final _SelectionGate gate;

  _GatedCatalog(super.catalogo, this.gate);

  @override
  Future<String?> originNodeIdOf(Place place) {
    if (place.type == PlaceType.poi || place.type == PlaceType.wc) {
      final completer = Completer<String?>();
      gate._origins.add(completer);
      return completer.future;
    }
    return super.originNodeIdOf(place);
  }

  @override
  Future<String?> routableNodeIdOfPoi(String idPoi) {
    final completer = Completer<String?>();
    gate._destinations.add(completer);
    return completer.future;
  }
}

/// Controller real cujo [placeCatalog] pode ser trocado pelo catálogo com
/// portão, depois do boot.
///
/// Nada da lógica de seleção é sobrescrito: `selectOrigin`,
/// `selectDestination`, `calculateRoute` e `finishNavigation` são os de
/// produção — é justamente a proteção deles que está sob teste.
class _GatedSelectionController extends NavigationSessionController {
  _GatedSelectionController({super.openDatabase, super.loader});

  final _SelectionGate gate = _SelectionGate();
  PlaceCatalog? _gated;

  /// Passa a servir o catálogo com portão. Chamado depois de
  /// [initialize], quando já existe banco.
  void installGate() => _gated = _GatedCatalog(
    CatalogoRepository(database!),
    gate,
  );

  /// O catálogo sem portão, para o teste montar `Place`s reais e conferir
  /// ids de nó sem ficar preso no próprio portão.
  PlaceCatalog get realPlaceCatalog =>
      PlaceCatalog(CatalogoRepository(database!));

  @override
  PlaceCatalog? get placeCatalog => _gated ?? super.placeCatalog;
}

/// Resultado de rota sintético, só para identificar *qual* requisição
/// publicou estado. O conteúdo do plano não importa aqui — o roteamento
/// real é coberto em `test/app/recommended_route_service_test.dart`.
RecommendedRouteFound _fakeRoute({
  required Place origin,
  required Place destination,
  List<String> texts = const ['Siga pela Rua 1 até o destino.'],
}) {
  const origem = GraphNode(
    id: 'O',
    name: 'O',
    x: 0,
    y: 0,
    type: GraphNodeType.crossing,
  );
  const destino = GraphNode(
    id: 'D',
    name: 'D',
    x: 10,
    y: 0,
    type: GraphNodeType.exhibitorAccess,
  );
  const aresta = GraphEdge(
    nodeAId: 'O',
    nodeBId: 'D',
    weight: 10,
    type: GraphEdgeType.corridor,
    via: 'Rua 1',
    direction: GraphEdgeDirection.bidirectional,
  );

  return RecommendedRouteFound(
    origin: origin,
    destination: destination,
    plan: const RoutePlanFound(
      path: [origem, destino],
      edges: [aresta],
      totalWeight: 10,
      viaChanges: 0,
      destinationNodeId: 'D',
      dminWeight: 10,
      weightLimit: 10.2,
    ),
    instructions: const RouteInstructions(instructions: [], checkpoints: []),
    instructionTexts: texts,
  );
}

/// Substitui a orquestração de rota por um resultado controlado — para
/// exercitar os estados do controller sem depender do roteamento real.
class _StubRouteService extends RecommendedRouteService {
  final Future<RecommendedRouteResult> Function(Place origin, Place destination)
  handler;
  int calls = 0;

  _StubRouteService(this.handler);

  @override
  Future<RecommendedRouteResult> plan({
    required NavigableGraph graph,
    required PlaceCatalog catalog,
    required Place origin,
    required Place destination,
    Set<String> unverifiedStandSideNodeIds = const {},
  }) {
    calls++;
    lastUnverifiedStandSideNodeIds = unverifiedStandSideNodeIds;
    return handler(origin, destination);
  }

  /// Regras locais recebidas no último cálculo.
  Set<String>? lastUnverifiedStandSideNodeIds;
}

/// Devolve um `BaseEspacialLoadResult` já pronto, sem reler nem reparsear
/// os CSVs — evita repetir o custo de parsing da base real a cada teste.
class _PrebuiltLoader extends BaseEspacialLoader {
  final BaseEspacialLoadResult result;

  /// Fingerprint fixo devolvido por [computeAssetsFingerprint] — não é
  /// calculado de bytes reais de asset (evita depender de `rootBundle` em
  /// testes que não são `testWidgets`). O valor em si é arbitrário; o que
  /// importa para os testes de freshness é que instâncias com o mesmo
  /// [fingerprint] representem "o mesmo dataset" e instâncias com
  /// [fingerprint] diferente representem datasets diferentes.
  final String fingerprint;

  const _PrebuiltLoader(this.result, {this.fingerprint = 'fp-real-base'});

  @override
  Future<BaseEspacialLoadResult> loadFromAssets() async => result;

  @override
  Future<String> computeAssetsFingerprint() async => fingerprint;
}

/// Envolve outro loader e conta quantas vezes `loadFromAssets()` foi
/// chamado — prova de que o controller não reimporta à toa.
class _CountingLoader extends BaseEspacialLoader {
  final BaseEspacialLoader inner;
  int calls = 0;

  _CountingLoader(this.inner);

  @override
  Future<BaseEspacialLoadResult> loadFromAssets() async {
    calls++;
    return inner.loadFromAssets();
  }

  @override
  Future<String> computeAssetsFingerprint() => inner.computeAssetsFingerprint();
}

/// Cabeçalho de CSV incorreto — reprova a validação estrutural
/// imediatamente, independente de qualquer contagem esperada. Serve só
/// para exercitar o caminho de erro do controller.
class _InvalidHeaderLoader extends BaseEspacialLoader {
  const _InvalidHeaderLoader();

  @override
  Future<BaseEspacialLoadResult> loadFromAssets() async {
    return loadFromContents(
      nodesCsv: 'id,tipo\nX,CRUZAMENTO\n',
      edgesCsv: 'id,origem,destino,peso,tipo,via,sentido\n',
    );
  }

  @override
  Future<String> computeAssetsFingerprint() async => 'fp-invalid-header';
}
