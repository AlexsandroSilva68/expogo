/// Relatórios de "Minha feira" (F5.5): a foto dos dados do visitante e os
/// valores calculados a partir dela.
///
/// Dart puro, sem Flutter e sem banco: a captura ([FairReportSnapshot]) é
/// feita uma vez, fora daqui, e tudo o que o relatório mostra — indicadores,
/// totais por dia e por agrupamento — é calculado por funções puras sobre
/// ela. A tela, o Excel e (no futuro) o PDF leem os mesmos valores de
/// [FairReport].
///
/// **Nada é inventado.** O que o aplicativo não registra (a data da visita,
/// o número do estande) não aparece como dado: aparece como ausente.
library;

/// A feira dos relatórios. Única nesta versão; quando as edições existirem
/// (ADR-F53-001), virá do manifesto da edição ativa.
const String kReportFairName = 'ABCasa 2026';

/// Expositor visitado, como o relatório o mostra.
class ReportVisit {
  /// Id cadastral (`EXP094`).
  final String expositorId;

  /// Nome gravado na visita (o que o visitante viu ao planejá-la).
  final String name;

  /// Categoria gravada na visita; na falta dela, a do catálogo.
  final String? category;

  /// Região do catálogo (`Sul / Oeste`), quando disponível.
  final String? region;

  /// Referência próxima do catálogo (`Cruzamento Rua 11 × Avenida P`),
  /// quando disponível.
  final String? nearbyReference;

  const ReportVisit({
    required this.expositorId,
    required this.name,
    this.category,
    this.region,
    this.nearbyReference,
  });
}

/// Gasto registrado, como o relatório o mostra.
class ReportExpense {
  final int id;

  /// Descrição gravada: o nome do expositor ou o texto livre ("Alimentação").
  final String description;

  /// Expositor do gasto, quando foi num expositor.
  final String? expositorId;
  final String? expositorName;

  /// Categoria do expositor no catálogo, quando disponível.
  final String? expositorCategory;

  final int valueCents;

  /// Momento do **registro** no aplicativo, não necessariamente o da compra.
  final DateTime registeredAt;

  const ReportExpense({
    required this.id,
    required this.description,
    required this.valueCents,
    required this.registeredAt,
    this.expositorId,
    this.expositorName,
    this.expositorCategory,
  });

  bool get atExpositor => expositorId != null;
}

/// Foto imutável dos dados do visitante no momento da geração.
class FairReportSnapshot {
  final String fairName;
  final DateTime generatedAt;

  /// Favoritos que são expositores (os POIs ficam de fora).
  final int favoriteExpositores;

  /// Visitas já realizadas, na ordem da lista "Minhas visitas".
  final List<ReportVisit> visited;

  /// Visitas planejadas ainda não realizadas.
  final int pendingVisits;

  /// Gastos, do mais antigo ao mais recente.
  final List<ReportExpense> expenses;

  /// Orçamento em centavos, ou `null` quando não definido.
  final int? budgetCents;

  FairReportSnapshot({
    required this.generatedAt,
    required this.favoriteExpositores,
    required List<ReportVisit> visited,
    required this.pendingVisits,
    required List<ReportExpense> expenses,
    required this.budgetCents,
    this.fairName = kReportFairName,
  }) : visited = List.unmodifiable(visited),
       expenses = List.unmodifiable(expenses);
}

/// Conclusão das visitas: realizadas ÷ (realizadas + pendentes).
class VisitCompletion {
  final int done;
  final int pending;

  const VisitCompletion({required this.done, required this.pending});

  /// Total planejado: realizadas **mais** pendentes. (O contador
  /// "Planejados" de Minha feira mostra só as pendentes.)
  int get total => done + pending;

  /// Fração de 0 a 1, ou `null` sem nenhuma visita planejada — nunca 0%
  /// sem denominador.
  double? get fraction => total == 0 ? null : done / total;
}

/// Utilização do orçamento: gasto ÷ orçamento.
class BudgetUsage {
  final int spentCents;

  /// `null` quando o orçamento não foi definido.
  final int? budgetCents;

  const BudgetUsage({required this.spentCents, required this.budgetCents});

  bool get hasBudget => budgetCents != null && budgetCents! > 0;

  /// Fração do orçamento usada (pode passar de 1), ou `null` sem orçamento.
  double? get fraction => hasBudget ? spentCents / budgetCents! : null;

  /// Orçamento − gasto (negativo quando ultrapassado), ou `null` sem
  /// orçamento.
  int? get balanceCents => hasBudget ? budgetCents! - spentCents : null;

  bool get exceeded => hasBudget && spentCents > budgetCents!;
}

/// Total dos gastos registrados num dia (data local do aparelho).
class DailyExpenseTotal {
  /// Meia-noite local do dia.
  final DateTime day;
  final int totalCents;
  final int count;

  const DailyExpenseTotal({
    required this.day,
    required this.totalCents,
    required this.count,
  });
}

/// De onde vem o rótulo de um agrupamento de gastos.
enum ExpenseGroupKind {
  /// Gastos em expositores, pela categoria do expositor no catálogo.
  expositorCategory,

  /// Gastos "Outro", pela descrição que o próprio visitante digitou — não
  /// é uma categoria oficial.
  otherDescription,
}

/// Total de um agrupamento de gastos.
class ExpenseGroupTotal {
  final ExpenseGroupKind kind;
  final String label;
  final int totalCents;
  final int count;

