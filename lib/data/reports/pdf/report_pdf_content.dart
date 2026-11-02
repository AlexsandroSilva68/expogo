import '../../../domain/reports/fair_report.dart';
import '../../user/minha_feira_store.dart' show formatBrl;
import '../report_kind.dart';

/// Conteúdo dos três PDFs (F5.5 Parte 2), já calculado e formatado a partir
/// do [FairReport] — o mesmo da captura do Excel.
///
/// Puro e testável: aqui ficam os textos, valores e totais; o desenho
/// (`report_pdf.dart`) só os dispõe na página. Os textos de um PDF com
/// fonte embutida não são legíveis no arquivo, então os testes de conteúdo
/// conferem este modelo.
///
/// - Valores em reais vêm de centavos inteiros ([formatBrl]); percentuais,
///   de [formatPercentBr]. Nenhum ponto flutuante entra num valor exibido.
/// - Nada é inventado: sem dado, a frase de ausência; nenhuma data de
///   visita (o aplicativo não a registra).

/// Linhas de uma tabela acima disso tornam o PDF grande demais (ver
/// [ReportTooLargeException]).
const int kPdfMaxTableRows = 5000;

/// Teto de caracteres de uma célula de tabela. O pacote `pdf` não divide
/// uma linha entre páginas: um texto sem limite (a descrição de um gasto é
/// livre) poderia gerar uma linha mais alta que a página. O texto completo
/// continua no Excel.
const int kPdfCellMaxChars = 300;

/// Quantos agrupamentos o gráfico do Resumo mostra; os demais viram uma
/// barra "Demais agrupamentos (N)".
const int kPdfSummaryMaxBars = 8;

/// Teto de caracteres do rótulo de uma barra do Resumo (a coluna de
/// rótulos é estreita); acima disso, abreviado com "…" e sinalizado.
const int kPdfBarLabelMaxChars = 60;

/// Marca, no PDF, cada sequência de caracteres que a fonte não desenha.
const String kPdfUnsupportedMarker = '[?]';

/// Adapta um texto à fonte do PDF: cada sequência de caracteres que a fonte
/// não desenha vira [kPdfUnsupportedMarker] (sem isso, o pacote desenharia
/// uma caixa por caractere), e `replaced` diz se isso aconteceu. O texto
/// original não muda: no banco e no Excel ele continua completo.
typedef PdfTextCleaner = ({String text, bool replaced}) Function(String text);

({String text, bool replaced}) _keep(String text) =>
    (text: text, replaced: false);

/// O que precisou ser adaptado nos textos de um documento, para a nota
/// dele ([pdfAdaptationNote]).
class PdfTextLog {
  bool replaced = false;
  bool abbreviated = false;
}

/// Nota do documento quando algum texto foi adaptado, ou `null` quando
/// nenhum foi. Os dois casos juntos viram uma nota só.
String? pdfAdaptationNote(PdfTextLog log) {
  if (log.replaced && log.abbreviated) {
    return 'Alguns caracteres não puderam ser representados neste PDF '
        '(indicados por $kPdfUnsupportedMarker) e textos longos foram '
        'abreviados (terminados em …). Consulte o relatório Excel para '
        'visualizar o texto original completo.';
  }
  if (log.replaced) {
    return 'Alguns caracteres não puderam ser representados neste PDF '
        '(indicados por $kPdfUnsupportedMarker). Consulte o relatório Excel '
        'para visualizar o texto original.';
  }
  if (log.abbreviated) {
    return 'Textos longos foram abreviados neste PDF (terminados em …). '
        'Consulte o relatório Excel para visualizar o conteúdo completo.';
  }
  return null;
}

/// O relatório tem mais linhas do que um PDF comporta com razoabilidade.
class ReportTooLargeException implements Exception {
  final ReportKind kind;
  final int rows;

  const ReportTooLargeException(this.kind, this.rows);

  @override
  String toString() =>
      'ReportTooLargeException(${kind.name}): $rows linhas (máximo '
      '$kPdfMaxTableRows)';
}

