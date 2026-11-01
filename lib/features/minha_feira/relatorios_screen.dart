import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/reports/fair_report_export.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/reports/fair_report.dart';
import '../common/navy_header.dart';
import '../shell/app_shell.dart';
import 'gastos_screen.dart';

/// Relatórios (F5.5) — "Como foi a minha participação na feira?"
///
/// Dois indicadores calculados dos registros do visitante (conclusão das
/// visitas e utilização do orçamento) e a exportação do Excel completo.
/// Só lê "Minha feira": nada aqui grava favoritos, visitas ou gastos.
class RelatoriosScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Onde o Excel é gravado, aberto e compartilhado. Injetável para
  /// testes; o app usa o Android.
  final ReportFileHandler files;

  /// Trava de "uma exportação por vez". `null` usa a do app
  /// ([reportExportGate]), compartilhada por todas as instâncias da tela;
  /// os testes passam a sua.
  final ReportExportGate? exportGate;

  const RelatoriosScreen({
    super.key,
    required this.controller,
    this.files = const PlatformReportFileHandler(),
    this.exportGate,
  });

  @override
  Widget build(BuildContext context) {
    final store = ExpoGoAppScope.storeOf(context);
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NavyHeader(
            title: 'Relatórios',
            subtitle: '$kReportFairName • Analise sua participação',
          ),
          Expanded(
            child: store == null
                ? const StoreUnavailableNotice()
                : ListenableBuilder(
                    listenable: store,
                    builder: (context, _) {
                      if (store.error != null) {
                        return const StoreUnavailableNotice();
                      }
                      if (!store.isLoaded) {
                        return const Center(
                          child: CircularProgressIndicator(),
                        );
                      }
                      return _RelatoriosBody(
                        store: store,
                        controller: controller,
                        files: files,
                        gate: exportGate ?? reportExportGate,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _RelatoriosBody extends StatelessWidget {
  final MinhaFeiraStore store;
  final NavigationSessionController controller;
  final ReportFileHandler files;
  final ReportExportGate gate;

  const _RelatoriosBody({
    required this.store,
    required this.controller,
    required this.files,
    required this.gate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final completion = VisitCompletion(
      done: store.visited.length,
      pending: store.planned.length,
    );
    final budget = BudgetUsage(
      spentCents: store.spentCents,
      budgetCents: store.budgetCents,
    );
    return ListView(
      padding: const EdgeInsets.all(ExpoGoSpacing.screen),
      children: [
        Text(
          'Análise da sua feira',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.md),
        _VisitsIndicator(completion: completion),
        const SizedBox(height: ExpoGoSpacing.md),
        _BudgetIndicator(budget: budget),
        const SizedBox(height: ExpoGoSpacing.xl),
        Text(
          'Exportar dados',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.md),
        _ExcelExportCard(
          store: store,
          controller: controller,
          files: files,
          gate: gate,
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ indicadores

class _VisitsIndicator extends StatelessWidget {
  final VisitCompletion completion;

  const _VisitsIndicator({required this.completion});

  @override
  Widget build(BuildContext context) {
    final fraction = completion.fraction;
    return _IndicatorCard(
      key: const Key('relatorios-conclusao-visitas'),
      icon: Icons.event_available_rounded,
      color: ExpoGoColors.primary,
      title: 'Conclusão das visitas',
      value: fraction == null ? kNoPlannedVisits : formatPercentBr(fraction),
      detail: fraction == null
          ? 'Planeje expositores em Minhas visitas para acompanhar.'
          : '${completion.done} de ${completion.total} visitas concluídas',
      progress: fraction,
    );
  }
}

class _BudgetIndicator extends StatelessWidget {
  final BudgetUsage budget;

  const _BudgetIndicator({required this.budget});

  @override
  Widget build(BuildContext context) {
    final fraction = budget.fraction;
    if (fraction == null) {
      return const _IndicatorCard(
        key: Key('relatorios-uso-orcamento'),
        icon: Icons.account_balance_wallet_rounded,
        color: ExpoGoColors.success,
        title: 'Utilização do orçamento',
        value: kBudgetNotSetIndicator,
        detail: 'Defina um orçamento em Meus gastos para acompanhar.',
      );
    }
    // As mesmas faixas (e cores) da barra de "Meus gastos".
    final color = budgetLevelColor(
      budgetLevel(budget.spentCents, budget.budgetCents)!,
    );
    final balance = budget.balanceCents!;
    return _IndicatorCard(
      key: const Key('relatorios-uso-orcamento'),
      icon: Icons.account_balance_wallet_rounded,
      color: ExpoGoColors.success,
      progressColor: color,
      title: 'Utilização do orçamento',
      value: formatPercentBr(fraction),
      detail:
          '${formatBrl(budget.spentCents)} de ${formatBrl(budget.budgetCents!)}',
      progress: fraction,
      footnote: budget.exceeded
          ? 'Ultrapassado em ${formatBrl(-balance)}'
          : 'Saldo disponível: ${formatBrl(balance)}',
      footnoteColor: budget.exceeded ? color : null,
    );
  }
}

class _IndicatorCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;

  /// Percentual ("66,7%") ou a frase de ausência ("Sem visitas planejadas").
  final String value;
  final String detail;

  /// Fração para a barra (pode passar de 1; a barra para no cheio), ou
  /// `null` sem barra.
  final double? progress;
  final Color? progressColor;
  final String? footnote;
  final Color? footnoteColor;

  const _IndicatorCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.detail,
    this.progress,
    this.progressColor,
    this.footnote,
    this.footnoteColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isPercent = progress != null;
    return ExpoGoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: ExpoGoSpacing.md),
          Text(
            value,
            style: isPercent
                ? theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  )
                : theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: ExpoGoColors.textSecondary,
                  ),
          ),
          const SizedBox(height: 2),
          Text(detail, style: theme.textTheme.bodySmall),
          if (progress != null) ...[
            const SizedBox(height: ExpoGoSpacing.md),
            ClipRRect(
              borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: ExpoGoColors.border,
                color: progressColor ?? color,
              ),
            ),
          ],
          if (footnote != null) ...[
            const SizedBox(height: ExpoGoSpacing.sm),
            Text(
              footnote!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: footnoteColor,
                fontWeight: footnoteColor == null ? null : FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Excel

class _ExcelExportCard extends StatelessWidget {
  final MinhaFeiraStore store;
  final NavigationSessionController controller;
  final ReportFileHandler files;
  final ReportExportGate gate;

  const _ExcelExportCard({
    required this.store,
    required this.controller,
    required this.files,
    required this.gate,
  });

  /// Gera o arquivo **uma vez** e oferece "Abrir" e "Compartilhar" sobre
  /// ele, num aviso modal.
  ///
  /// - Uma geração por vez no app inteiro ([ReportExportGate]): a trava é
  ///   ligada antes de qualquer espera, então um segundo toque — nesta tela
  ///   ou numa nova instância dela, se o visitante saiu e voltou — não gera
  ///   outro arquivo.
  /// - O [context] só é usado antes da espera. Depois dela, nada da tela é
  ///   tocado (ela pode já ter saído): o aviso vai para o navegador raiz do
  ///   app, e uma falha, para o [ScaffoldMessenger] do app.
  /// - Ao fechar o aviso (por qualquer caminho), a sessão é encerrada e o
  ///   arquivo é apagado ou deixado para o aplicativo externo
  ///   ([ReportFileSession.close]).
  Future<void> _export(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final run = gate.tryRun(
      () => exportFairReportExcel(
        store: store,
        files: files,
        loadExpositores: controller.placeCatalog?.listExpositorRows,
      ),
    );
    if (run == null) return;
    final SavedReportFile file;
    try {
      file = await run;
    } catch (e) {
      debugPrint('ExpoGo relatórios: falha ao exportar o Excel: $e');
      if (messenger != null && messenger.mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(exportFailureMessage(e))));
      }
      return;
    }
    final session = ReportFileSession(files, file);
    try {
      if (!navigator.mounted) return;
      await navigator.push<void>(
        DialogRoute<void>(
          context: navigator.context,
          barrierDismissible: false,
          barrierColor: Colors.black54,
          builder: (_) => ReportReadyDialog(session: session),
        ),
      );
    } finally {
      await session.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpoGoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: ExpoGoColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                child: const Icon(
                  Icons.table_view_rounded,
                  color: ExpoGoColors.success,
                ),
              ),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Relatório completo em Excel',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Exporte os dados da ABCasa organizados em três abas.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: ExpoGoSpacing.md),
          Text(
            'Resumo geral • Visitas • Gastos e orçamento',
            style: theme.textTheme.bodySmall?.copyWith(
              color: ExpoGoColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: ExpoGoSpacing.lg),
          ListenableBuilder(
            listenable: gate,
            builder: (context, _) {
              final busy = gate.isBusy;
              return ElevatedButton.icon(
                key: const Key('relatorios-exportar-excel'),
                onPressed: busy ? null : () => _export(context),
                icon: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share_rounded),
                label: Text(
                  busy ? 'Gerando Excel…' : 'Exportar Excel completo',
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Mensagem ao visitante para uma falha da geração — sem detalhe técnico.
String exportFailureMessage(Object error) => switch (error) {
  ReportExportException(step: ReportExportStep.save) =>
    'Não foi possível salvar o arquivo no aparelho. Tente novamente.',
  _ => 'Não foi possível gerar o Excel. Tente novamente.',
};

/// Mensagens do aviso "Relatório gerado".
const String kReportOpenRequested =
    'Solicitação enviada para abrir o relatório.';
const String kReportNoApp =
    'Nenhum aplicativo para abrir planilhas foi encontrado no aparelho. '
    'Use "Compartilhar" para enviar o arquivo.';
const String kReportOpenFailed =
    'Não foi possível abrir o relatório. Tente novamente ou use '
    '"Compartilhar".';
const String kReportShareFailed =
    'Não foi possível abrir o compartilhamento. Tente novamente.';

/// Aviso depois da geração: "Abrir" (aplicativo externo, como o Excel),
/// "Compartilhar" (menu nativo) e "Fechar", sobre o **mesmo** arquivo.
///
/// Uma ação por vez: enquanto uma está em andamento, os botões ficam
/// desabilitados e o aviso não fecha. O resultado de cada ação aparece
/// dentro do próprio aviso; nada é dito como "aberto" — o ExpoGo só sabe
/// que o pedido foi entregue ao Android.
///
/// "Fechar" e o voltar do sistema passam pelo mesmo fechamento, que confere
/// o estado **no momento do acionamento** (não o do último quadro): dois
/// acionamentos antes de uma reconstrução, ou "Fechar" logo depois de
/// "Abrir"/"Compartilhar", não removem nada além deste aviso.
class ReportReadyDialog extends StatefulWidget {
  final ReportFileSession session;

  const ReportReadyDialog({super.key, required this.session});

  @override
  State<ReportReadyDialog> createState() => _ReportReadyDialogState();
}

enum _DialogAction { open, share }

class _ReportReadyDialogState extends State<ReportReadyDialog> {
  _DialogAction? _running;
  String? _message;
  bool _messageIsError = false;

  /// Fechamento já consumido: nenhum outro fechamento nem ação depois dele.
  bool _closing = false;

  /// Fecha **só este aviso**, uma vez. Recusa enquanto uma ação está
  /// pendente — pela sessão, que fica ocupada assim que a ação começa,
  /// antes de qualquer reconstrução. Marca o fechamento antes do `pop`, e
  /// só tira a rota se ela for a do topo (nunca a tela de Relatórios
  /// abaixo).
  void _close() {
    if (_closing || !mounted || widget.session.isBusy) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  Future<void> _do<T>(
    _DialogAction action,
    Future<T>? Function() start,
    (String?, bool) Function(T result) describe,
    String failure,
  ) async {
    if (_closing) return;
    final future = start();
    if (future == null) return;
    setState(() {
      _running = action;
      _message = null;
    });
    String? message;
    var isError = false;
    try {
      (message, isError) = describe(await future);
    } catch (e) {
      debugPrint('ExpoGo relatórios: falha em ${action.name}: $e');
      (message, isError) = (failure, true);
    }
    if (!mounted) return;
    setState(() {
      _running = null;
      _message = message;
      _messageIsError = isError;
    });
  }

  void _open() => _do(
    _DialogAction.open,
    widget.session.open,
    (ReportOpenStatus s) => switch (s) {
      ReportOpenStatus.requested => (kReportOpenRequested, false),
      ReportOpenStatus.noApp => (kReportNoApp, true),
    },
    kReportOpenFailed,
  );

  // Compartilhado, fechado sem escolher ou sem resposta do sistema: nada a
  // dizer; o visitante continua no aviso.
  void _share() => _do(
    _DialogAction.share,
    widget.session.share,
    (ReportShareStatus _) => (null, false),
    kReportShareFailed,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = _running != null;
    Widget progress() => const SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    // O voltar do sistema nunca fecha sozinho: vai para [_close], com as
    // mesmas regras do botão "Fechar".
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      // Os botões ficam no conteúdo, numa coluna de largura uniforme, e não
      // em `actions`: os botões do tema têm largura mínima infinita
      // (`Size.fromHeight`), e a barra de ações os empilharia desalinhados.
      // `scrollable` evita estouro em telas pequenas ou com fonte grande.
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: ExpoGoSpacing.xl,
          vertical: ExpoGoSpacing.xl,
        ),
        icon: const Icon(
          Icons.check_circle_rounded,
          color: ExpoGoColors.success,
          size: 48,
        ),
        title: const Text(
          'Relatório gerado com sucesso!',
          textAlign: TextAlign.center,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Seu relatório Excel está pronto.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: ExpoGoColors.textSecondary,
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            // Nome amigável; o nome real do arquivo (com data e hora) vai
            // para o aplicativo que abre ou recebe o relatório.
            Container(
              key: const Key('relatorio-gerado-arquivo'),
              padding: const EdgeInsets.symmetric(
                horizontal: ExpoGoSpacing.md,
                vertical: ExpoGoSpacing.md,
              ),
              decoration: BoxDecoration(
                color: ExpoGoColors.background,
                border: Border.all(color: ExpoGoColors.border),
                borderRadius: BorderRadius.circular(ExpoGoRadius.md),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.table_view_rounded,
                    color: ExpoGoColors.success,
                  ),
                  const SizedBox(width: ExpoGoSpacing.sm),
                  Flexible(
                    child: Text(
                      'Relatório $kReportFairName',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: ExpoGoSpacing.md),
              Text(
                _message!,
                key: const Key('relatorio-gerado-mensagem'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: _messageIsError ? ExpoGoColors.error : null,
                ),
              ),
            ],
            const SizedBox(height: ExpoGoSpacing.xl),
            ElevatedButton.icon(
              key: const Key('relatorio-gerado-abrir'),
              onPressed: busy ? null : _open,
              icon: _running == _DialogAction.open
                  ? progress()
                  : const Icon(Icons.open_in_new_rounded),
              label: Text(
                _running == _DialogAction.open ? 'Abrindo…' : 'Abrir relatório',
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.md),
            OutlinedButton.icon(
              key: const Key('relatorio-gerado-compartilhar'),
              onPressed: busy ? null : _share,
              // Mesma altura, largura e forma do botão primário.
              style: OutlinedButton.styleFrom(
                foregroundColor: ExpoGoColors.primary,
                minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
                padding: const EdgeInsets.symmetric(
                  horizontal: ExpoGoSpacing.xl,
                ),
                side: const BorderSide(color: ExpoGoColors.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                textStyle: theme.textTheme.labelLarge,
              ),
              icon: _running == _DialogAction.share
                  ? progress()
                  : const Icon(Icons.share_rounded),
              label: Text(
                _running == _DialogAction.share
                    ? 'Compartilhando…'
                    : 'Compartilhar',
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.sm),
            TextButton(
              key: const Key('relatorio-gerado-fechar'),
              onPressed: busy ? null : _close,
              style: TextButton.styleFrom(
                foregroundColor: ExpoGoColors.textSecondary,
              ),
              child: const Text('Fechar'),
            ),
          ],
        ),
      ),
    );
  }
}
