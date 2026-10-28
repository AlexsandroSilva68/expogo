import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../domain/reports/fair_report.dart';
import 'xlsx_sheet_views.dart';

/// Nomes das três abas, nesta ordem.
const String kSummarySheet = 'Resumo geral';
const String kVisitsSheet = 'Visitas realizadas';
const String kExpensesSheet = 'Gastos e orçamento';

/// `ExpoGo_ABCasa_2026_20261028_1405.xlsx`.
String fairReportExcelFileName(DateTime generatedAt) {
  String two(int v) => v.toString().padLeft(2, '0');
  final t = generatedAt;
  return 'ExpoGo_ABCasa_2026_${t.year}${two(t.month)}${two(t.day)}_'
      '${two(t.hour)}${two(t.minute)}.xlsx';
}

/// Gera o Excel completo do relatório: **exatamente três abas** (Resumo
/// geral, Visitas realizadas, Gastos e orçamento).
///
/// Puro: não lê banco nem grava arquivo — recebe o relatório já calculado
/// e devolve os bytes.
///
/// - **Nunca há fórmula.** Todo texto (nomes e descrições digitadas pelo
///   visitante, inclusive algo como `=HYPERLINK(...)`) vai como célula de
///   texto (string compartilhada); os totais são calculados em centavos
///   inteiros no Dart e gravados como valores.
/// - Valores em reais são números com formato de moeda; datas e horários
///   são datas do Excel, filtráveis.
/// - O pacote `excel` não grava filtro nem cabeçalho congelado: isso é
///   acrescentado depois por [applySheetViewOptions].
Uint8List buildFairReportXlsx(FairReport report) {
  final excel = Excel.createExcel();
  final defaultSheet = excel.getDefaultSheet()!;
  excel.rename(defaultSheet, kSummarySheet);

  final summary = _Writer(excel[kSummarySheet]);
  final visits = _Writer(excel[kVisitsSheet]);
  final expenses = _Writer(excel[kExpensesSheet]);
  excel.setDefaultSheet(kSummarySheet);

  _writeSummary(summary, report);
  final visitsTable = _writeVisits(visits, report);
  final expensesTable = _writeExpenses(expenses, report);

  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('O pacote excel não gerou o arquivo.');
  }
  return applySheetViewOptions(bytes, {
    kSummarySheet: const SheetViewOptions(frozenRows: 3),
    kVisitsSheet: SheetViewOptions(
      frozenRows: visitsTable.headerRow + 1,
      autoFilterRef: visitsTable.ref,
    ),
    kExpensesSheet: SheetViewOptions(
      frozenRows: expensesTable.headerRow + 1,
      autoFilterRef: expensesTable.ref,
    ),
  });
}

// ------------------------------------------------------------------ abas

void _writeSummary(_Writer w, FairReport r) {
  final s = r.snapshot;
  final c = r.completion;
  final b = r.budget;
  w.setWidths([46, 26]);
  w.title(0, 'ExpoGo — Relatório da sua participação na ${s.fairName}');
  w.header(2, ['Indicador', 'Valor']);
  var row = 3;
  void line(String label, CellValue value, [CellStyle? style]) {
    w.text(row, 0, label);
    w.cell(row, 1, value, style);
    row++;
  }

  line('Feira', TextCellValue(s.fairName));
  line(
    'Data e horário de geração',
    DateTimeCellValue.fromDateTime(s.generatedAt),
    _styles.dateTime,
  );
  line('Expositores favoritos', IntCellValue(s.favoriteExpositores));
  line(
    'Visitas planejadas (realizadas + pendentes)',
    IntCellValue(c.total),
  );
  line('Visitas realizadas', IntCellValue(c.done));
  line('Visitas pendentes', IntCellValue(c.pending));
  _percentOr(line, 'Conclusão das visitas', c.fraction, kNoPlannedVisits);
  _moneyOr(line, 'Orçamento definido', b.budgetCents, kBudgetNotSet);
  line('Total gasto', _money(b.spentCents), _styles.money);
  _balance(line, b);
  _percentOr(
    line,
    'Utilização do orçamento',
    b.fraction,
    kBudgetNotSetIndicator,
  );
  row++;
  w.note(
    row,
    'Valores calculados a partir dos registros feitos no aplicativo, '
    'em ${_dateBr(s.generatedAt)}.',
  );
}