/// Tom de destaque de um valor ou de uma célula.
enum PdfTone { normal, success, warning, alert, muted }

/// Indicador da faixa do topo (rótulo, valor e um complemento opcional).
class PdfKpi {
  final String label;
  final String value;
  final String? detail;
  final PdfTone tone;

  const PdfKpi(
    this.label,
    this.value, {
    this.detail,
    this.tone = PdfTone.normal,
  });
}

/// Alinhamento de uma coluna.
enum PdfAlign { left, center, right }

/// Célula: texto e tom.
class PdfCell {
  final String text;
  final PdfTone tone;

  const PdfCell(this.text, [this.tone = PdfTone.normal]);
}

/// Tabela com cabeçalho repetido a cada página e, opcionalmente, uma linha
/// de total. Sem linhas, mostra [emptyMessage].
class PdfTable {
  final List<String> header;
  final List<double> flex;
  final List<PdfAlign> align;
  final List<List<PdfCell>> rows;
  final List<String>? total;
  final String emptyMessage;

  PdfTable({
    required this.header,
    required this.flex,
    required this.align,
    required this.rows,
    this.total,
    required this.emptyMessage,
  }) : assert(flex.length == header.length && align.length == header.length);
}

/// Barra do gráfico de agrupamentos.
class PdfBar {
  final String label;
  final int cents;

  const PdfBar(this.label, this.cents);
}

/// Destaque do Resumo: rótulo, valor e detalhe.
class PdfHighlight {
  final String label;
  final String value;
  final String detail;

  const PdfHighlight(this.label, this.value, this.detail);
}

/// Cabeçalho comum: título do documento e a identificação com o instante
/// da captura (o mesmo do Excel).
class PdfHeader {
  final String title;
  final String subtitle;

  const PdfHeader(this.title, this.subtitle);
}

PdfHeader _header(ReportKind kind, FairReport r) => PdfHeader(
  kind.title,
  'ExpoGo · ${r.snapshot.fairName} · Dados registrados até '
  '${pdfDateTimeBr(r.snapshot.generatedAt)}',
);

// ----------------------------------------------------------------- Resumo

class SummaryContent {
  final PdfHeader header;
  final List<PdfKpi> kpis;
  final int visitsDone;
  final int visitsPending;

  /// Até [kPdfSummaryMaxBars] agrupamentos e, se houver mais, a barra
  /// "Demais agrupamentos (N)". A soma é sempre o total gasto.
  final List<PdfBar> bars;

  /// Nota sob o gráfico quando há agrupamentos consolidados.
  final String? barsNote;
  final List<PdfHighlight> highlights;

  /// Nota de textos adaptados ([pdfAdaptationNote]), ou `null`.
  final String? note;

  const SummaryContent({
    required this.header,
    required this.kpis,
    required this.visitsDone,
    required this.visitsPending,
    required this.bars,
    required this.barsNote,
    required this.highlights,
    required this.note,
  });
}

