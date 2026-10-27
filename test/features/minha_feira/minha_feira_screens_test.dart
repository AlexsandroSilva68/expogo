import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/minha_feira/favoritos_screen.dart';
import 'package:expogo/features/minha_feira/gastos_screen.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/minha_feira/visitas_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Minha feira: favoritos, visitas e gastos sobre o armazenamento local
/// real (SQLite em memória nos testes).
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const cincoL = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP094',
    name: '5L TREVISAN',
    category: 'Decoração',
  );
  const bestKaza = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP198',
    name: 'BEST KAZA',
  );
  const praca = SavedPlace(
    kind: SavedPlaceKind.poi,
    id: 'POI002',
    name: 'Praça de Alimentação',
  );

  Future<MinhaFeiraStore> store(WidgetTester tester) async {
    final s = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
    );
    await tester.runAsync(() async {
      await s.load();
      await s.toggleFavorite(cincoL);
      await s.toggleFavorite(praca);
      await s.addVisit(cincoL);
      await s.addVisit(bestKaza);
      await s.setVisited('EXP198', true);
      await s.setBudget(50000);
      await s.addExpense(valueCents: 8000, expositor: cincoL);
      await s.addExpense(valueCents: 3500, description: 'Alimentação');
    });
    addTearDown(() => tester.runAsync(s.close));
    return s;
  }

  Widget app(Widget home, MinhaFeiraStore s) => MaterialApp(
    theme: ExpoGoTheme.light(),
    builder: (context, child) =>
        ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
    home: home,
  );

  final controller = NavigationSessionController();

  testWidgets('Minha feira: três entradas e o resumo real', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532); // celular ~390x844
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = await store(tester);
    await tester.pumpWidget(app(MinhaFeiraScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('Minha feira'), findsOneWidget);
    expect(find.text('Organize sua visita à feira'), findsOneWidget);
    expect(find.text('Favoritos'), findsWidgets);
    expect(find.text('Minhas visitas'), findsOneWidget);
    expect(find.text('Meus gastos'), findsOneWidget);
    expect(find.text('Resumo da sua visita'), findsOneWidget);
    expect(find.text('Planejados'), findsOneWidget);
    expect(find.text('Visitados'), findsOneWidget);
    expect(find.text('2'), findsOneWidget, reason: '2 favoritos');
    expect(find.text('1'), findsNWidgets(2), reason: '1 planejado, 1 visitado');
  });

  testWidgets('Meus favoritos: filtros Todos / Expositores / Pontos de '
      'interesse', (tester) async {
    final s = await store(tester);
    await tester.pumpWidget(app(FavoritosScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('5L TREVISAN'), findsOneWidget);
    // Categoria, sem o código interno do expositor (F5.2).
    expect(find.text('Decoração'), findsOneWidget);
    expect(find.textContaining('EXP094'), findsNothing);
    expect(find.text('Praça de Alimentação'), findsOneWidget);

    await tester.tap(find.text('Pontos de interesse'));
    await tester.pumpAndSettle();
    expect(find.text('5L TREVISAN'), findsNothing);
    expect(find.text('Praça de Alimentação'), findsOneWidget);
  });

  testWidgets('Minhas visitas: planejados e visitados, sem "otimizar ordem"', (
    tester,
  ) async {
    final s = await store(tester);
    await tester.pumpWidget(app(VisitasScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('Planejados (1)'), findsOneWidget);
    expect(find.text('Visitados (1)'), findsOneWidget);
    expect(find.text('5L TREVISAN'), findsOneWidget);
    expect(find.text('BEST KAZA'), findsNothing);
    expect(find.textContaining('Otimizar'), findsNothing);
    expect(find.text('Adicionar expositor'), findsOneWidget);

    await tester.tap(find.text('Visitados (1)'));
    await tester.pumpAndSettle();
    expect(find.text('BEST KAZA'), findsOneWidget);
    expect(find.text('5L TREVISAN'), findsNothing);
  });

  testWidgets('Meus gastos: orçamento, gasto, restante e registros', (
    tester,
  ) async {
    final s = await store(tester);
    await tester.pumpWidget(app(GastosScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text(r'R$ 500,00'), findsOneWidget);
    expect(find.text(r'R$ 115,00'), findsOneWidget);
    expect(find.text(r'R$ 385,00'), findsOneWidget);
    expect(find.text('5L TREVISAN'), findsOneWidget);
    expect(find.text(r'R$ 80,00'), findsOneWidget);
    expect(find.text('Alimentação'), findsOneWidget);
    expect(find.text(r'R$ 35,00'), findsOneWidget);
    expect(find.text('Adicionar gasto'), findsOneWidget);
  });

  testWidgets('Meus gastos: o gasto de expositor já cadastrado mostra só o '
      'nome; o código continua sendo o vínculo (F5.2)', (tester) async {
    final s = await store(tester);
    await tester.pumpWidget(app(GastosScreen(controller: controller), s));
    await tester.pumpAndSettle();

    // O item da lista (`_ExpenseTile`) exibia `EXP094` abaixo do nome.
    expect(find.text('5L TREVISAN'), findsOneWidget);
    expect(find.textContaining('EXP094'), findsNothing);
    expect(find.textContaining(RegExp(r'EXP\d')), findsNothing);

    // O vínculo do registro com o expositor não mudou.
    final doExpositor = s.expenses.singleWhere((e) => e.expositor != null);
    expect(doExpositor.expositor!.id, 'EXP094');
    expect(doExpositor.expositor!.name, '5L TREVISAN');
    expect(doExpositor.valueCents, 8000);
  });

  testWidgets('Minhas visitas: nenhum código de expositor na lista', (
    tester,
  ) async {
    final s = await store(tester);
    await tester.pumpWidget(app(VisitasScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('5L TREVISAN'), findsOneWidget);
    expect(find.textContaining(RegExp(r'EXP\d')), findsNothing);
  });
}
