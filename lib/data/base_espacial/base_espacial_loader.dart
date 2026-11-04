import 'dart:convert' show utf8;

import 'dart:typed_data' show Uint8List;

import 'package:crypto/crypto.dart' show sha256;

import '../../domain/spatial/spatial_coordinate_transform.dart';
import '../package/package_source.dart';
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

  /// Traçado físico por id de aresta (M3.2.3A), já **ordenado** por
  /// `ordem`, em coordenada de imagem. Vazio quando nenhuma aresta tem
  /// traçado — o caso atual da base.
  final Map<String, List<BaseEspacialEdgeGeometryRow>> edgeGeometry;

  /// Ids de `arestas_geometria.csv` que não existem em `arestas.csv`.
  /// Traçado de aresta inexistente reprova a base — nunca é descartado.
  final List<String> edgeGeometryComArestaInexistente;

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
    this.edgeGeometry = const {},
    this.edgeGeometryComArestaInexistente = const [],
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
      edgeGeometryComArestaInexistente.isEmpty &&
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
///
/// Os bytes vêm de [source], a origem do pacote espacial (ADR-F53-001,
/// Fase 2); hoje, o pacote embutido no APK. Mesmos arquivos, mesmos bytes e
/// mesma ordem de antes: o fingerprint e a importação não mudam.
class BaseEspacialLoader {
  final BaseEspacialParser parser;
  final BaseEspacialValidator validator;
  final PackageSource source;

  const BaseEspacialLoader({
    this.parser = const BaseEspacialParser(),
    this.validator = const BaseEspacialValidator(),
    this.source = const BundledPackageSource(),
  });

  /// Bytes de um arquivo do pacote; ausente é erro (a base precisa dos seis
  /// CSVs, como antes com o `rootBundle`).
  Future<Uint8List> _bytes(String path) async {
    final bytes = await source.read(path);
    if (bytes == null) {
      throw StateError('Arquivo da base espacial ausente do pacote: $path');
    }
    return bytes;
  }

  Future<String> _text(String path) async => utf8.decode(await _bytes(path));

