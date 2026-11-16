import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/reports/fair_report_export.dart';
import '../../data/reports/pdf/report_pdf.dart' show loadReportPdfFonts;
import '../../data/reports/pdf/report_pdf_content.dart'
    show ReportTooLargeException;
import '../../data/user/minha_feira_store.dart';
import '../../domain/reports/fair_report.dart';
import '../common/navy_header.dart';
import '../shell/app_shell.dart';
import 'minha_feira_status.dart';

/// Relatórios (F5.5) — a exportação dos dados de "Minha feira": o Excel
/// completo e três PDFs (Resumo da participação, Relatório de visitas e
/// Relatório financeiro). Os indicadores ficam dentro dos relatórios.
///
/// Só lê "Minha feira": nada aqui grava favoritos, visitas ou gastos.
class RelatoriosScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Onde os relatórios são gravados, abertos e compartilhados. Injetável
  /// para testes; o app usa o Android.
  final ReportFileHandler files;

  /// Trava de "uma exportação por vez". `null` usa a do app
  /// ([reportExportGate]), compartilhada por todas as instâncias da tela;
  /// os testes passam a sua.
  final ReportExportGate? exportGate;

  /// Fontes dos PDFs. Injetável para testes; o app as lê dos assets.
  final ReportPdfFontsLoader loadPdfFonts;

  const RelatoriosScreen({
    super.key,
    required this.controller,
    this.files = const PlatformReportFileHandler(),
    this.exportGate,
    this.loadPdfFonts = loadReportPdfFonts,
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
            subtitle: '$kReportFairName • Exporte seus relatórios',
          ),
          Expanded(
            child: store == null
                ? const StoreUnavailableNotice()
                : ListenableBuilder(
                    listenable: store,
                    builder: (context, _) {
                      if (MinhaFeiraStatus.blocksContent(store)) {
                        return MinhaFeiraStatusView(store: store);
                      }
                      if (!store.isLoaded) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return _RelatoriosBody(
                        exporter: _Exporter(
                          store: store,
                          controller: controller,
                          files: files,
                          gate: exportGate ?? reportExportGate,
                          loadPdfFonts: loadPdfFonts,
                        ),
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
  final _Exporter exporter;

  const _RelatoriosBody({required this.exporter});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sectionStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return ListView(
      padding: const EdgeInsets.all(ExpoGoSpacing.screen),
      children: [
        Text('Planilha Excel', style: sectionStyle),
        const SizedBox(height: ExpoGoSpacing.md),
        _ExcelCard(exporter: exporter),
        const SizedBox(height: ExpoGoSpacing.xl),
        Text('Relatórios PDF', style: sectionStyle),
        const SizedBox(height: ExpoGoSpacing.md),
        // Os três PDFs num cartão só, uma linha por relatório, com a ação
        // compacta à direita (antes, três cartões com botão largo cada).
        ExpoGoCard(
          padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.xs),
          child: Column(
            children: [
              for (final (i, (kind, description)) in const [
                (
                  ReportKind.summary,
                  'Indicadores, gráficos e destaques em uma página.',
                ),
                (
                  ReportKind.visits,
                  'Expositores planejados, status e totais por categoria.',
                ),
                (
                  ReportKind.finance,
                  'Orçamento, despesas e resumos por data e agrupamento.',
                ),
              ].indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 68),
                _PdfRow(exporter: exporter, kind: kind, description: description),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Gera um relatório **uma vez** e oferece "Abrir" e "Compartilhar" sobre
/// ele, num aviso modal.
///
/// - Uma geração por vez no app inteiro ([ReportExportGate]), entre o Excel
///   e os PDFs: a trava é ligada antes de qualquer espera, então um segundo
///   toque — em qualquer botão, nesta tela ou numa nova instância dela —
///   não gera outro arquivo.
/// - O [BuildContext] só é usado antes da espera. Depois dela, nada da tela
///   é tocado (ela pode já ter saído): o aviso vai para o navegador raiz do
///   app, e uma falha, para o [ScaffoldMessenger] do app.
/// - Ao fechar o aviso (por qualquer caminho), a sessão é encerrada e o
///   arquivo é apagado ou deixado para o aplicativo externo
///   ([ReportFileSession.close]).
class _Exporter {
  final MinhaFeiraStore store;
  final NavigationSessionController controller;
  final ReportFileHandler files;
  final ReportExportGate gate;
  final ReportPdfFontsLoader loadPdfFonts;

  const _Exporter({
    required this.store,
    required this.controller,
    required this.files,
    required this.gate,
    required this.loadPdfFonts,
  });

  Future<void> export(BuildContext context, ReportKind kind) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final run = gate.tryRun(
      () => exportFairReport(
        kind: kind,
        store: store,
        files: files,
        loadExpositores: controller.placeCatalog?.listExpositorRows,
        loadPdfFonts: loadPdfFonts,
      ),
      kind: kind,
    );
    if (run == null) return;
    final SavedReportFile file;
    try {
      file = await run;
    } catch (e) {
      debugPrint('ExpoGo relatórios: falha ao exportar ${kind.name}: $e');
      if (messenger != null && messenger.mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(exportFailureMessage(e, kind))),
          );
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
          builder: (_) => ReportReadyDialog(session: session, kind: kind),
        ),
      );
    } finally {
      await session.close();
    }
  }
}

/// Botão de exportação: desabilitado enquanto **qualquer** relatório é
/// gerado; "Gerando…" só no botão do relatório em geração.
class _ExportButton extends StatelessWidget {
  /// Chave do próprio botão (os testes leem o callback dele).
  final Key buttonKey;
  final _Exporter exporter;
  final ReportKind kind;
  final String label;
  final bool primary;

  const _ExportButton({
    required this.buttonKey,
    required this.exporter,
    required this.kind,
    required this.label,
    required this.primary,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: exporter.gate,
    builder: (context, _) {
      final gate = exporter.gate;
      final generating = gate.isBusy && gate.activeKind == kind;
      final onPressed = gate.isBusy
          ? null
          : () => exporter.export(context, kind);
      final icon = generating
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              primary ? Icons.ios_share_rounded : Icons.picture_as_pdf_rounded,
            );
      final text = Text(
        generating ? (kind.isPdf ? 'Gerando PDF…' : 'Gerando Excel…') : label,
      );
      if (primary) {
        return ElevatedButton.icon(
          key: buttonKey,
          onPressed: onPressed,
          icon: icon,
          label: text,
        );
      }
      // Ação compacta, na linha do relatório (área de toque mínima do app).
      return OutlinedButton.icon(
        key: buttonKey,
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: ExpoGoColors.primary,
          minimumSize: const Size(0, ExpoGoTouch.minHeight),
          padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.md),
          side: BorderSide(
            color: onPressed == null
                ? ExpoGoColors.border
                : ExpoGoColors.primary,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        icon: icon,
        label: text,
      );
    },
  );
}

/// Ícone quadrado dos cartões.
class _CardIcon extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _CardIcon(this.icon, this.color);

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
    ),
    child: Icon(icon, color: color),
  );
}

class _ExcelCard extends StatelessWidget {
  final _Exporter exporter;

  const _ExcelCard({required this.exporter});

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
              const _CardIcon(Icons.table_view_rounded, ExpoGoColors.success),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Relatório Excel',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: ExpoGoColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Resumo, visitas e gastos em uma planilha com gráficos '
                      'e tabelas.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: ExpoGoSpacing.lg),
          _ExportButton(
            buttonKey: const Key('relatorios-exportar-excel'),
            exporter: exporter,
            kind: ReportKind.excel,
            label: 'Exportar Excel',
            primary: true,
          ),
        ],
      ),
    );
  }
}

