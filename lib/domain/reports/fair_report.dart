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

/// Visita planejada (realizada ou pendente), como o relatório a mostra.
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

  /// Já marcada como visitada em "Minhas visitas".
  final bool visited;

  const ReportVisit({
    required this.expositorId,
    required this.name,
    required this.visited,
    this.category,
    this.region,
    this.nearbyReference,
  });
}

/// Expositor favorito (os POIs favoritos não entram nos relatórios).
class ReportFavorite {
  final String expositorId;
  final String name;

  const ReportFavorite({required this.expositorId, required this.name});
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
  final List<ReportFavorite> favorites;

  /// Todas as visitas planejadas — realizadas e pendentes —, na ordem da
  /// lista "Minhas visitas".
  final List<ReportVisit> visits;

  /// Gastos, do mais antigo ao mais recente.
  final List<ReportExpense> expenses;

  /// Orçamento em centavos, ou `null` quando não definido.
  final int? budgetCents;

  FairReportSnapshot({
    required this.generatedAt,
    required List<ReportFavorite> favorites,
    required List<ReportVisit> visits,
    required List<ReportExpense> expenses,
    required this.budgetCents,
    this.fairName = kReportFairName,
  }) : favorites = List.unmodifiable(favorites),
       visits = List.unmodifiable(visits),
       expenses = List.unmodifiable(expenses);

  int get favoriteExpositores => favorites.length;

  /// Visitas já realizadas, na ordem de "Minhas visitas".
  List<ReportVisit> get visited =>
      List.unmodifiable(visits.where((v) => v.visited));

  /// Visitas planejadas ainda não realizadas.
  int get pendingVisits => visits.where((v) => !v.visited).length;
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

  /// Soma de todos os gastos registrados até o fim deste dia.
  final int cumulativeCents;

  const DailyExpenseTotal({
    required this.day,
    required this.totalCents,
    required this.count,
    required this.cumulativeCents,
  });
}

/// Visitas planejadas de uma categoria.
class CategoryVisitTotal {
  final String category;
  final int done;
  final int pending;

  const CategoryVisitTotal({
    required this.category,
    required this.done,
    required this.pending,
  });

  int get total => done + pending;

  /// Fração concluída (sempre há denominador: a categoria só existe com
  /// pelo menos uma visita).
  double get fraction => done / total;
}

/// Categoria(s) líder(es) de um critério. Empates são mostrados juntos —
/// escolher uma delas seria arbitrário.
class CategoryLeaders {
  final List<String> categories;
  final int count;

  const CategoryLeaders({required this.categories, required this.count});
}

/// Rótulo de visitas sem categoria gravada nem no catálogo.
const String kNoCategory = 'Sem categoria';

/// De onde vem o rótulo de um agrupamento de gastos.
enum ExpenseGroupKind {
  /// Gastos em expositores, pela categoria do expositor no catálogo.
  expositorCategory,

  /// Gastos "Outro", pela descrição que o próprio visitante digitou — não
  /// é uma categoria oficial.
  otherDescription,
}

/// Total de um agrupamento de gastos.
///
/// O agrupamento é identificado por ([kind], [label]): uma categoria de
/// expositor e uma descrição digitada com o mesmo nome são grupos
/// distintos, e seus valores nunca se misturam.
class ExpenseGroupTotal {
  final ExpenseGroupKind kind;
  final String label;

  /// Nome mostrado nos relatórios: o próprio [label] ou, se outro
  /// agrupamento de origem diferente tem o mesmo nome, o nome com a origem
  /// ("Decoração (em expositores)" e "Decoração (outros gastos)").
  final String displayLabel;
  final int totalCents;
  final int count;

  const ExpenseGroupTotal({
    required this.kind,
    required this.label,
    required this.displayLabel,
    required this.totalCents,
    required this.count,
  });
}

/// Rótulo do agrupamento de um gasto em expositor sem categoria conhecida.
const String kNoCatalogCategory = 'Sem categoria no catálogo';

/// Informação que o catálogo não traz para este expositor.
const String kNotAvailable = 'Não disponível';

/// Orçamento não definido pelo visitante.
const String kBudgetNotSet = 'Não definido';

/// Indicadores sem denominador.
const String kNoPlannedVisits = 'Sem visitas planejadas';
const String kBudgetNotSetIndicator = 'Orçamento não definido';

