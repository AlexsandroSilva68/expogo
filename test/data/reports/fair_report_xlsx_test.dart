import 'dart:convert' show utf8;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart' show Excel;
import 'package:expogo/data/reports/fair_report_xlsx.dart';
import 'package:expogo/data/reports/xlsx_sheet_views.dart';
import 'package:expogo/domain/reports/fair_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// Excel dos relatórios (F5.5, refinamento): um painel (Resumo geral, com os
/// três únicos gráficos) e dois relatórios em tabela (Visitas; Gastos e
/// orçamento). O arquivo é aberto e o XML de cada aba, tabela e gráfico é
/// conferido — inclusive que cada gráfico mostra exatamente os valores das
/// células que cita.
void main() {
  final geradoEm = DateTime(2026, 10, 30, 18, 5);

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
    visita('EXP198', 'BEST KAZA', 'Utilidades', true, 'Norte / Leste',
        'Cruzamento Rua 11 × Avenida P'),
    visita('EXP094', '5L TREVISAN', 'Decoração', false),
    visita('EXP292', 'BONATTO PRESENTES', 'Presentes', true),
    visita('EXP010', 'ALFA DECOR', 'Decoração', true),
  ];
  final gastos = [
    gasto(1, 8010, DateTime(2026, 10, 27, 9, 30),
        expositor: '5L TREVISAN', categoria: 'Decoração'),
    gasto(2, 3520, DateTime(2026, 10, 27, 12, 15)),
    gasto(3, 45000, DateTime(2026, 10, 28, 11, 0),
        expositor: 'BEST KAZA', categoria: 'Utilidades'),
    gasto(4, 10, DateTime(2026, 10, 28, 18, 0),
        descricao: '=HYPERLINK("http://exemplo.invalid","clique")'),
    gasto(5, 20, DateTime(2026, 10, 28, 18, 1), descricao: '+SOMA(A1:A9)'),
  ];
  const favoritos = [
    ReportFavorite(expositorId: 'EXP198', name: 'BEST KAZA'),
    ReportFavorite(expositorId: 'EXP300', name: 'ZEEK'),
  ];

  test('nome do arquivo com data e hora da geração', () {
    expect(
      fairReportExcelFileName(DateTime(2026, 10, 28, 14, 5)),
      'ExpoGo_ABCasa_2026_20261028_1405.xlsx',
    );
  });

  group('arquivo completo', () {
    final x = _Xlsx(
      buildFairReportXlsx(
        relatorio(
          favoritos: favoritos,
          visitas: visitas,
          gastos: gastos,
          orcamento: 50000,
        ),
      ),
    );

    test('três abas, pacote íntegro, reaberto pelo pacote excel', () {
      expect(x.sheetNames, [kSummarySheet, kVisitsSheet, kExpensesSheet]);
      verifyXlsxPackage(x.bytes);
      expect(Excel.decodeBytes(x.bytes).tables.keys.toList(), x.sheetNames);
      final partes = x
          .file('[Content_Types].xml')
          .findAllElements('Override')
          .map((o) => o.getAttribute('PartName'))
          .toList();
      expect(partes.toSet().length, partes.length);
    });

    test('nenhuma fórmula; textos perigosos ficam texto', () {
      for (final name in x.sheetNames) {
        expect(x.sheet(name).findAllElements('f'), isEmpty, reason: name);
      }
      final c = x.cells(kExpensesSheet);
      expect(
        c['B9'],
        _Cell.text('=HYPERLINK("http://exemplo.invalid","clique")'),
      );
      expect(c['B10'], _Cell.text('+SOMA(A1:A9)'));
    });

    test('as três abas: mesmo cabeçalho, com o instante da captura', () {
      expect(
        [for (final name in x.sheetNames) x.cells(name)['A1']!.value],
        ['Resumo geral', 'Relatório de visitas', 'Relatório financeiro'],
      );
      for (final name in x.sheetNames) {
        expect(
          x.cells(name)['A2'],
          _Cell.text(
            'ExpoGo · ABCasa 2026 · Dados registrados até 30/10/2026 às 18:05',
          ),
          reason: name,
        );
      }
    });

    test('sem textos técnicos nem o tipo de agrupamento visível', () {
      final textos = [
        for (final name in x.sheetNames)
          for (final c in x.cells(name).values)
            if (c.isText) c.value,
      ];
      for (final trecho in [
        'gerado em',
        'Feira completa',
        'calculados a partir',
        'não são registrados',
        'não necessariamente',
        'Tipo de agrupamento',
        'Expositores por categoria',
        'Outros por descrição',
      ]) {
        expect(
          textos.where((t) => t.contains(trecho)),
          isEmpty,
          reason: trecho,
        );
      }
    });

    test('tabelas sem filtro aplicado e sem linha oculta', () {
      for (final name in [kVisitsSheet, kExpensesSheet]) {
        final tabela = x.table(name)!;
        final filtro = tabela.findAllElements('autoFilter').single;
        expect(filtro.getAttribute('ref'), tabela.getAttribute('ref'));
        expect(filtro.children.whereType<XmlElement>(), isEmpty, reason: name);
        expect(tabela.findAllElements('sortState'), isEmpty, reason: name);
      }
      for (final name in x.sheetNames) {
        final ocultas = x
            .sheet(name)
            .findAllElements('row')
            .where((r) => r.getAttribute('hidden') == '1');
        expect(ocultas, isEmpty, reason: name);
      }
    });

    test('exibição: congelamento, sem linhas de grade, paisagem, guia', () {
      expect(x.frozenRows(kSummarySheet), isNull);
      expect(x.frozenRows(kVisitsSheet), 5);
      expect(x.frozenRows(kExpensesSheet), 5);
      for (final name in x.sheetNames) {
        final ws = x.sheet(name);
        expect(
          ws.findAllElements('sheetView').first.getAttribute('showGridLines'),
          '0',
          reason: name,
        );
        final setup = ws.findAllElements('pageSetup').single;
        expect(setup.getAttribute('orientation'), 'landscape');
        expect(setup.getAttribute('fitToWidth'), '1');
        expect(
          ws.findAllElements('tabColor').single.getAttribute('rgb'),
          'FF0B2545',
        );
      }
    });

    group('Resumo geral (painel)', () {
      test('quatro indicadores; o orçamento fica identificável', () {
        final c = x.cells(kSummarySheet);
        expect(
          [for (final col in 'ADGJ'.split('')) c['${col}4']!.value],
          [
            'Visitas realizadas',
            'Conclusão das visitas',
            'Total gasto',
            'Valor ultrapassado',
          ],
        );
        expect(c['A5'], _Cell.number('3'));
        expect(c['A6'], _Cell.text('de 4 planejadas'));
        expect(c['D5'], _Cell.number('0.75'));
        expect(c['G5'], _Cell.number('565.6'));
        expect(c['G6'], _Cell.text('Orçamento da feira: R\$ 500,00'));
        expect(c['J5'], _Cell.number('65.6'));
        expect(c['J6'], _Cell.text('113,1% do orçamento utilizado'));
        // Nada além dos quatro cartões nas linhas deles.
        expect(c.keys.where((k) => RegExp(r'^[A-Z]+[4-6]$').hasMatch(k)),
            hasLength(12));
      });

      test('destaques compactos, sem repetir os cartões', () {
        final c = x.cells(kSummarySheet);
        String linha(String rotulo) {
          final r = c.entries
              .firstWhere((e) => e.key.startsWith('A') && e.value.value == rotulo)
              .key
              .substring(1);
          return '${c['E$r']!.value} | ${c['I$r']?.value}';
        }

        expect(
          linha('Categoria mais visitada'),
          'Decoração, Presentes, Utilidades | 1 realizada(s) cada (empate)',
        );
        expect(
          linha('Categoria com mais visitas pendentes'),
          'Decoração | 1 pendente(s)',
        );
        expect(
          linha('Dia de maior gasto registrado'),
          '28/10/2026 | R\$ 450,30 em 3 despesa(s)',
        );
        expect(
          linha('Favoritos ainda não planejados'),
          '1 | de 2 favorito(s): ZEEK',
        );
        final rotulos = {for (final v in c.values) v.value};
        for (final removido in [
          'Média por dia com gasto registrado',
          'Maior despesa registrada',
          'Favoritos por categoria',
        ]) {
          expect(rotulos, isNot(contains(removido)));
        }
      });

      test('três gráficos, só nesta aba', () {
        expect(x.charts(kSummarySheet).map(_kind), ['doughnut', 'col', 'bar']);
        expect(x.charts(kVisitsSheet), isEmpty);
        expect(x.charts(kExpensesSheet), isEmpty);
        expect(x.names.where((n) => n.startsWith('xl/charts/')), hasLength(3));
        expect(
          x.charts(kSummarySheet).map(
            (c) => c.findAllElements('a:t').first.innerText,
          ),
          [
            'Visitas: realizadas × pendentes',
            'Gastos por data de registro',
            'Distribuição dos gastos por agrupamento',
          ],
        );
      });

      test('cada gráfico mostra exatamente os valores das células que cita',
          () {
        var refs = 0;
        for (final chart in x.charts(kSummarySheet)) {
          for (final ref in chart.findAllElements('c:f')) {
            final parent = ref.parentElement!;
            final cache = parent
                .findElements(
                  parent.name.local == 'strRef' ? 'c:strCache' : 'c:numCache',
                )
                .single;
            final esperado = x.rangeValues(ref.innerText);
            final emCache = [
              for (final pt in cache.findElements('c:pt'))
                pt.getElement('c:v')!.innerText,
            ];
            expect(emCache.length, esperado.length, reason: ref.innerText);
            for (var i = 0; i < emCache.length; i++) {
              final a = double.tryParse(emCache[i]);
              final b = double.tryParse(esperado[i] ?? '');
              if (a != null && b != null) {
                expect(a, closeTo(b, 1e-9), reason: ref.innerText);
              } else {
                expect(emCache[i], esperado[i], reason: ref.innerText);
              }
            }
            refs++;
          }
        }
        // 3 gráficos × (categorias + valores).
        expect(refs, 6);
      });

      test('a rosca lê os totais da linha "Total geral" da aba Visitas', () {
        final rosca = x.charts(kSummarySheet).first;
        final refs = rosca.findAllElements('c:f').map((f) => f.innerText);
        final c = x.cells(kVisitsSheet);
        final total = c.entries
            .firstWhere((e) => e.value.value == 'Total geral')
            .key
            .substring(1);
        expect(refs.last, "'Visitas'!\$B\$$total:\$C\$$total");
        expect(x.rangeValues(refs.last), ['3', '1']);
        expect(x.rangeValues(refs.first), ['Realizadas', 'Pendentes']);
      });
    });

    group('Visitas (relatório)', () {
      test('faixa compacta de indicadores, na margem da tabela', () {
        final c = x.cells(kVisitsSheet);
        expect(
          [for (final col in 'ABCD'.split('')) c['${col}3']!.value],
          ['Visitas planejadas', 'Realizadas', 'Pendentes', 'Conclusão'],
        );
        expect(
          [for (final col in 'ABCD'.split('')) c['${col}4']!.value],
          ['4', '3', '1', '0.75'],
        );
      });

      test('tabela nativa única, na ordem planejada, com status', () {
        final c = x.cells(kVisitsSheet);
        expect(
          [for (final col in 'ABCDEF'.split('')) c['${col}5']!.value],
          kVisitsColumns,
        );
        expect(
          [for (final col in 'ABCDEF'.split('')) c['${col}6']!.value],
          ['1', 'BEST KAZA', 'Utilidades', 'Visitado', 'Norte / Leste',
            'Cruzamento Rua 11 × Avenida P'],
        );
        expect(
          [for (final col in 'ABCDEF'.split('')) c['${col}7']!.value],
          ['2', '5L TREVISAN', 'Decoração', 'Pendente', 'Não disponível',
            'Não disponível'],
        );
        expect(x.fillOf(kVisitsSheet, 'D6'), 'FFE3F6EE');
        expect(x.fillOf(kVisitsSheet, 'D7'), 'FFFFF4DC');
        final tabela = x.table(kVisitsSheet)!;
        expect(tabela.getAttribute('name'), kVisitsTable);
        expect(tabela.getAttribute('ref'), 'A5:F9');
        expect(
          tabela.findAllElements('tableColumn').map((t) => t.getAttribute('name')),
          kVisitsColumns,
        );
        expect(
          tabela.findAllElements('tableStyleInfo').single.getAttribute('name'),
          kExpoGoTableStyle,
        );
        expect(kVisitsColumns.any((h) => h.contains('Data')), isFalse);
      });

      test('resumo por categoria com total geral, na coluna A, logo após a '
          'tabela', () {
        final c = x.cells(kVisitsSheet);
        final secao = int.parse(
          c.entries
              .firstWhere((e) => e.value.value == 'Resumo por categoria')
              .key
              .substring(1),
        );
        expect(c['A$secao'], _Cell.text('Resumo por categoria'));
        // Tabela até a linha 9; uma linha em branco; a seção.
        expect(secao, 11);
        String linha(int r) => [
          for (final col in 'ABCDE'.split('')) c['$col$r']?.value,
        ].join(' | ');
        expect(
          linha(secao + 1),
          'Categoria | Realizadas | Pendentes | Total planejado | % concluído',
        );
        expect(linha(secao + 2), 'Decoração | 1 | 1 | 2 | 0.5');
        expect(linha(secao + 3), 'Presentes | 1 | 0 | 1 | 1.0');
        expect(linha(secao + 4), 'Utilidades | 1 | 0 | 1 | 1.0');
        expect(linha(secao + 5), 'Total geral | 3 | 1 | 4 | 0.75');
      });
    });

    group('Gastos e orçamento (relatório financeiro)', () {
      test('resumo financeiro compacto, na margem da tabela', () {
        final c = x.cells(kExpensesSheet);
        expect(
          [for (final col in 'ABCD'.split('')) c['${col}3']!.value],
          ['Orçamento da feira', 'Total de despesas', 'Valor ultrapassado',
            '% utilizado'],
        );
        expect(
          [for (final col in 'ABCD'.split('')) c['${col}4']!.value],
          ['500.0', '565.6', '65.6', '1.1312'],
        );
      });

      test('tabela de despesas: cinco colunas, sem o tipo de agrupamento', () {
        final c = x.cells(kExpensesSheet);
        expect(kExpensesColumns, [
          'Data do registro',
          'Descrição',
          'Expositor',
          'Agrupamento',
          'Valor',
        ]);
        expect(
          [for (final col in 'ABCDE'.split('')) c['${col}5']!.value],
          kExpensesColumns,
        );
        expect(c['F5'], isNull);
        final tabela = x.table(kExpensesSheet)!;
        expect(tabela.getAttribute('ref'), 'A5:E10');
        expect(
          tabela
              .findAllElements('tableColumn')
              .map((t) => t.getAttribute('name')),
          kExpensesColumns,
        );
        expect(
          tabela.findAllElements('tableColumns').single.getAttribute('count'),
          '5',
        );
        // Nada à direita da tabela nas linhas dela.
        expect(
          c.keys.where((k) => RegExp(r'^F([5-9]|10)$').hasMatch(k)),
          isEmpty,
        );
        // 27/10/2026 09:30 como data e hora do Excel.
        expect(
          double.parse(c['A6']!.value),
          closeTo(46322 + (9 * 60 + 30) / 1440, 1e-6),
        );
        expect(
          [for (final col in 'BCDE'.split('')) c['${col}6']!.value],
          ['5L TREVISAN', '5L TREVISAN', 'Decoração', '80.1'],
        );
        expect(c['C7'], isNull); // "Outro": sem expositor
        expect(c['D7'], _Cell.text('Alimentação'));
        final soma = [
          for (var r = 6; r <= 10; r++) double.parse(c['E$r']!.value),
        ].fold(0.0, (a, b) => a + b);
        expect(soma, closeTo(565.6, 1e-9));
      });

      test('resumos por dia e por agrupamento; total geral bate com os '
          'registros', () {
        final c = x.cells(kExpensesSheet);
        int linhaDe(String texto) => int.parse(
          c.entries
              .firstWhere(
                (e) => e.key.startsWith('A') && e.value.value == texto,
              )
              .key
              .substring(1),
        );
        // Tabela até a linha 10; uma linha em branco; a seção.
        expect(linhaDe('Gastos por data de registro'), 12);
        final dia = linhaDe('Gastos por data de registro') + 1;
        expect(
          [for (final col in 'ABCD'.split('')) c['$col$dia']!.value],
          ['Data', 'Despesas', 'Total registrado', 'Total acumulado'],
        );
        expect(
          [for (final col in 'ABCD'.split('')) c['$col${dia + 1}']!.value],
          ['46322.0', '2', '115.3', '115.3'],
        );
        expect(
          [for (final col in 'ABCD'.split('')) c['$col${dia + 2}']!.value],
          ['46323.0', '3', '450.3', '565.6'],
        );

        final grupo = linhaDe('Resumo por agrupamento') + 1;
        expect(
          [for (final col in 'ABCDE'.split('')) c['$col$grupo']?.value],
          ['Agrupamento', 'Despesas', 'Valor total', '% do total gasto', null],
        );
        expect(
          [for (final col in 'ABCD'.split('')) c['$col${grupo + 1}']!.value],
          ['Utilidades', '1', '450.0', '${45000 / 56560}'],
        );
        final somaGrupos = [
          for (var r = grupo + 1; r <= grupo + 5; r++)
            double.parse(c['C$r']!.value),
        ].fold(0.0, (a, b) => a + b);
        expect(somaGrupos, closeTo(565.6, 1e-9));
        final somaPercentuais = [
          for (var r = grupo + 1; r <= grupo + 5; r++)
            double.parse(c['D$r']!.value),
        ].fold(0.0, (a, b) => a + b);
        expect(somaPercentuais, closeTo(1, 1e-9));

        final total = linhaDe('Total geral das despesas · 5 registro(s)');
        expect(c['E$total'], _Cell.number('565.6'));
        expect(
          [for (final col in 'BCD'.split('')) c['$col$total']],
          [null, null, null],
        );
        final rotulos = {for (final v in c.values) v.value};
        expect(rotulos, isNot(contains('Maiores despesas (até 5)')));
      });
    });
  });

  group('sem nenhum registro', () {
    final x = _Xlsx(buildFairReportXlsx(relatorio()));

    test('arquivo íntegro, sem gráficos nem tabelas, ausências escritas', () {
      verifyXlsxPackage(x.bytes);
      expect(Excel.decodeBytes(x.bytes).tables, hasLength(3));
      expect(x.names.where((n) => n.startsWith('xl/drawings/')), isEmpty);
      expect(x.names.where((n) => n.startsWith('xl/charts/')), isEmpty);
      expect(x.names.where((n) => n.startsWith('xl/tables/')), isEmpty);

      final resumo = x.cells(kSummarySheet);
      expect(resumo['A5'], _Cell.number('0'));
      expect(resumo['A6'], _Cell.text('nenhuma visita planejada'));
      expect(resumo['D5'], _Cell.text(kNoPlannedVisits));
      expect(resumo['G6'], _Cell.text(kBudgetNotSetIndicator));
      expect(resumo['J4'], _Cell.text('Saldo disponível'));
      expect(resumo['J5'], _Cell.text(kBudgetNotSet));
      expect(resumo['J6'], _Cell.text('defina em Meus gastos'));
      final textos = {for (final v in resumo.values) v.value};
      expect(textos, containsAll(['Sem visitas planejadas.',
        'Sem gastos registrados.', 'Nenhuma visita realizada',
        'Nenhum gasto registrado', 'nenhum expositor favoritado']));

      final v = x.cells(kVisitsSheet);
      expect(v['A6']!.value, startsWith('Nenhuma visita planejada.'));
      expect(v['A8'], _Cell.text('Resumo por categoria'));
      final g = x.cells(kExpensesSheet);
      expect(g['A6'], _Cell.text('Nenhum gasto registrado.'));
      expect(g['A4'], _Cell.text(kBudgetNotSet));
      expect(g['C4'], _Cell.text(kBudgetNotSet));
      // "% utilizado" só com orçamento válido.
      expect(g['D3'], isNull);
      for (final name in x.sheetNames) {
        expect(
          x.cells(name)['A2']!.value,
          startsWith('ExpoGo · ABCasa 2026 · Dados registrados até'),
        );
      }
    });
  });

  group('dados parciais', () {
    test('só visitas: só a rosca; gastos dão lugar a avisos', () {
      final x = _Xlsx(
        buildFairReportXlsx(relatorio(visitas: visitas, favoritos: favoritos)),
      );
      verifyXlsxPackage(x.bytes);
      expect(x.charts(kSummarySheet).map(_kind), ['doughnut']);
      expect(x.table(kExpensesSheet), isNull);
    });

    test('só gastos, sem orçamento: gráficos de gastos, sem % utilizado', () {
      final x = _Xlsx(buildFairReportXlsx(relatorio(gastos: gastos)));
      verifyXlsxPackage(x.bytes);
      expect(x.charts(kSummarySheet).map(_kind), ['col', 'bar']);
      expect(x.cells(kExpensesSheet)['D3'], isNull);
      expect(x.cells(kSummarySheet)['G6'], _Cell.text(kBudgetNotSetIndicator));
    });

    test('só pendentes: rosca com zero realizadas', () {
      final x = _Xlsx(
        buildFairReportXlsx(
          relatorio(visitas: [
            for (final v in visitas)
              visita(v.expositorId, v.name, v.category, false),
          ]),
        ),
      );
      verifyXlsxPackage(x.bytes);
      final rosca = x.charts(kSummarySheet).single;
      expect(
        x.rangeValues(rosca.findAllElements('c:f').last.innerText),
        ['0', '4'],
      );
      expect(
        {for (final c in x.cells(kSummarySheet).values) c.value},
        contains('Nenhuma visita realizada'),
      );
    });

    test('orçamento não ultrapassado: "Saldo disponível"', () {
      final x = _Xlsx(
        buildFairReportXlsx(relatorio(gastos: gastos, orcamento: 100000)),
      );
      final c = x.cells(kSummarySheet);
      expect(c['J4'], _Cell.text('Saldo disponível'));
      expect(c['J5'], _Cell.number('434.4'));
      expect(c['J6'], _Cell.text('56,6% do orçamento utilizado'));
      expect(x.cells(kExpensesSheet)['C3'], _Cell.text('Saldo disponível'));
    });

    test('agrupamentos homônimos de origens diferentes ficam separados e '
        'identificáveis', () {
      final dia = DateTime(2026, 10, 28, 10);
      final x = _Xlsx(
        buildFairReportXlsx(
          relatorio(
            gastos: [
              gasto(1, 8000, dia, expositor: '5L TREVISAN',
                  categoria: 'Decoração'),
              gasto(2, 1500, dia, descricao: 'decoração'),
              gasto(3, 700, dia, descricao: 'Táxi'),
              // Ressalva do Codex: a descrição digitada coincide com o nome
              // mostrado do grupo de expositores.
              gasto(4, 500, dia, descricao: 'Decoração (em expositores)'),
            ],
          ),
        ),
      );
      verifyXlsxPackage(x.bytes);
      final c = x.cells(kExpensesSheet);
      // A coluna Agrupamento da tabela usa o mesmo nome do resumo, para o
      // filtro coincidir; a descrição fica como foi digitada.
      expect(
        [for (var r = 6; r <= 9; r++) c['D$r']!.value],
        [
          'Decoração (em expositores)',
          'decoração (outros gastos)',
          'Táxi',
          'Decoração (em expositores) (outros gastos)',
        ],
      );
      expect(c['B9'], _Cell.text('Decoração (em expositores)'));
      final grupo = int.parse(
        c.entries
            .firstWhere((e) => e.value.value == 'Resumo por agrupamento')
            .key
            .substring(1),
      ) + 2;
      String linha(int r) => [
        for (final col in 'ABC'.split('')) c['$col$r']!.value,
      ].join(' | ');
      expect(linha(grupo), 'Decoração (em expositores) | 1 | 80.0');
      expect(linha(grupo + 1), 'decoração (outros gastos) | 1 | 15.0');
      expect(linha(grupo + 2), 'Táxi | 1 | 7.0');
      expect(
        linha(grupo + 3),
        'Decoração (em expositores) (outros gastos) | 1 | 5.0',
      );
      final nomes = [for (var r = grupo; r <= grupo + 3; r++) c['A$r']!.value];
      expect(nomes.map((n) => n.toLowerCase()).toSet(), hasLength(4));
      // Cada nome da tabela existe no resumo, e a soma por nome bate.
      for (final nome in nomes) {
        final daTabela = [
          for (var r = 6; r <= 9; r++)
            if (c['D$r']!.value == nome) double.parse(c['E$r']!.value),
        ].fold(0.0, (a, b) => a + b);
        final r = grupo + nomes.indexOf(nome);
        expect(daTabela, closeTo(double.parse(c['C$r']!.value), 1e-9));
      }
      final total = int.parse(
        c.entries
            .firstWhere((e) => e.value.value.startsWith('Total geral'))
            .key
            .substring(1),
      );
      expect(c['E$total'], _Cell.number('107.0'));
      // O gráfico de barras usa os mesmos nomes e valores, lidos dessas
      // células.
      final barras = x.charts(kSummarySheet).last;
      final refs = barras.findAllElements('c:f').map((f) => f.innerText);
      expect(x.rangeValues(refs.first), nomes);
      expect(x.rangeValues(refs.last), ['80.0', '15.0', '7.0', '5.0']);
      expect(
        barras
            .findAllElements('c:strCache')
            .first
            .findAllElements('c:v')
            .map((v) => v.innerText),
        nomes,
      );
    });
  });
}

