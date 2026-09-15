import 'package:flutter/services.dart' show rootBundle;

import '../../domain/spatial/spatial_coordinate_transform.dart';
import 'base_espacial_parse_error.dart';
import 'base_espacial_parser.dart';
import 'base_espacial_rows.dart';
import 'base_espacial_validation.dart';
import 'catalogo_rows.dart';

/// Base espacial carregada e já medida.
///
/// Contém as linhas interpretadas (ainda com a coordenada de imagem
/// preservada), a transformação de eixo derivada da própria base e o
/// relatório de validação estrutural.
///
/// **Nada aqui é persistido.** A Fase 1 valida em memória; só depois de
/// todos os critérios estarem verdes a base pode ir para o SQLite.
class BaseEspacialLoadResult {
  final List<BaseEspacialNodeRow> nodes;
  final List<BaseEspacialEdgeRow> edges;

  /// Catálogo de apresentação. Vazio quando apenas o grafo foi carregado.
  final List<ExpositorCatalogRow> expositores;
  final List<PoiCatalogRow> pois;
  final List<ReferenciaPontoRow> referencias;

  /// Validação cruzada de `modelo_wc` entre grafo e catálogo. `null`
  /// quando o catálogo não foi carregado.
  final ModeloWcCrossCheck? modeloWcCrossCheck;

  /// Ids de `referencias_ponto.csv` que não existem em `nos.csv`.
  final List<String> referenciasComNoInexistente;

  /// Ids de expositor do catálogo sem nenhum nó de aproximação no grafo.
  final List<String> expositoresSemNo;

  /// Ids de expositor usados por nós mas ausentes do catálogo.
  final List<String> expositoresForaDoCatalogo;

  /// Derivada do maior `y` de imagem presente na base — nunca de um valor
  /// fixo em código, que deslocaria o grafo se a planta mudasse.
  final SpatialCoordinateTransform transform;

  final BaseEspacialValidationReport report;

  const BaseEspacialLoadResult({
    required this.nodes,
    required this.edges,
    required this.transform,
    required this.report,
    this.expositores = const [],
    this.pois = const [],
    this.referencias = const [],
    this.modeloWcCrossCheck,
    this.referenciasComNoInexistente = const [],
    this.expositoresSemNo = const [],
    this.expositoresForaDoCatalogo = const [],
  });

  /// Se o catálogo foi carregado junto do grafo.
  bool get hasCatalog =>
      expositores.isNotEmpty || pois.isNotEmpty || referencias.isNotEmpty;

  /// Válido exige o grafo íntegro **e**, quando o catálogo foi carregado,
  /// a integridade referencial dele mais a concordância de `modelo_wc`.
  ///
  /// A validação cruzada é obrigatória de propósito: divergência entre a
  /// fonte canônica (`pois.csv`) e a projeção no grafo (`nos.csv`) reprova
  /// a importação em vez de ser resolvida silenciosamente por algum critério
  /// de precedência.
  bool get isValid =>
      report.isValid &&
      (!hasCatalog ||
          (referenciasComNoInexistente.isEmpty &&
              expositoresSemNo.isEmpty &&
              expositoresForaDoCatalogo.isEmpty &&
              (modeloWcCrossCheck?.isOk ?? false)));

  /// `y` do nó na convenção do domínio (+y para cima).
  double domainYOf(BaseEspacialNodeRow node) =>
      transform.toDomainY(node.imageY);
}

/// Carrega a base espacial da ABCasa a partir dos CSVs.
///
/// Separa a leitura do conteúdo (asset, arquivo, string) da interpretação:
/// [loadFromContents] é puro e serve aos testes, que leem os CSVs reais do
/// disco; [loadFromAssets] é o caminho de runtime do app.
class BaseEspacialLoader {
  final BaseEspacialParser parser;
  final BaseEspacialValidator validator;

  const BaseEspacialLoader({
    this.parser = const BaseEspacialParser(),
    this.validator = const BaseEspacialValidator(),
  });

  static const String nodesAssetPath = 'assets/base_espacial/nos.csv';
  static const String edgesAssetPath = 'assets/base_espacial/arestas.csv';
  static const String expositoresAssetPath =
      'assets/base_espacial/expositores.csv';
  static const String poisAssetPath = 'assets/base_espacial/pois.csv';
  static const String referenciasAssetPath =
      'assets/base_espacial/referencias_ponto.csv';

