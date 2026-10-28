import 'dart:async';
import 'dart:typed_data';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/reports/fair_report_export.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/minha_feira/relatorios_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Relatórios (F5.5): o cartão em Minha feira, os dois indicadores e a
/// exportação do Excel pela interface.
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

  Future<MinhaFeiraStore> store(
    WidgetTester tester, {
    bool visitas = true,
    int? orcamento = 50000,
    bool gastos = true,
  }) async {
    final s = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
    );
    await tester.runAsync(() async {
      await s.load();
      if (visitas) {
        await s.addVisit(cincoL);
        await s.addVisit(bestKaza);
        await s.setVisited('EXP198', true);
      }
      if (orcamento != null) await s.setBudget(orcamento);
      if (gastos) {
        await s.addExpense(valueCents: 8000, expositor: cincoL);
        await s.addExpense(valueCents: 3500, description: 'Alimentação');
      }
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

  void celular(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532); // ~390x844
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  final controller = NavigationSessionController();

  /// Tela com uma trava própria do teste (a do app é global e vazaria
  /// estado entre testes).
  Widget tela(ReportFileSharer sharer, [ReportExportGate? gate]) =>
      RelatoriosScreen(
        controller: controller,
        sharer: sharer,
        exportGate: gate ?? ReportExportGate(),
      );

  testWidgets('Minha feira: Relatórios abaixo de Meus gastos e antes do '
      'resumo', (tester) async {
    celular(tester);
    final s = await store(tester);
    await tester.pumpWidget(app(MinhaFeiraScreen(controller: controller), s));
    await tester.pumpAndSettle();

    double y(Finder f) => tester.getTopLeft(f).dy;
    final ordem = [
      y(find.byKey(const Key('minha-feira-favoritos'))),
      y(find.byKey(const Key('minha-feira-visitas'))),
      y(find.byKey(const Key('minha-feira-gastos'))),
      y(find.byKey(const Key('minha-feira-relatorios'))),
      y(find.text('Resumo da sua visita')),
    ];
    expect(ordem, orderedEquals([...ordem]..sort()));
    expect(
      find.text('Analise sua participação na feira e exporte seus dados.'),
      findsOneWidget,
    );
    // O resumo continua com os três contadores de antes.
    expect(find.text('Planejados'), findsOneWidget);
    expect(find.text('Visitados'), findsOneWidget);

    await tester.tap(find.byKey(const Key('minha-feira-relatorios')));
    await tester.pumpAndSettle();
    expect(find.byType(RelatoriosScreen), findsOneWidget);
    expect(find.text('Relatórios'), findsOneWidget);
    expect(find.text('ABCasa 2026 • Analise sua participação'), findsOneWidget);
  });

  testWidgets('indicadores com dados reais', (tester) async {
    celular(tester);
    final s = await store(tester);
    await tester.pumpWidget(app(RelatoriosScreen(controller: controller), s));
    await tester.pumpAndSettle();

    expect(find.text('Análise da sua feira'), findsOneWidget);
    // 1 de 2 visitas; R$ 115 de R$ 500.
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('1 de 2 visitas concluídas'), findsOneWidget);
    expect(find.text('23%'), findsOneWidget);
    expect(find.text('R\$ 115,00 de R\$ 500,00'), findsOneWidget);
    expect(find.text('Saldo disponível: R\$ 385,00'), findsOneWidget);
    // Sem repetir os contadores de Minha feira.
    expect(find.text('Planejados'), findsNothing);
    expect(find.text('Relatório completo em Excel'), findsOneWidget);
    expect(
      find.text('Resumo geral • Visitas realizadas • Gastos e orçamento'),
      findsOneWidget,
    );
    // Nenhum botão de PDF, funcional ou não.
    expect(find.textContaining('PDF'), findsNothing);
  });

  testWidgets('sem visitas e sem orçamento: frases de ausência, nunca 0%', (
    tester,
  ) async {
    celular(tester);
    final s = await store(tester, visitas: false, orcamento: null);
    await tester.pumpWidget(app(RelatoriosScreen(controller: controller), s));
    await tester.pumpAndSettle();

    expect(find.text('Sem visitas planejadas'), findsOneWidget);
    expect(find.text('Orçamento não definido'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('orçamento sem gastos: 0%', (tester) async {
    celular(tester);
    final s = await store(tester, visitas: false, gastos: false);
    await tester.pumpWidget(app(RelatoriosScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Saldo disponível: R\$ 500,00'), findsOneWidget);
  });

  testWidgets('orçamento ultrapassado: passa de 100%, sem diálogo', (
    tester,
  ) async {
    celular(tester);
    final s = await store(tester, orcamento: 10000);
    await tester.pumpWidget(app(RelatoriosScreen(controller: controller), s));
    await tester.pumpAndSettle();
    expect(find.text('115%'), findsOneWidget);
    expect(find.text('Ultrapassado em R\$ 15,00'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  group('exportação', () {
    testWidgets('carregando: um toque só, botão desabilitado, mensagem só '
        'depois do arquivo', (tester) async {
      celular(tester);
      final s = await store(tester);
      final sharer = _FakeSharer();
      await tester.pumpWidget(
        app(tela(sharer), s),
      );
      await tester.pumpAndSettle();

      final botao = find.byKey(const Key('relatorios-exportar-excel'));
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();
      expect(find.text('Gerando Excel…'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(botao, warnIfMissed: false);
      await tester.pump();
      expect(sharer.calls, hasLength(1));

      sharer.complete(ReportShareStatus.shared);
      await tester.pumpAndSettle();
      expect(find.text('Exportar Excel completo'), findsOneWidget);
      final nome = sharer.calls.single.$2;
      expect(nome, matches(RegExp(r'^ExpoGo_ABCasa_2026_\d{8}_\d{4}\.xlsx$')));
      expect(find.text('Excel gerado: $nome'), findsOneWidget);
      // Os bytes entregues são um XLSX (zip).
      expect(sharer.calls.single.$1.sublist(0, 2), [0x50, 0x4B]);
    });

    testWidgets('compartilhamento fechado sem escolher: nenhuma mensagem', (
      tester,
    ) async {
      celular(tester);
      final s = await store(tester);
      final sharer = _FakeSharer();
      await tester.pumpWidget(
        app(tela(sharer), s),
      );
      await tester.pumpAndSettle();
      final botao = find.byKey(const Key('relatorios-exportar-excel'));
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();
      sharer.complete(ReportShareStatus.dismissed);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Exportar Excel completo'), findsOneWidget);
    });

    for (final (etapa, mensagem) in [
      (
        ReportExportStep.save,
        'Não foi possível salvar o arquivo no aparelho. Tente novamente.',
      ),
      (
        ReportExportStep.share,
        'O Excel foi gerado, mas não foi possível abrir o compartilhamento. '
            'Tente novamente.',
      ),
    ]) {
      testWidgets('falha ao ${etapa.name}: mensagem simples e botão de '
          'volta', (tester) async {
        celular(tester);
        final s = await store(tester);
        final sharer = _FakeSharer();
        await tester.pumpWidget(
          app(tela(sharer), s),
        );
        await tester.pumpAndSettle();
        final botao = find.byKey(const Key('relatorios-exportar-excel'));
        await tester.ensureVisible(botao);
        await tester.tap(botao);
        await tester.pump();
        sharer.fail(ReportExportException(etapa, StateError('disco')));
        await tester.pumpAndSettle();
        expect(find.text(mensagem), findsOneWidget);
        expect(find.textContaining('disco'), findsNothing);
        expect(find.text('Exportar Excel completo'), findsOneWidget);
      });
    }

    test('falha inesperada vira a mensagem genérica', () {
      expect(
        exportFailureMessage(StateError('x')),
        'Não foi possível gerar o Excel. Tente novamente.',
      );
    });

    testWidgets('dois acionamentos antes da reconstrução: uma exportação só', (
      tester,
    ) async {
      celular(tester);
      final s = await store(tester);
      final sharer = _FakeSharer();
      await tester.pumpWidget(app(tela(sharer), s));
      await tester.pumpAndSettle();

      // O mesmo callback, duas vezes, sem nenhum quadro entre elas.
      final botao = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('relatorios-exportar-excel')),
      );
      botao.onPressed!();
      botao.onPressed!();
      await tester.pump();
      expect(sharer.calls, hasLength(1));
      expect(find.text('Gerando Excel…'), findsOneWidget);

      sharer.complete(ReportShareStatus.shared);
      await tester.pumpAndSettle();
      expect(sharer.calls, hasLength(1));
    });

    testWidgets('sair durante a exportação e voltar: a tela nova vê a '
        'exportação em andamento e não inicia outra', (tester) async {
      celular(tester);
      final s = await store(tester);
      final sharer = _FakeSharer();
      final gate = ReportExportGate();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: ExpoGoTheme.light(),
          builder: (context, child) =>
              ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
          home: const Scaffold(body: Text('Minha feira (raiz)')),
        ),
      );
      void abrir() => nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => tela(sharer, gate)),
      );
      // Transições com o indicador de progresso girando: quadros
      // explícitos (pumpAndSettle não termina enquanto ele gira).
      Future<void> transicao() async {
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      abrir();
      await transicao();
      final botao = find.byKey(const Key('relatorios-exportar-excel'));
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();
      expect(sharer.calls, hasLength(1));

      // Sai da tela com o compartilhamento ainda pendente.
      nav.currentState!.pop();
      await transicao();
      expect(find.byType(RelatoriosScreen), findsNothing);
      expect(tester.takeException(), isNull);

      // Volta: outra instância da tela, a mesma exportação em andamento.
      abrir();
      await transicao();
      await tester.ensureVisible(botao);
      expect(find.text('Gerando Excel…'), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(botao).onPressed, isNull);
      await tester.tap(botao, warnIfMissed: false);
      await tester.pump();
      expect(sharer.calls, hasLength(1));

      // A primeira termina: o botão da tela nova volta, e a mensagem
      // aparece pelo ScaffoldMessenger do app.
      sharer.complete(ReportShareStatus.shared);
      await tester.pumpAndSettle();
      expect(find.text('Exportar Excel completo'), findsOneWidget);
      expect(
        find.text('Excel gerado: ${sharer.calls.single.$2}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // E uma nova exportação já é possível (o botão está habilitado; a
      // SnackBar cobre a parte de baixo, então o callback é chamado direto).
      final liberado = tester.widget<ButtonStyleButton>(botao).onPressed;
      expect(liberado, isNotNull);
      liberado!();
      await tester.pump();
      expect(sharer.calls, hasLength(2));
      sharer.complete(ReportShareStatus.dismissed);
      await tester.pumpAndSettle();
    });

    testWidgets('sair durante a exportação que falha: nenhum erro de widget '
        'descartado, e a trava é liberada', (tester) async {
      celular(tester);
      final s = await store(tester);
      final sharer = _FakeSharer();
      final gate = ReportExportGate();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: ExpoGoTheme.light(),
          builder: (context, child) =>
              ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
          home: const Scaffold(body: Text('Minha feira (raiz)')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => tela(sharer, gate)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final botao = find.byKey(const Key('relatorios-exportar-excel'));
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();

      nav.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      sharer.fail(
        const ReportExportException(ReportExportStep.share, 'sem menu'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(gate.isBusy, isFalse);
      expect(
        find.text(
          'O Excel foi gerado, mas não foi possível abrir o compartilhamento. '
          'Tente novamente.',
        ),
        findsOneWidget,
      );
    });
  });
}

/// Compartilhamento falso: guarda o que recebeu e só termina quando o
/// teste mandar.
class _FakeSharer implements ReportFileSharer {
  final calls = <(Uint8List, String)>[];
  Completer<ReportShareStatus>? _pending;

  @override
  Future<ReportShareStatus> share(Uint8List bytes, String fileName) {
    calls.add((bytes, fileName));
    return (_pending = Completer<ReportShareStatus>()).future;
  }

  void complete(ReportShareStatus status) => _pending!.complete(status);
  void fail(Object error) => _pending!.completeError(error);
}