/// Tipo do gráfico, como o XML o declara.
String _kind(XmlDocument chart) {
  if (chart.findAllElements('c:doughnutChart').isNotEmpty) return 'doughnut';
  return chart.findAllElements('c:barDir').single.getAttribute('val')!;
}

/// Célula lida do XML: texto (string compartilhada) ou número (`<v>`).
class _Cell {
  final bool isText;
  final String value;

  const _Cell(this.isText, this.value);
  const _Cell.text(this.value) : isText = true;
  const _Cell.number(this.value) : isText = false;

  @override
  bool operator ==(Object other) =>
      other is _Cell &&
      other.isText == isText &&
      (isText
          ? other.value == value
          : double.parse(other.value) == double.parse(value));

  @override
  int get hashCode => Object.hash(isText, value);

  @override
  String toString() => isText ? 'texto($value)' : 'número($value)';
}

/// Leitor mínimo do XLSX gerado, direto do XML.
class _Xlsx {
  final Uint8List bytes;
  final Archive _zip;

  _Xlsx(this.bytes) : _zip = ZipDecoder().decodeBytes(bytes);

  Set<String> get names => {for (final f in _zip.files) f.name};

  XmlDocument file(String name) => XmlDocument.parse(
    utf8.decode(_zip.findFile(name)!.content as List<int>),
  );