SummaryContent summaryContentOf(FairReport r, {PdfTextCleaner clean = _keep}) {
  final c = r.completion;
  final b = r.budget;
  final snap = r.snapshot;
  final log = PdfTextLog();
  String txt(String t, [int max = kPdfCellMaxChars]) =>
      pdfCellText(t, clean: clean, log: log, max: max);

  final balance = _balanceKpi(b);
  final kpis = [
    PdfKpi(
      'Visitas realizadas',
      '${c.done}',
      detail: c.total == 0
          ? 'nenhuma visita planejada'
          : 'de ${c.total} planejadas',
    ),
    PdfKpi(
      'Conclusão das visitas',
      c.fraction == null ? kNoPlannedVisits : formatPercentBr(c.fraction!),
      detail: c.fraction == null ? null : 'das visitas planejadas',
      tone: c.fraction == null ? PdfTone.muted : PdfTone.normal,
    ),
    PdfKpi(
      'Total gasto',
      formatBrl(b.spentCents),
      detail: b.budgetCents == null
          ? kBudgetNotSetIndicator
          : 'Orçamento da feira: ${formatBrl(b.budgetCents!)}',
    ),
    PdfKpi(
      balance.label,
      balance.value,
      detail: b.fraction == null
          ? 'defina em Meus gastos'
          : '${formatPercentBr(b.fraction!)} do orçamento utilizado',
      tone: balance.tone,
    ),
  ];

  // Os maiores agrupamentos, do maior para o menor (no empate, a ordem do
  // relatório); o resto, somado numa barra só.
  final ordered = [...r.groupTotals]
    ..sort((x, y) => y.totalCents.compareTo(x.totalCents));
  final List<PdfBar> bars;
  String? note;
  if (ordered.length <= kPdfSummaryMaxBars) {
    bars = [
      for (final g in ordered)
        PdfBar(txt(g.displayLabel, kPdfBarLabelMaxChars), g.totalCents),
    ];
  } else {
    final top = ordered.take(kPdfSummaryMaxBars);
    final rest = ordered.skip(kPdfSummaryMaxBars).toList();
    bars = [
      for (final g in top)
        PdfBar(txt(g.displayLabel, kPdfBarLabelMaxChars), g.totalCents),
      PdfBar(
        'Demais agrupamentos (${rest.length})',
        rest.fold(0, (s, g) => s + g.totalCents),
      ),
    ];
    note =
        'Os ${rest.length} demais agrupamentos estão detalhados no '
        'Relatório financeiro.';
  }

  // Os mesmos destaques do Excel.
  final mostVisited = r.mostVisitedCategories;
  final mostPending = r.mostPendingCategories;
  final peak = r.peakDay;
  final notPlanned = r.favoritesNotPlanned;
  final highlights = [
    PdfHighlight(
      'Categoria mais visitada',
      mostVisited == null
          ? 'Nenhuma visita realizada'
          : txt(mostVisited.categories.join(', ')),
      mostVisited == null
          ? ''
          : pdfCountPhrase(
              mostVisited.count,
              'visita realizada',
              'visitas realizadas',
              tie: mostVisited.categories.length > 1,
            ),
    ),
    PdfHighlight(
      'Categoria com mais visitas pendentes',
      mostPending == null
          ? 'Nenhuma visita pendente'
          : txt(mostPending.categories.join(', ')),
      mostPending == null
          ? ''
          : pdfCountPhrase(
              mostPending.count,
              'visita pendente',
              'visitas pendentes',
              tie: mostPending.categories.length > 1,
            ),
    ),
    PdfHighlight(
      'Dia de maior gasto registrado',
      peak == null ? 'Nenhum gasto registrado' : pdfDateBr(peak.day),
      peak == null
          ? ''
          : '${formatBrl(peak.totalCents)} em '
                '${pdfCountPhrase(peak.count, 'despesa', 'despesas')}',
    ),
    PdfHighlight(
      'Favoritos ainda não planejados',
      '${notPlanned.length}',
      snap.favorites.isEmpty
          ? 'nenhum expositor favoritado'
          : notPlanned.isEmpty
          ? 'todos os favoritos estão em Minhas visitas'
          : txt(
              'de ${pdfCountPhrase(snap.favorites.length, 'favorito', 'favoritos')}: '
              '${notPlanned.take(3).map((f) => f.name).join(', ')}'
              '${notPlanned.length > 3 ? '…' : ''}',
            ),
    ),
  ];

  return SummaryContent(
    header: _header(ReportKind.summary, r),
    kpis: kpis,
    visitsDone: c.done,
    visitsPending: c.pending,
    bars: bars,
    barsNote: note,
    highlights: highlights,
    note: pdfAdaptationNote(log),
  );
}

// ---------------------------------------------------------------- Visitas

class VisitsContent {
  final PdfHeader header;
  final List<PdfKpi> kpis;
  final PdfTable visits;
  final PdfTable categories;

  /// Nota de textos adaptados ([pdfAdaptationNote]), ou `null`.
  final String? note;

