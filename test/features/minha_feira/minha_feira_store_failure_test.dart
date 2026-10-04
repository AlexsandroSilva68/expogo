import 'dart:async';
import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/common/favorite_button.dart';
import 'package:expogo/features/minha_feira/gastos_screen.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/minha_feira/visitas_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// N01 — uma gravação de "Minha feira" que falha **não** escapa como erro
/// assíncrono não tratado: o visitante vê uma mensagem simples e a tela
/// continua mostrando o que de fato está gravado.
///
/// O `testWidgets` reprova o teste em qualquer exceção não tratada — é o
/// que provava o defeito antes da correção.
void main() {
  setUpAll(sqfliteFfiInit);

  const indisponivel =
      'Não foi possível acessar os dados da sua feira. Tente novamente.';
  const naoSalvou = 'Não foi possível salvar a alteração. Tente novamente.';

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

  final controller = NavigationSessionController();

  Widget app(Widget home, MinhaFeiraStore s) => MaterialApp(
    theme: ExpoGoTheme.light(),
    builder: (context, child) =>
        ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
    home: home,
  );

  void telaDeCelular(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// Deixa o banco (assíncrono de verdade) responder até [pronto] — espera
  /// por **condição**, com limite, não por um tempo fixo.
  Future<void> aguardar(
    WidgetTester tester,
    bool Function() pronto,
    String motivo,
  ) async {
    for (var i = 0; i < 400 && !pronto(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(pronto(), isTrue, reason: motivo);
  }

  /// Espera as gravações disparadas pela interface terminarem e desenha o
  /// resultado.
  Future<void> esperarGravacoes(WidgetTester tester, _SpyStore s) async {
    await aguardar(tester, () => s.pendentes == 0, 'gravação não terminou');
    await tester.pumpAndSettle();
  }

  /// Store real (SQLite em memória) já aberto, com [preparar] aplicado e
  /// com [falha] — um gatilho SQL — instalado depois: o banco passa a
  /// recusar aquela operação, como um disco cheio recusaria.
  Future<_SpyStore> storeQueRecusa(
    WidgetTester tester, {
    required Future<void> Function(MinhaFeiraStore) preparar,
    required String falha,
  }) async {
    late Database db;
    final s = _SpyStore(
      openDatabase: () async =>
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
    );
    await tester.runAsync(() async {
      await s.load();
      await preparar(s);
      await db.execute(falha);
    });
    // Fecha na zona do teste: depois dos toques, a fila do store vive
    // nela (e não na zona real do `runAsync`).
    addTearDown(() async {
      var fechado = false;
      unawaited(s.close().whenComplete(() => fechado = true));
      await aguardar(tester, () => fechado, 'o store não fechou');
    });
    return s;
  }

  testWidgets('cenário reproduzido: abertura pendente → Minha feira → Meus '
      'gastos → abertura falha → orçamento → Salvar: aviso, nada salvo, '
      'nenhuma exceção', (tester) async {
    telaDeCelular(tester);
    final gate = Completer<void>();
    final s = MinhaFeiraStore(
      openDatabase: () async {
        await gate.future;
        throw const FileSystemException('sem acesso ao armazenamento');
      },
    );
    addTearDown(s.dispose);
    unawaited(s.load());

    await tester.pumpWidget(app(MinhaFeiraScreen(controller: controller), s));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('minha-feira-gastos')));
    await tester.pumpAndSettle();
    expect(find.byType(GastosScreen), findsOneWidget);

    gate.complete(); // a abertura falha agora
    await tester.pumpAndSettle();
    expect(s.error, isNotNull);

    await tester.tap(find.byKey(const Key('gastos-editar-orcamento')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '500');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(find.text(indisponivel), findsOneWidget);
    expect(s.budgetCents, isNull);
    expect(find.text('Não definido'), findsOneWidget, reason: 'sem sucesso');
    expect(tester.takeException(), isNull);

    // Adicionar gasto, no mesmo estado: mesmo comportamento.
    await tester.tap(find.byKey(const Key('gastos-adicionar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outro'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Descrição (ex.: Alimentação)'),
      'Café',
    );
    await tester.enterText(find.byKey(const Key('gasto-valor')), '12,34');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar gasto'));
    await tester.pumpAndSettle();
    expect(find.text(indisponivel), findsOneWidget);
    expect(s.expenses, isEmpty);
    expect(find.text('Nenhum gasto registrado.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('N04: gasto GRAVADO, mas a tela não consegue reler: avisa que '
      'salvou — sem "não foi possível salvar", sem mandar repetir — e grava '
      'uma única vez', (tester) async {
    telaDeCelular(tester);
    late Database db;
    final s = _SpyStore(
      openDatabase: () async =>
          db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
    );
    await tester.runAsync(() async {
      await s.load();
      // A leitura de `preferencias` passa a falhar; gravar em `gastos`, não.
      for (final sql in [
        'ALTER TABLE preferencias RENAME TO preferencias_reais',
        'CREATE TABLE sumiu (chave TEXT, valor TEXT)',
        'CREATE VIEW preferencias AS SELECT chave, valor FROM sumiu',
        'DROP TABLE sumiu',
      ]) {
        await db.execute(sql);
      }
    });
    addTearDown(() async {
      var fechado = false;
      unawaited(s.close().whenComplete(() => fechado = true));
      await aguardar(tester, () => fechado, 'o store não fechou');
    });

    await tester.pumpWidget(app(GastosScreen(controller: controller), s));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gastos-adicionar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outro'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Descrição (ex.: Alimentação)'),
      'Café',
    );
    await tester.enterText(find.byKey(const Key('gasto-valor')), '12,34');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar gasto'));
    await tester.pump();
    await esperarGravacoes(tester, s);

    expect(
      find.text(
        'A alteração foi salva, mas não foi possível atualizar os dados na '
        'tela.',
      ),
      findsOneWidget,
    );
    expect(find.text(naoSalvou), findsNothing);
    expect(find.textContaining('Tente novamente'), findsNothing);
    expect(tester.takeException(), isNull);

    final gastos = await tester.runAsync(
      () => db.rawQuery('SELECT descricao, valor_centavos FROM gastos'),
    );
    expect(gastos, [
      {'descricao': 'Café', 'valor_centavos': 1234},
    ]);
  });

  testWidgets('favorito que o banco recusa: a estrela NÃO fica marcada e o '
      'visitante é avisado', (tester) async {
    final s = await storeQueRecusa(
      tester,
      preparar: (_) async {},
      falha:
          'CREATE TRIGGER f BEFORE INSERT ON favoritos '
          "BEGIN SELECT RAISE(ABORT, 'falha simulada'); END",
    );
    await tester.pumpWidget(
      app(const Scaffold(body: FavoriteButton(place: cincoL)), s),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);
    await tester.tap(find.byType(IconButton));
    await esperarGravacoes(tester, s);

    expect(find.text(naoSalvou), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);
    expect(s.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gasto removido com o gesto de arrastar, mas o banco recusa: '
      'o item volta à lista e o visitante é avisado', (tester) async {
    telaDeCelular(tester);
    final s = await storeQueRecusa(
      tester,
      preparar: (s) => s.addExpense(valueCents: 3500, description: 'Lanche'),
      falha:
          'CREATE TRIGGER f BEFORE DELETE ON gastos '
          "BEGIN SELECT RAISE(ABORT, 'falha simulada'); END",
    );
    await tester.pumpWidget(app(GastosScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('Lanche'), findsOneWidget);

    await tester.drag(find.text('Lanche'), const Offset(-600, 0));
    await tester.pump();
    await esperarGravacoes(tester, s);

    expect(find.text(naoSalvou), findsOneWidget);
    expect(find.text('Lanche'), findsOneWidget, reason: 'continua gravado');
    expect(s.expenses, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('visita marcada como visitada, mas o banco recusa: continua em '
      'planejados e o visitante é avisado', (tester) async {
    telaDeCelular(tester);
    final s = await storeQueRecusa(
      tester,
      preparar: (s) async {
        await s.addVisit(cincoL);
        await s.addVisit(bestKaza);
      },
      falha:
          'CREATE TRIGGER f BEFORE UPDATE ON visitas '
          "BEGIN SELECT RAISE(ABORT, 'falha simulada'); END",
    );
    await tester.pumpWidget(app(VisitasScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('Planejados (2)'), findsOneWidget);

    await tester.tap(find.byTooltip('Opções de 5L TREVISAN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marcar como visitado'));
    await tester.pump();
    await esperarGravacoes(tester, s);

    expect(find.text(naoSalvou), findsOneWidget);
    expect(find.text('Planejados (2)'), findsOneWidget);
    expect(find.text('Visitados (0)'), findsOneWidget);
    expect(s.planned.map((v) => v.place.id), ['EXP094', 'EXP198']);
    expect(tester.takeException(), isNull);
  });
}

/// O store real, contando as gravações em andamento — só para o teste saber
/// quando o banco (assíncrono de verdade) terminou de responder.
class _SpyStore extends MinhaFeiraStore {
  _SpyStore({required super.openDatabase});

  int pendentes = 0;

  Future<void> _conta(Future<void> Function() gravar) {
    pendentes++;
    return gravar().whenComplete(() => pendentes--);
  }

  @override
  Future<void> toggleFavorite(SavedPlace place) =>
      _conta(() => super.toggleFavorite(place));

  @override
  Future<void> removeExpense(int id) => _conta(() => super.removeExpense(id));

  @override
  Future<void> setVisited(String expositorId, bool visited) =>
      _conta(() => super.setVisited(expositorId, visited));

  @override
  Future<void> addExpense({
    required int valueCents,
    String? description,
    SavedPlace? expositor,
  }) => _conta(
    () => super.addExpense(
      valueCents: valueCents,
      description: description,
      expositor: expositor,
    ),
  );
}
