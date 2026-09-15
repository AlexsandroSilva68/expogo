/// Integridade dos catálogos de apresentação da base regenerada e sua
/// relação com o grafo.
///
/// Usa o parser CSV real do projeto em todas as verificações — separar por
/// vírgula na mão desalinharia campos entre aspas e produziria conclusões
/// erradas, exatamente como já aconteceu em fases anteriores.
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/base_espacial/base_espacial_validation.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/catalogo_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_node.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late BaseEspacialLoadResult load;
  late Database db;
  late BaseEspacialImportResult imported;
  late CatalogoRepository catalogo;

  String read(String name) =>
      File('assets/base_espacial/$name').readAsStringSync();

  setUpAll(() async {
    load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
    );
    db = await AppDatabase.open(inMemoryDatabasePath);
    imported = await BaseEspacialImporter(db).import(load);
    catalogo = CatalogoRepository(db);
  });

  tearDownAll(() async => db.close());

  group('Carregamento sem erro de parsing', () {
    test('nenhuma linha malformada nos cinco CSVs', () {
      expect(
        load.report.parseErrors,
        isEmpty,
        reason: load.report.parseErrors.join('\n'),
      );
    });

    test('a base completa é válida', () {
      expect(load.isValid, isTrue, reason: load.report.format());
    });
  });

  group('Contagens importadas', () {
    test('grafo e catálogo gravados com as quantidades esperadas', () async {
      expect(imported.nodesInserted, 1099);
      expect(imported.edgesInserted, 2127);
      expect(imported.expositoresInserted,
          BaseEspacialExpectations.totalExpositores);
      expect(imported.poisInserted, BaseEspacialExpectations.totalPois);
      expect(imported.referenciasInserted,
          BaseEspacialExpectations.totalReferencias);

      Future<int> count(String table) async => Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM $table'),
          )!;

      expect(await count('nodes'), 1099);
      expect(await count('edges'), 2127);
      expect(await count('catalogo_expositores'), 372);
      expect(await count('catalogo_pois'), 70);
      expect(await count('catalogo_referencias'), 885);
    });
  });

  group('Validação cruzada de modelo_wc (pois.csv × nos.csv)', () {
    test('as contagens totais dos dois arquivos NÃO são iguais, e tudo bem', () {
      final cross = load.modeloWcCrossCheck!;

      // Comparar totais acusaria falsa divergência: há banheiros de catálogo
      // na zona pública, sem nó roteável.
      expect(cross.graphWcCount, 32, reason: 'banheiros no grafo');
      expect(cross.catalogWcCount, 39, reason: 'banheiros no catálogo');
      expect(cross.catalogOnlyCount, 7, reason: 'só no catálogo, zona pública');
    });

    test('na interseção: 32 comparados, 32 consistentes, 0 divergências', () {
      final cross = load.modeloWcCrossCheck!;

      expect(cross.comparedIds, 32);
      expect(
        cross.divergences,
        isEmpty,
        reason: cross.divergences.join('\n'),
      );
      expect(cross.isOk, isTrue);
    });

    test('uma divergência reprova a importação, sem escolher um lado', () async {
      // pois.csv diz INTERIOR para WC001, nos.csv diz TERMINAL: nenhuma
      // regra de precedência deve resolver isso silenciosamente.
      //
      // A troca é feita na linha inteira, não por regex de campos: o campo
      // `nome` do WC001 é uma string entre aspas que contém vírgula, e um
      // padrão do tipo `[^,]*` não a atravessa.
      final linhas = read('pois.csv').split('\n');
      final indice = linhas.indexWhere((l) => l.startsWith('WC001,'));
      expect(indice, greaterThan(0), reason: 'linha do WC001 em pois.csv');
      expect(linhas[indice], contains(',TERMINAL,'));

      linhas[indice] =
          linhas[indice].replaceFirst(',TERMINAL,', ',INTERIOR,');
      final poisAdulterado = linhas.join('\n');

      final divergente = const BaseEspacialLoader().loadFromContents(
        nodesCsv: read('nos.csv'),
        edgesCsv: read('arestas.csv'),
        expositoresCsv: read('expositores.csv'),
        poisCsv: poisAdulterado,
        referenciasCsv: read('referencias_ponto.csv'),
      );

      expect(divergente.modeloWcCrossCheck!.isOk, isFalse);
      expect(divergente.modeloWcCrossCheck!.divergences, hasLength(1));
      expect(divergente.isValid, isFalse);

      final tempDir = await Directory.systemTemp.createTemp('expogo_cross_');
      addTearDown(() => tempDir.delete(recursive: true));
      final outroDb = await AppDatabase.open('${tempDir.path}/x.db');
      addTearDown(outroDb.close);

      expect(
        () => BaseEspacialImporter(outroDb).import(divergente),
        throwsA(isA<BaseEspacialImportException>()),
      );
      expect(
        Sqflite.firstIntValue(
          await outroDb.rawQuery('SELECT COUNT(*) FROM nodes'),
        ),
        0,
        reason: 'nada gravado',
      );
    });
  });

  group('Integridade dos 372 expositores', () {
    test('catálogo e grafo se referenciam mutuamente sem sobra', () {
      expect(load.expositores, hasLength(372));
      expect(load.expositoresSemNo, isEmpty,
          reason: 'expositor do catálogo sem nó de aproximação');
      expect(load.expositoresForaDoCatalogo, isEmpty,
          reason: 'id_expositor em nó, ausente do catálogo');
    });

    test('EXP -> destinationIds vem do grafo, não de lista duplicada', () async {
      // É exatamente o que a Fase 4 entregará ao roteador.
      final pontos = await catalogo.approachNodeIdsOf('EXP001');
      expect(pontos, isNotEmpty);

      final graph = await GraphRepository(db).loadGraph();
      for (final id in pontos) {
        final node = graph.nodeById(id);
        expect(node, isNotNull);
        expect(node!.type, GraphNodeType.exhibitorAccess);
      }

      final expositor = await catalogo.expositorById('EXP001');
      expect(expositor!.nome, '3UD PLASTIC');
      expect(expositor.categoria, isNotNull);
    });

    test('a soma dos pontos por expositor cobre os 885 nós de aproximação',
        () async {
      var total = 0;
      for (final expositor in await catalogo.allExpositores()) {
        total += (await catalogo.approachNodeIdsOf(expositor.idExpositor)).length;
      }
      expect(total, 885);
    });

    test('há expositores com múltiplos pontos de aproximação', () async {
      final rows = await db.rawQuery(
        'SELECT id_expositor, COUNT(*) AS c FROM nodes '
        'WHERE id_expositor IS NOT NULL GROUP BY id_expositor',
      );
      final comVarios =
          rows.where((r) => (r['c'] as int) > 1).length;
      final maximo = rows
          .map((r) => r['c'] as int)
          .reduce((a, b) => a > b ? a : b);

      // Característica desta versão da base, não invariante.
      expect(comVarios, 342);
      expect(maximo, 7);
    });
  });

  group('Integridade dos 70 POIs', () {
    test('ids únicos e persistidos', () async {
      expect(load.pois, hasLength(70));
      expect(load.pois.map((p) => p.idPoi).toSet(), hasLength(70));
      expect(await catalogo.allPois(), hasLength(70));
    });

    test('POI roteável × apenas cadastral é distinção explícita', () async {
      var roteaveis = 0;
      var apenasCadastrais = 0;
      for (final poi in load.pois) {
        final nodeId = await catalogo.routableNodeIdOfPoi(poi.idPoi);
        if (nodeId == null) {
          apenasCadastrais++;
        } else {
          roteaveis++;
        }
      }

      // 46 POIs do catálogo têm nó na malha (14 POI + 32 POI_WC); os
      // outros 24 ficam na zona pública, cuja circulação a planta não
      // desenha. A diferença é intencional.
      expect(roteaveis, 46);
      expect(apenasCadastrais, 24);
    });

    test('nome_curto não é identidade: pode repetir', () {
      final porNomeCurto = <String, int>{};
      for (final poi in load.pois) {
        final nome = poi.nomeCurto;
        if (nome == null) continue;
        porNomeCurto[nome] = (porNomeCurto[nome] ?? 0) + 1;
      }
      final repetidos =
          porNomeCurto.entries.where((e) => e.value > 1).toList();

      // Seis pares de banheiros adjacentes compartilham o rótulo de
      // propósito — a camada de catálogo poderá apresentá-los como uma
      // opção só e devolver todos os ids ao roteador.
      expect(repetidos, hasLength(6));
      for (final entry in repetidos) {
        expect(entry.value, 2, reason: entry.key);
      }
      // E mesmo repetindo o rótulo, os ids continuam distintos.
      expect(load.pois.map((p) => p.idPoi).toSet(), hasLength(70));
    });

    test('WC023/WC024 mantêm via_acesso vazia, com nome_curto de apresentação',
        () async {
      for (final id in ['WC023', 'WC024']) {
        final poi = await catalogo.poiById(id);
        expect(poi, isNotNull, reason: id);
        expect(poi!.modeloWc, 'INTERIOR');
        expect(
          poi.viaAcesso,
          isNull,
          reason: 'via_acesso vazia está correta: acesso lateral pelo corredor',
        );
        expect(poi.nomeCurto, 'Banheiro — Rua 9 / Avenida G');
      }
    });
  });

  group('Integridade das 885 referências', () {
    test('todas apontam para nós existentes', () {
      expect(load.referencias, hasLength(885));
      expect(load.referenciasComNoInexistente, isEmpty);
    });

    test('rótulo amigável recuperável por nó', () async {
      final referencia = await catalogo.referenciaOf('P|PA0001');
      expect(referencia, isNotNull);
      expect(referencia!.idExpositor, 'EXP001');
      expect(referencia.rotuloApp, isNotEmpty);
      // Referência humana, sem id técnico exposto.
      expect(referencia.rotuloApp, isNot(contains('|')));
      expect(referencia.rotuloApp, isNot(contains('PA0001')));
    });

    test('referências de um expositor com vários pontos desambiguam o lado',
        () async {
      final referencias = await catalogo.referenciasOfExpositor('EXP001');
      expect(referencias.length, greaterThan(1));
      // Rótulos distintos entre si: é o que permite ao usuário escolher a
      // frente correta de um stand grande.
      expect(
        referencias.map((r) => r.rotuloApp).toSet(),
        hasLength(referencias.length),
      );
    });

    test('a contagem persistida confere', () async {
      expect(await catalogo.countReferencias(), 885);
    });
  });

  group('Integridade estrutural do grafo permanece', () {
    test('sem FK inválida, sem órfão, alcançabilidade total', () {
      expect(load.report.danglingEndpoints, isEmpty);
      expect(load.report.orphanApproximationNodeIds, isEmpty);
      expect(load.report.bfsReachable.obtained, 1099);
      expect(load.report.bfsReachable.expected, 1099);
      expect(load.report.nodeTotal.obtained, 1099);
      expect(load.report.edgeTotal.obtained, 2127);
    });
  });
}