_Table _writeVisits(_Writer w, FairReport r) {
  final visited = r.snapshot.visited;
  w.setWidths([36, 24, 26, 42, 18, 18]);
  w.title(0, 'Visitas realizadas — ${r.snapshot.fairName}');
  w.note(
    1,
    'Data e horário da visita: o aplicativo não registra quando a visita '
    'foi marcada como realizada.',
  );
  if (visited.isEmpty) {
    w.note(2, 'Nenhuma visita realizada até a geração do relatório.');
  }
  const headerRow = 3;
  w.header(headerRow, [
    'Expositor',
    'Categoria',
    'Região',
    'Referência próxima',
    'Data da visita',
    'Horário da visita',
  ]);
  var row = headerRow + 1;
  for (final v in visited) {
    w.text(row, 0, v.name);
    w.text(row, 1, v.category ?? kNotAvailable);
    w.text(row, 2, v.region ?? kNotAvailable);
    w.text(row, 3, v.nearbyReference ?? kNotAvailable);
    w.text(row, 4, kNotRecorded);
    w.text(row, 5, kNotRecorded);
    row++;
  }
  return _Table(headerRow, 6, row - 1);
}

_Table _writeExpenses(_Writer w, FairReport r) {
  final expenses = r.snapshot.expenses;
  final b = r.budget;
  w.setWidths([36, 30, 26, 26, 18, 18, 16]);
  w.title(0, 'Gastos e orçamento — ${r.snapshot.fairName}');
  w.note(
    1,
    'Data e horário do registro no aplicativo — não necessariamente o '
    'momento da compra.',
  );
  if (expenses.isEmpty) w.note(2, 'Nenhum gasto registrado.');

  const headerRow = 3;
  w.header(headerRow, [
    'Descrição',
    'Expositor',
    'Tipo de agrupamento',
    'Agrupamento',
    'Data do registro',
    'Horário do registro',
    'Valor',
  ]);
  var row = headerRow + 1;
  for (final e in expenses) {
    w.text(row, 0, e.description);
    if (e.expositorName != null) w.text(row, 1, e.expositorName!);
    w.text(row, 2, expenseGroupKindLabel(expenseGroupKindOf(e)));
    w.text(row, 3, expenseGroupLabelOf(e));
    w.cell(
      row,
      4,
      DateCellValue.fromDateTime(e.registeredAt),
      _styles.date,
    );
    w.cell(
      row,
      5,
      TimeCellValue(hour: e.registeredAt.hour, minute: e.registeredAt.minute),
      _styles.time,
    );
    w.cell(row, 6, _money(e.valueCents), _styles.money);
    row++;
  }
  final table = _Table(headerRow, 7, row - 1);

  // Resumos, abaixo da tabela e fora do filtro dela.
  row += 2;
  w.section(row++, 'Resumo financeiro');
  w.header(row++, ['Item', 'Valor']);
  void line(String label, CellValue value, [CellStyle? style]) {
    w.text(row, 0, label);
    w.cell(row, 1, value, style);
    row++;
  }

  line('Total geral de despesas', _money(r.totalSpentCents), _styles.moneyTotal);
  line('Quantidade de despesas', IntCellValue(expenses.length));
  _moneyOr(line, 'Orçamento definido', b.budgetCents, kBudgetNotSet);
  _balance(line, b);
  _percentOr(
    line,
    'Utilização do orçamento',
    b.fraction,
    kBudgetNotSetIndicator,
  );

  row += 1;
  w.section(row++, 'Total por dia (data do registro)');
  w.header(row++, ['Data', 'Quantidade', 'Valor']);
  if (r.dailyTotals.isEmpty) {
    w.note(row++, 'Nenhum gasto registrado.');
  }
  for (final d in r.dailyTotals) {
    w.cell(row, 0, DateCellValue.fromDateTime(d.day), _styles.date);
    w.cell(row, 1, IntCellValue(d.count));
    w.cell(row, 2, _money(d.totalCents), _styles.money);
    row++;
  }

  row += 1;
  w.section(row++, 'Total por agrupamento');
  w.note(
    row++,
    '"Outros por descrição" usa o texto digitado no registro do gasto; não '
    'é uma categoria oficial.',
  );
  w.header(row++, ['Tipo de agrupamento', 'Agrupamento', 'Quantidade', 'Valor']);
  if (r.groupTotals.isEmpty) {
    w.note(row++, 'Nenhum gasto registrado.');
  }
  for (final g in r.groupTotals) {
    w.text(row, 0, expenseGroupKindLabel(g.kind));
    w.text(row, 1, g.label);
    w.cell(row, 2, IntCellValue(g.count));
    w.cell(row, 3, _money(g.totalCents), _styles.money);
    row++;
  }
  return table;
}

