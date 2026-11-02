import 'package:expogo/data/reports/pdf/report_pdf_content.dart';
import 'package:expogo/data/reports/report_kind.dart';
import 'package:expogo/domain/reports/fair_report.dart';
import 'package:flutter_test/flutter_test.dart';

/// Conteúdo dos três PDFs (F5.5 Parte 2): os textos, valores e totais que o
/// desenho dispõe na página — conferidos aqui, já que o texto de um PDF com
/// fonte embutida não é legível no arquivo.
void main() {
  final geradoEm = DateTime(2026, 11, 1, 18, 5);

  FairReport relatorio({
    List<ReportFavorite> favoritos = const [],
    List<ReportVisit> visitas = const [],
    List<ReportExpense> gastos = const [],
    int? orcamento,
  }) => FairReport.of(
    FairReportSnapshot(
      generatedAt: geradoEm,
      favorites: favoritos,
      visits: visitas,
      expenses: gastos,
      budgetCents: orcamento,
    ),
  );

  ReportVisit visita(
    String id,
    String nome,
    String? categoria,
    bool feita, [
    String? regiao,
    String? referencia,
  ]) => ReportVisit(
    expositorId: id,
    name: nome,
    category: categoria,
    visited: feita,
    region: regiao,
    nearbyReference: referencia,
  );

  ReportExpense gasto(
    int id,
    int cents,
    DateTime em, {
    String descricao = 'Alimentação',
    String? expositor,
    String? categoria,
  }) => ReportExpense(
    id: id,
    description: expositor ?? descricao,
    expositorId: expositor == null ? null : 'EXP$id',
    expositorName: expositor,
    expositorCategory: categoria,
    valueCents: cents,
    registeredAt: em,
  );

  final visitas = [
    visita(
      'EXP198',
      'BEST KAZA',
      'Utilidades',
      true,
      'Norte / Leste',
      'Cruzamento Rua 11 × Avenida P',
    ),
    visita('EXP094', '5L TREVISAN', 'Decoração', false),
    visita('EXP292', 'BONATTO PRESENTES', 'Presentes', true),
    visita('EXP010', 'ALFA DECOR', 'Decoração', true),
  ];
  final gastos = [
    gasto(
      1,
      8010,
      DateTime(2026, 10, 27, 9, 30),
      expositor: '5L TREVISAN',
      categoria: 'Decoração',
    ),
    gasto(2, 3520, DateTime(2026, 10, 27, 12, 15)),
    gasto(
      3,
      45000,
      DateTime(2026, 10, 28, 11, 0),
      expositor: 'BEST KAZA',
      categoria: 'Utilidades',
    ),
    gasto(
      4,
      10,
      DateTime(2026, 10, 28, 18, 0),
      descricao: '=HYPERLINK("http://exemplo.invalid","clique")',
    ),
    gasto(5, 20, DateTime(2026, 10, 28, 18, 1), descricao: 'decoração'),
  ];
  const favoritos = [
    ReportFavorite(expositorId: 'EXP198', name: 'BEST KAZA'),
    ReportFavorite(expositorId: 'EXP300', name: 'ZEEK'),
  ];
  final cheio = relatorio(
    favoritos: favoritos,
    visitas: visitas,
    gastos: gastos,
    orcamento: 50000,
  );

  test('cabeçalho: título do documento e o instante da captura', () {
    for (final (h, titulo) in [
      (summaryContentOf(cheio).header, 'Resumo da participação'),
      (visitsContentOf(cheio).header, 'Relatório de visitas'),
      (financeContentOf(cheio).header, 'Relatório financeiro'),
    ]) {
      expect(h.title, titulo);
      expect(
        h.subtitle,
        'ExpoGo · ABCasa 2026 · Dados registrados até 01/11/2026 às 18:05',
      );
    }
  });

  group('Resumo da participação', () {
    test('quatro indicadores, iguais aos do Excel', () {
      final c = summaryContentOf(cheio);
      expect(
        [for (final k in c.kpis) (k.label, k.value, k.detail)],
        [
          ('Visitas realizadas', '3', 'de 4 planejadas'),
          ('Conclusão das visitas', '75%', 'das visitas planejadas'),
          ('Total gasto', r'R$ 565,60', r'Orçamento da feira: R$ 500,00'),
          ('Valor ultrapassado', r'R$ 65,60', '113,1% do orçamento utilizado'),
        ],
      );
      expect(c.kpis.last.tone, PdfTone.alert);
      expect((c.visitsDone, c.visitsPending), (3, 1));
    });

    test('barras: nomes desambiguados, do maior ao menor, soma = total', () {
      final c = summaryContentOf(cheio);
      expect(
        [for (final b in c.bars) (b.label, b.cents)],
        [
          ('Utilidades', 45000),
          ('Decoração (em expositores)', 8010),
          ('Alimentação', 3520),
          ('decoração (outros gastos)', 20),
          ('=HYPERLINK("http://exemplo.invalid","clique")', 10),
        ],
      );
      expect(c.bars.fold(0, (s, b) => s + b.cents), cheio.totalSpentCents);
      expect(c.barsNote, isNull);
    });

    test('mais de oito agrupamentos: os oito maiores e "Demais '
        'agrupamentos (N)", sem perder valor', () {
      final r = relatorio(
        gastos: [
          for (var i = 0; i < 12; i++)
            gasto(
              i + 1,
              (i + 1) * 100,
              DateTime(2026, 10, 28, 10, i),
              descricao: 'Tipo $i',
            ),
        ],
      );
      final c = summaryContentOf(r);
      expect(c.bars, hasLength(kPdfSummaryMaxBars + 1));
      expect(
        [for (final b in c.bars.take(8)) b.cents],
        [1200, 1100, 1000, 900, 800, 700, 600, 500],
      );
      expect(c.bars.last.label, 'Demais agrupamentos (4)');
      expect(c.bars.last.cents, 400 + 300 + 200 + 100);
      expect(c.bars.fold(0, (s, b) => s + b.cents), r.totalSpentCents);
      expect(c.barsNote, contains('4 demais agrupamentos'));
      expect(c.barsNote, contains('Relatório financeiro'));
    });

    test('destaques: os mesmos do Excel', () {
      final c = summaryContentOf(cheio);
      expect(
        [for (final h in c.highlights) '${h.label} | ${h.value} | ${h.detail}'],
        [
          'Categoria mais visitada | Decoração, Presentes, Utilidades | '
              '1 visita realizada por categoria (empate)',
          'Categoria com mais visitas pendentes | Decoração | '
              '1 visita pendente',
          r'Dia de maior gasto registrado | 28/10/2026 | R$ 450,30 em 3 '
              'despesas',
          'Favoritos ainda não planejados | 1 | de 2 favoritos: ZEEK',
        ],
      );
    });

    test('redação dos destaques: singular, plural e empate', () {
      expect(
        pdfCountPhrase(1, 'visita realizada', 'visitas realizadas'),
        '1 visita realizada',
      );
      expect(
        pdfCountPhrase(3, 'visita realizada', 'visitas realizadas'),
        '3 visitas realizadas',
      );
      expect(
        pdfCountPhrase(1, 'visita pendente', 'visitas pendentes', tie: true),
        '1 visita pendente por categoria (empate)',
      );
      expect(
        pdfCountPhrase(2, 'visita pendente', 'visitas pendentes', tie: true),
        '2 visitas pendentes por categoria (empate)',
      );
      expect(pdfCountPhrase(1, 'despesa', 'despesas'), '1 despesa');

      // Num documento: duas visitas realizadas na mesma categoria, sem
      // empate; um único gasto no dia de pico; um único favorito.
      final r = relatorio(
        visitas: [
          visita('E1', 'A', 'Decoração', true),
          visita('E2', 'B', 'Decoração', true),
          visita('E3', 'C', 'Utilidades', true),
          visita('E4', 'D', 'Presentes', false),
          visita('E5', 'E', 'Presentes', false),
        ],
        gastos: [gasto(1, 990, DateTime(2026, 10, 28, 10))],
        favoritos: const [ReportFavorite(expositorId: 'E9', name: 'ZEEK')],
      );
      final h = summaryContentOf(r).highlights;
      expect(h[0].detail, '2 visitas realizadas');
      expect(h[1].detail, '2 visitas pendentes');
      expect(h[2].detail, r'R$ 9,90 em 1 despesa');
      expect(h[3].detail, 'de 1 favorito: ZEEK');
      for (final x in h) {
        expect(x.detail, isNot(contains('(s)')));
        expect(x.detail, isNot(contains('cada')));
      }
    });

    test('sem dados: frases de ausência, nada inventado', () {
      final c = summaryContentOf(relatorio());
      expect(c.kpis[0].detail, 'nenhuma visita planejada');
      expect(c.kpis[1].value, kNoPlannedVisits);
      expect(c.kpis[2].detail, kBudgetNotSetIndicator);
      expect(c.kpis[3].value, kBudgetNotSet);
      expect(c.bars, isEmpty);
      expect((c.visitsDone, c.visitsPending), (0, 0));
      expect(c.highlights.map((h) => h.value), [
        'Nenhuma visita realizada',
        'Nenhuma visita pendente',
        'Nenhum gasto registrado',
        '0',
      ]);
    });
  });

  group('Relatório de visitas', () {
    test('indicadores, todas as visitas na ordem e o resumo com total', () {
      final c = visitsContentOf(cheio);
      expect(
        [for (final k in c.kpis) (k.label, k.value)],
        [
          ('Visitas planejadas', '4'),
          ('Realizadas', '3'),
          ('Pendentes', '1'),
          ('Conclusão', '75%'),
        ],
      );
      expect(c.visits.header, [
        'Nº',
        'Expositor',
        'Categoria',
        'Status',
        'Região',
        'Referência próxima',
      ]);
      expect(
        [for (final r in c.visits.rows) r.map((x) => x.text).join(' | ')],
        [
          '1 | BEST KAZA | Utilidades | Visitado | Norte / Leste | '
              'Cruzamento Rua 11 × Avenida P',
          '2 | 5L TREVISAN | Decoração | Pendente | Não disponível | '
              'Não disponível',
          '3 | BONATTO PRESENTES | Presentes | Visitado | Não disponível | '
              'Não disponível',
          '4 | ALFA DECOR | Decoração | Visitado | Não disponível | '
              'Não disponível',
        ],
      );
      expect(c.visits.rows[0][3].tone, PdfTone.success);
      expect(c.visits.rows[1][3].tone, PdfTone.warning);
      // Nenhuma data de visita: o aplicativo não a registra.
      expect(c.visits.header.any((h) => h.contains('Data')), isFalse);

      expect(
        [for (final r in c.categories.rows) r.map((x) => x.text).join(' | ')],
        [
          'Decoração | 1 | 1 | 2 | 50%',
          'Presentes | 1 | 0 | 1 | 100%',
          'Utilidades | 1 | 0 | 1 | 100%',
        ],
      );
      expect(c.categories.total, ['Total geral', '3', '1', '4', '75%']);
    });

    test('sem visitas: listas vazias com a frase, sem total', () {
      final c = visitsContentOf(relatorio());
      expect(c.visits.rows, isEmpty);
      expect(c.visits.emptyMessage, startsWith('Nenhuma visita planejada.'));
      expect(c.categories.rows, isEmpty);
      expect(c.categories.total, isNull);
      expect(c.kpis.last.value, kNoPlannedVisits);
    });

    test('acima do limite de linhas: erro explícito, nada gerado', () {
      expect(
        () => visitsContentOf(cheio, maxRows: 3),
        throwsA(
          isA<ReportTooLargeException>()
              .having((e) => e.kind, 'kind', ReportKind.visits)
              .having((e) => e.rows, 'rows', 4),
        ),
      );
      expect(visitsContentOf(cheio, maxRows: 4).visits.rows, hasLength(4));
    });
  });

  group('Relatório financeiro', () {
    test('indicadores com o orçamento ultrapassado', () {
      final c = financeContentOf(cheio);
      expect(
        [for (final k in c.kpis) (k.label, k.value, k.tone)],
        [
          ('Orçamento da feira', r'R$ 500,00', PdfTone.normal),
          ('Total gasto', r'R$ 565,60', PdfTone.normal),
          ('Valor ultrapassado', r'R$ 65,60', PdfTone.alert),
          ('% utilizado', '113,1%', PdfTone.alert),
        ],
      );
    });

    test('despesas: quatro colunas, data e hora do registro, expositor '
        'quando houver; fórmula como texto', () {
      final c = financeContentOf(cheio);
      expect(c.expenses.header, [
        'Data do registro',
        'Descrição',
        'Expositor',
        'Valor',
      ]);
      expect(
        [for (final r in c.expenses.rows) r.map((x) => x.text).join(' | ')],
        [
          r'27/10/2026 09:30 | 5L TREVISAN | 5L TREVISAN | R$ 80,10',
          r'27/10/2026 12:15 | Alimentação | — | R$ 35,20',
          r'28/10/2026 11:00 | BEST KAZA | BEST KAZA | R$ 450,00',
          '28/10/2026 18:00 | =HYPERLINK("http://exemplo.invalid","clique") '
              r'| — | R$ 0,10',
          r'28/10/2026 18:01 | decoração | — | R$ 0,20',
        ],
      );
    });

    test('despesas em ordem cronológica do registro, com desempate '
        'estável; totais e lista original intocados', () {
      final fora = [
        gasto(7, 300, DateTime(2026, 10, 29, 9), descricao: 'G'),
        gasto(5, 100, DateTime(2026, 10, 28, 15), descricao: 'E'),
        // Mesmo instante: o id menor primeiro.
        gasto(9, 200, DateTime(2026, 10, 28, 10), descricao: 'I'),
        gasto(3, 400, DateTime(2026, 10, 28, 10), descricao: 'C'),
        // Mesmo instante e mesmo id: a ordem recebida.
        gasto(4, 10, DateTime(2026, 10, 27, 8), descricao: 'primeiro'),
        gasto(4, 20, DateTime(2026, 10, 27, 8), descricao: 'segundo'),
      ];
      final r = relatorio(gastos: fora);
      final c = financeContentOf(r);
      expect(
        [for (final row in c.expenses.rows) row[1].text],
        ['primeiro', 'segundo', 'C', 'I', 'E', 'G'],
      );
      // Todas as despesas, cada uma com o seu valor original.
      expect(
        [for (final row in c.expenses.rows) row[3].text],
        [
          r'R$ 0,10',
          r'R$ 0,20',
          r'R$ 4,00',
          r'R$ 2,00',
          r'R$ 1,00',
          r'R$ 3,00',
        ],
      );
      // A lista do relatório (a mesma que o Excel usa) não muda de ordem.
      expect(
        [for (final e in r.snapshot.expenses) e.description],
        ['G', 'E', 'I', 'C', 'primeiro', 'segundo'],
      );
      // Totais idênticos aos da ordem recebida.
      expect(c.total, ('Total geral das despesas · 6 registros', r'R$ 10,30'));
      expect(r.totalSpentCents, 1030);
      expect(r.dailyTotals.last.cumulativeCents, 1030);
      expect(
        kPdfExpenseDatesNote,
        'As datas apresentadas correspondem ao registro das despesas no '
        'aplicativo.',
      );
    });

    test('resumos por data e por agrupamento; tudo soma o total geral', () {
      final c = financeContentOf(cheio);
      expect(
        [for (final r in c.daily.rows) r.map((x) => x.text).join(' | ')],
        [
          r'27/10/2026 | 2 | R$ 115,30 | R$ 115,30',
          r'28/10/2026 | 3 | R$ 450,30 | R$ 565,60',
        ],
      );
      expect(
        [for (final r in c.groups.rows) r.map((x) => x.text).join(' | ')],
        [
          r'Utilidades | 1 | R$ 450,00 | 79,6%',
          r'Decoração (em expositores) | 1 | R$ 80,10 | 14,2%',
          r'Alimentação | 1 | R$ 35,20 | 6,2%',
          r'decoração (outros gastos) | 1 | R$ 0,20 | 0%',
          '=HYPERLINK("http://exemplo.invalid","clique") | 1 | R\$ 0,10 | 0%',
        ],
      );
      expect(c.total, ('Total geral das despesas · 5 registros', r'R$ 565,60'));
      // Mesmos totais do domínio (centavos inteiros).
      expect(cheio.groupTotals.fold(0, (s, g) => s + g.totalCents), 56560);
      expect(cheio.dailyTotals.last.cumulativeCents, 56560);
    });

    test('sem gastos e sem orçamento', () {
      final c = financeContentOf(relatorio());
      expect(c.expenses.rows, isEmpty);
      expect(c.daily.rows, isEmpty);
      expect(c.groups.rows, isEmpty);
      expect(c.total, ('Total geral das despesas · 0 registros', r'R$ 0,00'));
      expect(
        [for (final k in c.kpis) k.value],
        [kBudgetNotSet, r'R$ 0,00', kBudgetNotSet, kBudgetNotSet],
      );
    });

    test('total geral: "registro" no singular, plural e zero', () {
      String total(int n) => financeContentOf(
        relatorio(
          gastos: [
            for (var i = 1; i <= n; i++)
              gasto(i, 100, DateTime(2026, 10, 28, 10, i)),
          ],
        ),
      ).total.$1;
      expect(total(0), 'Total geral das despesas · 0 registros');
      expect(total(1), 'Total geral das despesas · 1 registro');
      expect(total(2), 'Total geral das despesas · 2 registros');
      expect(total(7), 'Total geral das despesas · 7 registros');
      for (final n in [0, 1, 2, 7]) {
        expect(total(n), isNot(contains('(s)')));
      }
    });

    test('acima do limite de linhas: erro explícito', () {
      expect(
        () => financeContentOf(cheio, maxRows: 4),
        throwsA(isA<ReportTooLargeException>()),
      );
    });
  });

  group('textos', () {
    /// Limpador de teste com a regra do PDF: cada sequência de caracteres
    /// "sem glifo" (aqui, a partir de U+2000, exceto … e —) vira um único
    /// marcador.
    ({String text, bool replaced}) marcaAltos(String s) {
      final out = StringBuffer();
      var replaced = false;
      var inRun = false;
      for (final r in s.runes) {
        final suportado = r < 0x2000 || r == 0x2026 || r == 0x2014;
        if (suportado) {
          out.writeCharCode(r);
          inRun = false;
        } else if (!inRun) {
          out.write(kPdfUnsupportedMarker);
          replaced = true;
          inRun = true;
        }
      }
      return (text: out.toString(), replaced: replaced);
    }

    test('texto longo: abreviado com "…", sem partir um caractere', () {
      final log = PdfTextLog();
      final longo = 'ação ' * 200;
      final t = pdfCellText(longo, log: log);
      expect(t.runes.length, kPdfCellMaxChars);
      expect(t, endsWith('…'));
      expect(t, startsWith('ação ação'));
      expect(log.abbreviated, isTrue);
      expect(log.replaced, isFalse);
      // Um emoji (dois códigos) na posição do corte não é partido.
      final emoji = '${'a' * (kPdfCellMaxChars - 2)}☕😀😀';
      final cortado = pdfCellText(emoji);
      expect(cortado.runes.length, kPdfCellMaxChars);
      expect(String.fromCharCodes(cortado.runes), cortado);
    });

    test('o corte nunca parte um marcador', () {
      for (var deslocamento = 0; deslocamento < 4; deslocamento++) {
        final texto =
            '${'a' * (kPdfCellMaxChars - 3 + deslocamento)}東京'
            '${'b' * 20}';
        final t = pdfCellText(texto, clean: marcaAltos);
        expect(t, endsWith('…'));
        final semFim = t.substring(0, t.length - 1);
        expect(semFim.endsWith('['), isFalse, reason: '$deslocamento');
        expect(semFim.endsWith('[?'), isFalse, reason: '$deslocamento');
      }
    });

    test('texto normal: inalterado e sem registro', () {
      final log = PdfTextLog();
      const normal = r'Café com açúcar — R$ 1.234,56 (12,5%) · nº 3 × 4…';
      expect(pdfCellText(normal, clean: marcaAltos, log: log), normal);
      expect((log.replaced, log.abbreviated), (false, false));
      expect(pdfAdaptationNote(log), isNull);
    });

    test('espaços e quebras de linha normalizados', () {
      expect(pdfCellText('  Café\n\n com   leite  '), 'Café com leite');
    });

    test('texto misto: a parte suportada fica; a outra vira um marcador '
        'por sequência', () {
      final log = PdfTextLog();
      expect(
        pdfCellText('Pedido 東京', clean: marcaAltos, log: log),
        'Pedido [?]',
      );
      expect(log.replaced, isTrue);
      expect(
        pdfCellText('Loja 東京大阪 e 札幌!', clean: marcaAltos),
        'Loja [?] e [?]!',
      );
    });

    test('texto todo sem suporte não fica vazio', () {
      expect(pdfCellText('東京', clean: marcaAltos), '[?]');
      expect(pdfCellText('😀😀😀', clean: marcaAltos), '[?]');
    });

    test('a nota: só quando houve adaptação, e uma só para os dois casos', () {
      final nenhum = PdfTextLog();
      expect(pdfAdaptationNote(nenhum), isNull);

      final marcado = PdfTextLog()..replaced = true;
      expect(
        pdfAdaptationNote(marcado),
        'Alguns caracteres não puderam ser representados neste PDF '
        '(indicados por [?]). Consulte o relatório Excel para visualizar o '
        'texto original.',
      );
      final abreviado = PdfTextLog()..abbreviated = true;
      expect(
        pdfAdaptationNote(abreviado),
        'Textos longos foram abreviados neste PDF (terminados em …). '
        'Consulte o relatório Excel para visualizar o conteúdo completo.',
      );
      final ambos = PdfTextLog()
        ..replaced = true
        ..abbreviated = true;
      final nota = pdfAdaptationNote(ambos)!;
      expect(nota, contains('[?]'));
      expect(nota, contains('abreviados'));
      expect('Consulte'.allMatches(nota), hasLength(1));
    });

    test('todo texto do visitante passa pela marcação; a nota aparece só '
        'no documento afetado', () {
      final r = relatorio(
        visitas: [visita('E1', 'Loja 東京', 'Decoração ☕', true, 'Norte ☕')],
        gastos: [gasto(1, 100, DateTime(2026, 10, 28), descricao: 'Café ☕')],
        favoritos: const [ReportFavorite(expositorId: 'E9', name: 'Flora ☕')],
      );
      final v = visitsContentOf(r, clean: marcaAltos);
      expect(v.visits.rows.single.map((c) => c.text).take(5), [
        '1',
        'Loja [?]',
        'Decoração [?]',
        'Visitado',
        'Norte [?]',
      ]);
      expect(v.note, contains('[?]'));
      final f = financeContentOf(r, clean: marcaAltos);
      expect(f.expenses.rows.single[1].text, 'Café [?]');
      expect(f.groups.rows.single[0].text, 'Café [?]');
      expect(f.note, contains('[?]'));
      // Valores e totais não passam pela marcação.
      expect(f.expenses.rows.single[3].text, r'R$ 1,00');
      expect(f.total.$2, r'R$ 1,00');
      final s = summaryContentOf(r, clean: marcaAltos);
      expect(s.bars.single.label, 'Café [?]');
      expect(s.highlights.first.value, 'Decoração [?]');
      expect(s.highlights.last.detail, 'de 1 favorito: Flora [?]');
      expect(s.note, contains('[?]'));

      // Sem nada a adaptar, nenhuma nota.
      expect(visitsContentOf(cheio, clean: marcaAltos).note, isNull);
      expect(financeContentOf(cheio, clean: marcaAltos).note, isNull);
      expect(summaryContentOf(cheio, clean: marcaAltos).note, isNull);
    });

    test('texto longo num documento: abreviado e com a nota; rótulo de '
        'barra com teto próprio', () {
      final longo = 'Descrição muito detalhada ' * 30;
      final r = relatorio(
        gastos: [gasto(1, 990, DateTime(2026, 10, 28), descricao: longo)],
      );
      final f = financeContentOf(r);
      expect(f.expenses.rows.single[1].text.runes.length, kPdfCellMaxChars);
      expect(f.note, startsWith('Textos longos foram abreviados'));
      final s = summaryContentOf(r);
      expect(s.bars.single.label.runes.length, kPdfBarLabelMaxChars);
      expect(s.bars.single.label, endsWith('…'));
      expect(s.note, startsWith('Textos longos foram abreviados'));
      // Os dois casos juntos: uma nota consolidada.
      final ambos = relatorio(
        gastos: [
          gasto(1, 990, DateTime(2026, 10, 28), descricao: longo),
          gasto(2, 10, DateTime(2026, 10, 28), descricao: '東京'),
        ],
      );
      final nota = financeContentOf(ambos, clean: marcaAltos).note!;
      expect(nota, contains('[?]'));
      expect(nota, contains('abreviados'));
    });
  });

  test('nomes e tipos dos arquivos', () {
    final t = DateTime(2026, 11, 1, 9, 5);
    expect(
      ReportKind.summary.fileName(t),
      'ExpoGo_ABCasa_2026_Resumo_20261101_0905.pdf',
    );
    expect(
      ReportKind.visits.fileName(t),
      'ExpoGo_ABCasa_2026_Visitas_20261101_0905.pdf',
    );
    expect(
      ReportKind.finance.fileName(t),
      'ExpoGo_ABCasa_2026_Financeiro_20261101_0905.pdf',
    );
    // O Excel continua com o nome de antes.
    expect(
      ReportKind.excel.fileName(t),
      'ExpoGo_ABCasa_2026_20261101_0905.xlsx',
    );
    expect(ReportKind.excel.mimeType, kXlsxMimeType);
    for (final k in [
      ReportKind.summary,
      ReportKind.visits,
      ReportKind.finance,
    ]) {
      expect(k.mimeType, 'application/pdf');
    }
  });
}