  XmlDocument get workbook => file('xl/workbook.xml');

  List<String> get sheetNames => [
    for (final s in workbook.findAllElements('sheet')) s.getAttribute('name')!,
  ];

  String _sheetPath(String name) {
    final sheet = workbook
        .findAllElements('sheet')
        .firstWhere((s) => s.getAttribute('name') == name);
    final id = sheet.attributes.firstWhere((a) => a.name.local == 'id').value;
    final target = file('xl/_rels/workbook.xml.rels')
        .findAllElements('Relationship')
        .firstWhere((r) => r.getAttribute('Id') == id)
        .getAttribute('Target')!;
    return target.startsWith('/') ? target.substring(1) : 'xl/$target';
  }

  XmlDocument sheet(String name) => file(_sheetPath(name));

  /// Alvos das relações de uma parte, pelo tipo (`drawing`, `table`...),
  /// na ordem dos ids.
  List<String> _relTargets(String part, String type) {
    final rels = part.replaceFirst(
      RegExp(r'([^/]+)$'),
      '_rels/${part.split('/').last}.rels',
    );
    if (!names.contains(rels)) return const [];
    final dir = part.substring(0, part.lastIndexOf('/'));
    final parent = dir.substring(0, dir.lastIndexOf('/'));
    final found = [
      for (final r in file(rels).findAllElements('Relationship'))
        if (r.getAttribute('Type')!.endsWith('/$type'))
          (r.getAttribute('Id')!, r.getAttribute('Target')!),
    ]..sort(
        (a, b) => int.parse(a.$1.substring(3))
            .compareTo(int.parse(b.$1.substring(3))),
      );
    return [
      for (final (_, t) in found)
        t.startsWith('../') ? '$parent/${t.substring(3)}' : '$dir/$t',
    ];
  }

