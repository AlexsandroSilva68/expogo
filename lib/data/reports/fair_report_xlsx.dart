import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../domain/reports/fair_report.dart';
import '../user/minha_feira_store.dart' show formatBrl;
import 'xlsx_charts.dart';
import 'xlsx_sheet_views.dart';
import 'xlsx_style.dart';

/// Nomes das três abas, nesta ordem.
const String kSummarySheet = 'Resumo geral';
const String kVisitsSheet = 'Visitas';
const String kExpensesSheet = 'Gastos e orçamento';

/// Tabelas nativas das abas de relatório.
const String kVisitsTable = 'TabelaVisitas';
const String kExpensesTable = 'TabelaGastos';

/// Cabeçalhos das tabelas principais (também os nomes das colunas das
/// tabelas nativas).
const List<String> kVisitsColumns = [
  'Ordem',
  'Expositor',
  'Categoria',
  'Status',
  'Região',
  'Referência próxima',
];
const List<String> kExpensesColumns = [
  'Data do registro',
  'Descrição',
  'Expositor',
  'Agrupamento',
  'Valor',
];

const String kStatusVisited = 'Visitado';
const String kStatusPending = 'Pendente';

/// `ExpoGo_ABCasa_2026_20261028_1405.xlsx`.
String fairReportExcelFileName(DateTime generatedAt) {
  final t = generatedAt;
  return 'ExpoGo_ABCasa_2026_${t.year}${_two(t.month)}${_two(t.day)}_'
      '${_two(t.hour)}${_two(t.minute)}.xlsx';
}

/// Gera o Excel completo do relatório, com **exatamente três abas**:
///
/// - **Resumo geral** — painel: quatro indicadores, os **três únicos
///   gráficos** do arquivo e os destaques;
/// - **Visitas** — relatório em tabela, sem gráficos;
/// - **Gastos e orçamento** — relatório financeiro em tabela, sem gráficos.
///
/// Puro: recebe o relatório já calculado e devolve os bytes.
///
/// - As três abas identificam o mesmo instante, o da captura dos dados
///   ("Dados registrados até…").
/// - Indicadores e resumos são da feira inteira naquele instante, gravados
///   como valores: os filtros das tabelas só ocultam linhas, e o arquivo
///   sai sem nenhum filtro aplicado.
/// - **Nunca há fórmula em célula.** Todo texto (inclusive o digitado pelo
///   visitante) vai como texto; totais e percentuais são calculados no Dart,
///   em centavos inteiros, e gravados como valores.
/// - Os gráficos apontam para as tabelas de resumo das abas de relatório e
///   levam uma cópia dos mesmos valores (ver `xlsx_charts.dart`).
/// - Nada é inventado: sem visitas, gastos ou orçamento, o arquivo diz isso
///   no lugar do dado, e o gráfico correspondente dá lugar a um aviso.
/// - Falha ao montar um gráfico ou o pacote é **erro** (a exportação falha
///   e o visitante é avisado), nunca um arquivo sem o gráfico.
Uint8List buildFairReportXlsx(FairReport report) {
  final excel = Excel.createExcel();
  excel.rename(excel.getDefaultSheet()!, kSummarySheet);
  final summary = _Writer(excel[kSummarySheet], kSummarySheet);
  final visits = _Writer(excel[kVisitsSheet], kVisitsSheet);
  final expenses = _Writer(excel[kExpensesSheet], kExpensesSheet);
  excel.setDefaultSheet(kSummarySheet);

  final s = ReportStyles();
  final visitsLayout = _writeVisits(visits, report, s);
  final expensesLayout = _writeExpenses(expenses, report, s);
  final charts = _writeSummary(
    summary,
    report,
    s,
    visitsLayout,
    expensesLayout,
  );

  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('O pacote excel não gerou o arquivo.');
  }
  return applySheetViewOptions(bytes, {
    kSummarySheet: SheetViewOptions(
      showGridLines: false,
      landscapeFitToWidth: true,
      tabColor: XlsxPalette.navy,
      charts: charts,
    ),
    kVisitsSheet: SheetViewOptions(
      frozenRows: _headerRow + 1,
      showGridLines: false,
      landscapeFitToWidth: true,
      tabColor: XlsxPalette.navy,
      table: visitsLayout.table,
    ),
    kExpensesSheet: SheetViewOptions(
      frozenRows: _headerRow + 1,
      showGridLines: false,
      landscapeFitToWidth: true,
      tabColor: XlsxPalette.navy,
      table: expensesLayout.table,
    ),
  });
}

