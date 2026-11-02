import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../domain/reports/fair_report.dart';
import '../../user/minha_feira_store.dart' show formatBrl;
import 'report_pdf_content.dart';

/// Desenho dos três PDFs (F5.5 Parte 2) a partir do conteúdo já calculado
/// em `report_pdf_content.dart`.
///
/// - A4 vertical, cabeçalho azul-marinho e rodapé "Página X de Y" em todas
///   as páginas (`pw.MultiPage`).
/// - Tabelas quebram **entre** linhas (nunca no meio de uma) e repetem o
///   cabeçalho em cada página (`TableRow.repeat`).
/// - Gráficos vetoriais, desenhados com os mesmos totais das tabelas.
/// - Fontes Roboto embutidas (acentos do português). Cada sequência de
///   caracteres que a fonte não desenha (um emoji, um ideograma) aparece
///   como [kPdfUnsupportedMarker] ([ReportPdfFonts.represent]), e o
///   documento ganha uma nota indicando o Excel — nada some em silêncio.

/// Fontes embutidas nos PDFs e os caracteres que as duas desenham.
class ReportPdfFonts {
  final pw.Font regular;
  final pw.Font bold;
  final Set<int> _supported;

  ReportPdfFonts._(this.regular, this.bold, this._supported);

  /// A partir dos arquivos TTF (regular e negrito).
  factory ReportPdfFonts.fromData(ByteData regular, ByteData bold) {
    final a = TtfParser(regular).charToGlyphIndexMap.keys.toSet();
    final b = TtfParser(bold).charToGlyphIndexMap.keys.toSet();
    return ReportPdfFonts._(
      pw.Font.ttf(regular),
      pw.Font.ttf(bold),
      a.intersection(b),
    );
  }

  /// [text] como o PDF consegue desenhar: o que as fontes têm fica igual;
  /// cada **sequência** de caracteres que elas não têm vira um único
  /// [kPdfUnsupportedMarker]; caracteres de controle viram espaço (o
  /// conteúdo normaliza os espaços depois). Itera por caractere (rune):
  /// pares substitutos ficam juntos, e um substituto solto vira marcador,
  /// sem exceção.
  ({String text, bool replaced}) represent(String text) {
    final out = StringBuffer();
    var replaced = false;
    var inRun = false;
    for (final rune in text.runes) {
      if (rune < 0x20 || rune == 0x7F) {
        out.write(' ');
        inRun = false;
      } else if (rune == 0x20 || _supported.contains(rune)) {
        out.writeCharCode(rune);
        inRun = false;
      } else if (!inRun) {
        out.write(kPdfUnsupportedMarker);
        replaced = true;
        inRun = true;
      }
    }
    return (text: out.toString(), replaced: replaced);
  }
}

/// Carrega a Roboto dos assets do app (`assets/fonts/`).
Future<ReportPdfFonts> loadReportPdfFonts() async => ReportPdfFonts.fromData(
  await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
  await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
);

/// Teto de páginas de um documento. O conteúdo já é limitado a
/// [kPdfMaxTableRows] linhas por tabela, bem abaixo disso.
const int _maxPages = 400;

/// Paleta do painel e do Excel.
abstract final class _C {
  static final navy = PdfColor.fromHex('#0B2545');
  static final primary = PdfColor.fromHex('#1A66F0');
  static final primarySoft = PdfColor.fromHex('#E8EFFE');
  static final success = PdfColor.fromHex('#16A36B');
  static final warning = PdfColor.fromHex('#C27803');
  static final error = PdfColor.fromHex('#D1342F');
  static final border = PdfColor.fromHex('#E4E9F2');
  static final headerText = PdfColor.fromHex('#C9D6EA');
  static final text = PdfColor.fromHex('#1F2937');
  static final textSecondary = PdfColor.fromHex('#5A6478');
  static final light = PdfColor.fromHex('#F8FAFD');

  /// Fundo das linhas alternadas das tabelas: um pouco mais marcado que
  /// [light], para continuar perceptível na impressão.
  static final zebra = PdfColor.fromHex('#F1F4F9');
}

PdfColor _toneColor(PdfTone tone) => switch (tone) {
  PdfTone.normal => _C.navy,
  PdfTone.success => _C.success,
  PdfTone.warning => _C.warning,
  PdfTone.alert => _C.error,
  PdfTone.muted => _C.textSecondary,
};

PdfColor _cellColor(PdfTone tone) =>
    tone == PdfTone.normal ? _C.text : _toneColor(tone);

// ---------------------------------------------------------------- documentos