typedef _Line = void Function(String label, CellValue value, [CellStyle? s]);

void _percentOr(_Line line, String label, double? fraction, String absent) {
  if (fraction == null) {
    line(label, TextCellValue(absent));
  } else {
    line(label, DoubleCellValue(fraction), _styles.percent);
  }
}

void _moneyOr(_Line line, String label, int? cents, String absent) {
  if (cents == null) {
    line(label, TextCellValue(absent));
  } else {
    line(label, _money(cents), _styles.money);
  }
}

/// Saldo disponível, ou o valor ultrapassado (sempre positivo, com o rótulo
/// dizendo o que é).
void _balance(_Line line, BudgetUsage b) {
  final balance = b.balanceCents;
  if (balance == null) {
    line('Saldo disponível', TextCellValue(kBudgetNotSet));
  } else if (b.exceeded) {
    line('Valor ultrapassado', _money(-balance), _styles.money);
  } else {
    line('Saldo disponível', _money(balance), _styles.money);
  }
}

/// Reais a partir de centavos inteiros: `cents / 100` é o double mais
/// próximo do valor exato, e o Excel o mostra com duas casas.
CellValue _money(int cents) => DoubleCellValue(cents / 100);

String _dateBr(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} às '
      '${two(t.hour)}:${two(t.minute)}';
}

// ---------------------------------------------------------------- escrita

/// Faixa de uma tabela com filtro: linha do cabeçalho (0-based), número de
/// colunas e última linha (0-based; igual ao cabeçalho quando vazia).
class _Table {
  final int headerRow;
  final int columns;
  final int lastRow;

  const _Table(this.headerRow, this.columns, this.lastRow);

  /// `A4:F10` (1-based, como o Excel).
  String get ref {
    final lastColumn = String.fromCharCode('A'.codeUnitAt(0) + columns - 1);
    return 'A${headerRow + 1}:$lastColumn${lastRow + 1}';
  }
}

class _Writer {
  final Sheet sheet;

  _Writer(this.sheet);

  void setWidths(List<double> widths) {
    for (var i = 0; i < widths.length; i++) {
      sheet.setColumnWidth(i, widths[i]);
    }
  }

  void cell(int row, int column, CellValue value, [CellStyle? style]) =>
      sheet.updateCell(
        CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row),
        value,
        cellStyle: style,
      );

  /// Texto sempre como texto: nunca vira fórmula.
  void text(int row, int column, String value) =>
      cell(row, column, TextCellValue(value));

  void title(int row, String value) =>
      cell(row, 0, TextCellValue(value), _styles.title);

  void section(int row, String value) =>
      cell(row, 0, TextCellValue(value), _styles.section);

  void note(int row, String value) =>
      cell(row, 0, TextCellValue(value), _styles.note);

  void header(int row, List<String> labels) {
    for (var i = 0; i < labels.length; i++) {
      cell(row, i, TextCellValue(labels[i]), _styles.header);
    }
  }
}

final _styles = _Styles();

class _Styles {
  static final _navy = ExcelColor.fromHexString('#0B2545');
  static final _soft = ExcelColor.fromHexString('#E8EFFE');
  static final _gray = ExcelColor.fromHexString('#5A6478');

  static final _brl = NumFormat.custom(
    formatCode: r'"R$ "#,##0.00;"-R$ "#,##0.00',
  );

  final title = CellStyle(bold: true, fontSize: 14, fontColorHex: _navy);
  final section = CellStyle(bold: true, fontSize: 12, fontColorHex: _navy);
  final note = CellStyle(italic: true, fontColorHex: _gray);
  final header = CellStyle(
    bold: true,
    fontColorHex: ExcelColor.white,
    backgroundColorHex: _navy,
  );
  final money = CellStyle(numberFormat: _brl);
  final moneyTotal = CellStyle(
    bold: true,
    backgroundColorHex: _soft,
    numberFormat: _brl,
  );
  final percent = CellStyle(numberFormat: NumFormat.custom(formatCode: '0.0%'));
  final date = CellStyle(
    numberFormat: NumFormat.custom(formatCode: 'dd/mm/yyyy'),
    horizontalAlign: HorizontalAlign.Left,
  );
  final time = CellStyle(
    numberFormat: NumFormat.standard_20,
    horizontalAlign: HorizontalAlign.Left,
  );
  final dateTime = CellStyle(
    numberFormat: NumFormat.custom(formatCode: 'dd/mm/yyyy hh:mm'),
    horizontalAlign: HorizontalAlign.Left,
  );
}
