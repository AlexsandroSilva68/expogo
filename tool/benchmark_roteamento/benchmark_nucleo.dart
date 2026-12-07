/// Núcleo do benchmark de sensibilidade da tolerância do roteador (M6.1, M1.3
/// e M4.1 do plano de avaliação do TCC, seções 3.6.2 e 3.6.3).
///
/// **Somente medição.** Este arquivo não altera o roteador, os checkpoints nem
/// qualquer regra de navegação: ele chama o [MulticriteriaRouter] real, com
/// o parâmetro `toleranceFactor` que o próprio roteador já expõe, e compara
/// com um Dijkstra de referência escrito aqui só para o experimento.
///
/// Reprodutibilidade:
/// - o sorteio dos pares usa um gerador próprio (mulberry32), de resultado
///   idêntico em qualquer plataforma e versão do Dart — o `Random(seed)` da
///   biblioteca padrão não garante isso entre versões;
/// - candidatos são ordenados por id antes do sorteio;
/// - o desempate do Dijkstra de referência é fixo (ver [dijkstraReferencia]).
library;

import 'package:collection/collection.dart';

import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/routing/min_weight_search.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/domain/routing/transit_policy.dart';
import 'package:expogo/domain/routing/via_progress.dart';

/// Tolerâncias avaliadas, em percentual. 0, 1 e 2 são a comparação
/// prioritária; 5 e 10, a complementar (TCC 3.6.3).
const List<int> kToleranciasPercentuais = [0, 1, 2, 5, 10];

/// Gerador pseudoaleatório mulberry32: 32 bits, determinístico.
class Mulberry32 {
  int _estado;

  Mulberry32(int semente) : _estado = semente & 0xFFFFFFFF;

  /// Próximo inteiro sem sinal de 32 bits.
  int proximo() {
    _estado = (_estado + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _estado;
    t = _imul(t ^ (t >> 15), t | 1);
    t = (t ^ (t + _imul(t ^ (t >> 7), t | 61))) & 0xFFFFFFFF;
    return (t ^ (t >> 14)) & 0xFFFFFFFF;
  }

  /// Inteiro em `[0, limite)`.
  int proximoAte(int limite) => proximo() % limite;

  /// Multiplicação de 32 bits com truncamento (`Math.imul` do JavaScript).
  static int _imul(int a, int b) {
    final alto = ((a & 0xFFFF0000) >> 16) * (b & 0xFFFF);
    final baixo = (a & 0xFFFF) * (b & 0xFFFF);
    final meio = (a & 0xFFFF) * ((b & 0xFFFF0000) >> 16);
    return (((alto + meio) << 16) + baixo) & 0xFFFFFFFF;
  }
}

/// Um par sorteado: um nó de origem e um expositor de destino, com todos os
/// pontos de aproximação dele (como o app entrega ao roteador).
class ParOrigemDestino {
  final String origemId;
  final String expositorId;
  final Set<String> aproximacoes;

  const ParOrigemDestino(this.origemId, this.expositorId, this.aproximacoes);
}

/// Resultado de uma rota (custo e mudanças de via) ou ausência dela.
class Medida {
  final double custo;
  final int mudancasVia;