/// Linha (a partir de 0) do cabeçalho das tabelas principais: título,
/// identificação e a faixa de indicadores (rótulo e valor) vêm antes. As
/// cinco primeiras linhas ficam congeladas.
const int _headerRow = 4;

// ------------------------------------------------------------------ Visitas

/// Posições da aba Visitas usadas pelo gráfico do Resumo.
class _VisitsLayout {
  final XlsxTableSpec? table;

  /// Linha do cabeçalho de "Resumo por categoria" (Realizadas em B,
  /// Pendentes em C) e a linha do total geral, ou `null` sem visitas.
  final int? categoryHeaderRow;
  final int? categoryTotalRow;

  _VisitsLayout(this.table, this.categoryHeaderRow, this.categoryTotalRow);
}

_VisitsLayout _writeVisits(_Writer w, FairReport r, ReportStyles s) {
  final visits = r.snapshot.visits;
  final c = r.completion;
  // A coluna A recebe a Ordem e, no resumo, o nome da categoria.
  w.widths([22, 34, 24, 16, 24, 42]);
  w.reportHeader('Relatório de visitas', 5, r, s);

  w.strip(2, 0, 5, s, {
    0: ('Visitas planejadas', IntCellValue(c.total), s.stripValue()),
    1: ('Realizadas', IntCellValue(c.done), s.stripValue()),
    2: ('Pendentes', IntCellValue(c.pending), s.stripValue()),
    3: c.fraction == null
        ? ('Conclusão', TextCellValue(kNoPlannedVisits), s.stripAbsent)
        : (
            'Conclusão',
            DoubleCellValue(c.fraction!),
            s.stripValue(format: XlsxFormats.percent),
          ),
  });

  // Tabela principal: todas as visitas planejadas.
  w.header(_headerRow, 0, kVisitsColumns, s);
  var row = _headerRow + 1;
  for (var i = 0; i < visits.length; i++) {
    final v = visits[i];
    w.cell(row, 0, IntCellValue(i + 1), s.order);
    w.text(row, 1, v.name, s.text);
    w.textOr(row, 2, v.category, s);
    w.text(
      row,
      3,
      v.visited ? kStatusVisited : kStatusPending,
      v.visited ? s.statusDone : s.statusPending,
    );
    w.textOr(row, 4, v.region, s);
    w.textOr(row, 5, v.nearbyReference, s);
    row++;
  }
  XlsxTableSpec? table;
  if (visits.isEmpty) {
    w.text(
      row++,
      0,
      'Nenhuma visita planejada. Adicione expositores em "Minhas visitas".',
      s.muted,
    );
  } else {
    table = XlsxTableSpec(
      name: kVisitsTable,
      ref: 'A${_headerRow + 1}:F$row',
      columns: kVisitsColumns,
    );
  }
  // Resumo por categoria, com o total geral, na margem da tabela.
  row += 1;
  w.section(row++, 0, 5, 'Resumo por categoria', s);
  final headerRow = row;
  w.header(row++, 0, const [
    'Categoria',
    'Realizadas',
    'Pendentes',
    'Total planejado',
    '% concluído',
  ], s);
  final categories = r.categoryVisits;
  if (categories.isEmpty) {
    w.text(row, 0, 'Nenhuma visita planejada.', s.muted);
    return _VisitsLayout(table, null, null);
  }
  for (var i = 0; i < categories.length; i++) {
    final cat = categories[i];
    w.summaryRow(
      row++,
      0,
      i,
      s,
      [
        TextCellValue(cat.category),
        IntCellValue(cat.done),
        IntCellValue(cat.pending),
        IntCellValue(cat.total),
        DoubleCellValue(cat.fraction),
      ],
      formats: {4: XlsxFormats.percent},
    );
  }
  final totalRow = row;
  w.totalRow(
    row,
    0,
    s,
    [
      TextCellValue('Total geral'),
      IntCellValue(c.done),
      IntCellValue(c.pending),
      IntCellValue(c.total),
      DoubleCellValue(c.fraction!),
    ],
    formats: {4: XlsxFormats.percent},
  );
  return _VisitsLayout(table, headerRow, totalRow);
}