  const ExpenseGroupTotal({
    required this.kind,
    required this.label,
    required this.totalCents,
    required this.count,
  });
}

/// Rótulo do agrupamento de um gasto em expositor sem categoria conhecida.
const String kNoCatalogCategory = 'Sem categoria no catálogo';

/// Informação que o aplicativo não grava (ex.: data da visita).
const String kNotRecorded = 'Não registrado';

/// Informação que o catálogo não traz para este expositor.
const String kNotAvailable = 'Não disponível';

/// Orçamento não definido pelo visitante.
const String kBudgetNotSet = 'Não definido';

/// Indicadores sem denominador.
const String kNoPlannedVisits = 'Sem visitas planejadas';
const String kBudgetNotSetIndicator = 'Orçamento não definido';

/// Nome de cada tipo de agrupamento, como aparece nos relatórios.
String expenseGroupKindLabel(ExpenseGroupKind kind) => switch (kind) {
  ExpenseGroupKind.expositorCategory => 'Expositores por categoria',
  ExpenseGroupKind.otherDescription => 'Outros por descrição',
};

/// Relatório calculado: a foto e tudo o que se deriva dela.
class FairReport {
  final FairReportSnapshot snapshot;
  final VisitCompletion completion;
  final BudgetUsage budget;
  final List<DailyExpenseTotal> dailyTotals;
  final List<ExpenseGroupTotal> groupTotals;

  FairReport._(
    this.snapshot,
    this.completion,
    this.budget,
    this.dailyTotals,
    this.groupTotals,
  );

  factory FairReport.of(FairReportSnapshot s) => FairReport._(
    s,
    VisitCompletion(done: s.visited.length, pending: s.pendingVisits),
    BudgetUsage(spentCents: totalCentsOf(s.expenses), budgetCents: s.budgetCents),
    List.unmodifiable(dailyTotalsOf(s.expenses)),
    List.unmodifiable(groupTotalsOf(s.expenses)),
  );

  int get totalSpentCents => budget.spentCents;
}

/// Soma em centavos inteiros (sem ponto flutuante).
int totalCentsOf(Iterable<ReportExpense> expenses) =>
    expenses.fold(0, (sum, e) => sum + e.valueCents);

/// Totais por dia, do dia mais antigo ao mais recente.
List<DailyExpenseTotal> dailyTotalsOf(Iterable<ReportExpense> expenses) {
  final byDay = <DateTime, (int, int)>{};
  for (final e in expenses) {
    final t = e.registeredAt;
    final day = DateTime(t.year, t.month, t.day);
    final (cents, count) = byDay[day] ?? (0, 0);
    byDay[day] = (cents + e.valueCents, count + 1);
  }
  final days = byDay.keys.toList()..sort();
  return [
    for (final d in days)
      DailyExpenseTotal(day: d, totalCents: byDay[d]!.$1, count: byDay[d]!.$2),
  ];
}

/// Totais por agrupamento: primeiro os expositores (por categoria), depois
/// os outros (por descrição); em cada parte, do maior total ao menor.
///
/// Descrições livres que só diferem em maiúsculas ou espaços ("Alimentação"
/// e " alimentação ") somam no mesmo grupo, com o rótulo da primeira
/// ocorrência. Acentos não são igualados: seria interpretar o que o
/// visitante escreveu.
List<ExpenseGroupTotal> groupTotalsOf(Iterable<ReportExpense> expenses) {
  final groups = <(ExpenseGroupKind, String), (String, int, int)>{};
  for (final e in expenses) {
    final kind = expenseGroupKindOf(e);
    final label = expenseGroupLabelOf(e);
    final key = (kind, label.toLowerCase());
    final (first, cents, count) = groups[key] ?? (label, 0, 0);
    groups[key] = (first, cents + e.valueCents, count + 1);
  }
  final result = [
    for (final MapEntry(key: (kind, _), value: (label, cents, count))
        in groups.entries)
      ExpenseGroupTotal(
        kind: kind,
        label: label,
        totalCents: cents,
        count: count,
      ),
  ];
  result.sort((a, b) {
    final byKind = a.kind.index.compareTo(b.kind.index);
    if (byKind != 0) return byKind;
    final byTotal = b.totalCents.compareTo(a.totalCents);
    return byTotal != 0 ? byTotal : a.label.compareTo(b.label);
  });
  return result;
}

/// Tipo de agrupamento de um gasto: em expositor ou "Outro".
ExpenseGroupKind expenseGroupKindOf(ReportExpense e) => e.atExpositor
    ? ExpenseGroupKind.expositorCategory
    : ExpenseGroupKind.otherDescription;

/// Rótulo do agrupamento de um gasto: a categoria do expositor no catálogo
/// ou, nos gastos "Outro", a descrição digitada (sem espaços sobrando).
String expenseGroupLabelOf(ReportExpense e) => e.atExpositor
    ? _blankToNull(e.expositorCategory) ?? kNoCatalogCategory
    : _blankToNull(_collapseSpaces(e.description)) ?? 'Sem descrição';

/// "66,7%" — uma casa decimal, sem ",0" no fim ("42%").
String formatPercentBr(double fraction) {
  final tenths = (fraction * 1000).round();
  final whole = tenths ~/ 10;
  final decimal = tenths % 10;
  return decimal == 0 ? '$whole%' : '$whole,$decimal%';
}

String? _blankToNull(String? s) =>
    s == null || s.trim().isEmpty ? null : s.trim();

String _collapseSpaces(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');
