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

  test('A. asset real (gerado pelas campanhas M3.2.3B e F5.1A): 14 arestas, '
      '15 pontos', () async {
    // Até o M3.2.3A o asset era só o cabeçalho. Desde o M3.2.3B ele é
    // GERADO por tool/geometry_campaign a partir do manifesto do lote; o
    // F5.1A herda o traçado da M3.2.3B e acrescenta 6 arestas (degrau pela
    // Avenida F, x 800).
    final asset = read('arestas_geometria.csv');
    expect(asset.replaceAll('\r\n', '\n'), '$header'
        'E0156,1,1030,1869\n'
        'E0163,1,2135,1880\n'
        'E0163,2,2276,1880\n'
        'E0267,1,800,2230\n'
        'E0647,1,800,2230\n'
        'E0672,1,800,2230\n'
        'E0723,1,2135,1880\n'
        'E0724,1,2276,1880\n'
        'E0811,1,1030,1869\n'
        'E0921,1,800,2380\n'
        'E1226,1,800,2230\n'
        'E1281,1,1030,1869\n'
        'E1466,1,800,2230\n'
        'E1857,1,2135,1880\n'
        'E1858,1,2276,1880\n');

    final l = load(asset);
    expect(l.isValid, isTrue, reason: l.report.format());
    expect(l.edgeGeometry.keys, [
      'E0156', 'E0163', 'E0267', 'E0647', 'E0672', 'E0723', 'E0724', 'E0811',
      'E0921', 'E1226', 'E1281', 'E1466', 'E1857', 'E1858',
    ]);

    final (db, g) = await importar(asset);
    expect(Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM edge_geometry')), 15);
    expect(g.edges.where((e) => e.geometry.isNotEmpty), hasLength(14));
    // Ordem canônica origem → destino: E0163 vai de N para O.
    expect(aresta(g, 'E0163').nodeAId, 'X|Rua 7|Avenida N');
    expect(aresta(g, 'E0163').geometry.map((p) => p.x), [2135, 2276]);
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
    expect(ids.toSet(), hasLength(2127), reason: 'ids únicos');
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
    expect(row['y'], 2820 - 1869, reason: 'banco guarda domínio');

    final pt = aresta(g, 'E0160').geometry.single;
    expect(pt, const EdgeGeometryPoint(1700, 2820 - 1869));
    final frame = MapFrame.abcasa(SpatialCoordinateTransform(
      maxImageY: (await GraphRepository(db).readMaxImageY())!,
    ));
    expect(frame.projectDomain(pt.x, pt.y), const MapPoint(1700, 1869));
  });

  test('I. maxImageY continua vindo só dos nós', () {
    // Um ponto de traçado muito abaixo de todos os nós (y imagem 5000).
    final l = load('${header}E0160,1,1700,5000\n');
    expect(l.isValid, isTrue);
    expect(l.transform.maxImageY, 2820);
    expect(load(header).transform.maxImageY, 2820);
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
      expect(g.nodes, hasLength(1099));
      expect(g.edges, hasLength(2127));
      expect(g.edges.every((e) => e.id != null), isTrue);
    });
  });
}
