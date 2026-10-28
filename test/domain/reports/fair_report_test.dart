import 'package:expogo/domain/reports/fair_report.dart';
import 'package:flutter_test/flutter_test.dart';

/// Indicadores e totais dos relatórios (F5.5), calculados só a partir do
/// que o visitante registrou.
void main() {
  ReportExpense gasto(
    int id,
    int cents,
    DateTime at, {
    String description = 'Alimentação',
    String? expositor,
    String? categoria,
  }) => ReportExpense(
    id: id,
    description: expositor ?? description,
    expositorId: expositor == null ? null : 'EXP$id',
    expositorName: expositor,
    expositorCategory: categoria,
    valueCents: cents,
    registeredAt: at,
  );

  FairReportSnapshot foto({
    int visitados = 0,
    int pendentes = 0,
    List<ReportExpense> gastos = const [],
    int? orcamento,
  }) => FairReportSnapshot(
    generatedAt: DateTime(2026, 10, 28, 14, 5),
    favoriteExpositores: 0,
    visited: [
      for (var i = 0; i < visitados; i++)
        ReportVisit(expositorId: 'EXP$i', name: 'Expositor $i'),
    ],
    pendingVisits: pendentes,
    expenses: gastos,
    budgetCents: orcamento,
  );

  group('Conclusão das visitas', () {
    test('sem visitas planejadas: sem percentual (nunca 0%)', () {
      final c = FairReport.of(foto()).completion;
      expect(c.total, 0);
      expect(c.fraction, isNull);
    });

    test('todas concluídas: 100%', () {
      final c = FairReport.of(foto(visitados: 4)).completion;
      expect(c.fraction, 1.0);
      expect(formatPercentBr(c.fraction!), '100%');
    });

    test('parcial: 10 de 15 = 66,7% (total = realizadas + pendentes)', () {
      final c = FairReport.of(foto(visitados: 10, pendentes: 5)).completion;
      expect((c.done, c.pending, c.total), (10, 5, 15));
      expect(formatPercentBr(c.fraction!), '66,7%');
    });

    test('nenhuma concluída, com planejadas: 0%', () {
      final c = FairReport.of(foto(pendentes: 3)).completion;
      expect(c.fraction, 0.0);
      expect(formatPercentBr(c.fraction!), '0%');
    });
  });

  group('Utilização do orçamento', () {
    final dia = DateTime(2026, 10, 28, 10);

    test('sem orçamento: sem percentual nem saldo', () {
      final b = FairReport.of(foto(gastos: [gasto(1, 4200, dia)])).budget;
      expect(b.hasBudget, isFalse);
      expect(b.fraction, isNull);
      expect(b.balanceCents, isNull);
      expect(b.exceeded, isFalse);
      expect(b.spentCents, 4200);
    });

    test('orçamento sem gastos: 0% e saldo inteiro', () {
      final b = FairReport.of(foto(orcamento: 100000)).budget;
      expect(b.fraction, 0.0);
      expect(formatPercentBr(b.fraction!), '0%');
      expect(b.balanceCents, 100000);
    });

    test('parcial: R\$ 420 de R\$ 1.000 = 42%', () {
      final b = FairReport.of(
        foto(orcamento: 100000, gastos: [gasto(1, 42000, dia)]),
      ).budget;
      expect(formatPercentBr(b.fraction!), '42%');
      expect(b.balanceCents, 58000);
      expect(b.exceeded, isFalse);
    });

    test('ultrapassado: passa de 100% e o saldo fica negativo', () {
      final b = FairReport.of(
        foto(
          orcamento: 100000,
          gastos: [gasto(1, 80000, dia), gasto(2, 32500, dia)],
        ),
      ).budget;
      expect(formatPercentBr(b.fraction!), '112,5%');
      expect(b.balanceCents, -12500);
      expect(b.exceeded, isTrue);
    });

    test('exatamente no limite não é ultrapassado', () {
      final b = FairReport.of(
        foto(orcamento: 5000, gastos: [gasto(1, 5000, dia)]),
      ).budget;
      expect(formatPercentBr(b.fraction!), '100%');
      expect(b.balanceCents, 0);
      expect(b.exceeded, isFalse);
    });
  });

  group('Totais dos gastos', () {
    test('centavos inteiros: 0,10 + 0,20 somam exatamente 0,30', () {
      final r = FairReport.of(
        foto(
          gastos: [
            gasto(1, 10, DateTime(2026, 10, 28)),
            gasto(2, 20, DateTime(2026, 10, 28)),
          ],
        ),
      );
      expect(r.totalSpentCents, 30);
    });

    test('total por dia, pela data local, em ordem cronológica', () {
      final r = FairReport.of(
        foto(
          gastos: [
            gasto(1, 1000, DateTime(2026, 10, 29, 9)),
            gasto(2, 2500, DateTime(2026, 10, 28, 23, 59)),
            gasto(3, 500, DateTime(2026, 10, 29, 0, 0)),
            gasto(4, 700, DateTime(2026, 10, 28, 8)),
          ],
        ),
      );
      expect(
        [for (final d in r.dailyTotals) (d.day, d.totalCents, d.count)],
        [(DateTime(2026, 10, 28), 3200, 2), (DateTime(2026, 10, 29), 1500, 2)],
      );
    });

    test('agrupamento: expositores por categoria, depois outros por '
        'descrição', () {
      final d = DateTime(2026, 10, 28);
      final r = FairReport.of(
        foto(
          gastos: [
            gasto(1, 8000, d, expositor: '5L TREVISAN', categoria: 'Decoração'),
            gasto(2, 2000, d, expositor: 'ZEEK', categoria: 'Decoração'),
            gasto(3, 9000, d, expositor: 'BEST KAZA', categoria: 'Utilidades'),
            gasto(4, 1500, d, expositor: 'SEM CATÁLOGO'),
            gasto(5, 3500, d, description: 'Alimentação'),
            gasto(6, 1000, d, description: '  alimentação  '),
            gasto(7, 4000, d, description: 'Táxi'),
          ],
        ),
      );
      expect(
        [
          for (final g in r.groupTotals)
            (g.kind, g.label, g.totalCents, g.count),
        ],
        [
          (ExpenseGroupKind.expositorCategory, 'Decoração', 10000, 2),
          (ExpenseGroupKind.expositorCategory, 'Utilidades', 9000, 1),
          (ExpenseGroupKind.expositorCategory, kNoCatalogCategory, 1500, 1),
          (ExpenseGroupKind.otherDescription, 'Alimentação', 4500, 2),
          (ExpenseGroupKind.otherDescription, 'Táxi', 4000, 1),
        ],
      );
      final soma = r.groupTotals.fold(0, (s, g) => s + g.totalCents);
      expect(soma, r.totalSpentCents);
    });

    test('sem gastos: listas vazias e total zero', () {
      final r = FairReport.of(foto());
      expect(r.totalSpentCents, 0);
      expect(r.dailyTotals, isEmpty);
      expect(r.groupTotals, isEmpty);
    });
  });

  test('formatPercentBr arredonda para uma casa', () {
    expect(formatPercentBr(2 / 3), '66,7%');
    expect(formatPercentBr(1 / 3), '33,3%');
    expect(formatPercentBr(0.0004), '0%');
    expect(formatPercentBr(0.9996), '100%');
  });

  test('a foto é imutável', () {
    final s = foto(visitados: 1);
    expect(() => s.visited.add(s.visited.first), throwsUnsupportedError);
  });
}
