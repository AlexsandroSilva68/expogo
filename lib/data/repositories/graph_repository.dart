import 'package:sqflite/sqflite.dart';

import '../../domain/graph/graph_edge.dart';
import '../../domain/graph/graph_edge_type.dart';
import '../../domain/graph/graph_node.dart';
import '../../domain/graph/navigable_graph.dart';

/// Lê e escreve o grafo navegável no SQLite, retornando/recebendo os
/// mesmos tipos de domínio do Módulo 1 (`GraphNode`, `GraphEdge`,
/// `NavigableGraph`) — o roteamento não sabe, nem precisa saber, que os
/// dados vêm do banco.
///
/// **Esta é a única porta de entrada do grafo no domínio.** Os DTOs da
/// importação (`BaseEspacialNodeRow`/`BaseEspacialEdgeRow`) vivem só entre
/// o CSV e o SQLite e nunca chegam até aqui — não existe uma segunda
/// representação paralela do grafo.
///
/// As coordenadas em `nodes.x/y` são **coordenada de domínio** (+y para
/// cima, decisão D1). A volta para coordenada de imagem é feita pela
/// `SpatialCoordinateTransform`, usando o `maxImageY` guardado em
/// [readMaxImageY].
class GraphRepository {
  final Database _db;

  const GraphRepository(this._db);

  static const String maxImageYKey = 'max_image_y';

  /// Fingerprint SHA-256 do conteúdo dos cinco CSVs da base espacial
  /// (`BaseEspacialLoader.computeAssetsFingerprint`). Diferente de
  /// [maxImageYKey] — que só prova que *alguma* base real foi importada
  /// alguma vez — esta chave identifica *qual* dataset está importado, e
  /// é o sinal correto de freshness usado pelo boot (Fase 4.1). Ausente em
  /// bancos criados antes desta chave existir.
  static const String datasetFingerprintKey = 'dataset_fingerprint';

  Future<void> insertNode(
    GraphNode node, {
    String? zona,
    String? modeloWc,
    String? rua,
    String? avenida,
    String? idExpositor,
    String? lado,
  }) {
    return _db.insert('nodes', {
      'id': node.id,
      'nome': node.name,
      'tipo': node.type.name,
      'x': node.x,
      'y': node.y,
      'zona': zona,
      'modelo_wc': modeloWc,
      'rua': rua,
      'avenida': avenida,
      'id_expositor': idExpositor,
      'lado': lado,
    });
  }

  /// Insere uma aresta. `ativo` representa apenas bloqueio *temporário* de
  /// uma conexão fisicamente existente (RF07.1) — uma conexão que não
  /// existe fisicamente nunca deve virar uma linha aqui, ativa ou não.
  Future<void> insertEdge(GraphEdge edge, {bool ativo = true}) {
    return _db.insert('edges', edgeToRow(edge, ativo: ativo));
  }

  /// Linha de `edges` correspondente a [edge]. Exposto para que a
  /// importação em lote monte as mesmas colunas sem duplicar o mapeamento.
  static Map<String, Object?> edgeToRow(GraphEdge edge, {bool ativo = true}) => {
        'id_aresta': edge.id,
        'node_a_id': edge.nodeAId,
        'node_b_id': edge.nodeBId,
        'peso': edge.weight,
        'tipo': edge.type.name,
        'via': edge.via,
        'sentido': edge.direction.name,
        'ativo': ativo ? 1 : 0,
      };

  /// Linha de `nodes` correspondente a [node] mais os atributos de origem.
  static Map<String, Object?> nodeToRow(
    GraphNode node, {
    String? zona,
    String? modeloWc,
    String? rua,
    String? avenida,
    String? idExpositor,
    String? lado,
  }) =>
      {
        'id': node.id,
        'nome': node.name,
        'tipo': node.type.name,
        'x': node.x,
        'y': node.y,
        'zona': zona,
        'modelo_wc': modeloWc,
        'rua': rua,
        'avenida': avenida,
        'id_expositor': idExpositor,
        'lado': lado,
      };