/// Origem acrescentada ao nome de agrupamentos homônimos.
String _groupOrigin(ExpenseGroupKind kind) => switch (kind) {
  ExpenseGroupKind.expositorCategory => '(em expositores)',
  ExpenseGroupKind.otherDescription => '(outros gastos)',
};

/// Relatório calculado: a foto e tudo o que se deriva dela.
class FairReport {
  final FairReportSnapshot snapshot;
  final VisitCompletion completion;
  final BudgetUsage budget;
  final List<DailyExpenseTotal> dailyTotals;
  final List<ExpenseGroupTotal> groupTotals;
  final List<CategoryVisitTotal> categoryVisits;

  /// Favoritos que ainda não estão em "Minhas visitas".
  final List<ReportFavorite> favoritesNotPlanned;

  /// Nome mostrado de cada agrupamento, pela chave lógica.
  final Map<(ExpenseGroupKind, String), String> _groupNames;

  FairReport._(
    this.snapshot,
    this.completion,
    this.budget,
    this.dailyTotals,
    this.groupTotals,
    this.categoryVisits,
    this.favoritesNotPlanned,
  ) : _groupNames = {
        for (final g in groupTotals)
          (g.kind, g.label.toLowerCase()): g.displayLabel,
      };

  factory FairReport.of(FairReportSnapshot s) {
    final planned = {for (final v in s.visits) v.expositorId};
    return FairReport._(
      s,
      VisitCompletion(done: s.visited.length, pending: s.pendingVisits),
      BudgetUsage(
        spentCents: totalCentsOf(s.expenses),
        budgetCents: s.budgetCents,
      ),
      List.unmodifiable(dailyTotalsOf(s.expenses)),
      List.unmodifiable(groupTotalsOf(s.expenses)),
      List.unmodifiable(categoryVisitTotalsOf(s.visits)),
      List.unmodifiable([
        for (final f in s.favorites)
          if (!planned.contains(f.expositorId)) f,
      ]),
    );
  }

  int get totalSpentCents => budget.spentCents;

  /// Nome do agrupamento de [e], igual ao do seu total em [groupTotals].
  String groupNameOf(ReportExpense e) =>
      _groupNames[_groupKeyOf(e)] ?? expenseGroupLabelOf(e);

  /// Categoria(s) com mais visitas realizadas, ou `null` sem nenhuma.
  CategoryLeaders? get mostVisitedCategories =>
      _leaders(categoryVisits, (c) => c.done);

  /// Categoria(s) com mais visitas pendentes, ou `null` sem nenhuma.
  CategoryLeaders? get mostPendingCategories =>
      _leaders(categoryVisits, (c) => c.pending);

  /// Dia com o maior total registrado (no empate, o primeiro), ou `null`
  /// sem gastos.
  DailyExpenseTotal? get peakDay => dailyTotals.isEmpty
      ? null
      : dailyTotals.reduce((a, b) => b.totalCents > a.totalCents ? b : a);
}

CategoryLeaders? _leaders(
  List<CategoryVisitTotal> totals,
  int Function(CategoryVisitTotal) value,
) {
  final best = totals.fold(0, (m, c) => value(c) > m ? value(c) : m);
  if (best == 0) return null;
  return CategoryLeaders(
    categories: [
      for (final c in totals)
        if (value(c) == best) c.category,
    ]..sort(),
    count: best,
  );
}

/// Visitas por categoria: da que tem mais realizadas para a que tem menos;
/// no empate, mais pendentes; depois, pelo nome.
List<CategoryVisitTotal> categoryVisitTotalsOf(Iterable<ReportVisit> visits) {
  final byCategory = <String, (int, int)>{};
  for (final v in visits) {
    final category = _blankToNull(v.category) ?? kNoCategory;
    final (done, pending) = byCategory[category] ?? (0, 0);
    byCategory[category] = v.visited ? (done + 1, pending) : (done, pending + 1);
  }
  final result = [
    for (final MapEntry(key: category, value: (done, pending))
        in byCategory.entries)
      CategoryVisitTotal(category: category, done: done, pending: pending),
  ];
  result.sort((a, b) {
    final byDone = b.done.compareTo(a.done);
    if (byDone != 0) return byDone;
    final byPending = b.pending.compareTo(a.pending);
    return byPending != 0 ? byPending : a.category.compareTo(b.category);
  });
  return result;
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
  var cumulative = 0;
  return [
    for (final d in days)
      DailyExpenseTotal(
        day: d,
        totalCents: byDay[d]!.$1,
        count: byDay[d]!.$2,
        cumulativeCents: cumulative += byDay[d]!.$1,
      ),
  ];
}

