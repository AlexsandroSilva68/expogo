import 'base_espacial_parse_error.dart';
import 'base_espacial_rows.dart';
import 'base_espacial_types.dart';
import 'catalogo_rows.dart';

/// Uma contagem verificada, sempre carregando **obtido e esperado juntos**
/// — inclusive quando batem. O relatório mostra os dois números em todos os
/// casos, para que "está correto" seja uma leitura e não uma suposição.
class BaseEspacialCountCheck {
  final String label;
  final int obtained;
  final int expected;

  const BaseEspacialCountCheck({
    required this.label,
    required this.obtained,
    required this.expected,
  });

  bool get isOk => obtained == expected;

  /// Ex.: `APROXIMACAO: 885 / 885`.
  String get formatted =>
      '${isOk ? "OK  " : "FALHA"} $label: $obtained / $expected';

  @override
  String toString() => formatted;
}

/// Resultado completo da validação estrutural da base espacial (Fase 1).
///
/// Só é considerada válida quando **todos** os critérios passam. Nenhuma
/// correção automática é feita: divergência é reportada para ser corrigida
/// na origem.
class BaseEspacialValidationReport {
  final List<BaseEspacialParseError> parseErrors;
  final List<BaseEspacialCountCheck> nodeTypeCounts;
  final BaseEspacialCountCheck nodeTotal;
  final List<BaseEspacialCountCheck> edgeTypeCounts;
  final BaseEspacialCountCheck edgeTotal;

  /// Arestas cuja origem ou destino não existe na tabela de nós.
  final List<BaseEspacialParseError> danglingEndpoints;

  /// Ids de nós `APROXIMACAO` sem nenhuma aresta incidente.
  final List<String> orphanApproximationNodeIds;

  /// Alcance da busca em largura a partir dos 3 nós `CONTROLE`.
  final BaseEspacialCountCheck bfsReachable;

  /// Quantidade de nós `CONTROLE` usados como origem da BFS.
  final BaseEspacialCountCheck bfsSources;

  const BaseEspacialValidationReport({
    required this.parseErrors,
    required this.nodeTypeCounts,
    required this.nodeTotal,
    required this.edgeTypeCounts,
    required this.edgeTotal,
    required this.danglingEndpoints,
    required this.orphanApproximationNodeIds,
    required this.bfsReachable,
    required this.bfsSources,
  });

  bool get isValid =>
      parseErrors.isEmpty &&
      nodeTypeCounts.every((c) => c.isOk) &&
      nodeTotal.isOk &&
      edgeTypeCounts.every((c) => c.isOk) &&
      edgeTotal.isOk &&
      danglingEndpoints.isEmpty &&
      orphanApproximationNodeIds.isEmpty &&
      bfsSources.isOk &&
      bfsReachable.isOk;

  /// Relatório legível, usado tanto nos testes quanto ao rodar a validação
  /// manualmente.
  String format() {
    final buffer = StringBuffer()
      ..writeln('=== Validação da base espacial (Fase 1) ===')
      ..writeln()
      ..writeln('-- Erros de parsing --');

    if (parseErrors.isEmpty) {
      buffer.writeln('OK   nenhum erro de parsing');
    } else {
      buffer.writeln('FALHA ${parseErrors.length} erro(s):');
      for (final error in parseErrors) {
        buffer.writeln('  $error');
      }
    }

    buffer
      ..writeln()
      ..writeln('-- Nós por tipo (obtido / esperado) --');
    for (final check in nodeTypeCounts) {
      buffer.writeln('  ${check.formatted}');
    }
    buffer.writeln('  ${nodeTotal.formatted}');

    buffer
      ..writeln()
      ..writeln('-- Arestas por tipo (obtido / esperado) --');
    for (final check in edgeTypeCounts) {
      buffer.writeln('  ${check.formatted}');
    }
    buffer.writeln('  ${edgeTotal.formatted}');

    buffer
      ..writeln()
      ..writeln('-- Integridade estrutural --');
    buffer.writeln(danglingEndpoints.isEmpty
        ? '  OK   nenhuma aresta aponta para nó inexistente'
        : '  FALHA ${danglingEndpoints.length} aresta(s) com extremo inexistente:');
    for (final error in danglingEndpoints.take(20)) {
      buffer.writeln('    $error');
    }

    buffer.writeln(orphanApproximationNodeIds.isEmpty
        ? '  OK   nenhum nó APROXIMACAO órfão'
        : '  FALHA ${orphanApproximationNodeIds.length} nó(s) APROXIMACAO sem aresta:');
    for (final id in orphanApproximationNodeIds.take(20)) {
      buffer.writeln('    $id');
    }

    buffer
      ..writeln()
      ..writeln('-- Conectividade (BFS a partir dos nós CONTROLE) --')
      ..writeln('  ${bfsSources.formatted}')
      ..writeln('  ${bfsReachable.formatted}')
      ..writeln()
      ..writeln(isValid
          ? 'RESULTADO: base VÁLIDA — todos os critérios estruturais verdes.'
          : 'RESULTADO: base INVÁLIDA — ver falhas acima.');

    return buffer.toString();
  }
}

