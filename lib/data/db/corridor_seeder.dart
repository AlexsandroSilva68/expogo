import 'package:sqflite/sqflite.dart';

import '../../domain/catalog/categoria.dart';
import '../../domain/catalog/expositor.dart';
import '../fixtures/sample_corridor_graph.dart';
import '../repositories/expositor_repository.dart';
import '../repositories/graph_repository.dart';

/// Popula o banco com o grafo de exemplo do Módulo 1
/// ([SampleCorridorGraph]) e alguns expositores/categorias de exemplo.
///
/// Idempotente: só popula quando a tabela `nodes` está vazia — rodar mais
/// de uma vez não duplica dados.
class CorridorSeeder {
  final Database _db;

  const CorridorSeeder(this._db);

  static const String categoriaModaId = 'categoria_moda';
  static const String expositor12Id = 'expositor_12';
  static const String expositor45Id = 'expositor_45';

  Future<void> seedIfEmpty() async {
    final count = Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM nodes'));
    if ((count ?? 0) > 0) {
      return;
    }

    final graphRepository = GraphRepository(_db);
    final expositorRepository = ExpositorRepository(_db);
    final graph = SampleCorridorGraph.build();

    for (final node in graph.nodes) {
      await graphRepository.insertNode(node);
    }
    for (final edge in graph.edges) {
      await graphRepository.insertEdge(edge);
    }

    await expositorRepository.insertCategoria(
      const Categoria(id: categoriaModaId, name: 'Moda'),
    );
    await expositorRepository.insertExpositor(
      const Expositor(
        id: expositor12Id,
        name: 'Expositor 12',
        accessNodeId: SampleCorridorGraph.acessoExpositor12Id,
      ),
    );
    await expositorRepository.insertExpositor(
      const Expositor(
        id: expositor45Id,
        name: 'Expositor 45',
        accessNodeId: SampleCorridorGraph.acessoExpositor45Id,
      ),
    );
    await expositorRepository.associarCategoria(expositor12Id, categoriaModaId);
  }
}