  const VisitsContent({
    required this.header,
    required this.kpis,
    required this.visits,
    required this.categories,
    required this.note,
  });
}

VisitsContent visitsContentOf(
  FairReport r, {
  int maxRows = kPdfMaxTableRows,
  PdfTextCleaner clean = _keep,
}) {
  final c = r.completion;
  final visits = r.snapshot.visits;
  if (visits.length > maxRows) {
    throw ReportTooLargeException(ReportKind.visits, visits.length);
  }
  final log = PdfTextLog();
  String txt(String t) => pdfCellText(t, clean: clean, log: log);
  PdfCell orNa(String? t) =>
      t == null ? const PdfCell(kNotAvailable, PdfTone.muted) : PdfCell(txt(t));
  final visitRows = [
    for (var i = 0; i < visits.length; i++)
      [
        PdfCell('${i + 1}'),
        PdfCell(txt(visits[i].name)),
        orNa(visits[i].category),
        visits[i].visited
            ? const PdfCell('Visitado', PdfTone.success)
            : const PdfCell('Pendente', PdfTone.warning),
        orNa(visits[i].region),
        orNa(visits[i].nearbyReference),
      ],
  ];
  final categoryRows = [
    for (final cat in r.categoryVisits)
      [
        PdfCell(txt(cat.category)),
        PdfCell('${cat.done}'),
        PdfCell('${cat.pending}'),
        PdfCell('${cat.total}'),
        PdfCell(formatPercentBr(cat.fraction)),
      ],
  ];
  return VisitsContent(
    header: _header(ReportKind.visits, r),
    kpis: [
      PdfKpi('Visitas planejadas', '${c.total}'),
      PdfKpi('Realizadas', '${c.done}', tone: PdfTone.success),
      PdfKpi('Pendentes', '${c.pending}', tone: PdfTone.warning),
      PdfKpi(
        'Conclusão',
        c.fraction == null ? kNoPlannedVisits : formatPercentBr(c.fraction!),
        tone: c.fraction == null ? PdfTone.muted : PdfTone.normal,
      ),
    ],
    visits: PdfTable(
      header: const [
        'Nº',
        'Expositor',
        'Categoria',
        'Status',
        'Região',
        'Referência próxima',
      ],
      flex: const [0.55, 2.4, 1.5, 1.15, 1.45, 2.3],
      align: const [
        PdfAlign.center,
        PdfAlign.left,
        PdfAlign.left,
        PdfAlign.left,
        PdfAlign.left,
        PdfAlign.left,
      ],
      rows: visitRows,
      emptyMessage:
          'Nenhuma visita planejada. Adicione expositores em "Minhas visitas".',
    ),
    categories: PdfTable(
      header: const [
        'Categoria',
        'Realizadas',
        'Pendentes',
        'Total planejado',
        '% concluído',
      ],
      flex: const [2.6, 1.1, 1.1, 1.3, 1.2],
      align: const [
        PdfAlign.left,
        PdfAlign.right,
        PdfAlign.right,
        PdfAlign.right,
        PdfAlign.right,
      ],
      rows: categoryRows,
      total: c.total == 0
          ? null
          : [
              'Total geral',
              '${c.done}',
              '${c.pending}',
              '${c.total}',
              formatPercentBr(c.fraction!),
            ],
      emptyMessage: 'Nenhuma visita planejada.',
    ),
    note: pdfAdaptationNote(log),
  );
}

// -------------------------------------------------------------- Financeiro

class FinanceContent {
  final PdfHeader header;
  final List<PdfKpi> kpis;
  final PdfTable expenses;
  final PdfTable daily;
  final PdfTable groups;

  /// "Total geral das despesas · N registros" e o valor.
  final (String, String) total;

  /// Nota de textos adaptados ([pdfAdaptationNote]), ou `null`.
  final String? note;

  const FinanceContent({
    required this.header,
    required this.kpis,
    required this.expenses,
    required this.daily,
    required this.groups,
    required this.total,
    required this.note,
  });
}

