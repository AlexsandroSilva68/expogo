/// Confere, com o serviço de rota real e a base real da ABCasa, cada cenário
/// de `docs/avaliacao_tcc/usabilidade/CARTOES_CENARIO.md`: a rota existe, e a
/// rota refeita a partir da posição do desvio (T4) também. Escreve o gabarito
/// (instruções e checkpoints) em `docs/avaliacao_tcc/usabilidade/GABARITO_AVALIADOR.md`.
///
/// Não altera nenhum comportamento do app: só lê e imprime.
/// Uso: `flutter test --no-pub tool/teste_usabilidade/conferir_cenarios_test.dart`
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/recommended_route_service.dart';
import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/catalogo_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/data/repositories/place_catalog.dart';
import 'package:expogo/domain/catalog/place.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('cenários do teste de usabilidade têm rota e rota refeita', () async {
    String read(String n) => File('assets/base_espacial/$n').readAsStringSync();
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      edgeGeometryCsv: read('arestas_geometria.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
    );
    expect(load.isValid, isTrue);
    final db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    final catalog = PlaceCatalog(CatalogoRepository(db));
    final graph = await GraphRepository(db).loadGraph();
    const service = RecommendedRouteService();

    final cartoes =
        File('docs/avaliacao_tcc/usabilidade/CARTOES_CENARIO.md').readAsStringSync();
    final re = RegExp(
      r'## Cenário (C\d+).*?Origem \(id\): `([^`]+)`; destino: (.*?) \(`([^`]+)`\); desvio \(id\): `([^`]+)`',
      dotAll: true,
    );
    final saida = StringBuffer()
      ..writeln('# Gabarito do avaliador (gerado do app real)')
      ..writeln()
      ..writeln('Instruções e checkpoints exatamente como o aplicativo os produz. '
          'Use para conferir o que o participante indica na planta.')
      ..writeln();

    Place cruzamento(String id) {
      final n = graph.nodeById(id)!;
      return Place(
        id: 'cruzamento:$id',
        type: PlaceType.crossing,
        displayName: n.name,
        technicalId: id,
      );
    }

    var achados = 0;
    for (final m in re.allMatches(cartoes)) {
      achados++;
      final c = m.group(1)!, o = m.group(2)!, e = m.group(4)!, d = m.group(5)!;
      final destino = await catalog.placeById('expositor:$e');
      expect(destino, isNotNull, reason: '$c: destino $e');
      Future<RecommendedRouteFound> rota(String origem) async {
        final r = await service.plan(
          graph: graph, catalog: catalog,
          origin: cruzamento(origem), destination: destino!,
        );
        expect(r, isA<RecommendedRouteFound>(), reason: '$c: rota de $origem');
        return r as RecommendedRouteFound;
      }

      final r1 = await rota(o);
      final r2 = await rota(d);
      saida
        ..writeln('## ${m.group(1)} — ${m.group(3)}')
        ..writeln()
        ..writeln('**Rota inicial** (origem ${graph.nodeById(o)!.name}):');
      for (var i = 0; i < r1.instructionTexts.length; i++) {
        saida.writeln('${i + 1}. ${r1.instructionTexts[i]}');
      }
      saida
        ..writeln()
        ..writeln('Checkpoints: ${r1.instructions.checkpoints.map((k) => '${k.index}=${k.node.name}').join(' · ')}')
        ..writeln()
        ..writeln('**Rota refeita no T4** (origem ${graph.nodeById(d)!.name}):');
      for (var i = 0; i < r2.instructionTexts.length; i++) {
        saida.writeln('${i + 1}. ${r2.instructionTexts[i]}');
      }
      saida
        ..writeln()
        ..writeln('Checkpoints: ${r2.instructions.checkpoints.map((k) => '${k.index}=${k.node.name}').join(' · ')}')
        ..writeln();
    }
    expect(achados, 5, reason: 'cartões encontrados');
    File('docs/avaliacao_tcc/usabilidade/GABARITO_AVALIADOR.md')
        .writeAsStringSync(saida.toString());
    await db.close();
  });
}