// ------------------------------------------------------------------ Gastos

/// Posições da aba Gastos usadas pelos gráficos do Resumo.
class _ExpensesLayout {
  final XlsxTableSpec? table;

  /// "Gastos por data de registro": primeira linha de dados (A = data,
  /// C = total).
  final int dailyFirstRow;

  /// "Resumo por agrupamento": primeira linha de dados (A = agrupamento,
  /// C = valor total).
  final int groupFirstRow;

  _ExpensesLayout(this.table, this.dailyFirstRow, this.groupFirstRow);
}

_ExpensesLayout _writeExpenses(_Writer w, FairReport r, ReportStyles s) {
  final expenses = r.snapshot.expenses;
  final b = r.budget;
  // A coluna A recebe a data e, no resumo, o nome do agrupamento.
  w.widths([26, 34, 28, 26, 16]);
  w.reportHeader('Relatório financeiro', 4, r, s);

  final (balanceLabel, balanceValue, balanceStyle) = _balance(b, s);
  w.strip(2, 0, 4, s, {
    0: b.budgetCents == null
        ? ('Orçamento da feira', TextCellValue(kBudgetNotSet), s.stripAbsent)
        : (
            'Orçamento da feira',
            _money(b.budgetCents!),
            s.stripValue(format: XlsxFormats.money),
          ),
    1: (
      'Total de despesas',
      _money(b.spentCents),
      s.stripValue(format: XlsxFormats.money),
    ),
    2: (balanceLabel, balanceValue, balanceStyle),
    // % utilizado só com orçamento válido.
    if (b.fraction != null)
      3: (
        '% utilizado',
        DoubleCellValue(b.fraction!),
        s.stripValue(format: XlsxFormats.percent, alert: b.exceeded),
      ),
  });

  // Tabela principal: todas as despesas registradas.
  w.header(_headerRow, 0, kExpensesColumns, s);
  var row = _headerRow + 1;
  for (final e in expenses) {
    w.cell(row, 0, DateTimeCellValue.fromDateTime(e.registeredAt), s.dateTime);
    w.text(row, 1, e.description, s.text);
    if (e.expositorName != null) w.text(row, 2, e.expositorName!, s.text);
    // O mesmo nome do resumo por agrupamento, para o filtro coincidir.
    w.text(row, 3, r.groupNameOf(e), s.text);
    w.cell(row, 4, _money(e.valueCents), s.money);
    row++;
  }
  XlsxTableSpec? table;
  if (expenses.isEmpty) {
    w.text(row++, 0, 'Nenhum gasto registrado.', s.muted);
  } else {
    table = XlsxTableSpec(
      name: kExpensesTable,
      ref: 'A${_headerRow + 1}:E$row',
      columns: kExpensesColumns,
    );
  }

  // Gastos por data de registro.
  row += 1;
  w.section(row++, 0, 4, 'Gastos por data de registro', s);
  w.header(row++, 0, const [
    'Data',
    'Despesas',
    'Total registrado',
    'Total acumulado',
  ], s);
  final dailyFirstRow = row;
  if (r.dailyTotals.isEmpty) {
    w.text(row++, 0, 'Nenhum gasto registrado.', s.muted);
  }
  for (var i = 0; i < r.dailyTotals.length; i++) {
    final d = r.dailyTotals[i];
    w.summaryRow(
      row++,
      0,
      i,
      s,
      [
        DateCellValue.fromDateTime(d.day),
        IntCellValue(d.count),
        _money(d.totalCents),
        _money(d.cumulativeCents),
      ],
      formats: {0: XlsxFormats.date, 2: XlsxFormats.money, 3: XlsxFormats.money},
    );
  }

  // Resumo por agrupamento. A origem (expositor ou "Outro") continua na
  // chave do agrupamento; só aparece no nome quando há homônimos.
  row += 1;
  w.section(row++, 0, 4, 'Resumo por agrupamento', s);
  w.header(row++, 0, const [
    'Agrupamento',
    'Despesas',
    'Valor total',
    '% do total gasto',
  ], s);
  final groupFirstRow = row;
  if (r.groupTotals.isEmpty) {
    w.text(row++, 0, 'Nenhum gasto registrado.', s.muted);
  }
  for (var i = 0; i < r.groupTotals.length; i++) {
    final g = r.groupTotals[i];
    w.summaryRow(
      row++,
      0,
      i,
      s,
      [
        TextCellValue(g.displayLabel),
        IntCellValue(g.count),
        _money(g.totalCents),
        DoubleCellValue(g.totalCents / r.totalSpentCents),
      ],
      formats: {2: XlsxFormats.money, 3: XlsxFormats.percent},
    );
  }

  // Total geral, ao final. As colunas do meio ficam vazias para o rótulo
  // transbordar sobre elas.
  row += 1;
  w.totalRow(
    row,
    0,
    s,
    [
      TextCellValue(
        'Total geral das despesas · ${expenses.length} registro(s)',
      ),
      null,
      null,
      null,
      _money(r.totalSpentCents),
    ],
    formats: {4: XlsxFormats.money},
  );
  return _ExpensesLayout(table, dailyFirstRow, groupFirstRow);
}

