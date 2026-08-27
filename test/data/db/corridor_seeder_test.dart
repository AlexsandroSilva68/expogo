import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/db/corridor_seeder.dart';
import 'package:expogo/data/fixtures/sample_corridor_graph.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;

  setUp(() async {
    db = await AppDatabase.open(inMemoryDatabasePath);
  });

  tearDown(() async {
    await db.close();
  });

  test('seed é idempotente: rodar duas vezes não duplica linhas', () async {
    final seeder = CorridorSeeder(db);
    final expectedNodeCount = SampleCorridorGraph.build().nodes.length;
    final expectedEdgeCount = SampleCorridorGraph.build().edges.length;

    await seeder.seedIfEmpty();
    await seeder.seedIfEmpty();

    Future<int> count(String table) async {
      final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
      return rows.first['c'] as int;
    }

    expect(await count('nodes'), expectedNodeCount);
    expect(await count('edges'), expectedEdgeCount);
    expect(await count('expositores'), 2);
    expect(await count('categorias'), 1);
    expect(await count('expositor_categorias'), 1);
  });
}
