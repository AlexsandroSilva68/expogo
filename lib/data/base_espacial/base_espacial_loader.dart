import 'package:flutter/services.dart' show rootBundle;

import '../../domain/spatial/spatial_coordinate_transform.dart';
import 'base_espacial_parse_error.dart';
import 'base_espacial_parser.dart';
import 'base_espacial_rows.dart';
import 'base_espacial_validation.dart';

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

  /// Derivada do maior `y` de imagem presente na base — nunca de um valor
  /// fixo em código, que deslocaria o grafo se a planta mudasse.
  final SpatialCoordinateTransform transform;

  final BaseEspacialValidationReport report;

  const BaseEspacialLoadResult({
    required this.nodes,
    required this.edges,
    required this.transform,
    required this.report,
  });

  bool get isValid => report.isValid;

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

  /// Interpreta e valida a base a partir do conteúdo dos dois CSVs.
  BaseEspacialLoadResult loadFromContents({
    required String nodesCsv,
    required String edgesCsv,
  }) {
    final nodeResult = parser.parseNodes(nodesCsv);
    final edgeResult = parser.parseEdges(edgesCsv);

    final parseErrors = <BaseEspacialParseError>[
      ...nodeResult.errors,
      ...edgeResult.errors,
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

    return BaseEspacialLoadResult(
      nodes: nodeResult.rows,
      edges: edgeResult.rows,
      transform: transform,
      report: report,
    );
  }

  /// Caminho de runtime: lê os CSVs declarados em `pubspec.yaml`.
  Future<BaseEspacialLoadResult> loadFromAssets() async {
    final nodesCsv = await rootBundle.loadString(nodesAssetPath);
    final edgesCsv = await rootBundle.loadString(edgesAssetPath);
    return loadFromContents(nodesCsv: nodesCsv, edgesCsv: edgesCsv);
  }
}