// ------------------------------------------------------------ Resumo geral

List<XlsxChartSpec> _writeSummary(
  _Writer w,
  FairReport r,
  ReportStyles s,
  _VisitsLayout visits,
  _ExpensesLayout expenses,
) {
  final snap = r.snapshot;
  final c = r.completion;
  final b = r.budget;
  // Cartões de 2 colunas, separados por colunas estreitas.
  w.widths([14, 14, 2, 14, 14, 2, 14, 14, 2, 14, 14]);
  w.reportHeader('Resumo geral', 10, r, s);
  w.height(2, 8);

  // Quatro indicadores.
  w.card(
    3,
    0,
    'Visitas realizadas',
    IntCellValue(c.done),
    s.kpiValue(),
    c.total == 0 ? 'nenhuma visita planejada' : 'de ${c.total} planejadas',
    s,
  );
  final completion = c.fraction;
  w.card(
    3,
    3,
    'Conclusão das visitas',
    completion == null
        ? TextCellValue(kNoPlannedVisits)
        : DoubleCellValue(completion),
    completion == null ? s.kpiAbsent : s.kpiValue(format: XlsxFormats.percent),
    completion == null ? '' : 'das visitas planejadas',
    s,
  );
  // O orçamento da feira fica identificável aqui, como informação
  // complementar do total gasto.
  w.card(
    3,
    6,
    'Total gasto',
    _money(b.spentCents),
    s.kpiValue(format: XlsxFormats.money),
    b.budgetCents == null
        ? kBudgetNotSetIndicator
        : 'Orçamento da feira: ${formatBrl(b.budgetCents!)}',
    s,
  );
  final (balanceLabel, balanceValue, _) = _balance(b, s);
  w.card(
    3,
    9,
    balanceLabel,
    balanceValue,
    b.balanceCents == null
        ? s.kpiAbsent
        : s.kpiValue(format: XlsxFormats.money, alert: b.exceeded),
    b.fraction == null
        ? 'defina em Meus gastos'
        : '${formatPercentBr(b.fraction!)} do orçamento utilizado',
    s,
  );
  w.height(6, 10);

  // Três gráficos: rosca e gastos por dia lado a lado; a distribuição dos
  // gastos, com rótulos mais longos, na largura toda.
  const visitsAnchor = XlsxAnchor(0, 7, 5, 24);
  const dailyAnchor = XlsxAnchor(6, 7, 11, 24);
  const groupAnchor = XlsxAnchor(0, 25, 11, 42);
  final charts = <XlsxChartSpec>[];
  final header = visits.categoryHeaderRow;
  final total = visits.categoryTotalRow;
  if (header == null || total == null) {
    w.placeholder(visitsAnchor, 'Sem visitas planejadas.', s);
  } else {
    charts.add(
      XlsxChartSpec(
        title: 'Visitas: realizadas × pendentes',
        kind: XlsxChartKind.doughnut,
        // Os rótulos e os totais vêm do cabeçalho e da linha de total de
        // "Resumo por categoria", na aba Visitas.
        categories: XlsxChartCategories.text(
          XlsxRange.row(kVisitsSheet, header, 1, 2),
          const ['Realizadas', 'Pendentes'],
        ),
        series: XlsxChartSeries(
          name: 'Visitas',
          color: XlsxPalette.primary,
          range: XlsxRange.row(kVisitsSheet, total, 1, 2),
          values: [c.done, c.pending],
        ),
        pointColors: const [XlsxPalette.success, XlsxPalette.warning],
        anchor: visitsAnchor,
        showValues: true,
        labelFormat: _countLabelFormat,
      ),
    );
  }
  if (snap.expenses.isEmpty) {
    w.placeholder(dailyAnchor, 'Sem gastos registrados.', s);
    w.placeholder(groupAnchor, 'Sem gastos registrados.', s);
  } else {
    final days = r.dailyTotals;
    final dFirst = expenses.dailyFirstRow;
    final dLast = dFirst + days.length - 1;
    charts.add(
      XlsxChartSpec(
        title: 'Gastos por data de registro',
        kind: XlsxChartKind.column,
        categories: XlsxChartCategories.dates(
          XlsxRange.column(kExpensesSheet, 0, dFirst, dLast),
          [for (final d in days) d.day],
        ),
        series: XlsxChartSeries(
          name: 'Total registrado',
          color: XlsxPalette.primary,
          range: XlsxRange.column(kExpensesSheet, 2, dFirst, dLast),
          values: [for (final d in days) d.totalCents / 100],
        ),
        anchor: dailyAnchor,
        valueFormat: _moneyAxisFormat,
      ),
    );
    final groups = r.groupTotals;
    final gFirst = expenses.groupFirstRow;
    final gLast = gFirst + groups.length - 1;
    charts.add(
      XlsxChartSpec(
        title: 'Distribuição dos gastos por agrupamento',
        kind: XlsxChartKind.bar,
        categories: XlsxChartCategories.text(
          XlsxRange.column(kExpensesSheet, 0, gFirst, gLast),
          [for (final g in groups) g.displayLabel],
        ),
        series: XlsxChartSeries(
          name: 'Valor total',
          color: XlsxPalette.primary,
          range: XlsxRange.column(kExpensesSheet, 2, gFirst, gLast),
          values: [for (final g in groups) g.totalCents / 100],
        ),
        anchor: groupAnchor,
        valueFormat: _moneyFormat,
        showValues: true,
        hideValueAxis: true,
      ),
    );
  }

  // Destaques: o que os cartões não mostram.
  var row = 44;
  w.section(row++, 0, 10, 'Destaques', s);
  w.mergedHeader(row++, s);
  var i = 0;
  void highlight(String label, CellValue value, String detail) =>
      w.highlight(row++, i++, label, value, detail, s);

  final mostVisited = r.mostVisitedCategories;
  highlight(
    'Categoria mais visitada',
    TextCellValue(
      mostVisited?.categories.join(', ') ?? 'Nenhuma visita realizada',
    ),
    mostVisited == null
        ? ''
        : '${mostVisited.count} realizada(s)'
              '${mostVisited.categories.length > 1 ? ' cada (empate)' : ''}',
  );
  final mostPending = r.mostPendingCategories;
  highlight(
    'Categoria com mais visitas pendentes',
    TextCellValue(
      mostPending?.categories.join(', ') ?? 'Nenhuma visita pendente',
    ),
    mostPending == null
        ? ''
        : '${mostPending.count} pendente(s)'
              '${mostPending.categories.length > 1 ? ' cada (empate)' : ''}',
  );
  final peak = r.peakDay;
  highlight(
    'Dia de maior gasto registrado',
    TextCellValue(peak == null ? 'Nenhum gasto registrado' : _dateBr(peak.day)),
    peak == null
        ? ''
        : '${formatBrl(peak.totalCents)} em ${peak.count} despesa(s)',
  );
  final notPlanned = r.favoritesNotPlanned;
  highlight(
    'Favoritos ainda não planejados',
    IntCellValue(notPlanned.length),
    snap.favorites.isEmpty
        ? 'nenhum expositor favoritado'
        : notPlanned.isEmpty
        ? 'todos os favoritos estão em Minhas visitas'
        : 'de ${snap.favorites.length} favorito(s): '
              '${notPlanned.take(3).map((f) => f.name).join(', ')}'
              '${notPlanned.length > 3 ? '…' : ''}',
  );
  return charts;
}