  /// Interpreta e valida a base.
  ///
  /// Os três CSVs de catálogo são opcionais: sem eles, apenas o grafo é
  /// carregado e validado, o que mantém compatível todo uso anterior.
  BaseEspacialLoadResult loadFromContents({
    required String nodesCsv,
    required String edgesCsv,
    String? expositoresCsv,
    String? poisCsv,
    String? referenciasCsv,
  }) {
    final nodeResult = parser.parseNodes(nodesCsv);
    final edgeResult = parser.parseEdges(edgesCsv);

    final expositorResult = expositoresCsv == null
        ? null
        : parser.parseExpositores(expositoresCsv);
    final poiResult = poisCsv == null ? null : parser.parsePois(poisCsv);
    final referenciaResult =
        referenciasCsv == null ? null : parser.parseReferencias(referenciasCsv);

    final parseErrors = <BaseEspacialParseError>[
      ...nodeResult.errors,
      ...edgeResult.errors,
      ...?expositorResult?.errors,
      ...?poiResult?.errors,
      ...?referenciaResult?.errors,
    ];

    final report = validator.validate(
      nodes: nodeResult.rows,
      edges: edgeResult.rows,
      parseErrors: parseErrors,
    );

    // A transformação precisa de pelo menos um nó. Base vazia já reprova na
    // validação acima; aqui evita-se apenas quebrar antes de poder reportar.
    final transform = nodeResult.rows.isEmpty
        ? const SpatialCoordinateTransform(maxImageY: 0)
        : SpatialCoordinateTransform.fromImageYValues(
            nodeResult.rows.map((n) => n.imageY),
          );

    // Integridade referencial do catálogo contra o grafo.
    final nodeIds = {for (final node in nodeResult.rows) node.id};
    final referenciasComNoInexistente = <String>[
      for (final ref in referenciaResult?.rows ?? const <ReferenciaPontoRow>[])
        if (!nodeIds.contains(ref.idNo)) ref.idNo,
    ]..sort();

    // A relação expositor -> pontos de aproximação vem do grafo
    // (`GraphNode.idExpositor`), nunca de uma lista duplicada no catálogo.
    final expositorIdsNoGrafo = <String>{
      for (final node in nodeResult.rows)
        if (node.idExpositor != null) node.idExpositor!,
    };
    final expositorIdsNoCatalogo = <String>{
      for (final row in expositorResult?.rows ?? const <ExpositorCatalogRow>[])
        row.idExpositor,
    };
    final expositoresSemNo = expositorResult == null
        ? const <String>[]
        : (expositorIdsNoCatalogo.difference(expositorIdsNoGrafo).toList()
          ..sort());
    final expositoresForaDoCatalogo = expositorResult == null
        ? const <String>[]
        : (expositorIdsNoGrafo.difference(expositorIdsNoCatalogo).toList()
          ..sort());

    final crossCheck = poiResult == null
        ? null
        : crossCheckModeloWc(nodes: nodeResult.rows, pois: poiResult.rows);

    return BaseEspacialLoadResult(
      nodes: nodeResult.rows,
      edges: edgeResult.rows,
      transform: transform,
      report: report,
      expositores: expositorResult?.rows ?? const [],
      pois: poiResult?.rows ?? const [],
      referencias: referenciaResult?.rows ?? const [],
      modeloWcCrossCheck: crossCheck,
      referenciasComNoInexistente: referenciasComNoInexistente,
      expositoresSemNo: expositoresSemNo,
      expositoresForaDoCatalogo: expositoresForaDoCatalogo,
    );
  }

  /// Caminho de runtime: lê os cinco CSVs declarados em `pubspec.yaml`.
  Future<BaseEspacialLoadResult> loadFromAssets() async {
    return loadFromContents(
      nodesCsv: await rootBundle.loadString(nodesAssetPath),
      edgesCsv: await rootBundle.loadString(edgesAssetPath),
      expositoresCsv: await rootBundle.loadString(expositoresAssetPath),
      poisCsv: await rootBundle.loadString(poisAssetPath),
      referenciasCsv: await rootBundle.loadString(referenciasAssetPath),
    );
  }
}