  List<XmlDocument> charts(String name) {
    final drawings = _relTargets(_sheetPath(name), 'drawing');
    if (drawings.isEmpty) return const [];
    return [for (final c in _relTargets(drawings.single, 'chart')) file(c)];
  }

  XmlElement? table(String name) {
    final tables = _relTargets(_sheetPath(name), 'table');
    return tables.isEmpty ? null : file(tables.single).rootElement;
  }

  late final List<String> _shared = [
    for (final si in file('xl/sharedStrings.xml').findAllElements('si'))
      si.findAllElements('t').map((t) => t.innerText).join(),
  ];

  final _cellsCache = <String, Map<String, _Cell>>{};

  Map<String, _Cell> cells(String name) => _cellsCache[name] ??= {
    for (final c in sheet(name).findAllElements('c'))
      if (c.getElement('v') != null)
        c.getAttribute('r')!: c.getAttribute('t') == 's'
            ? _Cell(true, _shared[int.parse(c.getElement('v')!.innerText)])
            : _Cell(false, c.getElement('v')!.innerText),
  };

  /// Valores das células de uma referência de gráfico, numa coluna ou numa
  /// linha (`'Gastos e orçamento'!$C$20:$C$22`, `'Visitas'!$C$20:$D$20`).
  List<String?> rangeValues(String formula) {
    final m = RegExp(r"^'?(.+?)'?!\$([A-Z]+)\$(\d+):\$([A-Z]+)\$(\d+)$")
        .firstMatch(formula)!;
    final c = cells(m[1]!.replaceAll("''", "'"));
    int col(String letters) => letters.codeUnits.fold(
      0,
      (n, u) => n * 26 + (u - 64),
    );
    String letter(int n) => String.fromCharCode(64 + n);
    final c1 = col(m[2]!), c2 = col(m[4]!);
    final r1 = int.parse(m[3]!), r2 = int.parse(m[5]!);
    return [
      for (var r = r1; r <= r2; r++)
        for (var k = c1; k <= c2; k++) c['${letter(k)}$r']?.value,
    ];
  }

  int? frozenRows(String name) {
    final pane = sheet(name).findAllElements('pane').firstOrNull;
    if (pane == null || pane.getAttribute('state') != 'frozen') return null;
    return int.parse(pane.getAttribute('ySplit')!);
  }

  /// Cor de fundo (ARGB) aplicada à célula [ref].
  String? fillOf(String name, String ref) {
    final c = sheet(name)
        .findAllElements('c')
        .firstWhere((c) => c.getAttribute('r') == ref);
    final styles = file('xl/styles.xml');
    final xf = styles
        .findAllElements('cellXfs')
        .single
        .findElements('xf')
        .elementAt(int.parse(c.getAttribute('s') ?? '0'));
    final fill = styles
        .findAllElements('fills')
        .single
        .findElements('fill')
        .elementAt(int.parse(xf.getAttribute('fillId') ?? '0'));
    return fill.findAllElements('fgColor').firstOrNull?.getAttribute('rgb');
  }
}
