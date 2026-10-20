import 'dart:io';

import 'package:csv/csv.dart';
import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/map/map_diagnostics.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Referencial do mapa (M3.1): a base, depois de importada (y invertido
/// para o domínio), precisa voltar exatamente à coordenada do CSV — que é
/// o pixel da planta.
///
/// O oráculo é o próprio `nos.csv`, lido aqui de forma independente do
/// pipeline de importação.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  late SpatialCoordinateTransform transform;
  late MapFrame frame;

  /// `id` → (tipo, x, y) como estão escritos no CSV.
  late Map<String, (String, double, double)> csvNodes;

  setUpAll(() async {
    final nodesCsv = File('assets/base_espacial/nos.csv').readAsStringSync();
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: nodesCsv,
      edgesCsv: File('assets/base_espacial/arestas.csv').readAsStringSync(),
    );
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    final repository = GraphRepository(db);
    graph = await repository.loadGraph();
    transform = SpatialCoordinateTransform(
      maxImageY: (await repository.readMaxImageY())!,
    );
    frame = MapFrame.abcasa(transform);

    final rows = const CsvToListConverter(eol: '\n', shouldParseNumbers: false)
        .convert(nodesCsv.replaceAll('\r\n', '\n').trim());
    final header = rows.first.cast<String>();
    final id = header.indexOf('id');
    final tipo = header.indexOf('tipo');
    final x = header.indexOf('x');
    final y = header.indexOf('y');
    csvNodes = {
      for (final row in rows.skip(1))
        row[id] as String: (
          row[tipo] as String,
          double.parse(row[x] as String),
          double.parse(row[y] as String),
        ),
    };
  });

  tearDownAll(() async => db.close());

  group('MapFrame', () {
    test('referencial da planta ABCasa: 2918 × 3040, distinto de maxImageY',
        () {
      expect(frame.width, 2918);
      expect(frame.height, 3040);
      // maxImageY é o eixo de reflexão (maior y da base), não a altura:
      // 2795 desde a F5.1C.2 (Rua 1 corrigida; era 2820).
      expect(transform.maxImageY, 2795);
      expect(transform.maxImageY, isNot(frame.height));
    });

    test('amostras reais: x preservado e y do CSV recuperado', () {
      final cruzamento = graph.nodeById('X|Rua 10|Avenida G')!;
      expect(frame.project(cruzamento), const MapPoint(1030, 1197));
      // No domínio o y está refletido — é a projeção que o desfaz.
      expect(cruzamento.y, 2795 - 1197);

      expect(
        frame.project(graph.nodeById('X|Rua 4|Avenida R')!),
        const MapPoint(2728, 2321), // Rua 4 leste desde a F5.1B
      );
      expect(
        frame.project(graph.nodeById('C|CTR001')!),
        const MapPoint(1514, 291),
      );
    });

    test('todos os 1.100 nós voltam exatamente ao x/y do CSV', () {
      expect(graph.nodes, hasLength(1100));
      expect(csvNodes, hasLength(1100));
      for (final node in graph.nodes) {
        final (_, x, y) = csvNodes[node.id]!;
        expect(frame.project(node), MapPoint(x, y), reason: node.id);
      }
    });

    test('toda a base cabe dentro da planta', () {
      for (final node in graph.nodes) {
        expect(frame.contains(frame.project(node)), isTrue, reason: node.id);
      }
    });

    test('contains inclui as bordas e rejeita o que está fora', () {
      expect(frame.contains(const MapPoint(0, 0)), isTrue);
      expect(frame.contains(const MapPoint(2918, 3040)), isTrue);
      expect(frame.contains(const MapPoint(-0.5, 10)), isFalse);
      expect(frame.contains(const MapPoint(10, 3040.5)), isFalse);
    });

    test('referencial sem área é recusado', () {
      expect(
        () => MapFrame(width: 0, height: 10, transform: transform),
        throwsArgumentError,
      );
      expect(
        () => MapFrame(width: 10, height: -1, transform: transform),
        throwsArgumentError,
      );
    });
  });

  group('MapDiagnostics', () {
    test('cruzamentos: exatamente os 166 estruturais da base, no x/y do CSV',
        () {
      final pontos = MapDiagnostics.crossings(graph, frame);
      final esperados = csvNodes.entries
          .where((e) => e.value.$1 == 'CRUZAMENTO')
          .map((e) => MapPoint(e.value.$2, e.value.$3))
          .toSet();

      expect(pontos, hasLength(166));
      expect(esperados, hasLength(166));
      expect(pontos.toSet(), esperados);
      expect(pontos.every(frame.contains), isTrue);
    });

    test('cruzamentos em ordem estável de id', () {
      final ids = graph.nodes
          .where((n) => n.type == GraphNodeType.crossing)
          .map((n) => n.id)
          .toList()
        ..sort();
      expect(
        MapDiagnostics.crossings(graph, frame),
        [for (final id in ids) frame.project(graph.nodeById(id)!)],
      );
    });

    test('corredores: as 292 arestas CORREDOR, entre cruzamentos da base', () {
      final segmentos = MapDiagnostics.corridors(graph, frame);
      final cruzamentos = MapDiagnostics.crossings(graph, frame).toSet();

      expect(segmentos, hasLength(292));
      for (final s in segmentos) {
        expect(cruzamentos, contains(s.a));
        expect(cruzamentos, contains(s.b));
      }
    });
  });
}
