import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/db/corridor_seeder.dart';
import 'package:expogo/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    // `databaseFactoryFfi` roda cada operação numa isolate à parte, o que
    // trava dentro da zona de tempo "fake" que `testWidgets`/`pumpAndSettle`
    // usa. `NoIsolate` evita isso, rodando tudo na isolate do teste.
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  testWidgets('ExpoGoApp carrega o grafo do SQLite e calcula um caminho', (
    WidgetTester tester,
  ) async {
    final database = await AppDatabase.open(inMemoryDatabasePath);
    await CorridorSeeder(database).seedIfEmpty();
    addTearDown(database.close);

    await tester.pumpWidget(ExpoGoApp(database: database));
    await tester.pumpAndSettle();

    expect(find.text('ExpoGo — Teste de rota (Módulo 1)'), findsOneWidget);

    await tester.tap(find.text('Calcular rota'));
    await tester.pump();

    // A tela não exibe mais distância em metros: o custo da rota é peso
    // relativo de planta (CLAUDE.md §7.1). O que prova que a rota foi
    // calculada é o caminho listado.
    expect(find.textContaining('Caminho ('), findsOneWidget);
    expect(find.byType(ListTile), findsWidgets);
  });
}
