/// Testes da Fase 4.2 (`PlaceCatalog`) sobre a base real — usa o parser CSV
/// do projeto, nunca separação por vírgula na mão (já causou conclusões
/// erradas em fases anteriores, ver `catalogo_test.dart`).
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/catalogo_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/data/repositories/place_catalog.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late CatalogoRepository catalogo;
  late PlaceCatalog places;
  late NavigableGraph graph;

  String read(String name) =>
      File('assets/base_espacial/$name').readAsStringSync();

  setUpAll(() async {
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
    );
    expect(load.isValid, isTrue, reason: load.report.format());

    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    catalogo = CatalogoRepository(db);
    places = PlaceCatalog(catalogo);
    graph = await GraphRepository(db).loadGraph();
  });

  tearDownAll(() async => db.close());

  group('Expositores', () {
    test('expositor com múltiplos pontos de aproximação: nenhum é escolhido '
        'antecipadamente', () async {
      // EXP001 tem mais de um ponto (já usado em catalogo_test.dart).
      final aproximacoes = await places.approachNodeIdsOfExpositor('EXP001');
      expect(aproximacoes.length, greaterThan(1));

      final place = await places.placeById('expositor:EXP001');
      expect(place, isNotNull);
      expect(place!.type, PlaceType.expositor);
      expect(place.displayName, '3UD PLASTIC');
      expect(place.technicalId, 'EXP001');
      // O Place não guarda nó nenhum — resolver é responsabilidade
      // separada, para não antecipar a escolha do roteador.
    });

    test('expositor com um único ponto de aproximação', () async {
      final expositores = await catalogo.allExpositores();
      String? idComUmSo;
      for (final expositor in expositores) {
        final aproximacoes = await places.approachNodeIdsOfExpositor(
          expositor.idExpositor,
        );
        if (aproximacoes.length == 1) {
          idComUmSo = expositor.idExpositor;
          break;
        }
      }
      expect(
        idComUmSo,
        isNotNull,
        reason: 'a base atual precisa ter ao menos um caso assim',
      );

      final aproximacoes = await places.approachNodeIdsOfExpositor(idComUmSo!);
      expect(aproximacoes, hasLength(1));

      final place = await places.placeById('expositor:$idComUmSo');
      expect(place, isNotNull);
      expect(place!.type, PlaceType.expositor);
    });

    test('approachNodeIdsOfExpositor delega ao CatalogoRepository — mesmo '
        'conjunto, sem segunda relação persistida', () async {
      final viaPlaceCatalog = await places.approachNodeIdsOfExpositor('EXP001');
      final viaCatalogo = await catalogo.approachNodeIdsOf('EXP001');
      expect(viaPlaceCatalog, viaCatalogo);
    });
  });

  group('POIs e banheiros', () {
    test(
      'POI roteável (WC001) resolve exatamente para o nó real W|WC001',
      () async {
        // WC001 e o nó W|WC001 são conhecidos de antemão por inspeção
        // direta de nos.csv/pois.csv — não descobertos consultando o
        // próprio `routableNodeIdOfPoi` (isso tornaria a expectativa
        // circular).
        final nodeId = await places.routableNodeIdOfPoi('WC001');
        expect(nodeId, 'W|WC001');

        final viaCatalogo = await catalogo.routableNodeIdOfPoi('WC001');
        expect(nodeId, viaCatalogo, reason: 'delega, não duplica a resolução');

        // Confirmação independente contra o grafo real, não só contra o
        // retorno do próprio método sob teste.
        expect(graph.nodeById(nodeId!), isNotNull);
      },
    );

    test('POI catalog-only (WC033) permanece sem destino roteável', () async {
      // WC033 existe no catálogo (zona pública) mas não tem nó em
      // nos.csv — confirmado por inspeção direta dos CSVs, não pela
      // resposta do próprio `routableNodeIdOfPoi`.
      expect(await places.routableNodeIdOfPoi('WC033'), isNull);

      // Confirmação independente: nenhum nó com esse id existe no grafo
      // real.
      expect(graph.nodeById('W|WC033'), isNull);

      // Mesmo sem nó roteável, o POI continua existindo como lugar
      // cadastral — a ausência de rota não apaga o lugar do catálogo.
      final poi = await catalogo.poiById('WC033');
      expect(poi, isNotNull);
      final place = await places.placeById(
        '${poi!.modeloWc != null ? 'wc' : 'poi'}:WC033',
      );
      expect(place, isNotNull);
    });

    test('banheiro é identificado semanticamente como PlaceType.wc', () async {
      final pois = await catalogo.allPois();
      final banheiro = pois.firstWhere((p) => p.modeloWc != null);

      final place = await places.placeById('wc:${banheiro.idPoi}');
      expect(place, isNotNull);
      expect(place!.type, PlaceType.wc);
    });

    test(
      'POI comum (sem modelo_wc) é PlaceType.poi, não PlaceType.wc',
      () async {
        final pois = await catalogo.allPois();
        final comum = pois.firstWhere((p) => p.modeloWc == null);

        final place = await places.placeById('poi:${comum.idPoi}');
        expect(place, isNotNull);
        expect(place!.type, PlaceType.poi);
      },
    );

    test(
      'nomes repetidos (banheiros gêmeos) não causam colisão de identidade',
      () async {
        final pois = await catalogo.allPois();
        final porNomeCurto = <String, List<String>>{};
        for (final poi in pois) {
          final nome = poi.nomeCurto;
          if (nome == null) continue;
          porNomeCurto.putIfAbsent(nome, () => []).add(poi.idPoi);
        }
        final duplicado = porNomeCurto.entries.firstWhere(
          (e) => e.value.length > 1,
        );
        final ids = duplicado.value;
        expect(ids.length, greaterThan(1));

        final placesDosGemeos = <Place>[];
        for (final id in ids) {
          final poi = await catalogo.poiById(id);
          final place = await places.placeById(
            '${poi!.modeloWc != null ? 'wc' : 'poi'}:$id',
          );
          placesDosGemeos.add(place!);
        }

        // Mesmo nome exibível, ids (e portanto identidade) distintos.
        expect(placesDosGemeos.map((p) => p.displayName).toSet(), hasLength(1));
        expect(
          placesDosGemeos.map((p) => p.id).toSet(),
          hasLength(placesDosGemeos.length),
        );
        expect(placesDosGemeos[0], isNot(placesDosGemeos[1]));
      },
    );

    test('listPois cobre o catálogo inteiro de POIs', () async {
      final total = (await catalogo.allPois()).length;
      expect(await places.listPois(), hasLength(total));
    });
  });

  group('Origens (referências de ponto)', () {
    test('referência amigável resolve para o node correto, sem id técnico '
        'exposto', () async {
      final place = await places.placeById('referencia:P|PA0001');

      expect(place, isNotNull);
      expect(place!.type, PlaceType.referencePoint);
      expect(place.technicalId, 'P|PA0001');
      expect(place.displayName, isNot(contains('|')));
      expect(place.displayName, isNot(contains('PA0001')));
      // Subtítulo aponta o expositor associado, sem duplicar a
      // identidade dele.
      expect(place.subtitle, '3UD PLASTIC');
    });

    test('listOrigins cobre as referências cadastradas; nenhuma expõe o id '
        'técnico como nome', () async {
      final total = await catalogo.countReferencias();
      final origens = await places.listOrigins();

      // Característica desta edição da base, não invariante permanente.
      expect(origens, hasLength(total));

      for (final origem in origens) {
        expect(origem.type, PlaceType.referencePoint);
        expect(origem.displayName, isNot(origem.technicalId));
        expect(origem.displayName, isNot(contains('|')));
      }
    });
  });

  group('placeById — casos gerais', () {
    test('id sem separador ou com prefixo desconhecido devolve null', () async {
      expect(await places.placeById('EXP001'), isNull);
      expect(await places.placeById('desconhecido:ABC'), isNull);
    });

    test(
      'prefixo "poi:" para um id que na verdade é banheiro não resolve',
      () async {
        final pois = await catalogo.allPois();
        final banheiro = pois.firstWhere((p) => p.modeloWc != null);

        expect(await places.placeById('poi:${banheiro.idPoi}'), isNull);
        expect(await places.placeById('wc:${banheiro.idPoi}'), isNotNull);
      },
    );

    test('id de expositor inexistente devolve null', () async {
      expect(await places.placeById('expositor:EXP999999'), isNull);
    });
  });
}
