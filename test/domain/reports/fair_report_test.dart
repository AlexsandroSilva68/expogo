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
    List<ReportVisit>? visitas,
    List<ReportFavorite> favoritos = const [],
  }) => FairReportSnapshot(
    generatedAt: DateTime(2026, 10, 28, 14, 5),
    favorites: favoritos,
    visits:
        visitas ??
        [
          for (var i = 0; i < visitados; i++)
            ReportVisit(expositorId: 'EXP$i', name: 'Expositor $i', visited: true),
          for (var i = 0; i < pendentes; i++)
            ReportVisit(
              expositorId: 'PEN$i',
              name: 'Pendente $i',
              visited: false,
            ),
        ],
    expenses: gastos,
    budgetCents: orcamento,
  );

  ReportVisit visita(String id, String? categoria, {required bool feita}) =>
      ReportVisit(
        expositorId: id,
        name: 'Expositor $id',
        category: categoria,
        visited: feita,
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
      // Sem homônimos, o nome mostrado é o próprio rótulo.
      expect(r.groupTotals.every((g) => g.displayLabel == g.label), isTrue);
    });

    test('nomes iguais de origens diferentes: grupos separados, nomes '
        'mostrados com a origem', () {
      final d = DateTime(2026, 10, 28);
      final r = FairReport.of(
        foto(
          gastos: [
            gasto(1, 8000, d, expositor: '5L TREVISAN', categoria: 'Decoração'),
            gasto(2, 1500, d, description: 'decoração'),
            gasto(3, 500, d, description: ' DECORAÇÃO '),
            gasto(4, 900, d, expositor: 'SEM CATÁLOGO'),
            gasto(5, 100, d, description: kNoCatalogCategory),
            gasto(6, 700, d, description: 'Táxi'),
          ],
        ),
      );
      expect(
        [
          for (final g in r.groupTotals)
            (g.kind, g.displayLabel, g.totalCents, g.count),
        ],
        [
          (
            ExpenseGroupKind.expositorCategory,
            'Decoração (em expositores)',
            8000,
            1,
          ),
          (
            ExpenseGroupKind.expositorCategory,
            '$kNoCatalogCategory (em expositores)',
            900,
            1,
          ),
          (
            ExpenseGroupKind.otherDescription,
            'decoração (outros gastos)',
            2000,
            2,
          ),
          (
            ExpenseGroupKind.otherDescription,
            'Táxi',
            700,
            1,
          ),
          (
            ExpenseGroupKind.otherDescription,
            '$kNoCatalogCategory (outros gastos)',
            100,
            1,
          ),
        ],
      );
      expect(r.groupTotals.fold(0, (s, g) => s + g.totalCents), 11700);
      // Cada gasto recebe o nome do seu grupo.
      expect(
        [for (final e in r.snapshot.expenses) r.groupNameOf(e)],
        [
          'Decoração (em expositores)',
          'decoração (outros gastos)',
          'decoração (outros gastos)',
          '$kNoCatalogCategory (em expositores)',
          '$kNoCatalogCategory (outros gastos)',
          'Táxi',
        ],
      );
    });

    test('sem gastos: listas vazias e total zero', () {
      final r = FairReport.of(foto());
      expect(r.totalSpentCents, 0);
      expect(r.dailyTotals, isEmpty);
      expect(r.groupTotals, isEmpty);
    });
  });

  group('Nomes mostrados dos agrupamentos (ressalva do Codex)', () {
    final d = DateTime(2026, 10, 28, 10);
    // Os três grupos do Codex, mais variações de maiúsculas e espaços que
    // caem nos mesmos grupos.
    List<ReportExpense> gastosCodex() => [
      gasto(1, 8000, d, expositor: '5L TREVISAN', categoria: 'Decoração'),
      gasto(2, 1500, d.add(const Duration(minutes: 1)),
          description: 'decoração'),
      gasto(3, 700, d.add(const Duration(minutes: 2)),
          description: 'Decoração (em expositores)'),
      gasto(4, 300, d.add(const Duration(minutes: 3)),
          description: '  DECORAÇÃO  '),
      gasto(5, 200, d.add(const Duration(minutes: 4)),
          description: ' decoração   (EM expositores) '),
      gasto(6, 900, d.add(const Duration(minutes: 5)),
          expositor: 'ALFA DECOR', categoria: 'Decoração'),
    ];
    String norm(String s) =>
        s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

    test('grupos distintos, nomes finais distintos; valores intactos', () {
      final r = FairReport.of(foto(gastos: gastosCodex()));
      expect(
        [
          for (final g in r.groupTotals)
            (g.kind, g.displayLabel, g.totalCents, g.count),
        ],
        [
          (
            ExpenseGroupKind.expositorCategory,
            'Decoração (em expositores)',
            8900,
            2,
          ),
          (
            ExpenseGroupKind.otherDescription,
            'decoração (outros gastos)',
            1800,
            2,
          ),
          (
            ExpenseGroupKind.otherDescription,
            'Decoração (em expositores) (outros gastos)',
            900,
            2,
          ),
        ],
      );
      final nomes = [for (final g in r.groupTotals) norm(g.displayLabel)];
      expect(nomes.toSet(), hasLength(nomes.length));
      expect(r.groupTotals.fold(0, (s, g) => s + g.totalCents), 11600);
      expect(r.totalSpentCents, 11600);
      // Cada gasto recebe o nome do seu grupo, e as descrições originais
      // ficam como foram digitadas.
      expect(
        [for (final e in r.snapshot.expenses) r.groupNameOf(e)],
        [
          'Decoração (em expositores)',
          'decoração (outros gastos)',
          'Decoração (em expositores) (outros gastos)',
          'decoração (outros gastos)',
          'Decoração (em expositores) (outros gastos)',
          'Decoração (em expositores)',
        ],
      );
      expect(
        r.snapshot.expenses[4].description,
        ' decoração   (EM expositores) ',
      );
    });

    test('os nomes não dependem da ordem dos registros', () {
      final base = FairReport.of(foto(gastos: gastosCodex()));
      List<(String, String, int)> resumo(FairReport r) => [
        for (final g in r.groupTotals) (g.label, g.displayLabel, g.totalCents),
      ];
      for (final ordem in [
        gastosCodex().reversed.toList(),
        [...gastosCodex()]..sort((a, b) => b.valueCents.compareTo(a.valueCents)),
        [...gastosCodex().skip(3), ...gastosCodex().take(3)],
      ]) {
        final r = FairReport.of(foto(gastos: ordem));
        expect(resumo(r), resumo(base));
        for (final e in ordem) {
          expect(r.groupNameOf(e), base.groupNameOf(e));
        }
      }
    });

    test('o que a origem não distingue ganha um número', () {
      final r = FairReport.of(
        foto(
          gastos: [
            // Mesma origem, nomes que só diferem em espaços: grupos
            // distintos pela chave, então nomes distintos.
            gasto(1, 100, d, expositor: 'A', categoria: 'Mesa  Posta'),
            gasto(2, 200, d, expositor: 'B', categoria: 'Mesa Posta'),
            gasto(3, 300, d, description: 'Táxi'),
          ],
        ),
      );
      expect(
        [for (final g in r.groupTotals) (g.displayLabel, g.totalCents)],
        [('Mesa Posta (2)', 200), ('Mesa  Posta', 100), ('Táxi', 300)],
      );
    });
  });

  group('Visitas por categoria e destaques', () {
    final visitas = [
      visita('A', 'Decoração', feita: true),
      visita('B', 'Decoração', feita: true),
      visita('C', 'Decoração', feita: false),
      visita('D', 'Utilidades', feita: true),
      visita('E', 'Utilidades', feita: true),
      visita('F', 'Têxtil', feita: false),
      visita('G', 'Têxtil', feita: false),
      visita('H', null, feita: false),
      visita('I', '  ', feita: true),
    ];

    test('realizadas e pendentes por categoria, ordenadas', () {
      final r = FairReport.of(foto(visitas: visitas));
      expect(
        [
          for (final c in r.categoryVisits)
            (c.category, c.done, c.pending, c.total),
        ],
        [
          ('Decoração', 2, 1, 3),
          ('Utilidades', 2, 0, 2),
          (kNoCategory, 1, 1, 2),
          ('Têxtil', 0, 2, 2),
        ],
      );
      expect(r.categoryVisits.first.fraction, closeTo(2 / 3, 1e-12));
      // A soma das categorias é o total planejado.
      expect(
        r.categoryVisits.fold(0, (s, c) => s + c.total),
        r.completion.total,
      );
    });

    test('líderes com empate aparecem juntos', () {
      final r = FairReport.of(foto(visitas: visitas));
      final mais = r.mostVisitedCategories!;
      expect(mais.categories, ['Decoração', 'Utilidades']);
      expect(mais.count, 2);
      final pend = r.mostPendingCategories!;
      expect(pend.categories, ['Têxtil']);
      expect(pend.count, 2);
    });

    test('sem visitas realizadas ou pendentes: sem líder', () {
      final soPendentes = FairReport.of(foto(pendentes: 2));
      expect(soPendentes.mostVisitedCategories, isNull);
      expect(soPendentes.mostPendingCategories, isNotNull);
      final soFeitas = FairReport.of(foto(visitados: 2));
      expect(soFeitas.mostPendingCategories, isNull);
      expect(FairReport.of(foto()).categoryVisits, isEmpty);
    });

    test('favoritos ainda não planejados', () {
      final r = FairReport.of(
        foto(
          visitas: [visita('A', 'Decoração', feita: false)],
          favoritos: const [
            ReportFavorite(expositorId: 'A', name: 'Alfa'),
            ReportFavorite(expositorId: 'B', name: 'Beta'),
            ReportFavorite(expositorId: 'C', name: 'Gama'),
          ],
        ),
      );
      expect(r.snapshot.favoriteExpositores, 3);
      expect(
        [for (final f in r.favoritesNotPlanned) f.expositorId],
        ['B', 'C'],
      );
      expect(FairReport.of(foto()).favoritesNotPlanned, isEmpty);
    });
  });

  group('Resumo por dia e dia de maior gasto', () {
    test('acumulado por dia termina no total; dia de pico', () {
      final r = FairReport.of(
        foto(
          gastos: [
            gasto(1, 1000, DateTime(2026, 10, 27, 9)),
            gasto(2, 5000, DateTime(2026, 10, 28, 9)),
            gasto(3, 1001, DateTime(2026, 10, 29, 9)),
            gasto(4, 5000, DateTime(2026, 10, 29, 10)),
            gasto(5, 300, DateTime(2026, 10, 30, 9)),
          ],
        ),
      );
      expect(
        [for (final d in r.dailyTotals) (d.totalCents, d.cumulativeCents)],
        [(1000, 1000), (5000, 6000), (6001, 12001), (300, 12301)],
      );
      expect(r.dailyTotals.last.cumulativeCents, r.totalSpentCents);
      expect(r.peakDay!.day, DateTime(2026, 10, 29));
    });

    test('dia de pico empatado: o primeiro', () {
      final r = FairReport.of(
        foto(
          gastos: [
            gasto(1, 500, DateTime(2026, 10, 27)),
            gasto(2, 501, DateTime(2026, 10, 28)),
            gasto(3, 501, DateTime(2026, 10, 29)),
          ],
        ),
      );
      expect(r.peakDay!.day, DateTime(2026, 10, 28));
    });

    test('sem gastos: sem dia de pico', () {
      expect(FairReport.of(foto()).peakDay, isNull);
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
    expect(() => s.visits.add(s.visits.first), throwsUnsupportedError);
    expect(() => s.favorites.clear(), throwsUnsupportedError);
    expect(() => s.expenses.clear(), throwsUnsupportedError);
  });
}