  static const String nodesAssetPath = 'assets/base_espacial/nos.csv';
  static const String edgesAssetPath = 'assets/base_espacial/arestas.csv';
  static const String expositoresAssetPath =
      'assets/base_espacial/expositores.csv';
  static const String poisAssetPath = 'assets/base_espacial/pois.csv';
  static const String referenciasAssetPath =
      'assets/base_espacial/referencias_ponto.csv';
  static const String edgeGeometryAssetPath =
      'assets/base_espacial/arestas_geometria.csv';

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
    String? edgeGeometryCsv,
  }) {
    final nodeResult = parser.parseNodes(nodesCsv);
    final edgeResult = parser.parseEdges(edgesCsv);
    final geometryResult = edgeGeometryCsv == null
        ? null
        : parser.parseEdgeGeometry(edgeGeometryCsv);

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
      ...?geometryResult?.errors,
    ];

    final report = validator.validate(
      nodes: nodeResult.rows,
      edges: edgeResult.rows,
      parseErrors: parseErrors,
    );

    // A transformação precisa de pelo menos um nó. Base vazia já reprova na
    // validação acima; aqui evita-se apenas quebrar antes de poder reportar.
    //
    // Derivada **só dos nós**: um ponto de traçado de aresta nunca desloca o
    // eixo de reflexão (M3.2.3A).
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

    // Traçado físico: agrupado por aresta e ordenado por `ordem`. Aresta
    // inexistente reprova; nada é descartado em silêncio.
    final edgeIds = {for (final edge in edgeResult.rows) edge.id};
    final edgeGeometry = <String, List<BaseEspacialEdgeGeometryRow>>{};
    final orphanIds = <String>{};
    for (final row in geometryResult?.rows ??
        const <BaseEspacialEdgeGeometryRow>[]) {
      if (!edgeIds.contains(row.idAresta)) {
        orphanIds.add(row.idAresta);
        continue;
      }
      edgeGeometry.putIfAbsent(row.idAresta, () => []).add(row);
    }
    for (final points in edgeGeometry.values) {
      points.sort((a, b) => a.ordem.compareTo(b.ordem));
    }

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
      edgeGeometry: {
        for (final entry in edgeGeometry.entries)
          entry.key: List.unmodifiable(entry.value),
      },
      edgeGeometryComArestaInexistente: orphanIds.toList()..sort(),
    );
  }

  /// Caminho de runtime: lê os seis CSVs do pacote ([source]).
  Future<BaseEspacialLoadResult> loadFromAssets() async {
    return loadFromContents(
      nodesCsv: await _text(nodesAssetPath),
      edgesCsv: await _text(edgesAssetPath),
      expositoresCsv: await _text(expositoresAssetPath),
      poisCsv: await _text(poisAssetPath),
      referenciasCsv: await _text(referenciasAssetPath),
      edgeGeometryCsv: await _text(edgeGeometryAssetPath),
    );
  }

  /// Ordem canônica dos cinco CSVs da base espacial — fixa e explícita,
  /// nunca dependente de listagem de filesystem ou de ordem de `Map`. É o
  /// que dá determinismo ao fingerprint: os mesmos cinco arquivos sempre
  /// entram na mesma ordem em [computeAssetsFingerprint].
  static const List<String> canonicalAssetOrder = [
    nodesAssetPath,
    edgesAssetPath,
    expositoresAssetPath,
    poisAssetPath,
    referenciasAssetPath,
    // M3.2.3A: o traçado das arestas faz parte do conteúdo da base — mudar
    // o traçado precisa disparar a reimportação, como mudar um nó.
    edgeGeometryAssetPath,
  ];

  /// Fingerprint SHA-256 determinístico dos cinco CSVs **hoje empacotados
  /// no app** — identidade de *conteúdo* do dataset.
  ///
  /// Existe para resolver uma lacuna que `GraphRepository.readMaxImageY()
  /// != null` não cobre: esse método só prova que alguma base real foi
  /// importada alguma vez, nunca que é a base atualmente empacotada — um
  /// app atualizado com CSVs regenerados, sem bump de
  /// `AppDatabase.schemaVersion`, continuaria servindo silenciosamente o
  /// dataset antigo. `schemaVersion` continua representando só a
  /// *estrutura* das tabelas; este fingerprint é quem representa o
  /// *conteúdo* da base.
  ///
  /// Não normaliza os bytes lidos — qualquer alteração no asset muda o
  /// resultado. Ler bytes brutos (e não o texto decodificado) evita
  /// depender de uma suposição sobre a reversibilidade da decodificação
  /// UTF-8 usada por [loadFromAssets]. Cobre só os seis CSVs (o manifesto
  /// entra no fingerprint na Fase 3).
  Future<String> computeAssetsFingerprint() async {
    final files = <(String, List<int>)>[];
    for (final path in canonicalAssetOrder) {
      files.add((path, await _bytes(path)));
    }
    return fingerprintOf(files);
  }

  /// Combina nome canônico + tamanho + bytes de cada entrada, nessa ordem,
  /// antes de aplicar SHA-256 — puro e testável sem tocar em asset bundle
  /// nenhum.
  ///
  /// O tamanho embutido antes de cada nome e de cada conteúdo torna a
  /// concatenação inequívoca: sem ele, dividir os mesmos bytes totais de
  /// forma diferente entre "arquivos" (ex.: `"ab"+"cd"` vs. `"a"+"bcd"`)
  /// produziria a mesma sequência de entrada e, portanto, o mesmo
  /// fingerprint por acidente.
  static String fingerprintOf(
    List<(String, List<int>)> filesInCanonicalOrder,
  ) {
    final input = <int>[];
    for (final (path, bytes) in filesInCanonicalOrder) {
      final nameBytes = utf8.encode(path);
      input
        ..addAll(_bigEndianLength(nameBytes.length))
        ..addAll(nameBytes)
        ..addAll(_bigEndianLength(bytes.length))
        ..addAll(bytes);
    }
    return sha256.convert(input).toString();
  }

  static List<int> _bigEndianLength(int value) => [
        (value >> 24) & 0xFF,
        (value >> 16) & 0xFF,
        (value >> 8) & 0xFF,
        value & 0xFF,
      ];
}