FinanceContent financeContentOf(
  FairReport r, {
  int maxRows = kPdfMaxTableRows,
  PdfTextCleaner clean = _keep,
}) {
  final b = r.budget;
  final expenses = r.snapshot.expenses;
  if (expenses.length > maxRows) {
    throw ReportTooLargeException(ReportKind.finance, expenses.length);
  }
  final chronological = pdfExpensesChronological(expenses);
  final balance = _balanceKpi(b);
  final log = PdfTextLog();
  String txt(String t) => pdfCellText(t, clean: clean, log: log);
  final expenseRows = [
    for (final e in chronological)
      [
        PdfCell(pdfDateTimeShort(e.registeredAt)),
        PdfCell(txt(e.description)),
        e.expositorName == null
            ? const PdfCell('—', PdfTone.muted)
            : PdfCell(txt(e.expositorName!)),
        PdfCell(formatBrl(e.valueCents)),
      ],
  ];
  final groupRows = [
    for (final g in r.groupTotals)
      [
        PdfCell(txt(g.displayLabel)),
        PdfCell('${g.count}'),
        PdfCell(formatBrl(g.totalCents)),
        PdfCell(formatPercentBr(g.totalCents / r.totalSpentCents)),
      ],
  ];
  return FinanceContent(
    header: _header(ReportKind.finance, r),
    kpis: [
      PdfKpi(
        'Orçamento da feira',
        b.budgetCents == null ? kBudgetNotSet : formatBrl(b.budgetCents!),
        tone: b.budgetCents == null ? PdfTone.muted : PdfTone.normal,
      ),
      PdfKpi('Total gasto', formatBrl(b.spentCents)),
      PdfKpi(balance.label, balance.value, tone: balance.tone),
      PdfKpi(
        '% utilizado',
        b.fraction == null ? kBudgetNotSet : formatPercentBr(b.fraction!),
        tone: b.fraction == null
            ? PdfTone.muted
            : b.exceeded
            ? PdfTone.alert
            : PdfTone.normal,
      ),
    ],
    expenses: PdfTable(
      header: const ['Data do registro', 'Descrição', 'Expositor', 'Valor'],
      flex: const [1.35, 2.6, 2.0, 1.15],
      align: const [
        PdfAlign.left,
        PdfAlign.left,
        PdfAlign.left,
        PdfAlign.right,
      ],
      rows: expenseRows,
      emptyMessage: 'Nenhum gasto registrado.',
    ),
    daily: PdfTable(
      header: const ['Data', 'Despesas', 'Total registrado', 'Total acumulado'],
      flex: const [1.4, 1.0, 1.5, 1.5],
      align: const [
        PdfAlign.left,
        PdfAlign.right,
        PdfAlign.right,
        PdfAlign.right,
      ],
      rows: [
        for (final d in r.dailyTotals)
          [
            PdfCell(pdfDateBr(d.day)),
            PdfCell('${d.count}'),
            PdfCell(formatBrl(d.totalCents)),
            PdfCell(formatBrl(d.cumulativeCents)),
          ],
      ],
      emptyMessage: 'Nenhum gasto registrado.',
    ),
    groups: PdfTable(
      header: const ['Agrupamento', 'Despesas', 'Valor total', '% do total'],
      flex: const [3.0, 1.0, 1.5, 1.2],
      align: const [
        PdfAlign.left,
        PdfAlign.right,
        PdfAlign.right,
        PdfAlign.right,
      ],
      rows: groupRows,
      emptyMessage: 'Nenhum gasto registrado.',
    ),
    total: (
      'Total geral das despesas · '
          '${pdfCountPhrase(expenses.length, 'registro', 'registros')}',
      formatBrl(r.totalSpentCents),
    ),
    note: pdfAdaptationNote(log),
  );
}

// ------------------------------------------------------------------ apoio