/// Divergência entre a classificação cadastral de um banheiro no catálogo
/// (`pois.csv`, fonte canônica) e a projeção no grafo (`nos.csv`).
class ModeloWcDivergence {
  final String idPoi;
  final String? noValue;
  final String? poiValue;

  const ModeloWcDivergence({
    required this.idPoi,
    required this.noValue,
    required this.poiValue,
  });

  @override
  String toString() => '$idPoi: nos.csv="$noValue" vs pois.csv="$poiValue"';
}

/// Resultado da validação cruzada de `modelo_wc` entre grafo e catálogo.
///
/// ## Por que a duplicação existe
///
/// `pois.csv` é a **fonte canônica cadastral** de `modelo_wc` — o cadastro
/// do POI pertence ao catálogo. `nos.csv` carrega o mesmo campo como
/// **projeção necessária ao grafo**, porque a regra estrutural de WC
/// TERMINAL da Fase 3 precisa dessa informação em tempo de
/// navegação/instrução.
///
/// São responsabilidades diferentes, não redundância acidental. Mas então os
/// dois **precisam concordar**, e essa concordância é verificada aqui — não
/// resolvida em produção. **Nenhuma lógica escolhe silenciosamente qual
/// arquivo "vence" em caso de divergência**: divergir reprova a validação.
///
/// ## Por que a comparação é feita na interseção
///
/// As contagens totais dos dois arquivos **não** devem ser comparadas entre
/// si. Há banheiros no catálogo que não têm nó roteável: ficam na zona
/// pública, cuja circulação a planta disponível não representa. Comparar
/// totais acusaria uma falsa divergência.
///
/// A comparação correta é sobre os ids presentes nos **dois** conjuntos.
class ModeloWcCrossCheck {
  /// Ids de banheiro presentes no grafo e no catálogo.
  final int comparedIds;

  /// Banheiros no grafo (`nos.csv`, tipo `POI_WC`).
  final int graphWcCount;

  /// Banheiros no catálogo (`pois.csv` com `modelo_wc` preenchido).
  final int catalogWcCount;

  final List<ModeloWcDivergence> divergences;

  const ModeloWcCrossCheck({
    required this.comparedIds,
    required this.graphWcCount,
    required this.catalogWcCount,
    required this.divergences,
  });

  bool get isOk => divergences.isEmpty;

  /// Banheiros do catálogo sem nó roteável — diferença **intencional**.
  int get catalogOnlyCount => catalogWcCount - comparedIds;

  String get formatted => '${isOk ? "OK  " : "FALHA"} modelo_wc na interseção: '
      '$comparedIds ids comparados, ${divergences.length} divergência(s) '
      '(grafo: $graphWcCount, catálogo: $catalogWcCount, '
      'só no catálogo: $catalogOnlyCount)';
}