// ---------------------------------------------------------------- valores

const String _moneyFormat = r'"R$ "#,##0.00';

/// Eixo de reais sem centavos (rótulos curtos).
const String _moneyAxisFormat = r'"R$ "#,##0';

/// Contagens nos rótulos; o zero não aparece (uma fatia vazia não ganha um
/// "0" sobreposto).
const String _countLabelFormat = '#,##0;-#,##0;;';

/// Saldo disponível, ou o valor ultrapassado (positivo, em vermelho, com o
/// rótulo dizendo o que é); sem orçamento, "Não definido".
(String, CellValue, CellStyle) _balance(BudgetUsage b, ReportStyles s) {
  final balance = b.balanceCents;
  if (balance == null) {
    return ('Saldo disponível', TextCellValue(kBudgetNotSet), s.stripAbsent);
  }
  if (b.exceeded) {
    return (
      'Valor ultrapassado',
      _money(-balance),
      s.stripValue(format: XlsxFormats.money, alert: true),
    );
  }
  return (
    'Saldo disponível',
    _money(balance),
    s.stripValue(format: XlsxFormats.money),
  );
}

/// Reais a partir de centavos inteiros: `cents / 100` é o double mais
/// próximo do valor exato, e o Excel o mostra com duas casas.
CellValue _money(int cents) => DoubleCellValue(cents / 100);

