import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';

/// Traçado físico das arestas na importação (M3.2.3A).
///
/// Usa os nós e arestas **reais** (a validação estrutural exige as
/// contagens da ABCasa) com traçados **sintéticos** que só existem neste
/// teste — o asset `arestas_geometria.csv` continua só com o cabeçalho.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  String read(String name) =>
      File('assets/base_espacial/$name').readAsStringSync();
  final nodesCsv = read('nos.csv');
  final edgesCsv = read('arestas.csv');
  const header = 'id_aresta,ordem,x,y\n';

  BaseEspacialLoadResult load(String geometryCsv) =>
      const BaseEspacialLoader().loadFromContents(
        nodesCsv: nodesCsv,
        edgesCsv: edgesCsv,
        edgeGeometryCsv: geometryCsv,
      );

  Future<(Database, NavigableGraph)> importar(String geometryCsv) async {
    final db = await AppDatabase.open(inMemoryDatabasePath);
    addTearDown(db.close);
    await BaseEspacialImporter(db).import(load(geometryCsv));
    return (db, await GraphRepository(db).loadGraph());
  }

  GraphEdge aresta(NavigableGraph g, String id) =>
      g.edges.singleWhere((e) => e.id == id);

  test('A. asset real (gerado pelas campanhas M3.2.3B, F5.1A, F5.1B, '
      'F5.1B.1, F5.1C.1 e F5.1C.2): 29 arestas, 30 pontos', () async {
    // Até o M3.2.3A o asset era só o cabeçalho. Desde o M3.2.3B ele é
    // GERADO por tool/geometry_campaign a partir do manifesto do lote; o
    // F5.1A herda o traçado da M3.2.3B e acrescenta 6 arestas (degrau pela
    // Avenida F, x 800). O F5.1B acrescenta 5 (degrau da Rua 8 pela Avenida
    // N; Rua 15 pelo vão NIX/CLEAN), redefine E0163 e remove E0724/E1858. O
    // F5.1B.1 remove E0054/E0802 (terminavam no falso cruzamento Rua 15 × R)
    // e acrescenta os acessos E1049 (Rua 6 a leste de R, pela Avenida R),
    // E1102/E1103 (TOP ÚTIL) e E1652/E1653 (ALLMIX), do eixo da Avenida R à
    // própria fachada, e E2010 (TT BRASIL), do eixo da Rua 9 à fachada norte.
    // A passagem NIX/CLEAN é reta entre dois nós próprios: sem traçado. A
    // F5.1C.1 acrescenta o acesso E2139 da JMD pela Avenida Q: do fim norte
    // da avenida, pelo triângulo de piso sob a parede, até a face leste do
    // JMD (dois cantos). A F5.1C.2 (eixos do Anexo Oeste) acrescenta os
    // degraus da Rua 7 do anexo (y 1808) ao nível F–G (y 1826) pela Avenida F
    // — E0155, E0656, E0893, E1983 —, os da Rua 9 do anexo (y 1380) ao nível
    // do pavilhão (y 1411) pela Avenida G — E0024, E1874 — e a E2142
    // (CORREIOS pela Avenida C até a Rua 1 corrigida, y 2795).
    final asset = read('arestas_geometria.csv');
    expect(asset.replaceAll('\r\n', '\n'), '$header'
        'E0024,1,1030,1380\n'
        'E0091,1,2135,1727\n'
        'E0155,1,800,1826\n'
        'E0156,1,1030,1869\n'
        'E0163,1,2135,1880\n'
        'E0267,1,800,2230\n'
        'E0647,1,800,2230\n'
        'E0656,1,800,1826\n'
        'E0672,1,800,2230\n'
        'E0697,1,2135,1727\n'
        'E0721,1,2135,1727\n'
        'E0723,1,2135,1880\n'
        'E0811,1,1030,1869\n'
        'E0893,1,800,1826\n'
        'E0921,1,800,2380\n'
        'E1049,1,2728,2062\n'
        'E1102,1,2728,1251\n'
        'E1103,1,2728,1251\n'
        'E1226,1,800,2230\n'
        'E1281,1,1030,1869\n'
        'E1466,1,800,2230\n'
        'E1652,1,2728,1343\n'
        'E1653,1,2728,1343\n'
        'E1857,1,2135,1880\n'
        'E1874,1,1030,1380\n'
        'E1983,1,800,1826\n'
        'E2010,1,2772,1411\n'
        'E2139,1,2560,285\n'
        'E2139,2,2560,320\n'
        'E2142,1,387,2795\n');

    final l = load(asset);
    expect(l.isValid, isTrue, reason: l.report.format());
    expect(l.edgeGeometry.keys, [
      'E0024', 'E0091', 'E0155', 'E0156', 'E0163', 'E0267', 'E0647', 'E0656',
      'E0672', 'E0697', 'E0721', 'E0723', 'E0811', 'E0893', 'E0921', 'E1049',
      'E1102', 'E1103', 'E1226', 'E1281', 'E1466', 'E1652', 'E1653', 'E1857',
      'E1874', 'E1983', 'E2010', 'E2139', 'E2142',
    ]);

    final (db, g) = await importar(asset);
    expect(Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM edge_geometry')), 30);
    expect(g.edges.where((e) => e.geometry.isNotEmpty), hasLength(29));
    // Ordem canônica origem → destino: E2010 vai da TT BRASIL ao cruzamento
    // Rua 9 × R (a ordem de vários pontos é coberta pelo teste C/D).
    expect(aresta(g, 'E2010').nodeAId, 'P|PA0862');
    expect(aresta(g, 'E2010').nodeBId, 'X|Rua 9|Avenida R');
    // A passagem não tem traçado: reta entre a entrada e a saída.
    expect(aresta(g, 'E2129').geometry, isEmpty);
    // Sequência completa (perder ou ganhar ponto, ou mudar x/y falha): no
    // domínio e, de volta, na planta.
    final maxY = (await GraphRepository(db).readMaxImageY())!;
    expect(aresta(g, 'E2010').geometry, [EdgeGeometryPoint(2772, maxY - 1411)]);
    final frame = MapFrame.abcasa(SpatialCoordinateTransform(maxImageY: maxY));
    expect(aresta(g, 'E2010').geometry.map((p) => frame.projectDomain(p.x, p.y)),
        const [MapPoint(2772, 1411)]);
  });

  test('A2. só cabeçalho continua aceito (traçado vazio = linha reta)',
      () async {
    final l = load(header);
    expect(l.isValid, isTrue, reason: l.report.format());
    expect(l.edgeGeometry, isEmpty);
    final (_, g) = await importar(header);
    expect(g.edges.every((e) => e.geometry.isEmpty), isTrue);
  });

  test('ids oficiais: toda aresta da base chega ao domínio com o id do CSV',
      () async {
    final (_, g) = await importar(header);
    final ids = g.edges.map((e) => e.id).toList();
    expect(ids, everyElement(isNotNull));
    expect(ids.toSet(), hasLength(2112), reason: 'ids únicos');
    expect(aresta(g, 'E0160').nodeAId, 'X|Rua 7|Avenida K');
    expect(aresta(g, 'E0160').nodeBId, 'X|Rua 7|Avenida L');
  });

  test('B. aresta válida com um ponto', () async {
    final (_, g) = await importar('${header}E0160,1,1700,1869\n');
    expect(aresta(g, 'E0160').geometry, hasLength(1));
    // As outras continuam sem traçado.
    expect(g.edges.where((e) => e.geometry.isNotEmpty), hasLength(1));
  });

  test('C/D. vários pontos, fora de ordem no arquivo, saem ordenados', () async {
    final l = load('${header}E0160,3,1800,1869\nE0160,1,1636,1869\n'
        'E0160,2,1700,1869\n');
    expect(l.isValid, isTrue);
    expect(l.edgeGeometry['E0160']!.map((r) => r.ordem), [1, 2, 3]);

    final (_, g) = await importar('${header}E0160,3,1800,1869\n'
        'E0160,1,1636,1869\nE0160,2,1700,1869\n');
    expect(aresta(g, 'E0160').geometry.map((pt) => pt.x), [1636, 1700, 1800]);
  });

  test('E. ordem repetida na mesma aresta reprova (sem gravar)', () async {
    final l = load('${header}E0160,1,1700,1869\nE0160,1,1750,1869\n');
    expect(l.isValid, isFalse);
    expect(l.report.format(), contains('ordem 1 repetida'));

    final db = await AppDatabase.open(inMemoryDatabasePath);
    addTearDown(db.close);
    await expectLater(BaseEspacialImporter(db).import(l),
        throwsA(isA<BaseEspacialImportException>()));
    expect(Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM edges')),
        0);
  });

  test('F. aresta inexistente reprova e é listada, nunca descartada', () async {
    final l = load('${header}E9999,1,10,10\n');
    expect(l.isValid, isFalse);
    expect(l.edgeGeometryComArestaInexistente, ['E9999']);

    final db = await AppDatabase.open(inMemoryDatabasePath);
    addTearDown(db.close);
    await expectLater(
      BaseEspacialImporter(db).import(l),
      throwsA(isA<BaseEspacialImportException>()
          .having((e) => e.message, 'mensagem', contains('E9999'))),
    );
  });

  test('G. coordenada ou ordem inválida reprova', () {
    for (final linha in [
      'E0160,1,abc,1869',
      'E0160,1,1700,',
      'E0160,1,NaN,1869',
      'E0160,1,1700,Infinity',
      'E0160,0,1700,1869',
      'E0160,1.5,1700,1869',
      ',1,1700,1869',
      'E0160,1,1700',
    ]) {
      expect(load('$header$linha\n').isValid, isFalse, reason: linha);
    }
    expect(load('id,ordem,x,y\n').isValid, isFalse, reason: 'cabeçalho');
  });

  test('H. imagem → domínio uma vez, e a planta volta ao valor do CSV',
      () async {
    final (db, g) = await importar('${header}E0160,1,1700,1869\n');
    final row = (await db.query('edge_geometry')).single;
    expect(row['x'], 1700);
    // maxImageY = maior y dos nós da base: 2795 desde a F5.1C.2 (era 2820).
    expect(row['y'], 2795 - 1869, reason: 'banco guarda domínio');

    final pt = aresta(g, 'E0160').geometry.single;
    expect(pt, const EdgeGeometryPoint(1700, 2795 - 1869));
    final frame = MapFrame.abcasa(SpatialCoordinateTransform(
      maxImageY: (await GraphRepository(db).readMaxImageY())!,
    ));
    expect(frame.projectDomain(pt.x, pt.y), const MapPoint(1700, 1869));
  });

  test('I. maxImageY continua vindo só dos nós', () {
    // Um ponto de traçado muito abaixo de todos os nós (y imagem 5000).
    final l = load('${header}E0160,1,1700,5000\n');
    expect(l.isValid, isTrue);
    expect(l.transform.maxImageY, 2795);
    expect(load(header).transform.maxImageY, 2795);
  });

  group('migração do schema v3 → v4', () {
    test('banco v3 é recriado com id_aresta e edge_geometry, e reimporta',
        () async {
      final dir = await Directory.systemTemp.createTemp('expogo_v4_');
      addTearDown(() => dir.delete(recursive: true));
      final path = p.join(dir.path, 'expogo.db');

      // Banco "antigo": schema v3 mínimo, com dados derivados.
      final antigo = await databaseFactory.openDatabase(path,
          options: OpenDatabaseOptions(
            version: 3,
            onCreate: (db, _) async {
              await db.execute('CREATE TABLE base_metadata '
                  '(chave TEXT PRIMARY KEY, valor TEXT NOT NULL)');
              await db.execute('CREATE TABLE nodes (id TEXT PRIMARY KEY, '
                  'nome TEXT NOT NULL, tipo TEXT NOT NULL, x REAL NOT NULL, '
                  'y REAL NOT NULL)');
              await db.execute('CREATE TABLE edges (id INTEGER PRIMARY KEY '
                  'AUTOINCREMENT, node_a_id TEXT NOT NULL, node_b_id TEXT '
                  'NOT NULL, peso REAL NOT NULL, tipo TEXT NOT NULL, via TEXT, '
                  'sentido TEXT NOT NULL, ativo INTEGER NOT NULL DEFAULT 1)');
              await db.insert('base_metadata',
                  {'chave': 'dataset_fingerprint', 'valor': 'antigo'});
            },
          ));
      await antigo.close();

      final db = await AppDatabase.open(path);
      addTearDown(db.close);
      expect(await db.getVersion(), AppDatabase.schemaVersion);
      final colunas = (await db.rawQuery('PRAGMA table_info(edges)'))
          .map((r) => r['name'])
          .toList();
      expect(colunas, contains('id_aresta'));
      expect(
        Sqflite.firstIntValue(await db.rawQuery(
            "SELECT COUNT(*) FROM sqlite_master WHERE name = 'edge_geometry'")),
        1,
      );
      // Decisão D4: dados derivados são descartados e a fonte reimportada —
      // nada de usuário vive aqui. O fingerprint antigo some, então o boot
      // reimporta.
      expect(await GraphRepository(db).readDatasetFingerprint(), isNull);

      await BaseEspacialImporter(db).import(load(header));
      final g = await GraphRepository(db).loadGraph();
      expect(g.nodes, hasLength(1100));
      expect(g.edges, hasLength(2112));
      expect(g.edges.every((e) => e.id != null), isTrue);
    });
  });
}
