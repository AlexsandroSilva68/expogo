import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';
import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Varredura oficial de rotas sobre a base OPERACIONAL (pós-M2 + M3.2.3B +
/// F5.1A + F5.1B + F5.1B.1 + F5.1C.1 + F5.1C.2).
///
/// A varredura é a da auditoria M3.2.2/M3.2.3: 12 origens (um ponto de
/// aproximação a cada 74, em ordem de id) × os 372 expositores, todos os
/// pontos de cada expositor como destinos candidatos — 4.452 rotas. Cada
/// rota é serializada com origem, expositor, caminho, arestas (pontas,
/// peso, tipo, via), custo, mudanças de via e destino escolhido.
///
/// Histórico (era `edge_geometry_neutrality_test.dart`):
/// - M3.2.3A (traçado vazio): digest
///   `2a29f6e4b083f47f18003f16c1b94ab402d4145d9440443ac6d8b2a36625664f`,
///   idêntico ao do M3.2 — a infraestrutura de traçado foi neutra.
/// - M3.2.3B (lote central da Rua 7): [digestOperacional]. Comparado rota a
///   rota com o M3.2.3A antes da aplicação: 653 rotas com outra sequência de
///   arestas, 95 com outro ponto de destino, 553 com outro custo, todas
///   explicadas pelo critério do roteador com os novos pesos (registro em
///   `docs/log_desenvolvimento.md`). A baseline M3.2.3A continua
///   reconstruível: `tool/geometry_campaign` (revert = pós-M2 + traçado
///   vazio, byte a byte).
/// - F5.1A (Anexo Oeste: Rua 4 e Rua 5 entre as Avenidas C e F): digest
///   M3.2.3B `c69960a05f70bdc836817c410d9eebf0bb45250ada3f012424a2ea4672c5128c`
///   -> [digestOperacional]. Rota a rota: 1.121 das 4.452 linhas mudam; 985
///   com o mesmo caminho, custo e destino (só os pesos individuais das
///   arestas re-pesadas — o percurso vertical entre níveis não movidos não
///   muda de comprimento); 49 com outra sequência de arestas (38: o caminho
///   antigo ficou mais caro; 2: empate; 9: dentro de 1,02 × Dmin com menos
///   mudanças de via, o critério do roteador), 127 com outro custo, 41 com
///   outro ponto de destino. Todas usam, na rota antiga ou na nova, uma aresta
///   cujo peso a campanha alterou; nenhuma diferença sem explicação.
/// - F5.1B (Ala Leste: Ruas 8, 7 e 4 entre O e R; Rua 15 Q–R pelo vão
///   NIX/CLEAN): digest F5.1A `19a4577db42bc79aaff995ac92ab9dee1286e6fcc8fc6fa8f2b2b322b1f372a5`
///   -> [digestOperacional]. Rota a rota: 883 das 4.452 linhas mudam; 414 só
///   nos pesos individuais; 220 com outra sequência de arestas (152: o
///   caminho antigo ficou mais caro; 14: mesmo custo e menos mudanças de via;
///   36: empate exato de custo e vias, desempatado pela ordem de exploração;
///   18: dentro de 1,02 × Dmin com menos mudanças de via), 319 com outro
///   custo, 50 com outro ponto de destino (27 mais baratos, 18 com menos
///   mudanças de via, 5 empates com acesso coincidente). 876 usam aresta
///   re-pesada pela campanha; as outras 7 são empates exatos (mesmo custo e
///   mesmas vias), como os dois acessos empilhados da NATALUZ. Nenhuma rota
///   com mais mudanças de via a custo igual; nenhuma diferença sem explicação.
/// - F5.1B.1 (validação física da Ala Leste, versão final): sai o falso
///   cruzamento Rua 15 × R; a passagem NIX/CLEAN ganha identidade própria
///   (via "Passagem entre NIX HOUSE e CLEAN TECH", entre dois nós de
///   circulação: entrada no fim da Rua 15 e saída na Rua 14); o PA0255 vira
///   ponto sem saída na entrada; pontos de rua da coluna a leste da Avenida R
///   do lado certo; pontos de avenida TOP ÚTIL, ALLMIX, LP HOUSE, MAXEB e L&T
///   nas próprias fachadas, TOP ÚTIL, ALLMIX e TT BRASIL a 7 px delas. Digest
///   F5.1B `b7159bfbc3ee4938fec1c535550e6859d5a7cb24efc154c72ea02bc8d0eb05f0`
///   -> [digestOperacional]. Rota a rota: 112 das 4.452 linhas mudam; 76
///   tinham o caminho antigo por uma aresta removida; 25 com a mesma sequência
///   e só aresta re-pesada; 3 com o caminho antigo mais caro (fora de 1,02 ×
///   Dmin); 2 dentro de 1,02 × Dmin com menos mudanças de via; 6 empates
///   exatos (mesmo custo e mesmas vias, sem aresta alterada) desempatados pela
///   ordem de exploração, que muda com o conjunto de arestas. 27 com outro
///   ponto de destino: 22 porque a campanha moveu ou religou um dos pontos do
///   expositor (outro custo) e 5 são empates exatos — NATALUZ
///   e BTC DECOR, pontos na mesma coordenada, e HOME QUADROS. Nenhuma rota sem
///   caminho; nenhuma com mais mudanças de via a custo igual. Contra a versão
///   anterior da F5.1B.1 (digest `0a9d5506…`): 17 linhas — 7 só re-pesadas
///   (ganchos de fachada), 2 que usavam a E0801 removida, 8 empates exatos.
///   (A versão reprovada, digest `b33fea52…`, foi substituída pela anterior.)
/// - F5.1C.1 (topologia crítica: sai a Rua 12 J–K, que atravessava o WC; a
///   Rua 16 termina no JMD e o falso cruzamento Rua 16 × Avenida Q, fora da
///   parede, dá lugar ao fim norte da Avenida Q; JMD pela Avenida Q chega à
///   face leste do próprio JMD; o acesso da CLINK respeita a Rua 13 × R).
///   Digest F5.1B.1 `637ffcdd…` -> [digestOperacional]. Rota a rota: 93 das
///   4.452 linhas mudam; 69 usavam a E0068 (Rua 12 J–K), 12 a E1270 (CLINK),
///   4 arestas da região JMD/Avenida Q; 8 são empates exatos (mesmo custo e
///   mesmas mudanças de via) desempatados pela ordem de exploração. 27 com
///   outro ponto de destino. Nenhuma rota sem caminho.
/// - F5.1C.2 (eixos do Anexo Oeste: Rua 1 D–F em y 2795, fora da Sala VIP;
///   Rua 7 A–F em y 1808, no meio do corredor, com degrau pela Avenida F;
///   Rua 9 do anexo em y 1380, pela abertura da parede do pavilhão, com
///   degrau pela Avenida G; a passagem do Food Truck Park, E0186, fica, com
///   peso 428; CORREIOS: E2122 → E2142). Digest F5.1C.1
///   `23d37f25b3a2747571ea00d03ccb93be3fbb19f06eb884e3d613234e49de2b99`
///   -> [digestOperacional]. Rota a rota: 752 das 4.452 linhas mudam; 419 só
///   nos pesos individuais (mesma sequência); 333 com outra sequência de
///   arestas, das quais 330 usam, na rota antiga ou na nova, aresta que a
///   campanha re-pesou, trocou ou traçou, e 3 são empates exatos (mesmo custo
///   e mesmas vias) desempatados pela ordem de exploração; 535 com outro
///   custo; 43 com outro ponto de destino; 47 com mais mudanças de via (a
///   rota antiga ficou mais cara ou saiu de 1,02 × Dmin). Nenhuma rota sem
///   caminho. Na varredura de todos os cruzamentos selecionáveis (60.636
///   rotas, roteador de produção) mudam 10.001, com 446 outros pontos de
///   chegada; entre eles, a BONATTO passa ao PA0704, ponto em trecho errado já
///   existente (F5.1C.3) — a chegada NÃO está validada visualmente.
void main() {
  const totalRotas = 4452;
  const digestOperacional =
      'e2552012cd336fad052575471a3a4ddc962c1cc0061a4acebfddb9b4dd7c0bfd';
  const comTracado = {
    // M3.2.3B (Rua 7 central). E0163 redefinida e E0724/E1858 sem traçado
    // desde a F5.1B (o cruzamento Rua 7 × O passou a y 1880).
    'E0156', 'E0163', 'E0723', 'E0811', 'E1281', 'E1857',
    // F5.1A (Anexo Oeste: degrau pela Avenida F)
    'E0267', 'E0647', 'E0672', 'E0921', 'E1226', 'E1466',
    // F5.1B (degrau da Rua 8 pela Avenida N)
    'E0091', 'E0697', 'E0721',
    // F5.1B.1 (acesso do RIO DE OURO pela Rua 6 a leste de R; ganchos da
    // TOP ÚTIL e da ALLMIX do eixo da Avenida R à própria fachada; da TT
    // BRASIL do eixo da Rua 9 à fachada norte). A passagem NIX/CLEAN é reta.
    'E1049', 'E1102', 'E1103', 'E1652', 'E1653', 'E2010',
    // F5.1C.1 (acesso da JMD pela Avenida Q: gancho pelo triângulo de piso
    // sob a parede diagonal até a face leste do JMD)
    'E2139',
    // F5.1C.2 (eixos do Anexo Oeste): degraus da Rua 7 pela Avenida F e da
    // Rua 9 pela Avenida G; acesso dos CORREIOS pela Avenida C (E2142).
    'E0024', 'E0155', 'E0656', 'E0893', 'E1874', 'E1983', 'E2142',
  };

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late BaseEspacialLoadResult load;

  setUpAll(() async {
    String read(String n) => File('assets/base_espacial/$n').readAsStringSync();
    load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      edgeGeometryCsv: read('arestas_geometria.csv'),
    );
    expect(load.isValid, isTrue, reason: load.report.format());
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    graph = await GraphRepository(db).loadGraph();
  });

  tearDownAll(() async => db.close());

  test('as 4.452 rotas da varredura oficial são as da base operacional', () {
    final pas = graph.nodes
        .where((n) => n.type == GraphNodeType.exhibitorAccess)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final expositorDe = {
      for (final r in load.nodes)
        if (r.idExpositor != null) r.id: r.idExpositor!,
    };
    final porExpositor = <String, Set<String>>{};
    for (final pa in pas) {
      porExpositor.putIfAbsent(expositorDe[pa.id]!, () => {}).add(pa.id);
    }
    final expositores = porExpositor.keys.toList()..sort();
    final origens = [for (var i = 0; i < pas.length; i += 74) pas[i].id];

    final linhas = <String>[];
    for (final o in origens) {
      for (final k in expositores) {
        if (porExpositor[k]!.contains(o)) continue;
        final r = const MulticriteriaRouter()
            .findRoute(graph, originId: o, destinationIds: porExpositor[k]!);
        if (r is! RoutePlanFound) {
          linhas.add('$o>$k:NONE');
          continue;
        }
        // Toda aresta usada vem da base com id; só as das campanhas têm
        // traçado.
        for (final e in r.edges) {
          expect(e.id, isNotNull);
          expect(e.geometry.isNotEmpty, comTracado.contains(e.id), reason: e.id);
        }
        final arestas = r.edges
            .map((e) =>
                '${e.nodeAId}~${e.nodeBId}~${e.weight}~${e.type.name}~${e.via}')
            .join(',');
        linhas.add('$o>$k|${r.path.map((n) => n.id).join(',')}|$arestas|'
            '${r.totalWeight}|${r.viaChanges}|${r.destinationNodeId}');
      }
    }

    expect(linhas, hasLength(totalRotas));
    expect(linhas.where((l) => l.endsWith(':NONE')), isEmpty);
    expect(sha256.convert(utf8.encode(linhas.join('\n'))).toString(),
        digestOperacional);
  });

  test('pesos idênticos ao CSV e id de aresta igual ao do CSV', () {
    final rows = const CsvToListConverter(eol: '\n', shouldParseNumbers: false)
        .convert(File('assets/base_espacial/arestas.csv')
            .readAsStringSync()
            .replaceAll('\r\n', '\n')
            .trim());
    final porId = {for (final r in rows.skip(1)) r[0] as String: r};
    expect(graph.edges, hasLength(porId.length));
    for (final e in graph.edges) {
      final r = porId[e.id]!;
      expect(e.nodeAId, r[1], reason: e.id);
      expect(e.nodeBId, r[2], reason: e.id);
      expect(e.weight, double.parse(r[3] as String), reason: e.id);
    }
    expect(graph.edges.where((e) => e.geometry.isNotEmpty).map((e) => e.id).toSet(),
        comTracado);
  });

  test('as quatro rotas reais: destino e custo na base operacional', () {
    // (origem, destinos, destino, custo na base operacional, custo M3.2.3A)
    for (final (origem, destinos, destino, custo, _) in [
      // 3UD (Rua 11) → 5L: +43 (Avenida L Rua 8→Rua 7: 161 → 204).
      ('P|PA0001', {'P|PA0207', 'P|PA0208'}, 'P|PA0207', 1600.7, 1557.7),
      // 3UD (Avenida P) → 5L: +65 (Rua 7 N→O: 141 → 206).
      ('P|PA0002', {'P|PA0207', 'P|PA0208'}, 'P|PA0207', 1636.0, 1571.0),
      // SHOW HOUSE (Rua 10) → SMO: até a F5.1C.1, 2986.8; F5.1C.2: +18 (o
      // degrau da Rua 7 do anexo na Avenida F, E0155 230 → 248).
      ('P|PA0393', {'P|PA0395', 'P|PA0396'}, 'P|PA0395', 3004.8, 2986.8),
      // SHOW HOUSE (Avenida Q) → SMO: no M3.2.3B o caminho pela Rua 7 passou
      // a 3041 (fora de 1,02 × 2933) e ficou o empatado pela Rua 9 / Avenida
      // D (2933). F5.1C.2: esse passou a 2977 (+31 na Rua 9 E→G, +13 na
      // Avenida D) e o pela Avenida G / Rua 7 a 2951 (+18): mesmas mudanças
      // de via, vence o mais barato.
      ('P|PA0394', {'P|PA0395', 'P|PA0396'}, 'P|PA0395', 2951.0, 2933.0),
    ]) {
      final r = const MulticriteriaRouter().findRoute(graph,
          originId: origem, destinationIds: destinos) as RoutePlanFound;
      expect(r.destinationNodeId, destino, reason: origem);
      expect(r.totalWeight, closeTo(custo, 1e-9), reason: origem);
    }
  });
}