  const Medida(this.custo, this.mudancasVia);
}

/// Sorteia [quantidade] pares distintos e conectados.
///
/// Origem: nó de aproximação (lado de estande) ou cruzamento (rua e avenida),
/// que são as origens navegáveis mais comuns no aplicativo. Destino: um
/// expositor com ao menos um ponto de aproximação, diferente do expositor
/// dono da origem. Só entram pares em que o Dijkstra encontra rota.
List<ParOrigemDestino> sortearPares(
  NavigableGraph grafo, {
  required Map<String, Set<String>> aproximacoesPorExpositor,
  required int semente,
  required int quantidade,
}) {
  final origens = grafo.nodes
      .where(
        (n) =>
            n.type == GraphNodeType.exhibitorAccess ||
            n.type == GraphNodeType.crossing,
      )
      .map((n) => n.id)
      .toList()
    ..sort();
  final expositores = aproximacoesPorExpositor.entries
      .where((e) => e.value.isNotEmpty)
      .map((e) => e.key)
      .toList()
    ..sort();
  if (origens.isEmpty || expositores.isEmpty) {
    throw StateError('Base sem origens ou sem expositores utilizáveis');
  }

  final prng = Mulberry32(semente);
  final vistos = <String>{};
  final pares = <ParOrigemDestino>[];
  var tentativas = 0;
  while (pares.length < quantidade) {
    if (++tentativas > quantidade * 200) {
      throw StateError('Não foi possível sortear $quantidade pares conectados');
    }
    final origem = origens[prng.proximoAte(origens.length)];
    final expositor = expositores[prng.proximoAte(expositores.length)];
    final aproximacoes = aproximacoesPorExpositor[expositor]!;
    if (aproximacoes.contains(origem)) continue;
    if (!vistos.add('$origem>$expositor')) continue;
    if (dijkstraReferencia(grafo, origem, aproximacoes) == null) continue;
    pares.add(ParOrigemDestino(origem, expositor, aproximacoes));
  }
  return pares;
}

/// Dijkstra de menor custo com caminho, usado como valor de referência.
///
/// Mesma regra de trânsito do app ([TransitPolicy]) e mesmo critério de
/// contagem de mudanças de via ([ViaProgress]). **Desempate fixo:** entre
/// caminhos de custo igual, vale o primeiro encontrado (aresta só substitui
/// o predecessor quando o custo cai de forma estrita, na ordem de adjacência
/// do grafo). O número de mudanças de via do Dijkstra depende dessa escolha,
/// por isso ela fica registrada aqui e no TCC.
Medida? dijkstraReferencia(
  NavigableGraph grafo,
  String origemId,
  Set<String> alvos,
) {
  if (grafo.nodeById(origemId) == null) return null;
  final melhor = <String, double>{origemId: 0};
  final anterior = <String, GraphEdge>{};
  final fila = HeapPriorityQueue<(String, double)>(
    (a, b) => a.$2.compareTo(b.$2),
  )..add((origemId, 0));
  final fechados = <String>{};

  while (fila.isNotEmpty) {
    final (id, custo) = fila.removeFirst();
    if (!fechados.add(id)) continue;
    if (alvos.contains(id)) {
      final arestas = <GraphEdge>[];
      var cursor = id;
      while (cursor != origemId) {
        final aresta = anterior[cursor]!;
        arestas.add(aresta);
        cursor = aresta.otherNode(cursor);
      }
      var progresso = ViaProgress.initial;
      for (final aresta in arestas.reversed) {
        progresso = progresso.advance(aresta.via);
      }
      return Medida(custo, progresso.changes);
    }
    final no = grafo.nodeById(id);
    if (no == null || !TransitPolicy.canExpandFrom(no, originId: origemId)) {
      continue;
    }
    for (final aresta in grafo.edgesFrom(id)) {
      if (!aresta.isTraversableFrom(id)) continue;
      final vizinho = aresta.otherNode(id);
      final novo = custo + aresta.weight;
      if (novo < (melhor[vizinho] ?? double.infinity)) {
        melhor[vizinho] = novo;
        anterior[vizinho] = aresta;
        fila.add((vizinho, novo));
      }
    }
  }
  return null;
}

/// Calcula a rota do roteador real com a tolerância dada (`percentual` = 2
/// significa fator 1,02). Devolve `null` se não houver rota.
Medida? rotaDoRoteador(
  NavigableGraph grafo,
  ParOrigemDestino par,
  int percentual,
) {
  final roteador = MulticriteriaRouter(toleranceFactor: 1 + percentual / 100);
  final resultado = roteador.findRoute(
    grafo,
    originId: par.origemId,
    destinationIds: par.aproximacoes,
  );
  return switch (resultado) {
    RoutePlanFound(:final totalWeight, :final viaChanges) =>
      Medida(totalWeight, viaChanges),
    RoutePlanNotFound() => null,
  };
}

/// Dmin pelo `MinWeightSearch` real do app, para conferir o Dijkstra de
/// referência (devem coincidir).
double? dminDoApp(NavigableGraph grafo, ParOrigemDestino par) =>
    const MinWeightSearch().globalMinWeight(
      grafo,
      originId: par.origemId,
      targetIds: par.aproximacoes,
    );

/// Linha de resultado de uma configuração em um par.
class LinhaResultado {
  final ParOrigemDestino par;
  final String configuracao;
  final Medida medida;
  final List<int> temposMicros;

