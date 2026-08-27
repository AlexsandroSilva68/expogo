import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/expositor_repository.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/catalog/expositor.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late ExpositorRepository repository;

  setUp(() async {
    db = await AppDatabase.open(inMemoryDatabasePath);
    repository = ExpositorRepository(db);

    // O nó de acesso precisa existir antes do expositor, por causa da
    // chave estrangeira em node_acesso_id.
    await GraphRepository(db).insertNode(
      const GraphNode(
        id: 'acesso_1',
        name: 'Acesso Expositor 1',
        x: 0,
        y: 0,
        type: GraphNodeType.exhibitorAccess,
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('round-trip: expositor inserido é recuperado com os mesmos dados', () async {
    const expositor = Expositor(
      id: 'expositor_1',
      name: 'Loja de Roupas XYZ',
      accessNodeId: 'acesso_1',
    );

    await repository.insertExpositor(expositor);
    final all = await repository.all();

    expect(all, [expositor]);
  });

  test('busca expositor por nome (parcial), suporte a RF05', () async {
    await repository.insertExpositor(
      const Expositor(id: 'e1', name: 'Loja de Roupas XYZ', accessNodeId: 'acesso_1'),
    );
    await repository.insertExpositor(
      const Expositor(id: 'e2', name: 'Padaria Central', accessNodeId: 'acesso_1'),
    );

    final results = await repository.searchByName('Roupas');

    expect(results.map((e) => e.id), ['e1']);
  });

  test(
    'recusa expositor referenciando node_acesso_id inexistente (chaves estrangeiras)',
    () async {
      expect(
        () => repository.insertExpositor(
          const Expositor(id: 'e1', name: 'X', accessNodeId: 'nao_existe'),
        ),
        throwsA(isA<DatabaseException>()),
      );
    },
  );
}
