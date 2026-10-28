import 'dart:convert' show utf8;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart' show Excel;
import 'package:expogo/data/reports/fair_report_xlsx.dart';
import 'package:expogo/domain/reports/fair_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// Excel completo dos relatórios (F5.5): o arquivo é aberto e o XML de
/// cada aba é conferido célula a célula.
void main() {
  final geradoEm = DateTime(2026, 10, 28, 14, 5);

  FairReport relatorio({
    List<ReportVisit> visitas = const [],
    int pendentes = 0,
    List<ReportExpense> gastos = const [],
    int? orcamento,
    int favoritos = 0,
  }) => FairReport.of(
    FairReportSnapshot(
      generatedAt: geradoEm,
      favoriteExpositores: favoritos,
      visited: visitas,
      pendingVisits: pendentes,
      expenses: gastos,
      budgetCents: orcamento,
    ),
  );

  final completo = relatorio(
    favoritos: 2,
    pendentes: 1,
    orcamento: 10000,
    visitas: const [
      ReportVisit(
        expositorId: 'EXP198',
        name: 'BEST KAZA',
        category: 'Utilidades',
        region: 'Norte / Leste',
        nearbyReference: 'Cruzamento Rua 11 × Avenida P',
      ),
      ReportVisit(expositorId: 'EXP292', name: 'BONATTO PRESENTES'),
    ],
    gastos: [
      ReportExpense(
        id: 1,
        description: '5L TREVISAN',
        expositorId: 'EXP094',
        expositorName: '5L TREVISAN',
        expositorCategory: 'Decoração',
        valueCents: 8010,
        registeredAt: DateTime(2026, 10, 28, 9, 30),
      ),
      ReportExpense(
        id: 2,
        description: 'Alimentação',
        valueCents: 3520,
        registeredAt: DateTime(2026, 10, 29, 12, 15),
      ),
      ReportExpense(
        id: 3,
        description: '=HYPERLINK("http://exemplo.invalid","clique")',
        valueCents: 10,
        registeredAt: DateTime(2026, 10, 29, 18, 0),
      ),
      ReportExpense(
        id: 4,
        description: '+SOMA(A1:A9)',
        valueCents: 20,
        registeredAt: DateTime(2026, 10, 29, 18, 1),
      ),
    ],
  );

  test('nome do arquivo com data e hora da geração', () {
    expect(
      fairReportExcelFileName(geradoEm),
      'ExpoGo_ABCasa_2026_20261028_1405.xlsx',
    );
  });

  group('arquivo completo', () {
    final x = _Xlsx(buildFairReportXlsx(completo));

    test('XLSX válido com exatamente três abas, na ordem', () {
      expect(x.sheetNames, [kSummarySheet, kVisitsSheet, kExpensesSheet]);
      // O próprio pacote excel reabre o arquivo.
      final reaberto = Excel.decodeBytes(x.bytes);
      expect(reaberto.tables.keys.toSet(), x.sheetNames.toSet());
    });

    test('nenhuma fórmula em nenhuma aba; textos perigosos ficam texto', () {
      for (final name in x.sheetNames) {
        expect(x.sheet(name).findAllElements('f'), isEmpty, reason: name);
      }
      final aba = x.cells(kExpensesSheet);
      expect(
        aba['A7'],
        _Cell.text('=HYPERLINK("http://exemplo.invalid","clique")'),
      );
      expect(aba['A8'], _Cell.text('+SOMA(A1:A9)'));
    });

    test('Resumo geral: indicadores e valores', () {
      final c = x.cells(kSummarySheet);
      expect(c['A3'], _Cell.text('Indicador'));
      expect(c['B3'], _Cell.text('Valor'));
      final linhas = {
        for (var r = 4; r <= 14; r++) c['A$r']!.value: c['B$r'],
      };
      expect(linhas['Feira'], _Cell.text('ABCasa 2026'));
      // 28/10/2026 14:05 como data do Excel (serial 46323 + 14h05).
      expect(
        double.parse(linhas['Data e horário de geração']!.value),
        closeTo(46323 + (14 * 60 + 5) / 1440, 1e-6),
      );
      expect(linhas['Expositores favoritos'], _Cell.number('2'));
      expect(
        linhas['Visitas planejadas (realizadas + pendentes)'],
        _Cell.number('3'),
      );
      expect(linhas['Visitas realizadas'], _Cell.number('2'));
      expect(linhas['Visitas pendentes'], _Cell.number('1'));
      expect(
        double.parse(linhas['Conclusão das visitas']!.value),
        closeTo(2 / 3, 1e-12),
      );
      expect(linhas['Orçamento definido'], _Cell.number('100.0'));
      expect(linhas['Total gasto'], _Cell.number('115.6'));
      expect(linhas['Valor ultrapassado'], _Cell.number('15.6'));
      expect(linhas.containsKey('Saldo disponível'), isFalse);
      expect(linhas['Utilização do orçamento'], _Cell.number('1.156'));
    });

    test('Visitas realizadas: localização real, data "Não registrado"', () {
      final c = x.cells(kVisitsSheet);
      expect(
        [for (final col in 'ABCDEF'.split('')) c['${col}4']!.value],
        [
          'Expositor',
          'Categoria',
          'Região',
          'Referência próxima',
          'Data da visita',
          'Horário da visita',
        ],
      );
      expect(
        [for (final col in 'ABCDEF'.split('')) c['${col}5']!.value],
        [
          'BEST KAZA',
          'Utilidades',
          'Norte / Leste',
          'Cruzamento Rua 11 × Avenida P',
          'Não registrado',
          'Não registrado',
        ],
      );
      expect(
        [for (final col in 'ABCDEF'.split('')) c['${col}6']!.value],
        [
          'BONATTO PRESENTES',
          'Não disponível',
          'Não disponível',
          'Não disponível',
          'Não registrado',
          'Não registrado',
        ],
      );
      expect(c['A7'], isNull);
    });

    test('Gastos: tabela com agrupamento e data/hora do registro', () {
      final c = x.cells(kExpensesSheet);
      expect(
        [for (final col in 'ABCDEFG'.split('')) c['${col}4']!.value],
        [
          'Descrição',
          'Expositor',
          'Tipo de agrupamento',
          'Agrupamento',
          'Data do registro',
          'Horário do registro',
          'Valor',
        ],
      );
      expect(c['A5'], _Cell.text('5L TREVISAN'));
      expect(c['B5'], _Cell.text('5L TREVISAN'));
      expect(c['C5'], _Cell.text('Expositores por categoria'));
      expect(c['D5'], _Cell.text('Decoração'));
      expect(double.parse(c['E5']!.value), 46323); // 28/10/2026
      expect(double.parse(c['F5']!.value), closeTo((9 * 60 + 30) / 1440, 1e-9));
      expect(c['G5'], _Cell.number('80.1'));
      // "Outro": sem expositor; agrupado pela descrição digitada.
      expect(c['B6'], isNull);
      expect(c['C6'], _Cell.text('Outros por descrição'));
      expect(c['D6'], _Cell.text('Alimentação'));
      expect(c['G6'], _Cell.number('35.2'));
    });

    test('Gastos: resumos com totais exatos em centavos', () {
      final c = x.cells(kExpensesSheet);
      String? valorDe(String rotulo, {String coluna = 'B'}) {
        final linha = c.entries
            .firstWhere((e) => e.key.startsWith('A') && e.value.value == rotulo)
            .key
            .substring(1);
        return c['$coluna$linha']?.value;
      }

      expect(valorDe('Total geral de despesas'), '115.6');
      expect(valorDe('Quantidade de despesas'), '4');
      expect(valorDe('Orçamento definido'), '100.0');
      expect(valorDe('Valor ultrapassado'), '15.6');
      expect(valorDe('Utilização do orçamento'), '1.156');

      // Total por dia: 28/10 = 80,10; 29/10 = 35,20 + 0,10 + 0,20 = 35,50.
      final dias = [
        for (final e in c.entries)
          if (e.key.startsWith('A') &&
              !e.value.isText &&
              [46323.0, 46324.0].contains(double.parse(e.value.value)))
            (
              double.parse(e.value.value),
              c['B${e.key.substring(1)}']!.value,
              c['C${e.key.substring(1)}']!.value,
            ),
      ];
      expect(dias, [(46323.0, '1', '80.1'), (46324.0, '3', '35.5')]);

      // Total por agrupamento.
      final grupos = [
        for (final e in c.entries)
          if (e.key.startsWith('A') &&
              (e.value.value == 'Expositores por categoria' ||
                  e.value.value == 'Outros por descrição') &&
              int.parse(e.key.substring(1)) > 10)
            [
              e.value.value,
              for (final col in 'BCD'.split(''))
                c['$col${e.key.substring(1)}']!.value,
            ],
      ];
      expect(grupos, [
        ['Expositores por categoria', 'Decoração', '1', '80.1'],
        ['Outros por descrição', 'Alimentação', '1', '35.2'],
        ['Outros por descrição', '+SOMA(A1:A9)', '1', '0.2'],
        [
          'Outros por descrição',
          '=HYPERLINK("http://exemplo.invalid","clique")',
          '1',
          '0.1',
        ],
      ]);
    });

    test('cabeçalhos congelados e filtros nas tabelas detalhadas', () {
      expect(x.frozenRows(kSummarySheet), 3);
      expect(x.frozenRows(kVisitsSheet), 4);
      expect(x.frozenRows(kExpensesSheet), 4);
      expect(x.autoFilter(kSummarySheet), isNull);
      expect(x.autoFilter(kVisitsSheet), 'A4:F6');
      expect(x.autoFilter(kExpensesSheet), 'A4:G8');
      final nomes = x.workbook
          .findAllElements('definedName')
          .map((d) => (d.getAttribute('localSheetId'), d.innerText))
          .toList();
      expect(nomes, [
        ('1', r"'Visitas realizadas'!$A$4:$F$6"),
        ('2', r"'Gastos e orçamento'!$A$4:$G$8"),
      ]);
    });

    test('formatos: moeda em reais, percentual, data e hora', () {
      final codes = x
          .file('xl/styles.xml')
          .findAllElements('numFmt')
          .map((n) => n.getAttribute('formatCode'))
          .toSet();
      expect(codes, containsAll([
        r'"R$ "#,##0.00;"-R$ "#,##0.00',
        '0.0%',
        'dd/mm/yyyy',
        'dd/mm/yyyy hh:mm',
      ]));
      // A célula de valor usa o formato de moeda.
      expect(x.numFmtOf(kExpensesSheet, 'G5'), r'"R$ "#,##0.00;"-R$ "#,##0.00');
      expect(x.numFmtOf(kSummarySheet, 'B10'), '0.0%');
      expect(x.numFmtOf(kExpensesSheet, 'E5'), 'dd/mm/yyyy');
    });
  });

  group('sem nenhum registro', () {
    final x = _Xlsx(buildFairReportXlsx(relatorio()));

    test('arquivo válido, três abas, ausências declaradas', () {
      expect(x.sheetNames, [kSummarySheet, kVisitsSheet, kExpensesSheet]);
      expect(Excel.decodeBytes(x.bytes).tables, hasLength(3));
      final resumo = x.cells(kSummarySheet);
      final valores = {
        for (var r = 4; r <= 14; r++) resumo['A$r']!.value: resumo['B$r'],
      };
      expect(valores['Conclusão das visitas'], _Cell.text('Sem visitas planejadas'));
      expect(valores['Orçamento definido'], _Cell.text('Não definido'));
      expect(valores['Saldo disponível'], _Cell.text('Não definido'));
      expect(
        valores['Utilização do orçamento'],
        _Cell.text('Orçamento não definido'),
      );
      expect(valores['Total gasto'], _Cell.number('0.0'));

      final visitas = x.cells(kVisitsSheet);
      expect(
        visitas['A3'],
        _Cell.text('Nenhuma visita realizada até a geração do relatório.'),
      );
      expect(visitas['A5'], isNull);
      expect(x.autoFilter(kVisitsSheet), 'A4:F4');

      final gastos = x.cells(kExpensesSheet);
      expect(gastos['A3'], _Cell.text('Nenhum gasto registrado.'));
      expect(x.autoFilter(kExpensesSheet), 'A4:G4');
    });
  });

  test('orçamento não ultrapassado: "Saldo disponível"', () {
    final x = _Xlsx(
      buildFairReportXlsx(
        relatorio(
          orcamento: 100000,
          gastos: [
            ReportExpense(
              id: 1,
              description: 'Alimentação',
              valueCents: 42000,
              registeredAt: geradoEm,
            ),
          ],
        ),
      ),
    );
    final c = x.cells(kSummarySheet);
    final valores = {for (var r = 4; r <= 14; r++) c['A$r']!.value: c['B$r']};
    expect(valores['Saldo disponível'], _Cell.number('580.0'));
    expect(valores['Utilização do orçamento'], _Cell.number('0.42'));
    expect(valores.containsKey('Valor ultrapassado'), isFalse);
  });
}

