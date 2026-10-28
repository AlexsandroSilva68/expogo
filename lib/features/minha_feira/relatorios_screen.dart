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

  /// Onde o Excel é gravado e compartilhado. Injetável para testes; o app
  /// usa o compartilhamento do Android.
  final ReportFileSharer sharer;

  /// Trava de "uma exportação por vez". `null` usa a do app
  /// ([reportExportGate]), compartilhada por todas as instâncias da tela;
  /// os testes passam a sua.
  final ReportExportGate? exportGate;

  const RelatoriosScreen({
    super.key,
    required this.controller,
    this.sharer = const PlatformReportFileSharer(),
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
                        sharer: sharer,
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
  final ReportFileSharer sharer;
  final ReportExportGate gate;

  const _RelatoriosBody({
    required this.store,
    required this.controller,
    required this.sharer,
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
          sharer: sharer,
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
  final ReportFileSharer sharer;
  final ReportExportGate gate;

  const _ExcelExportCard({
    required this.store,
    required this.controller,
    required this.sharer,
    required this.gate,
  });

  /// Uma exportação por vez no app inteiro ([ReportExportGate]): a trava é
  /// ligada antes de qualquer espera, então um segundo toque — nesta tela
  /// ou numa nova instância dela, se o visitante saiu e voltou — não gera
  /// outro arquivo nem abre outro compartilhamento.
  ///
  /// O [context] só é usado antes da espera. Depois dela, nada da tela é
  /// tocado (ela pode já ter saído): o botão volta sozinho, pela trava, e a
  /// mensagem vai para o [ScaffoldMessenger] do app, se ainda existir.
  Future<void> _export(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final run = gate.tryRun(
      () => exportFairReportExcel(
        store: store,
        sharer: sharer,
        loadExpositores: controller.placeCatalog?.listExpositorRows,
      ),
    );
    if (run == null) return;
    String? message;
    try {
      final exported = await run;
      // Só depois de o arquivo existir. Fechar o compartilhamento sem
      // escolher um destino não é falha nem sucesso: nada a dizer.
      if (exported.status != ReportShareStatus.dismissed) {
        message = 'Excel gerado: ${exported.fileName}';
      }
    } catch (e) {
      debugPrint('ExpoGo relatórios: falha ao exportar o Excel: $e');
      message = exportFailureMessage(e);
    }
    if (message != null && messenger != null && messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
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
            'Resumo geral • Visitas realizadas • Gastos e orçamento',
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

/// Mensagem ao visitante para uma falha da exportação — sem detalhe
/// técnico.
String exportFailureMessage(Object error) => switch (error) {
  ReportExportException(step: ReportExportStep.save) =>
    'Não foi possível salvar o arquivo no aparelho. Tente novamente.',
  ReportExportException(step: ReportExportStep.share) =>
    'O Excel foi gerado, mas não foi possível abrir o compartilhamento. '
        'Tente novamente.',
  _ => 'Não foi possível gerar o Excel. Tente novamente.',
};