String _two(int v) => v.toString().padLeft(2, '0');

String _dateBr(DateTime t) => '${_two(t.day)}/${_two(t.month)}/${t.year}';

String _dateTimeBr(DateTime t) =>
    '${_dateBr(t)} às ${_two(t.hour)}:${_two(t.minute)}';

// ---------------------------------------------------------------- escrita

class _Writer {
  final Sheet sheet;
  final String name;

  _Writer(this.sheet, this.name);

  void widths(List<double> widths) {
    for (var i = 0; i < widths.length; i++) {
      sheet.setColumnWidth(i, widths[i]);
    }
  }

  void height(int row, double h) => sheet.setRowHeight(row, h);

  void cell(int row, int column, CellValue? value, CellStyle style) =>
      sheet.updateCell(
        CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row),
        value,
        cellStyle: style,
      );

  /// Texto sempre como texto: nunca vira fórmula.
  void text(int row, int column, String value, CellStyle style) =>
      cell(row, column, TextCellValue(value), style);

  /// Texto do catálogo, ou "Não disponível" em cinza.
  void textOr(int row, int column, String? value, ReportStyles s) =>
      value == null
      ? text(row, column, kNotAvailable, s.muted)
      : text(row, column, value, s.text);

  void merge(int r1, int c1, int r2, int c2) => sheet.merge(
    CellIndex.indexByColumnRow(columnIndex: c1, rowIndex: r1),
    CellIndex.indexByColumnRow(columnIndex: c2, rowIndex: r2),
  );

  /// Faixa azul-marinho do título, das colunas 0 a [lastColumn].
  void titleBand(int row, int lastColumn, String title, ReportStyles s) {
    text(row, 0, title, s.titleBand);
    merge(row, 0, row, lastColumn);
    height(row, 30);
  }

  /// Cabeçalho das três abas: faixa com o título e a identificação, com o
  /// instante em que os dados foram capturados para a exportação.
  void reportHeader(
    String title,
    int lastColumn,
    FairReport r,
    ReportStyles s,
  ) {
    titleBand(0, lastColumn, title, s);
    text(
      1,
      0,
      'ExpoGo · ${r.snapshot.fairName} · Dados registrados até '
      '${_dateTimeBr(r.snapshot.generatedAt)}',
      s.subtitle,
    );
    merge(1, 0, 1, lastColumn);
  }

  void section(int row, int c1, int c2, String title, ReportStyles s) {
    for (var c = c1; c <= c2; c++) {
      cell(row, c, c == c1 ? TextCellValue(title) : null, s.section);
    }
    height(row, 22);
  }

  void header(int row, int firstColumn, List<String> labels, ReportStyles s) {
    for (var i = 0; i < labels.length; i++) {
      text(row, firstColumn + i, labels[i], s.tableHeader);
    }
    height(row, 20);
  }

  /// Faixa discreta de indicadores (rótulo em cima, valor embaixo) das
  /// colunas [c1] a [c2]; as colunas sem indicador só recebem o fundo.
  void strip(
    int row,
    int c1,
    int c2,
    ReportStyles s,
    Map<int, (String, CellValue, CellStyle)> items,
  ) {
    for (var c = c1; c <= c2; c++) {
      final item = items[c];
      if (item == null) {
        cell(row, c, null, s.stripFill);
        cell(row + 1, c, null, s.stripFill);
      } else {
        text(row, c, item.$1, s.stripLabel);
        cell(row + 1, c, item.$2, item.$3);
      }
    }
    height(row, 14);
    height(row + 1, 20);
  }

  /// Cartão de indicador de duas colunas: rótulo, valor e dica.
  void card(
    int row,
    int column,
    String label,
    CellValue value,
    CellStyle valueStyle,
    String hint,
    ReportStyles s,
  ) {
    text(row, column, label, s.kpiLabel);
    merge(row, column, row, column + 1);
    cell(row + 1, column, value, valueStyle);
    merge(row + 1, column, row + 1, column + 1);
    text(row + 2, column, hint, s.kpiHint);
    merge(row + 2, column, row + 2, column + 1);
    height(row, 18);
    height(row + 1, 30);
    height(row + 2, 16);
  }

  /// Linha de tabela de resumo, a partir de [firstColumn]; [index] alterna
  /// o fundo.
  void summaryRow(
    int row,
    int firstColumn,
    int index,
    ReportStyles s,
    List<CellValue?> values, {
    Map<int, NumFormat> formats = const {},
  }) {
    for (var i = 0; i < values.length; i++) {
      cell(
        row,
        firstColumn + i,
        values[i],
        s.summaryCell(striped: index.isOdd, format: formats[i]),
      );
    }
  }

  void totalRow(
    int row,
    int firstColumn,
    ReportStyles s,
    List<CellValue?> values, {
    Map<int, NumFormat> formats = const {},
  }) {
    for (var i = 0; i < values.length; i++) {
      cell(row, firstColumn + i, values[i], s.total(format: formats[i]));
    }
    height(row, 20);
  }

  /// Cabeçalho da tabela de destaques (Indicador | Valor | Detalhe), com as
  /// mesmas mesclagens das linhas.
  void mergedHeader(int row, ReportStyles s) {
    text(row, 0, 'Indicador', s.mergedHeader);
    merge(row, 0, row, 3);
    text(row, 4, 'Valor', s.mergedHeader);
    merge(row, 4, row, 7);
    text(row, 8, 'Detalhe', s.mergedHeader);
    merge(row, 8, row, 10);
    height(row, 20);
  }

  void highlight(
    int row,
    int index,
    String label,
    CellValue value,
    String detail,
    ReportStyles s,
  ) {
    final striped = index.isOdd;
    cell(
      row,
      0,
      TextCellValue(label),
      s.summaryCell(striped: striped, bold: true, border: false),
    );
    merge(row, 0, row, 3);
    cell(row, 4, value, s.highlightValue(striped: striped));
    merge(row, 4, row, 7);
    cell(row, 8, TextCellValue(detail), s.highlightDetail(striped: striped));
    merge(row, 8, row, 10);
    height(row, 30);
  }

  /// Aviso no lugar de um gráfico sem dados (canto superior esquerdo da
  /// área do gráfico).
  void placeholder(XlsxAnchor anchor, String message, ReportStyles s) =>
      text(anchor.fromRow, anchor.fromColumn, message, s.chartPlaceholder);
}