class _PdfRow extends StatelessWidget {
  final _Exporter exporter;
  final ReportKind kind;
  final String description;

  const _PdfRow({
    required this.exporter,
    required this.kind,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          kind.title,
          style: theme.textTheme.labelLarge?.copyWith(
            color: ExpoGoColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(description, style: theme.textTheme.bodySmall),
      ],
    );
    final button = _ExportButton(
      buttonKey: Key('relatorios-gerar-pdf-${kind.name}'),
      exporter: exporter,
      kind: kind,
      label: 'Gerar PDF',
      primary: false,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ExpoGoSpacing.lg,
        ExpoGoSpacing.md,
        ExpoGoSpacing.md,
        ExpoGoSpacing.md,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Tela estreita ou fonte grande: a ação desce para baixo do
          // texto, alinhada à direita — nada estoura.
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final narrow = constraints.maxWidth / scale < 300;
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _CardIcon(
                      Icons.picture_as_pdf_rounded,
                      ExpoGoColors.primary,
                    ),
                    const SizedBox(width: ExpoGoSpacing.md),
                    Expanded(child: texts),
                  ],
                ),
                const SizedBox(height: ExpoGoSpacing.sm),
                Align(alignment: Alignment.centerRight, child: button),
              ],
            );
          }
          return Row(
            children: [
              const _CardIcon(
                Icons.picture_as_pdf_rounded,
                ExpoGoColors.primary,
              ),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(child: texts),
              const SizedBox(width: ExpoGoSpacing.sm),
              button,
            ],
          );
        },
      ),
    );
  }
}

/// Mensagem ao visitante para uma falha da geração — sem detalhe técnico.
String exportFailureMessage(
  Object error, [
  ReportKind kind = ReportKind.excel,
]) => switch (error) {
  ReportExportException(step: ReportExportStep.save) =>
    'Não foi possível salvar o arquivo no aparelho. Tente novamente.',
  ReportExportException(cause: ReportTooLargeException()) =>
    'Há registros demais para um PDF. Use o Relatório Excel, que '
        'traz todos os dados.',
  _ when kind.isPdf => 'Não foi possível gerar o PDF. Tente novamente.',
  _ => 'Não foi possível gerar o Excel. Tente novamente.',
};

/// Mensagens do aviso "Relatório gerado".
const String kReportOpenRequested =
    'Solicitação enviada para abrir o relatório.';
const String kReportNoApp =
    'Nenhum aplicativo para abrir planilhas foi encontrado no aparelho. '
    'Use "Compartilhar" para enviar o arquivo.';
const String kReportNoAppPdf =
    'Nenhum aplicativo para abrir PDF foi encontrado no aparelho. '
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

  /// O relatório gerado: define os textos e o ícone do aviso.
  final ReportKind kind;

  const ReportReadyDialog({
    super.key,
    required this.session,
    required this.kind,
  });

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
      ReportOpenStatus.noApp => (
        widget.kind.isPdf ? kReportNoAppPdf : kReportNoApp,
        true,
      ),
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
              widget.kind.readyMessage,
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
                  Icon(
                    widget.kind.isPdf
                        ? Icons.picture_as_pdf_rounded
                        : Icons.table_view_rounded,
                    color: widget.kind.isPdf
                        ? ExpoGoColors.primary
                        : ExpoGoColors.success,
                  ),
                  const SizedBox(width: ExpoGoSpacing.sm),
                  Flexible(
                    child: Text(
                      widget.kind.friendlyName,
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
