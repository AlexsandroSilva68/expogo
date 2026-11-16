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
import 'package:expogo/core/search/search_text.dart';
import 'package:expogo/data/repositories/place_catalog.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/catalog/place_search.dart';
import 'package:expogo/domain/graph/graph_node.dart';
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

    test('destinos: gêmeos com mesmo nome **e** mesmo ponto aparecem uma vez; '
        'gêmeos em pontos diferentes continuam separados', () async {
      final destinos = await places.listPoiDestinations();
      final ids = destinos.map((p) => p.technicalId).toSet();
      // Mesmo nome e mesmo nó (x, y), conferidos em nos.csv/pois.csv: um só.
      for (final (fica, sai) in const [
        ('WC007', 'WC008'),
        ('WC015', 'WC016'),
        ('WC023', 'WC024'),
        ('WC028', 'WC038'),
      ]) {
        expect(ids, contains(fica), reason: fica);
        expect(ids, isNot(contains(sai)), reason: sai);
      }
      // Mesmo nome, pontos diferentes (1575 x 1514): os dois ficam.
      expect(ids, containsAll(['WC017', 'WC018']));
      // Mesmo ponto, nomes diferentes: os dois ficam.
      expect(ids, containsAll(['WC028', 'WC029', 'POI009', 'POI010']));
      // Sem nó (catálogo apenas): continuam listados.
      expect(ids, contains('WC033'));
      expect(destinos, hasLength((await places.listPois()).length - 4));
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

  // --------------------------------------------------------------------
  // Fase 4.6A.1 — origem por expositor, por cruzamento e por POI
  // --------------------------------------------------------------------

  group('Origem por expositor — pontos próprios (caso ZEEK)', () {
    /// Descobre o id da ZEEK pelo **nome cadastral**, não pelo método em
    /// teste: se a resolução de pontos próprios estivesse errada, este
    /// ancoramento continuaria certo.
    Future<String> idDaZeek() async {
      final expositores = await catalogo.allExpositores();
      final zeek = expositores.where((e) => e.nome == 'ZEEK').toList();
      expect(zeek, hasLength(1), reason: 'ZEEK é um expositor único na base');
      return zeek.single.idExpositor;
    }

    test('ZEEK é EXP371 e tem exatamente dois pontos próprios: Rua 11 e '
        'Avenida Q', () async {
      final id = await idDaZeek();
      expect(id, 'EXP371');

      final pontos = await places.approachPointsOfExpositor(id);

      expect(pontos.map((p) => p.via).toSet(), {'Rua 11', 'Avenida Q'});
      expect(pontos.map((p) => p.nodeId).toSet(), {'P|PA0882', 'P|PA0883'});
      // Via única dentro do expositor: o rótulo curto basta, sem o
      // contexto longo do cadastro.
      for (final ponto in pontos) {
        expect(ponto.needsContext, isFalse);
        expect(ponto.label, ponto.via);
      }
    });

    test('Avenida P NÃO é oferecida como ponto próprio da ZEEK — e a base '
        'mostra por quê', () async {
      final id = await idDaZeek();

      final pontos = await places.approachPointsOfExpositor(id);
      expect(
        pontos.where((p) => p.via == 'Avenida P'),
        isEmpty,
        reason: 'Avenida P não é lado da ZEEK',
      );
      expect(
        pontos.where((p) => p.label.contains('Avenida P')),
        isEmpty,
        reason: 'nem como rótulo',
      );

      // A prova independente de que a busca textual antiga errava: existe
      // sim uma referência na Avenida P cujo rótulo menciona ZEEK — só que
      // ela **pertence a outro expositor**.
      final referencias = await catalogo.allReferencias();
      final mencionamZeek = referencias
          .where((r) => r.rotuloApp.contains('ZEEK'))
          .toList();
      expect(mencionamZeek, isNotEmpty);
      final naAvenidaP = mencionamZeek
          .where((r) => r.via == 'Avenida P')
          .toList();
      expect(
        naAvenidaP,
        hasLength(1),
        reason: 'é este registro que a busca textual trazia por engano',
      );
      expect(
        naAvenidaP.single.idExpositor,
        isNot(id),
        reason: 'o dono estrutural do ponto não é a ZEEK',
      );

      // E o dono real é a 3UD PLASTIC, que menciona ZEEK como vizinha.
      final dono = await catalogo.expositorById(naAvenidaP.single.idExpositor!);
      expect(dono!.nome, '3UD PLASTIC');
    });

    test('a busca por "zeek" na lista de expositores devolve só a ZEEK — a '
        'vizinhança não entra', () async {
      final expositores = await places.listExpositores();
      final encontrados = expositores
          .where((e) => matchesAnySearch([e.displayName, e.subtitle], 'zeek'))
          .toList();

      expect(encontrados, hasLength(1));
      expect(encontrados.single.displayName, 'ZEEK');
    });

    test('identidade do ponto é preservada: o Place de origem carrega o nó, '
        'e o nome exibido é o do expositor', () async {
      final id = await idDaZeek();
      final pontos = await places.approachPointsOfExpositor(id);
      final avenidaQ = pontos.firstWhere((p) => p.via == 'Avenida Q');

      final origem = avenidaQ.asOriginPlace('ZEEK');
      expect(origem.technicalId, 'P|PA0883');
      expect(origem.id, 'referencia:P|PA0883');
      expect(origem.type, PlaceType.referencePoint);
      expect(origem.displayName, 'ZEEK');
      expect(origem.subtitle, 'Avenida Q');
      // E o nó é real.
      expect(graph.nodeById('P|PA0883'), isNotNull);
    });

    test('dois pontos próprios na mesma via não são colapsados', () async {
      // Encontra um caso real pelas referências cruas, sem usar o método
      // em teste para descobri-lo.
      final referencias = await catalogo.allReferencias();
      final porExpositorEVia = <String, List<String>>{};
      for (final r in referencias) {
        final idExpositor = r.idExpositor;
        final via = r.via;
        if (idExpositor == null || via == null) continue;
        porExpositorEVia.putIfAbsent('$idExpositor@$via', () => []).add(r.idNo);
      }
      final ambiguo = porExpositorEVia.entries
          .where((e) => e.value.length > 1)
          .toList();
      expect(
        ambiguo,
        isNotEmpty,
        reason: 'a base atual tem 8 pares (expositor, via) com dois pontos',
      );

      final chave = ambiguo.first.key.split('@');
      final idExpositor = chave.first;
      final via = chave.last;
      final nosEsperados = ambiguo.first.value.toSet();

      final pontos = await places.approachPointsOfExpositor(idExpositor);
      final naVia = pontos.where((p) => p.via == via).toList();

      // Uma entrada por nó — nenhuma fusão por nome de via.
      expect(naVia.map((p) => p.nodeId).toSet(), nosEsperados);
      expect(naVia.length, nosEsperados.length);
      // E o rótulo passa a trazer contexto, senão as duas entradas ficariam
      // indistinguíveis na tela.
      for (final ponto in naVia) {
        expect(ponto.needsContext, isTrue);
        expect(ponto.label, ponto.fullLabel);
        expect(ponto.label, isNot(via));
      }
      expect(
        naVia.map((p) => p.label).toSet(),
        hasLength(naVia.length),
        reason: 'rótulos distintos, senão o desempate não desempata',
      );
    });

    test('expositor não resolve para nó de origem: quem escolhe o lado é o '
        'usuário', () async {
      final expositor = (await places.placeById('expositor:EXP371'))!;
      expect(await places.originNodeIdOf(expositor), isNull);
    });
  });

  group('Origem por rua/avenida — cruzamentos', () {
    test('Rua 11 + Avenida Q resolve para X|Rua 11|Avenida Q', () async {
      final crossing = await places.crossingOf(
        rua: 'Rua 11',
        avenida: 'Avenida Q',
      );

      expect(crossing, isNotNull);
      expect(crossing!.nodeId, 'X|Rua 11|Avenida Q');
      expect(crossing.displayName, 'Rua 11 × Avenida Q');
      expect(graph.nodeById(crossing.nodeId), isNotNull);
      expect(graph.nodeById(crossing.nodeId)!.type, GraphNodeType.crossing);

      final origem = crossing.asOriginPlace;
      expect(origem.type, PlaceType.crossing);
      expect(origem.technicalId, 'X|Rua 11|Avenida Q');
      expect(await places.originNodeIdOf(origem), 'X|Rua 11|Avenida Q');
    });

    test('combinação inexistente devolve null — nenhum nó é inventado',
        () async {
      // A Rua 11 cruza da Avenida G à R; a Avenida A não chega nela.
      expect(
        await places.crossingOf(rua: 'Rua 11', avenida: 'Avenida A'),
        isNull,
      );
      expect(
        await places.crossingOf(rua: 'Rua 99', avenida: 'Avenida Q'),
        isNull,
      );
    });

    test('a seleção só oferece avenidas que cruzam a rua escolhida', () async {
      final porRua = await places.crossingsByRua();

      final rua11 = porRua['Rua 11'];
      expect(rua11, isNotNull);
      final avenidas = rua11!.map((c) => c.avenida).toList();
      expect(avenidas, contains('Avenida Q'));
      expect(avenidas, isNot(contains('Avenida A')));
      // Todos os nós ofertados existem no grafo.
      for (final crossing in rua11) {
        expect(graph.nodeById(crossing.nodeId), isNotNull);
      }
    });

    test('todos os cruzamentos da base entram, agrupados e em ordem natural',
        () async {
      final porRua = await places.crossingsByRua();
      final total = porRua.values.fold<int>(
        0,
        (sum, list) => sum + list.length,
      );

      // Característica desta edição da base, não invariante permanente.
      // Entram os cruzamentos com rua E avenida. Desde a F5.1B.1 há dois nós
      // CRUZAMENTO só com a rua — a entrada (Rua 15) e a saída (Rua 14) da
      // passagem NIX/CLEAN, nós de circulação —, que o catálogo não oferece
      // (nada inventado); e o falso "Rua 15 × Avenida R" saiu da base. Desde
      // a F5.1C.1 o falso "Rua 16 × Avenida Q" (fora da parede) também saiu;
      // no lugar dele está o fim norte da Avenida Q, só com a avenida.
      final cruzamentosNoGrafo = graph.nodes
          .where((n) => n.type == GraphNodeType.crossing);
      final comAsDuasVias = cruzamentosNoGrafo
          .where((n) => n.rua != null && n.avenida != null)
          .length;
      expect(cruzamentosNoGrafo, hasLength(166));
      expect(total, comAsDuasVias);
      expect(total, 163);

      // Ordem natural: Rua 2 antes de Rua 10 (ordenação lexicográfica
      // colocaria "Rua 10" primeiro).
      final ruas = porRua.keys.toList();
      expect(ruas.indexOf('Rua 2'), lessThan(ruas.indexOf('Rua 10')));
      expect(ruas.first, 'Rua 1');
      expect(ruas.last, 'Rua 16');
    });
  });

  group('Origem por POI', () {
    test('POI roteável resolve para o nó navegável correto', () async {
      final poi = (await places.placeById('poi:POI003'))!;
      final nodeId = await places.originNodeIdOf(poi);

      expect(nodeId, isNotNull);
      expect(graph.nodeById(nodeId!), isNotNull);
      expect(nodeId, await places.routableNodeIdOfPoi('POI003'));
      // O nome exibido é o cadastral amigável, nunca "POI003".
      expect(poi.displayName, isNot(contains('POI003')));
    });

    test('POI catalog-only não resolve para nó nenhum', () async {
      // Verificação independente: nenhum nó do grafo corresponde a POI001,
      // nem pelo id direto nem pelo sufixo `|POI001`.
      final semNoNoGrafo = graph.nodes.every(
        (n) => n.id != 'POI001' && !n.id.endsWith('|POI001'),
      );
      expect(semNoNoGrafo, isTrue, reason: 'POI001 é cadastral, não navegável');

      final poi = (await places.placeById('poi:POI001'))!;
      expect(await places.originNodeIdOf(poi), isNull);
    });

    test('listRoutableOriginPois só oferece o que tem nó — e é um '
        'subconjunto estrito do catálogo', () async {
      final todos = await places.listPois();
      final roteaveis = await places.listRoutableOriginPois();

      expect(roteaveis.length, lessThan(todos.length));
      for (final poi in roteaveis) {
        expect(
          await places.originNodeIdOf(poi),
          isNotNull,
          reason: '${poi.id} foi oferecido como origem',
        );
      }

      final ids = roteaveis.map((p) => p.id).toSet();
      expect(ids, contains('poi:POI003'));
      expect(ids, isNot(contains('poi:POI001')));
    });

    test('busca por "água" encontra o POI cadastrado sem acento', () async {
      final roteaveis = await places.listRoutableOriginPois();
      final encontrados = roteaveis
          .where((p) => matchesAnySearch([p.displayName, p.subtitle], 'água'))
          .toList();

      // Um único "AGUA E CAFÉ" existe na base atual — nenhum POI novo foi
      // cadastrado nesta fase.
      expect(encontrados, hasLength(1));
      expect(encontrados.single.technicalId, 'POI003');
    });
  });

  group('Endereço legível e busca global (F5.2), sobre a base real', () {
    Future<List<Place>> todos() async => [
      ...await places.listExpositores(),
      for (final lista in (await places.crossingsByRua()).values)
        for (final c in lista) c.asOriginPlace,
      ...await places.listPois(),
    ];

    test('todo lugar da busca tem endereço, e só de campo cadastral', () async {
      final expositores = {
        for (final r in await places.listExpositorRows()) r.idExpositor: r,
      };
      final pois = {for (final r in await catalogo.allPois()) r.idPoi: r};
      final lista = await todos();
      expect(lista, hasLength(372 + 163 + 70));
      for (final p in lista) {
        expect(p.locationLabel?.trim(), isNotEmpty, reason: p.id);
        switch (p.type) {
          case PlaceType.expositor:
            expect(p.locationLabel,
                expositores[p.technicalId]!.referenciaProxima!.trim());
          case PlaceType.poi || PlaceType.wc:
            final r = pois[p.technicalId]!;
            expect(p.locationLabel,
                poiLocationLabel(rua: r.rua, avenida: r.avenida));
          case PlaceType.crossing:
            final n = graph.nodeById(p.technicalId)!;
            expect(p.locationLabel,
                'Cruzamento da ${n.rua} com a ${n.avenida}');
          case PlaceType.referencePoint:
            fail('ponto de partida não entra na busca: ${p.id}');
        }
      }
    });

    test('nome e endereço nunca trazem id técnico', () async {
      final idTecnico = RegExp(r'EXP\d{3}|POI\d{3}|WC\d{3}|PA\d{4}|[XP]\|');
      for (final p in await todos()) {
        expect(idTecnico.hasMatch(p.displayName), isFalse, reason: p.id);
        expect(idTecnico.hasMatch(p.locationLabel!), isFalse, reason: p.id);
      }
    });

    test('POI de várias vias: o endereço repete o cadastro, sem inferência',
        () async {
      final praca = (await places.listPois())
          .singleWhere((p) => p.technicalId == 'POI002');
      expect(praca.locationLabel, 'Rua 15, Rua 14 · Avenida H, Avenida I');
      expect(poiLocationLabel(rua: ' ', avenida: null), isNull);
      expect(poiLocationLabel(rua: 'Rua 11', avenida: 'Avenida K'),
          'Rua 11 · Avenida K');
    });

    test('busca real: "rua 9" começa pelos cruzamentos da Rua 9; "bonatto" '
        'acha o expositor; "banheiro" acha banheiros', () async {
      final lista = await todos();
      final rua9 = searchPlaces(lista, 'rua 9');
      expect(rua9, isNotEmpty);
      expect(rua9.first.type, PlaceType.crossing);
      expect(rua9.first.displayName, startsWith('Rua 9 ×'));
      expect(rua9.where((p) => p.displayName.startsWith('Rua 10')), isEmpty);
      expect(searchPlaces(lista, 'bonatto').first.displayName,
          'BONATTO PRESENTES');
      final banheiros = searchPlaces(lista, 'banheiro');
      expect(banheiros, isNotEmpty);
      expect(banheiros.every((p) => p.type == PlaceType.wc), isTrue);
    });
  });
}