  /// Guarda o `maxImageY` da base importada — sem ele a conversão de volta
  /// para coordenada de imagem seria irreversível (decisão D1).
  Future<void> writeMaxImageY(double maxImageY) {
    return _db.insert(
      'base_metadata',
      {'chave': maxImageYKey, 'valor': maxImageY.toString()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Lê o `maxImageY` persistido, ou `null` se nenhuma base foi importada.
  Future<double?> readMaxImageY() async {
    final rows = await _db.query(
      'base_metadata',
      where: 'chave = ?',
      whereArgs: [maxImageYKey],
    );
    if (rows.isEmpty) return null;
    return double.tryParse(rows.first['valor'] as String);
  }

  /// Lê o `dataset_fingerprint` persistido, ou `null` se nenhuma
  /// importação gravou um (banco novo, ou banco criado antes desta chave
  /// existir — ver [datasetFingerprintKey]).
  Future<String?> readDatasetFingerprint() async {
    final rows = await _db.query(
      'base_metadata',
      where: 'chave = ?',
      whereArgs: [datasetFingerprintKey],
    );
    if (rows.isEmpty) return null;
    return rows.first['valor'] as String;
  }

  /// Reconstrói o [NavigableGraph] a partir do banco.
  ///
  /// Arestas com `ativo = false` são excluídas — o roteamento nunca deve
  /// recebê-las (bloqueio temporário não é ausência física de conexão, mas
  /// também não deve ser usada para rotear enquanto bloqueada).
  Future<NavigableGraph> loadGraph() async {
    final nodeRows = await _db.query('nodes');
    final edgeRows = await _db.query('edges', where: 'ativo = ?', whereArgs: [1]);

    // Traçado físico (M3.2.3A), associado à aresta **exata** pelo id — nunca
    // pelo par de nós, que não distingue arestas paralelas.
    final geometryRows = await _db.query(
      'edge_geometry',
      orderBy: 'edge_id, seq',
    );
    final geometryByEdge = <String, List<EdgeGeometryPoint>>{};
    for (final row in geometryRows) {
      geometryByEdge.putIfAbsent(row['edge_id'] as String, () => []).add(
            EdgeGeometryPoint(
              (row['x'] as num).toDouble(),
              (row['y'] as num).toDouble(),
            ),
          );
    }

    return NavigableGraph(
      nodes: nodeRows.map(nodeFromRow).toList(),
      edges: [
        for (final row in edgeRows)
          edgeFromRow(
            row,
            geometry: geometryByEdge[row['id_aresta'] as String?] ?? const [],
          ),
      ],
    );
  }

  /// Atributos de origem de um nó que não fazem parte do modelo de domínio
  /// do grafo, mas foram preservados na importação (decisão D2).
  Future<Map<String, Object?>?> readNodeAttributes(String nodeId) async {
    final rows = await _db.query('nodes', where: 'id = ?', whereArgs: [nodeId]);
    return rows.isEmpty ? null : rows.first;
  }

  static GraphNode nodeFromRow(Map<String, Object?> row) => GraphNode(
        id: row['id'] as String,
        name: row['nome'] as String,
        x: (row['x'] as num).toDouble(),
        y: (row['y'] as num).toDouble(),
        type: GraphNodeType.values.byName(row['tipo'] as String),
        // Propaga a classificação cadastral do banheiro para o domínio. A
        // coluna já existia desde o schema v2; só não chegava até aqui.
        wcLayout: WcLayout.fromCsv(row['modelo_wc'] as String?),
        // Mesmo caso de `rua`/`avenida`: colunas persistidas desde o v2,
        // agora propagadas para que a orientação por referências use campo
        // estruturado em vez de texto de rótulo.
        rua: row['rua'] as String?,
        avenida: row['avenida'] as String?,
      );

  static GraphEdge edgeFromRow(
    Map<String, Object?> row, {
    List<EdgeGeometryPoint> geometry = const [],
  }) =>
      GraphEdge(
        id: row['id_aresta'] as String?,
        nodeAId: row['node_a_id'] as String,
        nodeBId: row['node_b_id'] as String,
        weight: (row['peso'] as num).toDouble(),
        type: GraphEdgeType.values.byName(row['tipo'] as String),
        via: row['via'] as String?,
        direction:
            GraphEdgeDirection.values.byName(row['sentido'] as String),
        geometry: List.unmodifiable(geometry),
      );
}