/// Contagens esperadas da base da ABCasa, conforme os critérios de aceite
/// da Fase 1 (`docs/prompts/ExpoGo_Prompt_Fases_ClaudeCode_V3.md`).
///
/// A campanha F5.1B.1 (`tool/geometry_campaign/lote_f51b1.json`) é a
/// primeira a mudar a topologia: remove 17 arestas (14 ACESSO e 3 CORREDOR —
/// ligações fisicamente falsas, as do cruzamento inexistente Rua 15 × Avenida
/// R e a Rua 14 Q–R, dividida na saída da passagem NIX/CLEAN) e adiciona 7 (3
/// ACESSO e 4 CORREDOR, entre eles a própria passagem). Sai o falso CRUZAMENTO
/// Rua 15 × Avenida R e entram dois nós de circulação do tipo CRUZAMENTO só
/// com a rua (entrada e saída da passagem; não selecionáveis). Nós 1099 ->
/// 1100; CRUZAMENTO 165 -> 166; ACESSO 1763 -> 1752; CORREDOR 293 -> 294;
/// total de arestas 2127 -> 2117.
///
/// A F5.1C.1 (`lote_f51c1.json`, topologia crítica) remove 12 arestas (7
/// ACESSO, 3 CORREDOR, 2 ACESSO_WC: a Rua 12 J–K, que atravessava o WC, a
/// Rua 16 P–Q e o falso cruzamento Rua 16 × Avenida Q, fora da parede, com
/// as ligações dele, e o acesso da CLINK que pulava a Rua 13 × R) e adiciona
/// 7 (4 ACESSO, 1 CORREDOR, 2 ACESSO_WC). O falso CRUZAMENTO sai e entra o
/// fim norte da Avenida Q (CRUZAMENTO só com a avenida; não selecionável).
/// ACESSO 1752 -> 1749; CORREDOR 294 -> 292; total de arestas 2117 -> 2112.
class BaseEspacialExpectations {
  const BaseEspacialExpectations._();

  static const Map<BaseEspacialNodeType, int> nodesByType = {
    BaseEspacialNodeType.aproximacao: 885,
    BaseEspacialNodeType.cruzamento: 166,
    BaseEspacialNodeType.poiWc: 32,
    BaseEspacialNodeType.poi: 14,
    BaseEspacialNodeType.controle: 3,
  };

  static const Map<BaseEspacialEdgeType, int> edgesByType = {
    BaseEspacialEdgeType.acesso: 1749,
    BaseEspacialEdgeType.corredor: 292,
    BaseEspacialEdgeType.acessoWc: 35,
    BaseEspacialEdgeType.acessoPoi: 33,
    BaseEspacialEdgeType.portao: 3,
  };

  static const int totalNodes = 1100;
  static const int totalEdges = 2112;
  static const int controlNodes = 3;

  /// Contagens dos catálogos de apresentação.
  static const int totalExpositores = 372;
  static const int totalPois = 70;
  static const int totalReferencias = 885;
}

/// Valida `modelo_wc` entre a projeção do grafo e a fonte canônica do
/// catálogo, **sobre a interseção dos ids** — ver [ModeloWcCrossCheck].
///
/// O id do POI no catálogo (`WC001`) corresponde ao sufixo do id do nó
/// (`W|WC001`), que é como a base relaciona os dois.
ModeloWcCrossCheck crossCheckModeloWc({
  required List<BaseEspacialNodeRow> nodes,
  required List<PoiCatalogRow> pois,
}) {
  String suffixOf(String nodeId) => nodeId.split('|').last;

  final graphWc = <String, String?>{
    for (final node in nodes)
      if (node.tipo == BaseEspacialNodeType.poiWc)
        suffixOf(node.id): node.modeloWc,
  };
  final catalogWc = <String, String?>{
    for (final poi in pois)
      if (poi.modeloWc != null) poi.idPoi: poi.modeloWc,
  };

  final shared = graphWc.keys.where(catalogWc.containsKey).toList()..sort();
  final divergences = <ModeloWcDivergence>[
    for (final id in shared)
      if (graphWc[id] != catalogWc[id])
        ModeloWcDivergence(
          idPoi: id,
          noValue: graphWc[id],
          poiValue: catalogWc[id],
        ),
  ];

  return ModeloWcCrossCheck(
    comparedIds: shared.length,
    graphWcCount: graphWc.length,
    catalogWcCount: catalogWc.length,
    divergences: divergences,
  );
}

/// Executa os critérios estruturais da Fase 1 sobre a base já interpretada.
///
/// Não corrige nada e não descarta nada: apenas mede e reporta.
class BaseEspacialValidator {
  const BaseEspacialValidator();

