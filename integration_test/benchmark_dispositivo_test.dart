/// Medição de desempenho do roteador no **dispositivo físico** (métrica M4.1
/// do TCC, seção 3.6.2).
///
/// Roda o mesmo experimento do computador (100 pares, tolerâncias de 0, 1, 2,
/// 5 e 10% e Dijkstra de referência), com uma execução de aquecimento
/// descartada e cinco repetições por par e configuração, cronometrando só o
/// cálculo da rota. Não altera o aplicativo: apenas chama o roteador real.
///
/// Comando (com o `ID` do aparelho obtido em `flutter devices`):
///
/// `flutter test integration_test/benchmark_dispositivo_test.dart -d ID`
///
/// Os resultados saem no console, uma linha por registro, com os prefixos
/// `BENCH_PARAM` (chave e valor), `BENCH_PARES` (linha do CSV de pares) e
/// `BENCH_TEMPOS` (linha do CSV de tempos brutos).
/// O script `tool/benchmark_roteamento/capturar_saida_dispositivo.py` separa
/// essas linhas em arquivos CSV.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/catalogo_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:sqflite/sqflite.dart';

import '../tool/benchmark_roteamento/benchmark_nucleo.dart';

const int _semente = int.fromEnvironment('BENCH_SEMENTE', defaultValue: 2026);
const int _quantidade = int.fromEnvironment('BENCH_PARES', defaultValue: 100);
const int _repeticoes = int.fromEnvironment('BENCH_REPETICOES', defaultValue: 5);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('benchmark do roteador no dispositivo', (tester) async {
    // Mesma carga do aplicativo: assets empacotados -> banco -> repositório.
    final carga = await const BaseEspacialLoader().loadFromAssets();
    expect(carga.isValid, isTrue, reason: carga.report.format());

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
      semente: _semente,
      quantidade: _quantidade,
    );
    final linhas = executarExperimento(grafo, pares, repeticoes: _repeticoes);

    // ignore: avoid_print
    print('BENCH_PARAM,semente=$_semente');
    // ignore: avoid_print
    print('BENCH_PARAM,pares=${pares.length}');
    // ignore: avoid_print
    print('BENCH_PARAM,repeticoes=$_repeticoes');
    // ignore: avoid_print
    print('BENCH_PARAM,nos=${grafo.nodes.length}');
    // ignore: avoid_print
    print('BENCH_PARAM,arestas=${grafo.edges.length}');
    for (final l in linhas) {
      // ignore: avoid_print
      print('BENCH_PARES,${linhaPares(l)}');
      for (final t in linhasTempos(l)) {
        // ignore: avoid_print
        print('BENCH_TEMPOS,$t');
      }
    }
    // ignore: avoid_print
    print('BENCH_FIM,${linhas.length}');
  });
}