/// Totais por agrupamento: primeiro os expositores (por categoria), depois
/// os outros (por descrição); em cada parte, do maior total ao menor.
///
/// Descrições livres que só diferem em maiúsculas ou espaços ("Alimentação"
/// e " alimentação ") somam no mesmo grupo, com o rótulo do primeiro
/// registro (pela data do registro e, no empate, pelo id), qualquer que
/// seja a ordem da lista. Acentos não são igualados: seria interpretar o
/// que o visitante escreveu.
///
/// Grupos distintos sempre têm nomes mostrados distintos (ver
/// [_displayNames]); os valores de cada grupo nunca se misturam.
List<ExpenseGroupTotal> groupTotalsOf(Iterable<ReportExpense> expenses) {
  final chronological = [...expenses]
    ..sort((a, b) {
      final byTime = a.registeredAt.compareTo(b.registeredAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  final groups = <(ExpenseGroupKind, String), (String, int, int)>{};
  for (final e in chronological) {
    final key = _groupKeyOf(e);
    final (first, cents, count) = groups[key] ?? (expenseGroupLabelOf(e), 0, 0);
    groups[key] = (first, cents + e.valueCents, count + 1);
  }
  final names = _displayNames({
    for (final MapEntry(:key, value: (label, _, _)) in groups.entries)
      key: label,
  });
  final result = [
    for (final MapEntry(key: key, value: (label, cents, count))
        in groups.entries)
      ExpenseGroupTotal(
        kind: key.$1,
        label: label,
        displayLabel: names[key]!,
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

/// Nome mostrado de cada grupo, **único** sem diferença de maiúsculas nem
/// de espaços. Depende só do conjunto de grupos, nunca da ordem:
///
/// 1. o mesmo nome em origens diferentes ganha a origem nos dois grupos
///    ("Decoração (em expositores)", "decoração (outros gastos)");
/// 2. se um nome assim coincide com o de outra origem (a descrição digitada
///    "Decoração (em expositores)"), quem ainda não tem a origem a ganha;
/// 3. o que ainda se repetir ganha um número, " (2)", " (3)"..., na ordem
///    da origem e do nome.
Map<(ExpenseGroupKind, String), String> _displayNames(
  Map<(ExpenseGroupKind, String), String> labels,
) {
  String norm(String s) => _collapseSpaces(s).toLowerCase();
  final keys = labels.keys.toList()
    ..sort((a, b) {
      final byKind = a.$1.index.compareTo(b.$1.index);
      return byKind != 0 ? byKind : a.$2.compareTo(b.$2);
    });
  final names = {for (final k in keys) k: labels[k]!};
  final withOrigin = <(ExpenseGroupKind, String)>{};
  void addOrigin((ExpenseGroupKind, String) k) {
    names[k] = '${names[k]} ${_groupOrigin(k.$1)}';
    withOrigin.add(k);
  }

  final kindsByName = <String, Set<ExpenseGroupKind>>{};
  for (final k in keys) {
    (kindsByName[norm(names[k]!)] ??= {}).add(k.$1);
  }
  for (final k in keys) {
    if (kindsByName[norm(names[k]!)]!.length > 1) addOrigin(k);
  }

  while (true) {
    final buckets = <String, List<(ExpenseGroupKind, String)>>{};
    for (final k in keys) {
      (buckets[norm(names[k]!)] ??= []).add(k);
    }
    final repeated = buckets.values.where((b) => b.length > 1).toList();
    if (repeated.isEmpty) return names;
    for (final bucket in repeated) {
      final plain = bucket.where((k) => !withOrigin.contains(k)).toList();
      final mixed = bucket.map((k) => k.$1).toSet().length > 1;
      if (plain.isNotEmpty && mixed) {
        plain.forEach(addOrigin);
        continue;
      }
      final taken = {for (final k in keys) norm(names[k]!)};
      for (final k in bucket.skip(1)) {
        var n = 2;
        while (taken.contains(norm('${names[k]} ($n)'))) {
          n++;
        }
        names[k] = '${names[k]} ($n)';
        taken.add(norm(names[k]!));
      }
    }
  }
}

/// Chave lógica do agrupamento de um gasto: a origem e o nome, sem
/// diferença de maiúsculas.
(ExpenseGroupKind, String) _groupKeyOf(ReportExpense e) =>
    (expenseGroupKindOf(e), expenseGroupLabelOf(e).toLowerCase());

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
