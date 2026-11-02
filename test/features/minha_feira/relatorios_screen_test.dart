import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_dimensions.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/reports/fair_report_export.dart';
import 'package:expogo/data/reports/pdf/report_pdf.dart';
import 'package:expogo/data/reports/pdf/report_pdf_content.dart'
    show ReportTooLargeException;
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/minha_feira/relatorios_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Relatórios (F5.5): o cartão em Minha feira, a tela simplificada (Excel
/// e três PDFs) e a exportação pela interface.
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

  /// Celular "alto": os quatro botões construídos ao mesmo tempo (a lista é
  /// preguiçosa e, na altura normal, o último cartão ainda não existe).
  void celularAlto(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  final controller = NavigationSessionController();

  /// As fontes reais dos PDFs, lidas do disco (sem depender do bundle).
  Future<ReportPdfFonts> fontesDoDisco() async => ReportPdfFonts.fromData(
    File('assets/fonts/Roboto-Regular.ttf')
        .readAsBytesSync()
        .buffer
        .asByteData(),
    File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync().buffer.asByteData(),
  );

  /// Tela com uma trava própria do teste (a do app é global e vazaria
  /// estado entre testes).
  Widget tela(ReportFileHandler files, [ReportExportGate? gate]) =>
      RelatoriosScreen(
        controller: controller,
        files: files,
        exportGate: gate ?? ReportExportGate(),
        loadPdfFonts: fontesDoDisco,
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
    expect(find.text('ABCasa 2026 • Exporte seus relatórios'), findsOneWidget);
    expect(find.text('ABCasa 2026 • Analise sua participação'), findsNothing);
  });

  testWidgets('tela simplificada: um cartão Excel e três PDFs, sem os '
      'indicadores', (tester) async {
    celularAlto(tester);
    final s = await store(tester);
    await tester.pumpWidget(app(tela(_FakeFiles()), s));
    await tester.pumpAndSettle();

    // Os indicadores saíram da tela (continuam dentro dos relatórios).
    expect(find.text('Análise da sua feira'), findsNothing);
    expect(find.text('Conclusão das visitas'), findsNothing);
    expect(find.text('Utilização do orçamento'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Planejados'), findsNothing);

    // Excel: título, descrição das três abas e o botão.
    expect(find.text('Planilha Excel'), findsOneWidget); // seção
    expect(find.text('Relatório Excel'), findsOneWidget); // cartão
    expect(
      find.text(
        'Resumo, visitas e gastos em uma planilha com gráficos e tabelas.',
      ),
      findsOneWidget,
    );
    expect(find.text('Exportar Excel'), findsOneWidget);

    // PDFs: três opções independentes, cada uma com o seu botão.
    expect(find.text('Relatórios PDF'), findsOneWidget);
    for (final titulo in [
      'Resumo da participação',
      'Relatório de visitas',
      'Relatório financeiro',
    ]) {
      expect(find.text(titulo), findsOneWidget);
    }
    double y(Finder f) => tester.getTopLeft(f).dy;
    final ordem = [
      y(find.byKey(const Key('relatorios-exportar-excel'))),
      for (final k in ['summary', 'visits', 'finance'])
        y(find.byKey(Key('relatorios-gerar-pdf-$k'))),
    ];
    expect(ordem, orderedEquals([...ordem]..sort()));
    expect(find.text('Gerar PDF'), findsNWidgets(3));
  });

  testWidgets('tela pequena com fonte grande: os quatro cartões sem '
      'estouro, botões com a área de toque mínima', (tester) async {
    tester.view.physicalSize = const Size(320 * 2, 568 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = await store(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
        ),
        home: tela(_FakeFiles()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final k in [
      'relatorios-exportar-excel',
      'relatorios-gerar-pdf-summary',
      'relatorios-gerar-pdf-visits',
      'relatorios-gerar-pdf-finance',
    ]) {
      final b = find.byKey(Key(k));
      await tester.scrollUntilVisible(
        b,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: k);
      expect(
        tester.getSize(b).height,
        greaterThanOrEqualTo(ExpoGoTouch.minHeight),
        reason: k,
      );
    }
  });

  group('exportação', () {
    final botao = find.byKey(const Key('relatorios-exportar-excel'));
    final abrir = find.byKey(const Key('relatorio-gerado-abrir'));
    final compartilhar = find.byKey(const Key('relatorio-gerado-compartilhar'));
    final fechar = find.byKey(const Key('relatorio-gerado-fechar'));
    final mensagem = find.byKey(const Key('relatorio-gerado-mensagem'));

    /// Abre a tela, toca em exportar e conclui a gravação: o aviso aparece.
    Future<_FakeFiles> gerado(WidgetTester tester) async {
      celular(tester);
      final s = await store(tester);
      final files = _FakeFiles();
      await tester.pumpWidget(app(tela(files), s));
      await tester.pumpAndSettle();
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();
      files.completeSave();
      await tester.pumpAndSettle();
      return files;
    }

    ButtonStyleButton botaoDe(WidgetTester tester, Finder f) =>
        tester.widget<ButtonStyleButton>(f);

    testWidgets('gerando: um toque só, botão desabilitado; depois, o aviso '
        'com Abrir, Compartilhar e Fechar', (tester) async {
      celular(tester);
      final s = await store(tester);
      final files = _FakeFiles();
      await tester.pumpWidget(app(tela(files), s));
      await tester.pumpAndSettle();

      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();
      expect(find.text('Gerando Excel…'), findsOneWidget);
      expect(find.byType(ReportReadyDialog), findsNothing);
      await tester.tap(botao, warnIfMissed: false);
      await tester.pump();
      expect(files.saves, hasLength(1));

      files.completeSave();
      await tester.pumpAndSettle();
      expect(find.text('Relatório gerado com sucesso!'), findsOneWidget);
      expect(abrir, findsOneWidget);
      expect(compartilhar, findsOneWidget);
      expect(fechar, findsOneWidget);
      final nome = files.saves.single.$2;
      expect(nome, matches(RegExp(r'^ExpoGo_ABCasa_2026_\d{8}_\d{4}\.xlsx$')));
      // O aviso mostra o nome amigável; o nome real fica no arquivo.
      expect(find.text('Seu relatório Excel está pronto.'), findsOneWidget);
      expect(find.text('Relatório ABCasa 2026'), findsOneWidget);
      expect(find.text(nome), findsNothing);
      expect(find.text('Abrir relatório'), findsOneWidget);
      // Os bytes gravados são um XLSX (zip).
      expect(files.saves.single.$1.sublist(0, 2), [0x50, 0x4B]);
      // Nada foi aberto nem compartilhado sozinho.
      expect(files.opens, isEmpty);
      expect(files.shares, isEmpty);
      expect(find.text('Exportar Excel'), findsOneWidget);
    });

    testWidgets('layout do aviso: Abrir, Compartilhar e Fechar empilhados, '
        'os dois primeiros com a mesma largura', (tester) async {
      await gerado(tester);
      final a = tester.getRect(abrir);
      final c = tester.getRect(compartilhar);
      final f = tester.getRect(fechar);
      final arquivo = tester.getRect(
        find.byKey(const Key('relatorio-gerado-arquivo')),
      );
      // Ordem vertical: arquivo, Abrir, Compartilhar, Fechar.
      expect(arquivo.bottom, lessThanOrEqualTo(a.top));
      expect(a.bottom, lessThanOrEqualTo(c.top));
      expect(c.bottom, lessThanOrEqualTo(f.top));
      // Mesma largura, mesma margem e mesma altura para as duas ações.
      expect(c.width, closeTo(a.width, 0.5));
      expect(c.left, closeTo(a.left, 0.5));
      expect(c.height, closeTo(a.height, 0.5));
      // Fechar centralizado sob as ações.
      expect(f.center.dx, closeTo(a.center.dx, 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('tela pequena com fonte grande: o aviso cabe, sem estouro', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320 * 2, 568 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = await store(tester);
      final files = _FakeFiles();
      await tester.pumpWidget(
        MaterialApp(
          theme: ExpoGoTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: ExpoGoAppScope(
              link: AppShellLink(),
              store: s,
              child: child!,
            ),
          ),
          home: tela(files),
        ),
      );
      await tester.pumpAndSettle();
      // A lista é preguiçosa: na tela pequena, o botão só existe depois de
      // rolar até ele.
      await tester.scrollUntilVisible(
        botao,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      botaoDe(tester, botao).onPressed!();
      await tester.pump();
      expect(files.saves, hasLength(1));
      files.completeSave();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ReportReadyDialog), findsOneWidget);
      // As três ações continuam alcançáveis (o conteúdo rola se preciso).
      for (final f in [abrir, compartilhar, fechar]) {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        expect(tester.getRect(f).width, greaterThan(0));
      }
      await tester.tap(fechar);
      await tester.pumpAndSettle();
      expect(find.byType(ReportReadyDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Abrir e depois Compartilhar: o mesmo arquivo, sem gerar '
        'outro; nunca diz que abriu', (tester) async {
      final files = await gerado(tester);
      final arquivo = files.saved!;

      await tester.tap(abrir);
      await tester.pump();
      expect(find.text('Abrindo…'), findsOneWidget);
      expect(botaoDe(tester, compartilhar).onPressed, isNull);
      expect(botaoDe(tester, fechar).onPressed, isNull);
      files.completeOpen(ReportOpenStatus.requested);
      await tester.pumpAndSettle();
      expect(find.text(kReportOpenRequested), findsOneWidget);
      expect(find.textContaining('aberto com sucesso'), findsNothing);

      await tester.tap(compartilhar);
      await tester.pump();
      expect(find.text('Compartilhando…'), findsOneWidget);
      files.completeShare(ReportShareStatus.shared);
      await tester.pumpAndSettle();

      expect(files.opens.single, same(arquivo));
      expect(files.shares.single, same(arquivo));
      expect(files.saves, hasLength(1));

      await tester.tap(fechar);
      await tester.pumpAndSettle();
      expect(find.byType(ReportReadyDialog), findsNothing);
      // Pedido de abertura feito: o arquivo fica para o app externo.
      expect(files.discards, isEmpty);
      expect(files.saves, hasLength(1));
    });

    testWidgets('sem aplicativo compatível: avisa e sugere Compartilhar; '
        'fechar apaga o arquivo', (tester) async {
      final files = await gerado(tester);
      await tester.tap(abrir);
      await tester.pump();
      files.completeOpen(ReportOpenStatus.noApp);
      await tester.pumpAndSettle();
      expect(find.text(kReportNoApp), findsOneWidget);
      expect(find.byType(ReportReadyDialog), findsOneWidget);
      expect(botaoDe(tester, compartilhar).onPressed, isNotNull);

      await tester.tap(fechar);
      await tester.pumpAndSettle();
      expect(files.discards.single, same(files.saved));
    });

    testWidgets('falha ao abrir: mensagem simples, sem travar; dá para '
        'tentar de novo', (tester) async {
      final files = await gerado(tester);
      await tester.tap(abrir);
      await tester.pump();
      files.failOpen(
        const ReportExportException(ReportExportStep.open, 'OPEN_FAILED'),
      );
      await tester.pumpAndSettle();
      expect(find.text(kReportOpenFailed), findsOneWidget);
      expect(find.textContaining('OPEN_FAILED'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(abrir);
      await tester.pump();
      expect(files.opens, hasLength(2));
      files.completeOpen(ReportOpenStatus.requested);
      await tester.pumpAndSettle();
      expect(find.text(kReportOpenRequested), findsOneWidget);
      expect(mensagem, findsOneWidget);
    });

    testWidgets('compartilhamento fechado sem escolher: nenhuma mensagem; '
        'falha: mensagem simples', (tester) async {
      final files = await gerado(tester);
      await tester.tap(compartilhar);
      await tester.pump();
      files.completeShare(ReportShareStatus.dismissed);
      await tester.pumpAndSettle();
      expect(mensagem, findsNothing);
      expect(find.byType(ReportReadyDialog), findsOneWidget);

      await tester.tap(compartilhar);
      await tester.pump();
      files.failShare(
        const ReportExportException(ReportExportStep.share, 'sem menu'),
      );
      await tester.pumpAndSettle();
      expect(find.text(kReportShareFailed), findsOneWidget);
      expect(files.shares, hasLength(2));
      expect(files.saves, hasLength(1));
    });

    testWidgets('Fechar sem nenhuma ação: o aviso some, o arquivo é apagado '
        'e nada é gerado de novo', (tester) async {
      final files = await gerado(tester);
      await tester.tap(fechar);
      await tester.pumpAndSettle();
      expect(find.byType(ReportReadyDialog), findsNothing);
      expect(files.discards.single, same(files.saved));
      expect(files.saves, hasLength(1));
      expect(find.text('Exportar Excel'), findsOneWidget);
    });

    testWidgets('durante uma ação, voltar não fecha o aviso nem descarta o '
        'arquivo', (tester) async {
      final files = await gerado(tester);
      await tester.tap(compartilhar);
      await tester.pump();
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      await nav.maybePop();
      await tester.pump();
      expect(find.byType(ReportReadyDialog), findsOneWidget);
      expect(files.discards, isEmpty);
      files.completeShare(ReportShareStatus.dismissed);
      await tester.pumpAndSettle();
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.byType(ReportReadyDialog), findsNothing);
      expect(files.discards, hasLength(1));
    });

    testWidgets('dois toques em Abrir no mesmo quadro: um pedido só', (
      tester,
    ) async {
      final files = await gerado(tester);
      final b = botaoDe(tester, abrir);
      b.onPressed!();
      b.onPressed!();
      await tester.pump();
      expect(files.opens, hasLength(1));
      files.completeOpen(ReportOpenStatus.requested);
      await tester.pumpAndSettle();
    });

    for (final (etapa, texto) in [
      (
        ReportExportStep.save,
        'Não foi possível salvar o arquivo no aparelho. Tente novamente.',
      ),
      (
        ReportExportStep.generate,
        'Não foi possível gerar o Excel. Tente novamente.',
      ),
    ]) {
      testWidgets('falha ao ${etapa.name}: mensagem simples, sem aviso, e '
          'botão de volta', (tester) async {
        celular(tester);
        final s = await store(tester);
        final files = _FakeFiles();
        await tester.pumpWidget(app(tela(files), s));
        await tester.pumpAndSettle();
        await tester.ensureVisible(botao);
        await tester.tap(botao);
        await tester.pump();
        files.failSave(ReportExportException(etapa, StateError('disco')));
        await tester.pumpAndSettle();
        expect(find.text(texto), findsOneWidget);
        expect(find.textContaining('disco'), findsNothing);
        expect(find.byType(ReportReadyDialog), findsNothing);
        expect(find.text('Exportar Excel'), findsOneWidget);
      });
    }

    test('falha inesperada vira a mensagem genérica', () {
      expect(
        exportFailureMessage(StateError('x')),
        'Não foi possível gerar o Excel. Tente novamente.',
      );
    });

    testWidgets('dois acionamentos antes da reconstrução: uma geração só', (
      tester,
    ) async {
      celular(tester);
      final s = await store(tester);
      final files = _FakeFiles();
      await tester.pumpWidget(app(tela(files), s));
      await tester.pumpAndSettle();

      // O mesmo callback, duas vezes, sem nenhum quadro entre elas.
      final b = botaoDe(tester, botao);
      b.onPressed!();
      b.onPressed!();
      await tester.pump();
      expect(files.saves, hasLength(1));
      expect(find.text('Gerando Excel…'), findsOneWidget);

      files.completeSave();
      await tester.pumpAndSettle();
      expect(files.saves, hasLength(1));
      expect(find.byType(ReportReadyDialog), findsOneWidget);
    });

    testWidgets('sair durante a geração e voltar: a tela nova vê a geração '
        'em andamento e não inicia outra; o aviso aparece no fim', (
      tester,
    ) async {
      celular(tester);
      final s = await store(tester);
      final files = _FakeFiles();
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
      void entrar() => nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => tela(files, gate)),
      );
      // Transições com o indicador de progresso girando: quadros
      // explícitos (pumpAndSettle não termina enquanto ele gira).
      Future<void> transicao() async {
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      entrar();
      await transicao();
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();
      expect(files.saves, hasLength(1));

      // Sai da tela com a gravação ainda pendente.
      nav.currentState!.pop();
      await transicao();
      expect(find.byType(RelatoriosScreen), findsNothing);
      expect(tester.takeException(), isNull);

      // Volta: outra instância da tela, a mesma geração em andamento.
      entrar();
      await transicao();
      await tester.ensureVisible(botao);
      expect(find.text('Gerando Excel…'), findsOneWidget);
      expect(botaoDe(tester, botao).onPressed, isNull);
      await tester.tap(botao, warnIfMissed: false);
      await tester.pump();
      expect(files.saves, hasLength(1));

      // A primeira termina: o aviso aparece pelo navegador do app, e o
      // botão da tela nova volta.
      files.completeSave();
      await tester.pumpAndSettle();
      expect(find.byType(ReportReadyDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(fechar);
      await tester.pumpAndSettle();
      expect(files.discards, hasLength(1));
      expect(find.text('Exportar Excel'), findsOneWidget);

      // E uma nova exportação já é possível.
      botaoDe(tester, botao).onPressed!();
      await tester.pump();
      expect(files.saves, hasLength(2));
      files.completeSave();
      await tester.pumpAndSettle();
      await tester.tap(fechar);
      await tester.pumpAndSettle();
    });

    testWidgets('sair durante a geração que falha: nenhum erro de widget '
        'descartado, e a trava é liberada', (tester) async {
      celular(tester);
      final s = await store(tester);
      final files = _FakeFiles();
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
        MaterialPageRoute<void>(builder: (_) => tela(files, gate)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(botao);
      await tester.tap(botao);
      await tester.pump();

      nav.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      files.failSave(
        const ReportExportException(ReportExportStep.save, 'disco'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(gate.isBusy, isFalse);
      expect(find.byType(ReportReadyDialog), findsNothing);
      expect(
        find.text(
          'Não foi possível salvar o arquivo no aparelho. Tente novamente.',
        ),
        findsOneWidget,
      );
    });

    group('Fechar seguro (correção da auditoria do Codex)', () {
      /// Relatórios empilhada sobre uma rota raiz, com o aviso aberto: assim
      /// um `pop` a mais tiraria a tela de Relatórios, e o teste veria.
      Future<(_FakeFiles, GlobalKey<NavigatorState>)> avisoSobrePilha(
        WidgetTester tester,
      ) async {
        celular(tester);
        final s = await store(tester);
        final files = _FakeFiles();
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
          MaterialPageRoute<void>(
            builder: (_) => tela(files, ReportExportGate()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(botao);
        await tester.tap(botao);
        await tester.pump();
        files.completeSave();
        await tester.pumpAndSettle();
        expect(find.byType(ReportReadyDialog), findsOneWidget);
        return (files, nav);
      }

      /// Callback real do botão, lido do widget montado (o mesmo que o
      /// toque chamaria), sem esperar reconstrução.
      VoidCallback callback(WidgetTester tester, Finder f) =>
          botaoDe(tester, f).onPressed!;

      /// Só o aviso saiu: Relatórios continua no topo, sobre a raiz.
      void soOAvisoSaiu(WidgetTester tester, GlobalKey<NavigatorState> nav) {
        expect(find.byType(ReportReadyDialog), findsNothing);
        expect(find.byType(RelatoriosScreen), findsOneWidget);
        expect(nav.currentState!.canPop(), isTrue);
        expect(tester.takeException(), isNull);
      }

      testWidgets('Fechar duas vezes sem reconstrução: um pop só; a tela de '
          'Relatórios fica', (tester) async {
        final (files, nav) = await avisoSobrePilha(tester);
        final fechar1 = callback(tester, fechar);
        fechar1();
        fechar1();
        await tester.pumpAndSettle();
        soOAvisoSaiu(tester, nav);
        expect(files.discards, hasLength(1));
      });

      testWidgets('Abrir e Fechar no mesmo quadro: o aviso fica até a '
          'abertura terminar, e o arquivo não é descartado', (tester) async {
        final (files, nav) = await avisoSobrePilha(tester);
        final abrir1 = callback(tester, abrir);
        final fechar1 = callback(tester, fechar);
        abrir1();
        fechar1();
        await tester.pump();
        expect(files.opens, hasLength(1));
        expect(find.byType(ReportReadyDialog), findsOneWidget);
        expect(files.discards, isEmpty);

        files.completeOpen(ReportOpenStatus.requested);
        await tester.pumpAndSettle();
        expect(find.byType(ReportReadyDialog), findsOneWidget);

        // Depois da ação concluída, Fechar funciona normalmente; com o
        // pedido de abertura feito, o arquivo fica para o app externo.
        await tester.tap(fechar);
        await tester.pumpAndSettle();
        soOAvisoSaiu(tester, nav);
        expect(files.discards, isEmpty);
      });

      testWidgets('Compartilhar e Fechar no mesmo quadro: o aviso fica até o '
          'menu fechar, e só então o arquivo é descartado', (tester) async {
        final (files, nav) = await avisoSobrePilha(tester);
        final compartilhar1 = callback(tester, compartilhar);
        final fechar1 = callback(tester, fechar);
        compartilhar1();
        fechar1();
        fechar1();
        await tester.pump();
        expect(files.shares, hasLength(1));
        expect(find.byType(ReportReadyDialog), findsOneWidget);
        expect(files.discards, isEmpty);

        files.completeShare(ReportShareStatus.dismissed);
        await tester.pumpAndSettle();
        expect(find.byType(ReportReadyDialog), findsOneWidget);
        expect(files.discards, isEmpty);

        await tester.tap(fechar);
        await tester.pumpAndSettle();
        soOAvisoSaiu(tester, nav);
        expect(files.discards, hasLength(1));
      });

      testWidgets('Fechar e depois Abrir no mesmo quadro: nada é aberto '
          'depois do fechamento', (tester) async {
        final (files, nav) = await avisoSobrePilha(tester);
        final fechar1 = callback(tester, fechar);
        final abrir1 = callback(tester, abrir);
        final compartilhar1 = callback(tester, compartilhar);
        fechar1();
        abrir1();
        compartilhar1();
        await tester.pumpAndSettle();
        soOAvisoSaiu(tester, nav);
        expect(files.opens, isEmpty);
        expect(files.shares, isEmpty);
        expect(files.discards, hasLength(1));
      });

      testWidgets('voltar do sistema: bloqueado durante a ação, fecha só o '
          'aviso depois dela', (tester) async {
        final (files, nav) = await avisoSobrePilha(tester);
        callback(tester, abrir)();
        // Voltar no mesmo quadro do toque, antes de qualquer reconstrução.
        await nav.currentState!.maybePop();
        await tester.pump();
        expect(find.byType(ReportReadyDialog), findsOneWidget);
        expect(files.discards, isEmpty);

        files.completeOpen(ReportOpenStatus.noApp);
        await tester.pumpAndSettle();
        await nav.currentState!.maybePop();
        await tester.pumpAndSettle();
        soOAvisoSaiu(tester, nav);
        expect(files.discards, hasLength(1));
      });
    });
  });

  group('PDFs', () {
    final excel = find.byKey(const Key('relatorios-exportar-excel'));
    Finder pdf(ReportKind k) =>
        find.byKey(Key('relatorios-gerar-pdf-${k.name}'));
    final abrir = find.byKey(const Key('relatorio-gerado-abrir'));
    final fechar = find.byKey(const Key('relatorio-gerado-fechar'));
    ButtonStyleButton botaoDe(WidgetTester tester, Finder f) =>
        tester.widget<ButtonStyleButton>(f);

    for (final (kind, parte, amigavel) in [
      (ReportKind.summary, 'Resumo', 'Resumo da participação — ABCasa 2026'),
      (ReportKind.visits, 'Visitas', 'Relatório de visitas — ABCasa 2026'),
      (ReportKind.finance, 'Financeiro', 'Relatório financeiro — ABCasa 2026'),
    ]) {
      testWidgets('${kind.name}: gera um PDF real, uma vez, e oferece Abrir '
          'e Compartilhar', (tester) async {
        celularAlto(tester);
        final s = await store(tester);
        final files = _FakeFiles();
        await tester.pumpWidget(app(tela(files), s));
        await tester.pumpAndSettle();

        await tester.ensureVisible(pdf(kind));
        await tester.tap(pdf(kind));
        await tester.pump();
        expect(find.text('Gerando PDF…'), findsOneWidget);
        // Ninguém mais gera enquanto isso: nem o Excel, nem outro PDF.
        expect(botaoDe(tester, excel).onPressed, isNull);
        for (final outro in ReportKind.values.where((k) => k.isPdf)) {
          expect(botaoDe(tester, pdf(outro)).onPressed, isNull);
        }
        expect(files.saves, hasLength(1));

        final (bytes, nome) = files.saves.single;
        expect(files.mimeTypes.single, kPdfMimeType);
        expect(
          nome,
          matches(RegExp('^ExpoGo_ABCasa_2026_${parte}_\\d{8}_\\d{4}\\.pdf\$')),
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

        files.completeSave();
        await tester.pumpAndSettle();
        expect(find.text('Seu relatório em PDF está pronto.'), findsOneWidget);
        expect(find.text(amigavel), findsOneWidget);
        expect(find.text(nome), findsNothing);

        await tester.tap(abrir);
        await tester.pump();
        expect(files.opens.single, same(files.saved));
        expect(files.opens.single.mimeType, kPdfMimeType);
        files.completeOpen(ReportOpenStatus.noApp);
        await tester.pumpAndSettle();
        expect(find.text(kReportNoAppPdf), findsOneWidget);

        await tester.tap(fechar);
        await tester.pumpAndSettle();
        expect(find.byType(ReportReadyDialog), findsNothing);
        expect(files.discards.single, same(files.saved));
        expect(files.saves, hasLength(1));
        // Tudo liberado de novo.
        expect(botaoDe(tester, excel).onPressed, isNotNull);
        expect(botaoDe(tester, pdf(kind)).onPressed, isNotNull);
      });
    }

    testWidgets('Excel em geração: os três PDFs ficam desabilitados, e o '
        'Excel segue o fluxo de antes', (tester) async {
      celularAlto(tester);
      final s = await store(tester);
      final files = _FakeFiles();
      await tester.pumpWidget(app(tela(files), s));
      await tester.pumpAndSettle();

      // Dois acionamentos do PDF logo após o Excel, no mesmo quadro.
      botaoDe(tester, excel).onPressed!();
      final resumo = botaoDe(tester, pdf(ReportKind.summary)).onPressed!;
      resumo();
      await tester.pump();
      expect(files.saves, hasLength(1));
      expect(files.mimeTypes.single, kXlsxMimeType);
      expect(find.text('Gerando Excel…'), findsOneWidget);
      expect(find.text('Gerando PDF…'), findsNothing);
      for (final k in ReportKind.values.where((k) => k.isPdf)) {
        expect(botaoDe(tester, pdf(k)).onPressed, isNull);
      }

      files.completeSave();
      await tester.pumpAndSettle();
      expect(find.text('Seu relatório Excel está pronto.'), findsOneWidget);
      expect(find.text('Relatório ABCasa 2026'), findsOneWidget);
      await tester.tap(fechar);
      await tester.pumpAndSettle();
      expect(files.saves, hasLength(1));
    });

    testWidgets('registros demais para um PDF: mensagem que indica o Excel', (
      tester,
    ) async {
      celularAlto(tester);
      final s = await store(tester);
      final files = _FakeFiles();
      await tester.pumpWidget(app(tela(files), s));
      await tester.pumpAndSettle();
      await tester.ensureVisible(pdf(ReportKind.visits));
      // A falha de geração (registros demais) chega como a de antes.
      files.failNextSave = const ReportExportException(
        ReportExportStep.generate,
        ReportTooLargeException(ReportKind.visits, 6000),
      );
      await tester.tap(pdf(ReportKind.visits));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Há registros demais para um PDF. Use o Relatório Excel, que traz '
          'todos os dados.',
        ),
        findsOneWidget,
      );
      expect(find.byType(ReportReadyDialog), findsNothing);
    });

    test('mensagens de falha por tipo', () {
      expect(
        exportFailureMessage(StateError('x'), ReportKind.finance),
        'Não foi possível gerar o PDF. Tente novamente.',
      );
      expect(
        exportFailureMessage(StateError('x')),
        'Não foi possível gerar o Excel. Tente novamente.',
      );
      expect(
        exportFailureMessage(
          const ReportExportException(ReportExportStep.save, 'disco'),
          ReportKind.summary,
        ),
        'Não foi possível salvar o arquivo no aparelho. Tente novamente.',
      );
    });
  });
}

/// Arquivos falsos: guardam o que receberam, e a gravação, a abertura e o
/// compartilhamento só terminam quando o teste mandar.
class _FakeFiles implements ReportFileHandler {
  final saves = <(Uint8List, String)>[];
  final mimeTypes = <String>[];
  final opens = <SavedReportFile>[];
  final shares = <SavedReportFile>[];
  final discards = <SavedReportFile>[];
  SavedReportFile? saved;

  /// Se definido, a próxima gravação falha com este erro.
  Object? failNextSave;

  Completer<SavedReportFile>? _save;
  Completer<ReportOpenStatus>? _open;
  Completer<ReportShareStatus>? _share;

  @override
  Future<SavedReportFile> save(
    Uint8List bytes,
    String fileName,
    String mimeType,
  ) {
    saves.add((bytes, fileName));
    mimeTypes.add(mimeType);
    final falha = failNextSave;
    if (falha != null) {
      failNextSave = null;
      return Future.error(falha);
    }
    return (_save = Completer<SavedReportFile>()).future;
  }

  void completeSave() {
    final (bytes, name) = saves.last;
    _save!.complete(
      saved = SavedReportFile(
        path: '/cache/relatorios/exportacao_${saves.length}/$name',
        fileName: name,
        byteLength: bytes.length,
        mimeType: mimeTypes.last,
      ),
    );
  }

  void failSave(Object error) => _save!.completeError(error);

  @override
  Future<ReportOpenStatus> open(SavedReportFile file) {
    opens.add(file);
    return (_open = Completer<ReportOpenStatus>()).future;
  }

  void completeOpen(ReportOpenStatus status) => _open!.complete(status);
  void failOpen(Object error) => _open!.completeError(error);

  @override
  Future<ReportShareStatus> share(SavedReportFile file) {
    shares.add(file);
    return (_share = Completer<ReportShareStatus>()).future;
  }

  void completeShare(ReportShareStatus status) => _share!.complete(status);
  void failShare(Object error) => _share!.completeError(error);

  @override
  Future<void> discard(SavedReportFile file) async => discards.add(file);
}
