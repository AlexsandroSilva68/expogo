/// Executor do benchmark no computador (Dart VM).
///
/// Gera os custos e as mudanças de via por par e configuração (que não
/// dependem do dispositivo) e uma medição de tempo **de referência** do
/// computador. Os tempos que valem para a métrica M4.1 do TCC são os do
/// dispositivo físico (`integration_test/benchmark_dispositivo_test.dart`).
///
/// Não faz parte da suíte do aplicativo: fica fora de `test/` e só roda
/// quando chamado explicitamente:
///
///   flutter test tool/benchmark_roteamento/benchmark_host_test.dart
///
/// Variáveis de ambiente opcionais: `BENCH_SEMENTE` (padrão 2026),
/// `BENCH_PARES` (padrão 100), `BENCH_REPETICOES` (padrão 5) e
/// `BENCH_SAIDA` (pasta de saída).
@Timeout(Duration(minutes: 20))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/catalogo_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';

import 'benchmark_nucleo.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('benchmark de sensibilidade da tolerância (base completa da ABCasa)',
      () async {
    final env = Platform.environment;
    final semente = int.parse(env['BENCH_SEMENTE'] ?? '2026');
    final quantidade = int.parse(env['BENCH_PARES'] ?? '100');
    final repeticoes = int.parse(env['BENCH_REPETICOES'] ?? '5');
    final saida = env['BENCH_SAIDA'] ?? 'docs/avaliacao_tcc/sensibilidade';

    String ler(String nome) =>
        File('assets/base_espacial/$nome').readAsStringSync();

    final carga = const BaseEspacialLoader().loadFromContents(
      nodesCsv: ler('nos.csv'),
      edgesCsv: ler('arestas.csv'),
      edgeGeometryCsv: ler('arestas_geometria.csv'),
      expositoresCsv: ler('expositores.csv'),
      poisCsv: ler('pois.csv'),
      referenciasCsv: ler('referencias_ponto.csv'),
    );
    expect(carga.isValid, isTrue, reason: carga.report.format());

    // Mesmo caminho do aplicativo: banco -> importador -> repositório.
    final db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(carga);
    final grafo = await GraphRepository(db).loadGraph();
    final catalogo = CatalogoRepository(db);
    final aproximacoes = <String, Set<String>>{
      for (final e in carga.expositores)
        e.idExpositor: await catalogo.approachNodeIdsOf(e.idExpositor),
    };
    await db.close();

    final pares = sortearPares(
      grafo,
      aproximacoesPorExpositor: aproximacoes,
      semente: semente,
      quantidade: quantidade,
    );
    final linhas = executarExperimento(grafo, pares, repeticoes: repeticoes);

    // Verificações do experimento (M1.1 e M1.3): falham a execução se violadas.
    final dijkstraPorPar = {
      for (final l in linhas.where((l) => l.configuracao == 'Dijkstra'))
        '${l.par.origemId}>${l.par.expositorId}': l.medida,
    };
    for (final l in linhas.where((l) => l.configuracao != 'Dijkstra')) {
      final ref = dijkstraPorPar['${l.par.origemId}>${l.par.expositorId}']!;
      final pct = int.parse(l.configuracao.split('_').last);
      expect(
        l.medida.custo,
        lessThanOrEqualTo(ref.custo * (1 + pct / 100) * (1 + 1e-9)),
        reason: 'custo acima do limite (${l.configuracao}, ${l.par.origemId})',
      );
      expect(
        l.medida.mudancasVia,
        lessThanOrEqualTo(ref.mudancasVia),
        reason: 'mais mudanças que o Dijkstra (${l.configuracao})',
      );
    }

    Directory(saida).createSync(recursive: true);
    File('$saida/resultados_pares.csv').writeAsStringSync(
      '$kCabecalhoPares\n${linhas.map(linhaPares).join('\n')}\n',
    );
    File('$saida/tempos_brutos_computador.csv').writeAsStringSync(
      '$kCabecalhoTempos\n'
      '${linhas.expand(linhasTempos).join('\n')}\n',
    );
    File('$saida/parametros.txt').writeAsStringSync(
      'semente=$semente\npares=${pares.length}\nrepeticoes=$repeticoes\n'
      'aquecimento=1 execucao descartada por par e configuracao\n'
      'nos=${grafo.nodes.length}\narestas=${grafo.edges.length}\n'
      'tolerancias_percentuais=$kToleranciasPercentuais\n',
    );
    // ignore: avoid_print
    print('Pares: ${pares.length} | linhas: ${linhas.length} | saída: $saida');
  });
}
