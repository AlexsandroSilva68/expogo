import '../../domain/reports/fair_report.dart';
import 'fair_report_xlsx.dart' show fairReportExcelFileName;

/// Tipo MIME do XLSX.
const String kXlsxMimeType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Tipo MIME do PDF.
const String kPdfMimeType = 'application/pdf';

/// Os relatórios exportáveis (F5.5): o Excel completo e os três PDFs.
enum ReportKind {
  excel,
  summary,
  visits,
  finance;

  bool get isPdf => this != ReportKind.excel;

  String get mimeType => isPdf ? kPdfMimeType : kXlsxMimeType;

  /// Nome do relatório, como aparece na tela, no aviso e no título do PDF.
  String get title => switch (this) {
    ReportKind.excel => 'Relatório Excel',
    ReportKind.summary => 'Resumo da participação',
    ReportKind.visits => 'Relatório de visitas',
    ReportKind.finance => 'Relatório financeiro',
  };

  /// Nome amigável do arquivo no aviso "Relatório gerado" (o nome real,
  /// com data e hora, vai para o aplicativo que abre ou recebe).
  String get friendlyName => switch (this) {
    ReportKind.excel => 'Relatório $kReportFairName',
    _ => '$title — $kReportFairName',
  };

  /// Subtítulo do aviso "Relatório gerado".
  String get readyMessage => isPdf
      ? 'Seu relatório em PDF está pronto.'
      : 'Seu relatório Excel está pronto.';

  /// Nome do arquivo: `ExpoGo_ABCasa_2026_20261028_1405.xlsx` no Excel (o
  /// de antes) e `ExpoGo_ABCasa_2026_Resumo_20261028_1405.pdf` nos PDFs.
  String fileName(DateTime generatedAt) {
    if (!isPdf) return fairReportExcelFileName(generatedAt);
    final part = switch (this) {
      ReportKind.summary => 'Resumo',
      ReportKind.visits => 'Visitas',
      _ => 'Financeiro',
    };
    String two(int v) => v.toString().padLeft(2, '0');
    final t = generatedAt;
    return 'ExpoGo_ABCasa_2026_${part}_${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}.pdf';
  }
}