  BaseEspacialValidationReport validate({
    required List<BaseEspacialNodeRow> nodes,
    required List<BaseEspacialEdgeRow> edges,
    required List<BaseEspacialParseError> parseErrors,
  }) {
    final nodesById = {for (final node in nodes) node.id: node};

    final nodeTypeCounts = [
      for (final entry in BaseEspacialExpectations.nodesByType.entries)
        BaseEspacialCountCheck(
          label: entry.key.csvValue,
          obtained: nodes.where((n) => n.tipo == entry.key).length,
          expected: entry.value,
        ),
    ];

    final edgeTypeCounts = [
      for (final entry in BaseEspacialExpectations.edgesByType.entries)
        BaseEspacialCountCheck(
          label: entry.key.csvValue,
          obtained: edges.where((e) => e.tipo == entry.key).length,
          expected: entry.value,
        ),
    ];

    // Todos os extremos de aresta precisam existir na tabela de nós.
    final danglingEndpoints = <BaseEspacialParseError>[];
    for (final edge in edges) {
      final missing = <String>[
        if (!nodesById.containsKey(edge.origemId)) 'origem "${edge.origemId}"',
        if (!nodesById.containsKey(edge.destinoId))
          'destino "${edge.destinoId}"',
      ];
      if (missing.isNotEmpty) {
        danglingEndpoints.add(BaseEspacialParseError(
          file: 'arestas.csv',
          line: -1,
          reason: 'aresta "${edge.id}" aponta para nó inexistente: '
              '${missing.join(" e ")}',
        ));
      }
    }

    // Adjacência não-direcionada, usada para órfãos e para a BFS.
    final adjacency = <String, List<String>>{};
    for (final edge in edges) {
      adjacency.putIfAbsent(edge.origemId, () => []).add(edge.destinoId);
      adjacency.putIfAbsent(edge.destinoId, () => []).add(edge.origemId);
    }

    final orphanApproximationNodeIds = [
      for (final node in nodes)
        if (node.tipo == BaseEspacialNodeType.aproximacao &&
            (adjacency[node.id]?.isEmpty ?? true))
          node.id,
    ];

    final controlNodeIds = [
      for (final node in nodes)
        if (node.tipo == BaseEspacialNodeType.controle) node.id,
    ];

    final reachable = _breadthFirstReach(controlNodeIds, adjacency);

    return BaseEspacialValidationReport(
      parseErrors: parseErrors,
      nodeTypeCounts: nodeTypeCounts,
      nodeTotal: BaseEspacialCountCheck(
        label: 'TOTAL de nós',
        obtained: nodes.length,
        expected: BaseEspacialExpectations.totalNodes,
      ),
      edgeTypeCounts: edgeTypeCounts,
      edgeTotal: BaseEspacialCountCheck(
        label: 'TOTAL de arestas',
        obtained: edges.length,
        expected: BaseEspacialExpectations.totalEdges,
      ),
      danglingEndpoints: danglingEndpoints,
      orphanApproximationNodeIds: orphanApproximationNodeIds,
      bfsSources: BaseEspacialCountCheck(
        label: 'nós CONTROLE usados como origem',
        obtained: controlNodeIds.length,
        expected: BaseEspacialExpectations.controlNodes,
      ),
      bfsReachable: BaseEspacialCountCheck(
        label: 'nós alcançados pela BFS',
        obtained: reachable.length,
        expected: BaseEspacialExpectations.totalNodes,
      ),
    );
  }

  /// Busca em largura a partir de todos os [sources] simultaneamente.
  ///
  /// Percorre o grafo como ele é fisicamente, **sem** aplicar a regra de
  /// "POI/POI_WC/CONTROLE são destino e não passagem" (`CLAUDE.md` §7.3):
  /// aquela é uma regra de roteamento, da Fase 2. Aqui o que se mede é
  /// conectividade estrutural — se algum nó ficou desligado da malha.
  Set<String> _breadthFirstReach(
    List<String> sources,
    Map<String, List<String>> adjacency,
  ) {
    final visited = <String>{...sources};
    final queue = <String>[...sources];

    var head = 0;
    while (head < queue.length) {
      final current = queue[head++];
      for (final neighbor in adjacency[current] ?? const <String>[]) {
        if (visited.add(neighbor)) {
          queue.add(neighbor);
        }
      }
    }

    return visited;
  }
}
