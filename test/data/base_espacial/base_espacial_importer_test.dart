import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';

/// Passo 4 — ciclo completo `CSV → DTO → SQLite → GraphRepository/domínio`
/// com a base real da ABCasa.
///
/// O que se verifica aqui não é só a contagem: é se os atributos
/// **sobrevivem** ao ciclo inteiro, incluindo a reversibilidade da
/// coordenada usando o `maxImageY` persistido.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late BaseEspacialLoadResult load;
  late BaseEspacialImportResult imported;
  late NavigableGraph graph;
  late GraphRepository repository;

  setUpAll(() async {
    load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: File('assets/base_espacial/nos.csv').readAsStringSync(),
      edgesCsv: File('assets/base_espacial/arestas.csv').readAsStringSync(),
    );

    db = await AppDatabase.open(inMemoryDatabasePath);
    repository = GraphRepository(db);
    imported = await BaseEspacialImporter(db).import(load);
    graph = await repository.loadGraph();
  });

  tearDownAll(() async => db.close());

  group('Contagens persistidas × esperadas', () {
    test('grava 1.100 nós e 2.112 arestas', () {
      expect(imported.nodesInserted, 1100);
      expect(imported.edgesInserted, 2112);
    });

    test('o banco realmente contém essas linhas', () async {
      Future<int> count(String table) async => Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM $table'),
          )!;

      expect(await count('nodes'), 1100);
      expect(await count('edges'), 2112);
    });

    test('o grafo relido pelo domínio tem 1.100 nós e 2.112 arestas', () {
      expect(graph.nodes, hasLength(1100));
      expect(graph.edges, hasLength(2112));
    });

    test('contagem por tipo de nó sobrevive ao ciclo', () {
      int count(GraphNodeType type) =>
          graph.nodes.where((n) => n.type == type).length;

      expect(count(GraphNodeType.exhibitorAccess), 885, reason: 'APROXIMACAO');
      expect(count(GraphNodeType.crossing), 166, reason: 'CRUZAMENTO');
      expect(count(GraphNodeType.poiWc), 32, reason: 'POI_WC');
      expect(count(GraphNodeType.pointOfInterest), 14, reason: 'POI');
      expect(count(GraphNodeType.accessControl), 3, reason: 'CONTROLE');
    });

    test('contagem por tipo de aresta sobrevive ao ciclo', () {
      int count(GraphEdgeType type) =>
          graph.edges.where((e) => e.type == type).length;

      expect(count(GraphEdgeType.access), 1749, reason: 'ACESSO');
      expect(count(GraphEdgeType.corridor), 292, reason: 'CORREDOR');
      expect(count(GraphEdgeType.accessWc), 35, reason: 'ACESSO_WC');
      expect(count(GraphEdgeType.accessPoi), 33, reason: 'ACESSO_POI');
      expect(count(GraphEdgeType.gate), 3, reason: 'PORTAO');
    });
  });

  group('Round-trip dos atributos', () {
    test('weight chega ao domínio com o valor do CSV', () {
      // E0001: Rua 16 / Avenida I -> Rua 16 / Avenida J, peso 221.
      final edge = graph.edges.singleWhere(
        (e) =>
            e.nodeAId == 'X|Rua 16|Avenida I' &&
            e.nodeBId == 'X|Rua 16|Avenida J',
      );
      expect(edge.weight, 221);
    });

    test('via sobrevive, e as 3 arestas de portão continuam sem via', () {
      final comVia = graph.edges.where((e) => e.via != null).length;
      final semVia = graph.edges.where((e) => e.via == null).toList();

      expect(comVia, 2109); // 2112 - 3 portões (F5.1B.1: 2127 -> 2117; F5.1C.1: -> 2112)
      expect(semVia, hasLength(3));
      expect(
        semVia.every((e) => e.type == GraphEdgeType.gate),
        isTrue,
        reason: 'as únicas arestas sem via são as de portão',
      );

      final corredor = graph.edges.firstWhere(
        (e) => e.nodeAId == 'X|Rua 16|Avenida I',
      );
      expect(corredor.via, 'Rua 16');
    });

    test('sentido sobrevive: toda a base é bidirecional', () {
      expect(
        graph.edges.every(
          (e) => e.direction == GraphEdgeDirection.bidirectional,
        ),
        isTrue,
      );
      // E continua percorrível nos dois sentidos.
      final edge = graph.edges.first;
      expect(edge.isTraversableFrom(edge.nodeAId), isTrue);
      expect(edge.isTraversableFrom(edge.nodeBId), isTrue);
    });

    test('zona sobrevive ao ciclo, sem regra de negócio aplicada', () async {
      final rows = await db.query('nodes', columns: ['zona']);
      final zonas = <String?, int>{};
      for (final row in rows) {
        final zona = row['zona'] as String?;
        zonas[zona] = (zonas[zona] ?? 0) + 1;
      }
      expect(zonas, {'FEIRA': 1097, 'PORTAO': 3});

      final controle = await repository.readNodeAttributes('C|CTR001');
      expect(controle!['zona'], 'PORTAO');
    });

    test('id_expositor e demais atributos de origem sobrevivem', () async {
      // 885 nós de aproximação carregam id_expositor; 372 expositores
      // distintos, que serão remodelados 1:N depois (decisão D2).
      final comExpositor = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(*) FROM nodes WHERE id_expositor IS NOT NULL',
      ));
      expect(comExpositor, 885);

      final distintos = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(DISTINCT id_expositor) FROM nodes '
        'WHERE id_expositor IS NOT NULL',
      ));
      expect(distintos, 372);

      final pa = await repository.readNodeAttributes('P|PA0001');
      expect(pa!['id_expositor'], 'EXP001');
      expect(pa['nome'], '3UD PLASTIC');
      expect(pa['lado'], 'Sul (voltado para a Rua 11)');
      // Base regenerada: "Rua 11" era um valor semanticamente errado na
      // coluna `avenida`; agora vive em `rua`. 414 nós APROXIMACAO tinham
      // esse defeito. Normalização aprovada, sem efeito geométrico.
      expect(pa['rua'], 'Rua 11');
      expect(pa['avenida'], isNull);

      // modelo_wc preservado para as instruções da Fase 3.
      final wc = await repository.readNodeAttributes('W|WC001');
      expect(wc!['modelo_wc'], 'TERMINAL');
    });
  });

  group('Precisão de weight ao longo do pipeline', () {
    test('a coluna SQLite de peso é REAL, não INTEGER', () async {
      final columns = await db.rawQuery('PRAGMA table_info(edges)');
      final peso = columns.singleWhere((c) => c['name'] == 'peso');

      expect(peso['type'], 'REAL');
      expect(peso['notnull'], 1);
    });

    test('a base real contém pesos com parte decimal', () {
      // Se um dia a base for regenerada só com inteiros, este teste falha e
      // avisa que os testes de decimal abaixo deixaram de exercitar dado
      // real — o pipeline continua precisando preservar double.
      final comDecimal =
          load.edges.where((e) => e.peso != e.peso.roundToDouble()).length;

      // 1021 até a Etapa B; E0703/E0704 (ZEIN) e E1845/E1846 (INTERPONTE)
      // eram 169,5 e viraram 1 ao levar os pontos para o cruzamento.
      // 1017 até o L0 da Etapa C; E1078/E1079 (SHOW HOUSE, PA0394) eram
      // 133,5 e viraram 107 no trecho confirmado. O L1 manteve 1015 (as
      // perdas e ganhos de decimal se compensaram); o L2 levou a 991 (nas
      // 170 ACESSO do lote, 48 perderam e 24 ganharam parte decimal); o L3
      // levou a 995 (nas 92 ACESSO do lote, 12 perderam e 16 ganharam).
      // A F5.1C.1 levou a 993: saíram E0464/E1503/E1850 (106,5) e E1270
      // (189,5); entraram E2135 (59,5) e E2136 (56,5).
      // Valor da base oficial: muda a cada campanha aplicada.
      expect(comDecimal, 993, reason: 'de 2112 arestas');
    });

    test(
      'pesos decimais reais chegam ao domínio sem truncamento nem '
      'arredondamento (CSV → DTO → SQLite → domínio)',
      () async {
        // Valores conferidos diretamente no CSV. Arestas escolhidas FORA da
        // campanha M2 (nenhum lote L0-L3, nenhum retido, nem GS/T reais):
        // ACESSO de pontos coerentes com confiança alta, que as migrações não
        // tocam — AD VELAS (PA0005) e ARTE SANTA (PA0015).
        const esperado = <String, double>{
          'E0302': 66.8,
          'E0303': 22.2,
          'E0322': 92.2,
          'E0323': 30.8,
        };

        for (final entry in esperado.entries) {
          final dto = load.edges.singleWhere((e) => e.id == entry.key);
          expect(dto.peso, entry.value, reason: '${entry.key} no DTO');

          final rows = await db.query(
            'edges',
            where: 'node_a_id = ? AND node_b_id = ?',
            whereArgs: [dto.origemId, dto.destinoId],
          );
          expect(rows.single['peso'], entry.value,
              reason: '${entry.key} no SQLite');
          expect(rows.single['peso'], isA<double>(),
              reason: '${entry.key} não pode virar int no SQLite');

          final edge = graph.edges.singleWhere(
            (e) => e.nodeAId == dto.origemId && e.nodeBId == dto.destinoId,
          );
          expect(edge.weight, entry.value, reason: '${entry.key} no domínio');
          expect(edge.weight, isA<double>());
        }
      },
    );

    test('nenhum peso da base inteira é truncado no ciclo', () {
      // Cobertura ampla, não por amostra: todo peso do CSV tem que reaparecer
      // idêntico no domínio.
      //
      // A chave inclui a VIA porque a base tem 15 pares de arestas paralelas
      // — os mesmos dois nós ligados duas vezes, por vias diferentes e com
      // pesos diferentes (ex.: I|POI002 ↔ X|Rua 14|Avenida H aparece como
      // "Avenida H" peso 138 e como "Rua 14" peso 1). Chavear só por
      // (origem, destino) colapsaria uma sobre a outra.
      String key(String a, String b, String? via) => '$a->$b|$via';

      final domainByKey = {
        for (final e in graph.edges) key(e.nodeAId, e.nodeBId, e.via): e.weight,
      };
      expect(
        domainByKey,
        hasLength(graph.edges.length),
        reason: '(origem, destino, via) tem que ser único',
      );

      final divergentes = <String>[];
      for (final dto in load.edges) {
        final domain = domainByKey[key(dto.origemId, dto.destinoId, dto.via)];
        if (domain != dto.peso) {
          divergentes.add('${dto.id}: DTO ${dto.peso} != domínio $domain');
        }
      }

      expect(divergentes, isEmpty, reason: divergentes.take(20).join('\n'));
    });

    test(
      'arestas paralelas da base sobrevivem ao ciclo sem se colapsarem',
      () {
        // 15 pares (30 arestas) ligam os mesmos dois nós por vias distintas.
        // Se a persistência as deduplicasse, a contagem total cairia e uma
        // rota legítima poderia sumir.
        final paralelas = graph.edges
            .where((e) =>
                e.nodeAId == 'I|POI002' &&
                e.nodeBId == 'X|Rua 14|Avenida H')
            .toList();

        expect(paralelas, hasLength(2));
        expect(
          paralelas.map((e) => e.via).toSet(),
          {'Avenida H', 'Rua 14'},
        );
        expect(
          paralelas.map((e) => e.weight).toSet(),
          {138.0, 1.0},
        );
      },
    );

    test(
      'REGRESSÃO: peso fracionário sintético sobrevive ao round-trip pelo '
      'SQLite, mesmo com mais casas do que a base atual usa',
      () async {
        // A base hoje usa uma casa decimal. Este teste existe para o caso de
        // uma regeneração futura trazer pesos com mais precisão: o pipeline
        // não pode introduzir arredondamento próprio.
        final tempDir = await Directory.systemTemp.createTemp('expogo_weight_');
        addTearDown(() => tempDir.delete(recursive: true));
        final tempDb = await AppDatabase.open('${tempDir.path}/peso.db');
        addTearDown(tempDb.close);

        final repo = GraphRepository(tempDb);
        await repo.insertNode(const GraphNode(
          id: 'a',
          name: 'A',
          x: 0,
          y: 0,
          type: GraphNodeType.crossing,
        ));
        await repo.insertNode(const GraphNode(
          id: 'b',
          name: 'B',
          x: 1,
          y: 0,
          type: GraphNodeType.crossing,
        ));

        const pesoFracionario = 123.456789;
        await repo.insertEdge(const GraphEdge(
          nodeAId: 'a',
          nodeBId: 'b',
          weight: pesoFracionario,
          type: GraphEdgeType.corridor,
          via: 'Rua 1',
          direction: GraphEdgeDirection.bidirectional,
        ));

        final relido = await repo.loadGraph();
        expect(relido.edges.single.weight, pesoFracionario);
        expect(relido.edges.single.weight, isA<double>());
      },
    );
  });

  group('Coordenadas: domínio persistido, imagem recuperável', () {
    test('o nó guarda coordenada de domínio, não a de imagem', () {
      final poi = graph.nodes.singleWhere((n) => n.id == 'I|POI002');
      final original = load.nodes.singleWhere((n) => n.id == 'I|POI002');

      expect(poi.x, 1248.5, reason: 'x nunca é convertido');
      expect(original.imageY, 482.0, reason: 'valor cru do CSV');
      expect(
        poi.y,
        load.transform.maxImageY - 482.0,
        reason: 'y persistido é coordenada de domínio (+y para cima)',
      );
      expect(poi.y, isNot(482.0));
    });

    test('maxImageY é persistido nos metadados', () async {
      expect(imported.maxImageY, 2795.0);
      expect(await repository.readMaxImageY(), 2795.0);
    });

    test(
      'maxImageY persistido vale exatamente 2795.0 (Rua 1 corrigida na F5.1C.2; '
      'era 2820.0) — valor derivado da base '
      'validada, não um default nem constante de código',
      () async {
        final persistido = await repository.readMaxImageY();

        expect(persistido, 2795.0);
        // E é de fato o maior y de imagem da base, não um número solto.
        final maiorDaBase = load.nodes
            .map((n) => n.imageY)
            .reduce((a, b) => a > b ? a : b);
        expect(persistido, maiorDaBase);
        expect(persistido, isNot(0.0), reason: 'default cairia em 0');
      },
    );

    test(
      'o nó persistido guarda SOMENTE a coordenada de domínio — não existe '
      'coluna com a coordenada de imagem',
      () async {
        final columns = await db.rawQuery('PRAGMA table_info(nodes)');
        final names = columns.map((c) => c['name'] as String).toSet();

        expect(names, containsAll(<String>{'x', 'y'}));
        // Nenhuma coluna espelhando a coordenada de imagem.
        expect(
          names.where((n) => n.contains('image') || n.contains('imagem')),
          isEmpty,
          reason: 'guardar as duas coordenadas seria redundância (decisão D1)',
        );

        // E o valor gravado em `y` é o de domínio, não o do CSV.
        final row = (await db.query(
          'nodes',
          where: 'id = ?',
          whereArgs: ['I|POI002'],
        )).single;
        expect(row['y'], 2795.0 - 482.0);
        expect(row['y'], isNot(482.0), reason: 'não é a coordenada de imagem');
      },
    );

    test(
      'ciclo completo num nó real: CSV → DTO → SQLite → domínio → imagem '
      'reconstruída com o maxImageY lido do banco',
      () async {
        const nodeId = 'I|POI002';

        // CSV → DTO
        final dto = load.nodes.singleWhere((n) => n.id == nodeId);
        expect(dto.x, 1248.5);
        expect(dto.imageY, 482.0);

        // maxImageY vem do metadado persistido — nunca recalculado do CSV
        // nem hardcoded nesta verificação.
        final maxImageYPersistido = await repository.readMaxImageY();
        expect(maxImageYPersistido, isNotNull);

        // SQLite → domínio
        final domain = graph.nodes.singleWhere((n) => n.id == nodeId);
        expect(domain.x, 1248.5, reason: 'x nunca é transformado');
        expect(domain.y, maxImageYPersistido! - 482.0);
        expect(domain.y, 2795.0 - 482.0);

        // domínio → imagem reconstruída
        final transform =
            SpatialCoordinateTransform(maxImageY: maxImageYPersistido);
        final yImageReconstruido = transform.toImageY(domain.y);

        expect(
          yImageReconstruido,
          dto.imageY,
          reason: 'a inversa tem que recuperar exatamente o y de imagem',
        );
        expect(yImageReconstruido, 482.0);
      },
    );

    test(
      'reversibilidade: domínio lido do banco volta à coordenada de imagem '
      'original para TODOS os 1.100 nós, usando o maxImageY persistido',
      () async {
        final maxImageY = await repository.readMaxImageY();
        expect(maxImageY, isNotNull);

        final transform = SpatialCoordinateTransform(maxImageY: maxImageY!);
        final originalImageY = {
          for (final row in load.nodes) row.id: row.imageY,
        };

        final divergentes = <String>[];
        for (final node in graph.nodes) {
          final backToImageY = transform.toImageY(node.y);
          if (backToImageY != originalImageY[node.id]) {
            divergentes.add(
              '${node.id}: esperado ${originalImageY[node.id]}, '
              'obtido $backToImageY',
            );
          }
        }

        expect(
          divergentes,
          isEmpty,
          reason: 'nós que não voltaram à coordenada de imagem original:\n'
              '${divergentes.take(20).join("\n")}',
        );
      },
    );
  });

  group('Importação de base inválida', () {
    test('reprova sem gravar nada, e não recria o banco como conserto', () async {
      // Banco próprio em arquivo: `inMemoryDatabasePath` devolve a MESMA
      // instância compartilhada dentro do processo de teste, então abri-lo
      // de novo daria o banco já populado pelos testes acima.
      final tempDir = await Directory.systemTemp.createTemp('expogo_import_');
      addTearDown(() => tempDir.delete(recursive: true));

      final outroDb = await AppDatabase.open('${tempDir.path}/teste.db');
      addTearDown(outroDb.close);

      final invalida = const BaseEspacialLoader().loadFromContents(
        nodesCsv: 'id,tipo,rotulo,x,y,rua,avenida,id_expositor,lado,modelo_wc,zona\n'
            'X|A,TIPO_INVENTADO,ruim,1,2,,,,,,FEIRA\n',
        edgesCsv: 'id,origem,destino,peso,tipo,via,sentido\n',
      );

      expect(
        () => BaseEspacialImporter(outroDb).import(invalida),
        throwsA(isA<BaseEspacialImportException>()),
      );

      final count = Sqflite.firstIntValue(
        await outroDb.rawQuery('SELECT COUNT(*) FROM nodes'),
      );
      expect(count, 0, reason: 'nada foi gravado pela metade');
    });

    test('sentido desconhecido é erro, nunca um padrão silencioso', () {
      expect(
        () => BaseEspacialImporter.directionOf('mao_unica_misteriosa'),
        throwsA(isA<BaseEspacialImportException>()),
      );
    });
  });
}
