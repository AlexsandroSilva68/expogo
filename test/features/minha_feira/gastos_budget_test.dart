import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_colors.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/minha_feira/gastos_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// "Meus gastos": barra de orçamento por faixa, aviso dos 85% e confirmação
/// antes de ultrapassar 100% — sobre o armazenamento local real (SQLite em
/// memória). Orçamento de R$ 100,00 nos cenários de tela.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  // ======================================================================
  // Regras puras
  // ======================================================================

  group('budgetLevel', () {
    test('sem orçamento ou orçamento zero: nenhuma faixa (sem divisão)', () {
      expect(budgetLevel(5000, null), isNull);
      expect(budgetLevel(5000, 0), isNull);
      expect(budgetLevel(0, 0), isNull);
    });

    test('faixas nos limites exatos, em centavos', () {
      const b = 10000; // R$ 100,00
      expect(budgetLevel(0, b), BudgetLevel.ok);
      expect(budgetLevel(5999, b), BudgetLevel.ok);
      expect(budgetLevel(6000, b), BudgetLevel.attention); // 60%
      expect(budgetLevel(8499, b), BudgetLevel.attention);
      expect(budgetLevel(8500, b), BudgetLevel.critical); // 85%
      expect(budgetLevel(10000, b), BudgetLevel.critical); // 100%
      expect(budgetLevel(10001, b), BudgetLevel.exceeded);
      // Orçamento que não divide redondo: 85% de R$ 0,07 é 5,95 centavos.
      expect(budgetLevel(5, 7), BudgetLevel.attention);
      expect(budgetLevel(6, 7), BudgetLevel.critical);
    });

    test('cores: verde, amarelo, vermelho e vermelho-escuro', () {
      expect(budgetLevelColor(BudgetLevel.ok), ExpoGoColors.success);
      expect(budgetLevelColor(BudgetLevel.attention), ExpoGoColors.warning);
      expect(budgetLevelColor(BudgetLevel.critical), ExpoGoColors.error);
      final escuro = budgetLevelColor(BudgetLevel.exceeded);
      expect(escuro, isNot(ExpoGoColors.error));
      expect(
        escuro.computeLuminance(),
        lessThan(ExpoGoColors.error.computeLuminance()),
      );
    });
  });

  // ======================================================================
  // Tela
  // ======================================================================

  Future<MinhaFeiraStore> store(
    WidgetTester tester, {
    int? budget = 10000,
    List<int> gastos = const [],
  }) async {
    // Banco em memória **próprio** de cada store (sem instância única):
    // nada se acumula nem é fechado entre cenários.
    final s = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      ),
    );
    await tester.runAsync(() async {
      await s.load();
      await s.setBudget(budget);
      for (final g in gastos) {
        await s.addExpense(valueCents: g, description: 'Alimentação');
      }
    });
    // Gravações disparadas pela tela encadeiam a fila do armazenamento na
    // zona de tempo simulado: o fechamento só termina com quadros
    // bombeados, então ele é conduzido aqui, quadro a quadro.
    addTearDown(() async {
      var fechado = false;
      s.close().then((_) => fechado = true);
      for (var i = 0; i < 40 && !fechado; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      expect(fechado, isTrue, reason: 'o armazenamento fechou');
    });
    return s;
  }

  Future<void> abrir(WidgetTester tester, MinhaFeiraStore s) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        builder: (context, child) =>
            ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
        home: GastosScreen(controller: NavigationSessionController()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Deixa a gravação real (SQLite) terminar e a tela assentar.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
    }
  }

  /// Toque que grava no SQLite real: acontece fora do tempo simulado (como
  /// nos demais testes de Minha feira), senão a gravação nunca anda.
  Future<void> tapGravando(WidgetTester tester, Finder alvo) async {
    await tester.runAsync(() async {
      await tester.tap(alvo);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await settle(tester);
  }

  /// Abre "Adicionar gasto" (Outro / Alimentação), digita [valor] e salva.
  Future<void> adicionar(WidgetTester tester, String valor) async {
    await tester.tap(find.byKey(const Key('gastos-adicionar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outro'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('gasto-valor')), valor);
    await tester.pumpAndSettle();
    await tapGravando(tester, find.byKey(const Key('gasto-salvar')));
  }

  LinearProgressIndicator barra(WidgetTester tester) =>
      tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('gastos-barra-orcamento')),
      );

  // O pop-up "Atenção ao orçamento!" (85%) foi removido: nenhuma ação
  // pode exibi-lo. Procurado pela chave antiga e pelo título.
  final alerta85 = find.byWidgetPredicate(
    (w) =>
        w.key == const Key('gastos-alerta-85') ||
        (w is Text && w.data == 'Atenção ao orçamento!'),
  );
  final confirmar = find.byKey(const Key('gastos-confirmar-excedente'));

  testWidgets('cor da barra em cada faixa (50%, 60%, 85%, 100%, 120%)', (
    tester,
  ) async {
    for (final (gasto, cor, valor) in [
      (5000, ExpoGoColors.success, 0.5),
      (6000, ExpoGoColors.warning, 0.6),
      (8500, ExpoGoColors.error, 0.85),
      (10000, ExpoGoColors.error, 1.0),
      (12000, budgetLevelColor(BudgetLevel.exceeded), 1.0),
    ]) {
      final s = await store(tester, gastos: [gasto]);
      await abrir(tester, s);
      expect(barra(tester).color, cor, reason: '$gasto');
      expect(barra(tester).value, valor, reason: 'cheia acima de 100%');
      expect(alerta85, findsNothing, reason: 'abrir a tela não avisa');
      await tester.pumpWidget(const SizedBox());
    }
  });

  // Orçamento zero não chega à tela: o armazenamento recusa valor <= 0
  // (`setBudget`). A regra pura cobre o zero (grupo `budgetLevel`).
  testWidgets('a folha mostra quanto sobra (ou passa) do orçamento com o '
      'valor digitado', (tester) async {
    final s = await store(tester, budget: 10000, gastos: [5000]);
    await abrir(tester, s);
    await tester.tap(find.byKey(const Key('gastos-adicionar')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('gasto-valor')), '30,00');
    await tester.pump();
    expect(find.text('Sobram R\$ 20,00 do orçamento.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('gasto-valor')), '70,00');
    await tester.pump();
    expect(find.text('Passa R\$ 20,00 do orçamento.'), findsOneWidget);
  });

  testWidgets('sem orçamento: sem barra e sem pop-ups', (tester) async {
    final s = await store(tester, budget: null);
    await abrir(tester, s);
    expect(find.byKey(const Key('gastos-barra-orcamento')), findsNothing);
    await adicionar(tester, '500,00');
    expect(confirmar, findsNothing);
    expect(alerta85, findsNothing);
    expect(s.spentCents, 50000, reason: 'gasto salvo normalmente');
  });

  testWidgets('entrar, permanecer, sair e voltar à faixa dos 85%: nenhum '
      'pop-up (o alerta foi removido); a barra muda de cor', (tester) async {
    final s = await store(tester, gastos: [5000]); // 50%
    await abrir(tester, s);

    await adicionar(tester, '40,00'); // 90%
    expect(alerta85, findsNothing);
    expect(confirmar, findsNothing);
    expect(barra(tester).color, ExpoGoColors.error);

    await adicionar(tester, '5,00'); // 95%
    expect(alerta85, findsNothing);

    // Excluir o gasto de R$ 40: 55%. Excluir nunca pede confirmação.
    final quarenta = s.expenses.firstWhere((e) => e.valueCents == 4000);
    await tester.runAsync(() => s.removeExpense(quarenta.id));
    await settle(tester);
    expect(confirmar, findsNothing);
    expect(alerta85, findsNothing);
    expect(barra(tester).color, ExpoGoColors.success);

    await adicionar(tester, '30,00'); // 85% exatos
    expect(alerta85, findsNothing);
    expect(confirmar, findsNothing);
    expect(barra(tester).color, ExpoGoColors.error);
    expect(s.spentCents, 8500);
  });

  testWidgets('exatamente 100%: sem confirmação nem alerta; barra vermelha', (
    tester,
  ) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await adicionar(tester, '50,00');
    expect(confirmar, findsNothing);
    expect(alerta85, findsNothing);
    expect(s.spentCents, 10000);
    expect(barra(tester).color, ExpoGoColors.error);
  });

  testWidgets('ultrapassar direto (50% → 150%): só a confirmação; "Voltar" '
      'não salva e mantém o formulário; "Confirmar despesa" salva', (
    tester,
  ) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await adicionar(tester, '100,00');

    expect(confirmar, findsOneWidget);
    expect(find.text('Ultrapassar orçamento?'), findsOneWidget);
    expect(alerta85, findsNothing, reason: 'nunca os dois ao mesmo tempo');

    // Voltar: nada salvo, formulário intacto.
    await tester.tap(find.byKey(const Key('gastos-excedente-voltar')));
    await settle(tester);
    expect(confirmar, findsNothing);
    expect(s.expenses, hasLength(1));
    expect(s.spentCents, 5000);
    expect(find.byKey(const Key('gasto-valor')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('gasto-valor')))
          .controller!
          .text,
      '100,00',
    );

    // Salvar de novo e confirmar.
    await tester.tap(find.byKey(const Key('gasto-salvar')));
    await settle(tester);
    expect(confirmar, findsOneWidget);
    await tapGravando(
      tester,
      find.byKey(const Key('gastos-excedente-confirmar')),
    );
    expect(confirmar, findsNothing);
    expect(alerta85, findsNothing, reason: 'só a confirmação');
    expect(s.spentCents, 15000, reason: 'o orçamento pode ficar ultrapassado');
    expect(barra(tester).color, budgetLevelColor(BudgetLevel.exceeded));
    expect(barra(tester).value, 1.0);
  });

  testWidgets('já ultrapassado: novo gasto pede confirmação; excluir não', (
    tester,
  ) async {
    final s = await store(tester, gastos: [12000]); // 120%
    await abrir(tester, s);
    await adicionar(tester, '1,00');
    expect(confirmar, findsOneWidget);
    await tapGravando(
      tester,
      find.byKey(const Key('gastos-excedente-confirmar')),
    );
    expect(s.spentCents, 12100);
    expect(alerta85, findsNothing);

    // Excluir pelo botão da lista: sem diálogo nenhum.
    await tapGravando(tester, find.byTooltip('Excluir gasto').first);
    expect(confirmar, findsNothing);
    expect(alerta85, findsNothing);
    expect(s.expenses, hasLength(1));
  });

  // ======================================================================
  // Acionamentos repetidos (auditoria do Codex)
  // ======================================================================

  final telaGastos = find.byType(GastosScreen);
  final folhaValor = find.byKey(const Key('gasto-valor'));
  final salvar = find.byKey(const Key('gasto-salvar'));
  final botaoConfirmar = find.byKey(const Key('gastos-excedente-confirmar'));
  final botaoVoltar = find.byKey(const Key('gastos-excedente-voltar'));

  /// Abre a folha (Outro / Alimentação) e digita [valor], sem salvar.
  Future<void> preencher(WidgetTester tester, String valor) async {
    await tester.tap(find.byKey(const Key('gastos-adicionar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outro'));
    await tester.pumpAndSettle();
    await tester.enterText(folhaValor, valor);
    await tester.pumpAndSettle();
  }

  /// Dois toques no mesmo quadro (sem `pump` entre eles), fora do tempo
  /// simulado quando o toque grava.
  Future<void> doisToques(WidgetTester tester, Finder alvo) async {
    await tester.runAsync(() async {
      await tester.tap(alvo);
      await tester.tap(alvo, warnIfMissed: false);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await settle(tester);
  }

  /// O callback do botão chamado duas vezes antes de o primeiro terminar
  /// (acessibilidade, teclado, ação de semântica) — o caso que o toque real
  /// não alcança, porque o Navigator absorve o segundo toque do quadro.
  Future<void> duasChamadas(WidgetTester tester, Finder botao) async {
    final onPressed = tester.widget<ButtonStyleButton>(botao).onPressed!;
    await tester.runAsync(() async {
      onPressed();
      onPressed();
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await settle(tester);
  }

  testWidgets('callback de "Salvar gasto" chamado duas vezes (sem '
      'excedente): um gasto, e a tela de gastos não é fechada', (
    tester,
  ) async {
    final s = await store(tester, gastos: [1000]);
    await abrir(tester, s);
    await preencher(tester, '5,00');
    await duasChamadas(tester, salvar);
    expect(telaGastos, findsOneWidget, reason: 'só a folha fecha');
    expect(folhaValor, findsNothing);
    expect(s.expenses, hasLength(2));
    expect(s.spentCents, 1500);
  });

  testWidgets('callback de "Salvar gasto" chamado duas vezes (com '
      'excedente): um só diálogo', (tester) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await preencher(tester, '100,00');
    await duasChamadas(tester, salvar);
    expect(confirmar, findsOneWidget);
    expect(s.expenses, hasLength(1));
  });

  testWidgets('callback de "Confirmar despesa" chamado duas vezes: uma '
      'despesa, a tela de gastos continua', (tester) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await preencher(tester, '100,00');
    await tester.tap(salvar);
    await settle(tester);
    await duasChamadas(tester, botaoConfirmar);
    expect(confirmar, findsNothing);
    expect(telaGastos, findsOneWidget);
    expect(folhaValor, findsNothing);
    expect(s.spentCents, 15000);
    expect(s.expenses, hasLength(2));
  });

  testWidgets('callback de "Voltar" chamado duas vezes: a folha continua '
      'aberta e preenchida', (tester) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await preencher(tester, '100,00');
    await tester.tap(salvar);
    await settle(tester);
    await duasChamadas(tester, botaoVoltar);
    expect(confirmar, findsNothing);
    expect(telaGastos, findsOneWidget);
    expect(folhaValor, findsOneWidget);
    expect(tester.widget<TextField>(folhaValor).controller!.text, '100,00');
    expect(s.expenses, hasLength(1));

    // A proteção foi liberada: nova tentativa abre a confirmação de novo.
    await tester.tap(salvar);
    await settle(tester);
    expect(confirmar, findsOneWidget);
  });

  testWidgets('dois toques rápidos em "Salvar gasto" (sem excedente): um '
      'gasto, e a tela de gastos não é fechada', (tester) async {
    final s = await store(tester, gastos: [1000]); // 10%
    await abrir(tester, s);
    await preencher(tester, '5,00');
    await doisToques(tester, salvar);
    expect(telaGastos, findsOneWidget, reason: 'só a folha fecha');
    expect(folhaValor, findsNothing);
    expect(s.expenses, hasLength(2));
    expect(s.spentCents, 1500);
  });

  testWidgets('dois toques rápidos em "Salvar gasto" (com excedente): um só '
      'diálogo de confirmação', (tester) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await preencher(tester, '100,00');
    await doisToques(tester, salvar);
    expect(confirmar, findsOneWidget);
    expect(s.expenses, hasLength(1), reason: 'nada salvo antes de responder');
  });

  testWidgets('toques repetidos em "Confirmar despesa": registra uma vez e não '
      'fecha a tela de gastos', (tester) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await preencher(tester, '100,00');
    await tester.tap(salvar);
    await settle(tester);
    expect(confirmar, findsOneWidget);

    await doisToques(tester, botaoConfirmar);
    expect(confirmar, findsNothing);
    expect(telaGastos, findsOneWidget, reason: 'nenhum pop a mais');
    expect(folhaValor, findsNothing, reason: 'a folha fechou uma vez');
    expect(s.expenses, hasLength(2));
    expect(s.spentCents, 15000, reason: 'a despesa entrou uma única vez');
  });

  testWidgets('toques repetidos em "Voltar": a folha continua aberta e '
      'preenchida; nada é salvo', (tester) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await preencher(tester, '100,00');
    await tester.tap(salvar);
    await settle(tester);

    await doisToques(tester, botaoVoltar);
    expect(confirmar, findsNothing);
    expect(telaGastos, findsOneWidget);
    expect(folhaValor, findsOneWidget, reason: 'a folha não foi fechada');
    expect(
      tester.widget<TextField>(folhaValor).controller!.text,
      '100,00',
    );
    expect(s.expenses, hasLength(1));
  });

  testWidgets('cancelar e tentar de novo: a proteção é liberada e o gasto '
      'válido entra uma vez', (tester) async {
    final s = await store(tester, gastos: [5000]);
    await abrir(tester, s);
    await preencher(tester, '100,00');
    await tester.tap(salvar);
    await settle(tester);
    await tester.tap(botaoVoltar);
    await settle(tester);

    // Mesmo valor de novo: a confirmação volta a aparecer (uma vez).
    await doisToques(tester, salvar);
    expect(confirmar, findsOneWidget);
    await tester.tap(botaoVoltar);
    await settle(tester);

    // Valor ajustado, dentro do orçamento: salva sem diálogo, uma vez.
    await tester.enterText(folhaValor, '20,00');
    await tester.pumpAndSettle();
    await doisToques(tester, salvar);
    expect(confirmar, findsNothing);
    expect(folhaValor, findsNothing);
    expect(telaGastos, findsOneWidget);
    expect(s.expenses, hasLength(2));
    expect(s.spentCents, 7000);
  });

  testWidgets('reduzir o orçamento até a faixa dos 85%: sem pop-up; barra '
      'vermelha', (tester) async {
    final s = await store(tester, gastos: [5000]); // 50% de R$ 100
    await abrir(tester, s);
    await tester.tap(find.byKey(const Key('gastos-editar-orcamento')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '55,00'); // ~91%
    await tapGravando(tester, find.text('Salvar'));
    expect(s.budgetCents, 5500);
    expect(alerta85, findsNothing);
    expect(barra(tester).color, ExpoGoColors.error);
  });
}