  const LinhaResultado(this.par, this.configuracao, this.medida, this.temposMicros);
}

/// Cabeçalho do CSV por par e configuração.
const String kCabecalhoPares =
    'origem,destino,configuracao,custo,mudancas_via,tempo_medio_ms,'
    'tempos_ms_repeticoes';

/// Cabeçalho do CSV bruto dos tempos.
const String kCabecalhoTempos = 'origem,destino,configuracao,repeticao,tempo_ms';

String _ms(int micros) => (micros / 1000).toStringAsFixed(3);

String linhaPares(LinhaResultado l) {
  final media = l.temposMicros.isEmpty
      ? 0
      : l.temposMicros.reduce((a, b) => a + b) / l.temposMicros.length;
  return '${l.par.origemId},${l.par.expositorId},${l.configuracao},'
      '${l.medida.custo.toStringAsFixed(4)},${l.medida.mudancasVia},'
      '${(media / 1000).toStringAsFixed(3)},'
      '${l.temposMicros.map(_ms).join('|')}';
}

List<String> linhasTempos(LinhaResultado l) => [
  for (var i = 0; i < l.temposMicros.length; i++)
    '${l.par.origemId},${l.par.expositorId},${l.configuracao},${i + 1},'
        '${_ms(l.temposMicros[i])}',
];

/// Roda o experimento completo e devolve uma linha por par e configuração.
///
/// Para cada par e configuração: uma execução de aquecimento descartada e
/// [repeticoes] execuções cronometradas com `Stopwatch` ao redor apenas do
/// cálculo da rota. Verifica, a cada par, que o custo do Dijkstra de
/// referência coincide com o `Dmin` do app e que o roteador sempre acha rota.
List<LinhaResultado> executarExperimento(
  NavigableGraph grafo,
  List<ParOrigemDestino> pares, {
  int repeticoes = 5,
}) {
  final linhas = <LinhaResultado>[];
  for (final par in pares) {
    final referencia = dijkstraReferencia(grafo, par.origemId, par.aproximacoes);
    final dmin = dminDoApp(grafo, par);
    if (referencia == null || dmin == null ||
        (referencia.custo - dmin).abs() > 1e-9) {
      throw StateError(
        'Dijkstra de referência diverge do Dmin do app em '
        '${par.origemId} -> ${par.expositorId}: '
        '${referencia?.custo} x $dmin',
      );
    }

    linhas.add(
      LinhaResultado(
        par,
        'Dijkstra',
        referencia,
        _cronometrar(
          () => dijkstraReferencia(grafo, par.origemId, par.aproximacoes),
          repeticoes,
        ),
      ),
    );
    for (final pct in kToleranciasPercentuais) {
      final medida = rotaDoRoteador(grafo, par, pct);
      if (medida == null) {
        throw StateError(
          'Roteador sem rota a $pct% em ${par.origemId} -> ${par.expositorId}',
        );
      }
      linhas.add(
        LinhaResultado(
          par,
          'Tolerancia_$pct',
          medida,
          _cronometrar(() => rotaDoRoteador(grafo, par, pct), repeticoes),
        ),
      );
    }
  }
  return linhas;
}

/// Uma execução de aquecimento (descartada) e [repeticoes] cronometradas.
List<int> _cronometrar(void Function() acao, int repeticoes) {
  acao(); // aquecimento
  final tempos = <int>[];
  final cronometro = Stopwatch();
  for (var i = 0; i < repeticoes; i++) {
    cronometro
      ..reset()
      ..start();
    acao();
    cronometro.stop();
    tempos.add(cronometro.elapsedMicroseconds);
  }
  return tempos;
}