/// Célula lida do XML: texto (string compartilhada) ou número (`<v>`).
class _Cell {
  final bool isText;
  final String value;
  final int style;

  const _Cell(this.isText, this.value, [this.style = 0]);
  const _Cell.text(this.value) : isText = true, style = 0;
  const _Cell.number(this.value) : isText = false, style = 0;

  @override
  bool operator ==(Object other) =>
      other is _Cell && other.isText == isText && other.value == value;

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

  XmlDocument file(String name) => XmlDocument.parse(
    utf8.decode(_zip.findFile(name)!.content as List<int>),
  );

  XmlDocument get workbook => file('xl/workbook.xml');

  List<String> get sheetNames => [
    for (final s in workbook.findAllElements('sheet')) s.getAttribute('name')!,
  ];

  XmlDocument sheet(String name) {
    final sheet = workbook
        .findAllElements('sheet')
        .firstWhere((s) => s.getAttribute('name') == name);
    final id = sheet.attributes.firstWhere((a) => a.name.local == 'id').value;
    final target = file('xl/_rels/workbook.xml.rels')
        .findAllElements('Relationship')
        .firstWhere((r) => r.getAttribute('Id') == id)
        .getAttribute('Target')!;
    return file(target.startsWith('/') ? target.substring(1) : 'xl/$target');
  }