/// Resumo da participação: uma página A4 quando o conteúdo cabe (sem cortar
/// nada para forçar: o que não couber segue para a próxima).
Future<Uint8List> buildSummaryPdf(
  FairReport report,
  ReportPdfFonts fonts, {
  bool compress = true,
}) {
  final c = summaryContentOf(report, clean: fonts.represent);
  return _save(c.header, fonts, compress, [
    _kpiGrid(c.kpis),
    if (c.note != null) _adaptationNote(c.note!),
    pw.SizedBox(height: 4),
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 4,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _section('Visitas: realizadas × pendentes'),
              _doughnut(c.visitsDone, c.visitsPending),
            ],
          ),
        ),
        pw.SizedBox(width: 16),
        pw.Expanded(
          flex: 5,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _section('Destaques'),
              for (final h in c.highlights) _highlight(h),
            ],
          ),
        ),
      ],
    ),
    _section('Distribuição dos gastos por agrupamento'),
    _bars(c.bars),
    if (c.barsNote != null)
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 4),
        child: pw.Text(c.barsNote!, style: _small()),
      ),
  ]);
}

/// Relatório de visitas: indicadores, todas as visitas planejadas e o
/// resumo por categoria.
Future<Uint8List> buildVisitsPdf(
  FairReport report,
  ReportPdfFonts fonts, {
  bool compress = true,
  int maxRows = kPdfMaxTableRows,
}) {
  final c = visitsContentOf(report, maxRows: maxRows, clean: fonts.represent);
  return _save(c.header, fonts, compress, [
    _kpiStrip(c.kpis),
    if (c.note != null) _adaptationNote(c.note!),
    _section('Visitas planejadas'),
    _table(c.visits),
    _section('Resumo por categoria'),
    _table(c.categories),
  ]);
}

/// Relatório financeiro: indicadores, todas as despesas, os resumos por
/// data de registro e por agrupamento e o total geral.
Future<Uint8List> buildFinancePdf(
  FairReport report,
  ReportPdfFonts fonts, {
  bool compress = true,
  int maxRows = kPdfMaxTableRows,
}) {
  final c = financeContentOf(report, maxRows: maxRows, clean: fonts.represent);
  return _save(c.header, fonts, compress, [
    _kpiStrip(c.kpis),
    if (c.note != null) _adaptationNote(c.note!),
    _section('Despesas registradas'),
    pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Text(kPdfExpenseDatesNote, style: _small()),
    ),
    _table(c.expenses),
    _section('Gastos por data de registro'),
    _table(c.daily),
    _section('Resumo por agrupamento'),
    _table(c.groups),
    pw.SizedBox(height: 10),
    _totalLine(c.total.$1, c.total.$2),
  ]);
}

Future<Uint8List> _save(
  PdfHeader header,
  ReportPdfFonts fonts,
  bool compress,
  List<pw.Widget> body,
) {
  final theme = pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold)
      .copyWith(
        defaultTextStyle: pw.TextStyle(
          font: fonts.regular,
          fontBold: fonts.bold,
          fontSize: 9,
          color: _C.text,
        ),
      );
  final doc = pw.Document(
    compress: compress,
    theme: theme,
    title: '${header.title} — $kReportFairName',
    author: 'ExpoGo',
    creator: 'ExpoGo',
  );
  doc.addPage(
    pw.MultiPage(
      maxPages: _maxPages,
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 24),
        theme: theme,
      ),
      header: (_) => _headerBand(header),
      footer: (context) => _footer(header.title, context),
      build: (_) => body,
    ),
  );
  return doc.save();
}

// ------------------------------------------------------------------ partes

pw.TextStyle _small({PdfColor? color}) =>
    pw.TextStyle(fontSize: 7.5, color: color ?? _C.textSecondary);

pw.Widget _headerBand(PdfHeader h) => pw.Container(
  width: double.infinity,
  margin: const pw.EdgeInsets.only(bottom: 12),
  padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  decoration: pw.BoxDecoration(
    color: _C.navy,
    borderRadius: pw.BorderRadius.circular(4),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        h.title,
        style: pw.TextStyle(
          fontSize: 15,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
      pw.SizedBox(height: 3),
      pw.Text(
        h.subtitle,
        style: pw.TextStyle(fontSize: 8.5, color: _C.headerText),
      ),
    ],
  ),
);

pw.Widget _footer(String title, pw.Context context) => pw.Container(
  margin: const pw.EdgeInsets.only(top: 8),
  padding: const pw.EdgeInsets.only(top: 4),
  decoration: pw.BoxDecoration(
    border: pw.Border(top: pw.BorderSide(color: _C.border, width: 0.6)),
  ),
  child: pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text('ExpoGo · $title · $kReportFairName', style: _small()),
      pw.Text(
        'Página ${context.pageNumber} de ${context.pagesCount}',
        style: _small(),
      ),
    ],
  ),
);