/// Observação exibida junto à tabela de despesas do Relatório financeiro.
const kPdfExpenseDatesNote =
    'As datas apresentadas correspondem ao registro das despesas no '
    'aplicativo.';

/// Despesas da mais antiga para a mais recente pela data e hora do
/// registro. No mesmo instante, a ordem é pelo id e, por fim, pela ordem
/// recebida (critério estável). Só a apresentação no PDF: a lista original
/// (e o Excel) não muda.
List<ReportExpense> pdfExpensesChronological(List<ReportExpense> expenses) {
  final indexed = [for (var i = 0; i < expenses.length; i++) (i, expenses[i])];
  indexed.sort((a, b) {
    final byTime = a.$2.registeredAt.compareTo(b.$2.registeredAt);
    if (byTime != 0) return byTime;
    final byId = a.$2.id.compareTo(b.$2.id);
    if (byId != 0) return byId;
    return a.$1.compareTo(b.$1);
  });
  return [for (final (_, e) in indexed) e];
}

/// "1 visita realizada" / "3 visitas realizadas", com " por categoria
/// (empate)" quando mais de uma categoria tem a mesma contagem.
String pdfCountPhrase(
  int count,
  String singular,
  String plural, {
  bool tie = false,
}) =>
    '$count ${count == 1 ? singular : plural}'
    '${tie ? ' por categoria (empate)' : ''}';

/// Saldo disponível, valor ultrapassado (positivo, em alerta) ou "Não
/// definido" — as mesmas regras do Excel.
({String label, String value, PdfTone tone}) _balanceKpi(BudgetUsage b) {
  final balance = b.balanceCents;
  if (balance == null) {
    return (
      label: 'Saldo disponível',
      value: kBudgetNotSet,
      tone: PdfTone.muted,
    );
  }
  if (b.exceeded) {
    return (
      label: 'Valor ultrapassado',
      value: formatBrl(-balance),
      tone: PdfTone.alert,
    );
  }
  return (
    label: 'Saldo disponível',
    value: formatBrl(balance),
    tone: PdfTone.normal,
  );
}

/// Texto vindo do visitante ou do catálogo, pronto para uma célula do PDF:
///
/// 1. [clean] troca cada sequência de caracteres que a fonte não desenha
///    por [kPdfUnsupportedMarker] — nenhum texto some em silêncio;
/// 2. espaços e quebras de linha são normalizados;
/// 3. acima de [max] caracteres, o texto é abreviado com "…", por
///    caractere (rune), nunca no meio de um caractere de dois códigos nem
///    de um marcador.
///
/// O que acontecer fica registrado em [log], para a nota do documento.
String pdfCellText(
  String text, {
  PdfTextCleaner clean = _keep,
  PdfTextLog? log,
  int max = kPdfCellMaxChars,
}) {
  final cleaned = clean(text);
  if (cleaned.replaced) log?.replaced = true;
  final normalized = cleaned.text.trim().replaceAll(RegExp(r'\s+'), ' ');
  final runes = normalized.runes;
  if (runes.length <= max) return normalized;
  log?.abbreviated = true;
  var cut = String.fromCharCodes(runes.take(max - 1));
  // Um marcador partido no corte ("[" ou "[?") sai inteiro.
  for (final partial in const ['[?', '[']) {
    final at = cut.length - partial.length;
    if (cut.endsWith(partial) &&
        normalized.startsWith(kPdfUnsupportedMarker, at)) {
      cut = cut.substring(0, at);
      break;
    }
  }
  return '${cut.trimRight()}…';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// `28/10/2026`.
String pdfDateBr(DateTime t) => '${_two(t.day)}/${_two(t.month)}/${t.year}';

/// `28/10/2026 às 14:05`.
String pdfDateTimeBr(DateTime t) =>
    '${pdfDateBr(t)} às ${_two(t.hour)}:${_two(t.minute)}';

/// `28/10/2026 14:05` (célula de tabela).
String pdfDateTimeShort(DateTime t) =>
    '${pdfDateBr(t)} ${_two(t.hour)}:${_two(t.minute)}';
