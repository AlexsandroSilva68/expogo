import 'package:sqflite/sqflite.dart';

import '../../domain/graph/graph_edge.dart';
import '../../domain/graph/graph_node.dart';
import '../../domain/graph/navigable_graph.dart';

/// Lê e escreve o grafo navegável no SQLite, retornando/recebendo os
/// mesmos tipos de domínio do Módulo 1 (`GraphNode`, `GraphEdge`,
/// `NavigableGraph`) — o A* não sabe, nem precisa saber, que os dados vêm
/// do banco.
class GraphRepository {
  final Database _db;

  const GraphRepository(this._db);

  Future<void> insertNode(GraphNode node) {
    return _db.insert('nodes', {
      'id': node.id,
      'nome': node.name,
      'tipo': node.type.name,
      'x': node.x,
      'y': node.y,
    });
  }

  /// Insere uma aresta. `ativo` representa apenas bloqueio *temporário* de
  /// uma conexão fisicamente existente (RF07.1) — uma conexão que não
  /// existe fisicamente nunca deve virar uma linha aqui, ativa ou não.
  Future<void> insertEdge(GraphEdge edge, {bool ativo = true}) {
    return _db.insert('edges', {
      'node_a_id': edge.nodeAId,
      'node_b_id': edge.nodeBId,
      'distancia_metros': edge.distanceMeters,
      'ativo': ativo ? 1 : 0,
    });
  }

  /// Reconstrói o [NavigableGraph] a partir do banco.
  ///
  /// Arestas com `ativo = false` são excluídas — o A* nunca deve recebê-las
  /// (RF16.4 / bloqueio temporário não é ausência física de conexão, mas
  /// também não deve ser usada para rotear enquanto bloqueada).
  Future<NavigableGraph> loadGraph() async {
    final nodeRows = await _db.query('nodes');
    final edgeRows = await _db.query('edges', where: 'ativo = ?', whereArgs: [1]);

    return NavigableGraph(
      nodes: nodeRows.map(_nodeFromRow).toList(),
      edges: edgeRows.map(_edgeFromRow).toList(),
    );
  }

  GraphNode _nodeFromRow(Map<String, Object?> row) => GraphNode(
    id: row['id'] as String,
    name: row['nome'] as String,
    x: (row['x'] as num).toDouble(),
    y: (row['y'] as num).toDouble(),
    type: GraphNodeType.values.byName(row['tipo'] as String),
  );

  GraphEdge _edgeFromRow(Map<String, Object?> row) => GraphEdge(
    nodeAId: row['node_a_id'] as String,
    nodeBId: row['node_b_id'] as String,
    distanceMeters: (row['distancia_metros'] as num).toDouble(),
  );
}