pw.Widget _section(String title) => pw.Container(
  margin: const pw.EdgeInsets.only(top: 14, bottom: 6),
  padding: const pw.EdgeInsets.only(bottom: 3),
  decoration: pw.BoxDecoration(
    border: pw.Border(bottom: pw.BorderSide(color: _C.navy, width: 1)),
  ),
  child: pw.Text(
    title,
    style: pw.TextStyle(
      fontSize: 11,
      fontWeight: pw.FontWeight.bold,
      color: _C.navy,
    ),
  ),
);

pw.Widget _kpiBox(PdfKpi k, {double valueSize = 12}) => pw.Container(
  padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 8),
  decoration: pw.BoxDecoration(
    color: _C.light,
    border: pw.Border.all(color: _C.border, width: 0.6),
    borderRadius: pw.BorderRadius.circular(4),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(k.label, style: _small()),
      pw.SizedBox(height: 3),
      pw.Text(
        k.value,
        style: pw.TextStyle(
          fontSize: k.tone == PdfTone.muted ? valueSize - 2 : valueSize,
          fontWeight: pw.FontWeight.bold,
          color: _toneColor(k.tone),
        ),
      ),
      if (k.detail != null) ...[
        pw.SizedBox(height: 2),
        pw.Text(k.detail!, style: _small()),
      ],
    ],
  ),
);

/// Faixa de indicadores dos relatórios (uma linha).
pw.Widget _kpiStrip(List<PdfKpi> kpis) => pw.Row(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    for (var i = 0; i < kpis.length; i++) ...[
      if (i > 0) pw.SizedBox(width: 8),
      pw.Expanded(child: _kpiBox(kpis[i])),
    ],
  ],
);

/// Cartões do Resumo (2 × 2, valores maiores).
pw.Widget _kpiGrid(List<PdfKpi> kpis) => pw.Column(
  children: [
    for (var i = 0; i < kpis.length; i += 2)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: _kpiBox(kpis[i], valueSize: 16)),
            pw.SizedBox(width: 8),
            pw.Expanded(
              child: i + 1 < kpis.length
                  ? _kpiBox(kpis[i + 1], valueSize: 16)
                  : pw.SizedBox(),
            ),
          ],
        ),
      ),
  ],
);

pw.TextAlign _textAlign(PdfAlign a) => switch (a) {
  PdfAlign.left => pw.TextAlign.left,
  PdfAlign.center => pw.TextAlign.center,
  PdfAlign.right => pw.TextAlign.right,
};

pw.Widget _cell(
  String text,
  PdfAlign align, {
  bool bold = false,
  PdfColor? color,
}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
  child: pw.Text(
    text,
    textAlign: _textAlign(align),
    style: pw.TextStyle(
      fontSize: 8.5,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color ?? _C.text,
    ),
  ),
);

/// Tabela com cabeçalho repetido em cada página, linhas alternadas e,
/// opcionalmente, uma linha de total. Sem linhas, a frase de ausência.
pw.Widget _table(PdfTable t) {
  if (t.rows.isEmpty) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Text(
        t.emptyMessage,
        style: pw.TextStyle(color: _C.textSecondary),
      ),
    );
  }
  return pw.Table(
    columnWidths: {
      for (var i = 0; i < t.flex.length; i++) i: pw.FlexColumnWidth(t.flex[i]),
    },
    border: pw.TableBorder(
      horizontalInside: pw.BorderSide(color: _C.border, width: 0.5),
      bottom: pw.BorderSide(color: _C.border, width: 0.5),
    ),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      pw.TableRow(
        repeat: true,
        decoration: pw.BoxDecoration(color: _C.primarySoft),
        children: [
          for (var i = 0; i < t.header.length; i++)
            _cell(t.header[i], t.align[i], bold: true, color: _C.navy),
        ],
      ),
      for (var r = 0; r < t.rows.length; r++)
        pw.TableRow(
          decoration: r.isOdd ? pw.BoxDecoration(color: _C.zebra) : null,
          children: [
            for (var i = 0; i < t.rows[r].length; i++)
              _cell(
                t.rows[r][i].text,
                t.align[i],
                color: _cellColor(t.rows[r][i].tone),
              ),
          ],
        ),
      if (t.total != null)
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _C.primarySoft),
          children: [
            for (var i = 0; i < t.total!.length; i++)
              _cell(t.total![i], t.align[i], bold: true, color: _C.navy),
          ],
        ),
    ],
  );
}

pw.Widget _totalLine(String label, String value) => pw.Container(
  padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
  decoration: pw.BoxDecoration(
    color: _C.primarySoft,
    borderRadius: pw.BorderRadius.circular(3),
  ),
  child: pw.Row(
    children: [
      pw.Expanded(
        child: pw.Text(
          label,
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _C.navy),
        ),
      ),
      pw.Text(
        value,
        style: pw.TextStyle(
          fontSize: 11,
          fontWeight: pw.FontWeight.bold,
          color: _C.navy,
        ),
      ),
    ],
  ),
);

