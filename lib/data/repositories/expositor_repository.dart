import 'package:sqflite/sqflite.dart';

import '../../domain/catalog/categoria.dart';
import '../../domain/catalog/expositor.dart';

/// Lê e escreve expositores e categorias no SQLite.
class ExpositorRepository {
  final Database _db;

  const ExpositorRepository(this._db);

  Future<void> insertExpositor(Expositor expositor) {
    return _db.insert('expositores', {
      'id': expositor.id,
      'nome': expositor.name,
      'node_acesso_id': expositor.accessNodeId,
    });
  }

  Future<void> insertCategoria(Categoria categoria) {
    return _db.insert('categorias', {'id': categoria.id, 'nome': categoria.name});
  }

  Future<void> associarCategoria(String expositorId, String categoriaId) {
    return _db.insert('expositor_categorias', {
      'expositor_id': expositorId,
      'categoria_id': categoriaId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<Expositor>> all() async {
    final rows = await _db.query('expositores');
    return rows.map(_expositorFromRow).toList();
  }

  /// Busca por nome, inclusive parcial (suporte a RF05).
  Future<List<Expositor>> searchByName(String query) async {
    final rows = await _db.query(
      'expositores',
      where: 'nome LIKE ?',
      whereArgs: ['%$query%'],
    );
    return rows.map(_expositorFromRow).toList();
  }

  Expositor _expositorFromRow(Map<String, Object?> row) => Expositor(
    id: row['id'] as String,
    name: row['nome'] as String,
    accessNodeId: row['node_acesso_id'] as String,
  );
}