  late final List<String> _shared = [
    for (final si in file('xl/sharedStrings.xml').findAllElements('si'))
      si.findAllElements('t').map((t) => t.innerText).join(),
  ];

  Map<String, _Cell> cells(String name) => {
    for (final c in sheet(name).findAllElements('c'))
      if (c.getElement('v') != null)
        c.getAttribute('r')!: c.getAttribute('t') == 's'
            ? _Cell(
                true,
                _shared[int.parse(c.getElement('v')!.innerText)],
                int.parse(c.getAttribute('s') ?? '0'),
              )
            : _Cell(
                false,
                c.getElement('v')!.innerText,
                int.parse(c.getAttribute('s') ?? '0'),
              ),
  };

  int? frozenRows(String name) {
    final pane = sheet(name).findAllElements('pane').firstOrNull;
    if (pane == null || pane.getAttribute('state') != 'frozen') return null;
    return int.parse(pane.getAttribute('ySplit')!);
  }

  String? autoFilter(String name) =>
      sheet(name).findAllElements('autoFilter').firstOrNull?.getAttribute('ref');

  /// Código do formato numérico aplicado à célula [ref].
  String? numFmtOf(String name, String ref) {
    final c = sheet(name)
        .findAllElements('c')
        .firstWhere((c) => c.getAttribute('r') == ref);
    final styles = file('xl/styles.xml');
    final xf = styles
        .findAllElements('cellXfs')
        .single
        .findElements('xf')
        .elementAt(int.parse(c.getAttribute('s') ?? '0'));
    final id = xf.getAttribute('numFmtId');
    return styles
        .findAllElements('numFmt')
        .where((n) => n.getAttribute('numFmtId') == id)
        .firstOrNull
        ?.getAttribute('formatCode');
  }
}