/// Nota discreta, abaixo dos indicadores, quando algum texto do documento
/// foi adaptado (caracteres não representados ou textos abreviados).
pw.Widget _adaptationNote(String text) => pw.Container(
  width: double.infinity,
  margin: const pw.EdgeInsets.only(top: 8),
  padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
  decoration: pw.BoxDecoration(
    color: _C.light,
    border: pw.Border(left: pw.BorderSide(color: _C.primary, width: 2)),
  ),
  child: pw.Text(text, style: _small(color: _C.text)),
);

pw.Widget _placeholder(String text) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 8),
  child: pw.Text(text, style: pw.TextStyle(color: _C.textSecondary)),
);

pw.Widget _legendItem(PdfColor color, String label, String value) => pw.Row(
  children: [
    pw.Container(
      width: 9,
      height: 9,
      decoration: pw.BoxDecoration(
        color: color,
        borderRadius: pw.BorderRadius.circular(2),
      ),
    ),
    pw.SizedBox(width: 5),
    pw.Text('$label: ', style: pw.TextStyle(color: _C.textSecondary)),
    pw.Text(value, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
  ],
);

/// Rosca de realizadas × pendentes. Sem visitas, a frase de ausência (o
/// gráfico não tem o que dividir); uma fatia zerada não é desenhada.
pw.Widget _doughnut(int done, int pending) {
  final total = done + pending;
  if (total == 0) return _placeholder('Sem visitas planejadas.');
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SizedBox(
        width: 120,
        height: 120,
        child: pw.Chart(
          grid: pw.PieGrid(),
          datasets: [
            if (done > 0)
              pw.PieDataSet(
                value: done,
                color: _C.success,
                innerRadius: 34,
                legendPosition: pw.PieLegendPosition.none,
              ),
            if (pending > 0)
              pw.PieDataSet(
                value: pending,
                color: _C.warning,
                innerRadius: 34,
                legendPosition: pw.PieLegendPosition.none,
              ),
          ],
        ),
      ),
      pw.SizedBox(height: 8),
      _legendItem(_C.success, 'Realizadas', '$done'),
      pw.SizedBox(height: 3),
      _legendItem(_C.warning, 'Pendentes', '$pending'),
      pw.SizedBox(height: 3),
      pw.Text('Total planejado: $total', style: _small()),
    ],
  );
}

/// Barras horizontais proporcionais ao maior valor, com o valor ao lado.
pw.Widget _bars(List<PdfBar> bars) {
  if (bars.isEmpty) return _placeholder('Sem gastos registrados.');
  final max = bars.fold(0, (m, b) => b.cents > m ? b.cents : m);
  const scale = 1000;
  return pw.Column(
    children: [
      for (final b in bars)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
          child: pw.Row(
            children: [
              pw.SizedBox(
                width: 150,
                // Sem limite de linhas: o rótulo já vem abreviado (com
                // "…" e a nota do documento), nunca cortado em silêncio.
                child: pw.Text(
                  b.label,
                  textAlign: pw.TextAlign.right,
                  style: const pw.TextStyle(fontSize: 8),
                ),
              ),
              pw.SizedBox(width: 6),
              pw.Expanded(
                child: pw.Row(
                  children: [
                    if (b.cents > 0)
                      pw.Expanded(
                        flex: max == 0
                            ? 1
                            : (b.cents * scale ~/ max).clamp(1, scale),
                        child: pw.Container(height: 10, color: _C.primary),
                      ),
                    if (max > 0 && b.cents < max)
                      pw.Expanded(
                        flex: (scale - (b.cents * scale ~/ max)).clamp(
                          1,
                          scale,
                        ),
                        child: pw.SizedBox(height: 10),
                      ),
                  ],
                ),
              ),
              pw.SizedBox(width: 6),
              pw.SizedBox(
                width: 70,
                child: pw.Text(
                  formatBrl(b.cents),
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

pw.Widget _highlight(PdfHighlight h) => pw.Container(
  width: double.infinity,
  margin: const pw.EdgeInsets.only(bottom: 6),
  padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
  decoration: pw.BoxDecoration(
    color: _C.light,
    borderRadius: pw.BorderRadius.circular(3),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(h.label, style: _small()),
      pw.SizedBox(height: 2),
      pw.Text(
        h.value,
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _C.primary),
      ),
      if (h.detail.isNotEmpty) ...[
        pw.SizedBox(height: 1),
        pw.Text(h.detail, style: _small()),
      ],
    ],
  ),
);
