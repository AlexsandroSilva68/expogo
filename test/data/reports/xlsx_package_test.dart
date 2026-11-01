import 'dart:convert' show utf8;

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:expogo/data/reports/fair_report_xlsx.dart';
import 'package:expogo/data/reports/xlsx_charts.dart';
import 'package:expogo/data/reports/xlsx_sheet_views.dart';
import 'package:expogo/domain/reports/fair_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// Gráficos nativos e integridade do pacote XLSX (F5.5, reformulação).
///
/// Os defeitos que fizeram o Excel recusar as primeiras versões —
/// tipo de conteúdo declarado duas vezes, um desenho ligado a três abas —
/// precisam ser barrados aqui, antes de o arquivo chegar ao visitante.
void main() {
  group('referências e datas', () {
    test('letra da coluna', () {
      expect(
        [0, 1, 25, 26, 27, 701, 702].map(columnLetter),
        ['A', 'B', 'Z', 'AA', 'AB', 'ZZ', 'AAA'],
      );
    });

    test('número de série de data do Excel, sem hora nem fuso', () {
      expect(excelDateSerial(DateTime(2026, 10, 28)), 46323);
      expect(excelDateSerial(DateTime(2026, 10, 28, 23, 59)), 46323);
      expect(excelDateSerial(DateTime(1900, 3, 1)), 61);
    });

    test('referências de coluna e de linha, com aba entre aspas', () {
      expect(
        const XlsxRange.column('Gastos e orçamento', 2, 19, 21).formula,
        r"'Gastos e orçamento'!$C$20:$C$22",
      );
      expect(
        const XlsxRange.row('Visitas', 19, 2, 3).formula,
        r"'Visitas'!$C$20:$D$20",
      );
      expect(const XlsxRange.row('Visitas', 19, 2, 3).length, 2);
      expect(
        const XlsxRange.column("D'Ávila", 0, 0, 1).formula,
        r"'D''Ávila'!$A$1:$A$2",
      );
    });
  });

  group('especificação do gráfico', () {
    const anchor = XlsxAnchor(0, 0, 4, 10);
    XlsxChartSpec spec({
      List<String> labels = const ['A', 'B'],
      List<num> values = const [1, 2],
      XlsxRange valuesRange = const XlsxRange.column('Aba', 1, 0, 1),
      bool showValues = false,
      bool hideValueAxis = false,
      List<String>? pointColors,
      XlsxChartKind kind = XlsxChartKind.column,
    }) => XlsxChartSpec(
      title: 'Teste',
      kind: kind,
      categories: XlsxChartCategories.text(
        XlsxRange.column('Aba', 0, 0, labels.isEmpty ? 0 : labels.length - 1),
        labels,
      ),
      series: XlsxChartSeries(
        name: 'S',
        color: '1A66F0',
        values: values,
        range: valuesRange,
      ),
      anchor: anchor,
      showValues: showValues,
      hideValueAxis: hideValueAxis,
      pointColors: pointColors,
    );

    test('incoerências são recusadas (nunca um gráfico pela metade)', () {
      expect(() => spec(labels: const []), throwsArgumentError);
      expect(() => spec(values: const [1]), throwsArgumentError);
      expect(
        () => spec(valuesRange: const XlsxRange.column('Aba', 1, 0, 2)),
        throwsArgumentError,
      );
      expect(() => spec(hideValueAxis: true), throwsArgumentError);
      expect(() => spec(pointColors: const ['FFFFFF']), throwsArgumentError);
    });

    test('rosca: dados numa linha, uma cor por fatia, legenda', () {
      final doc = XmlDocument.parse(
        chartPartXml(
          XlsxChartSpec(
            title: 'Rosca',
            kind: XlsxChartKind.doughnut,
            categories: XlsxChartCategories.text(
              const XlsxRange.row('Visitas', 12, 2, 3),
              const ['Realizadas', 'Pendentes'],
            ),
            series: const XlsxChartSeries(
              name: 'Visitas',
              color: '1A66F0',
              range: XlsxRange.row('Visitas', 19, 2, 3),
              values: [3, 1],
            ),
            pointColors: const ['16A36B', 'C27803'],
            anchor: anchor,
            showValues: true,
          ),
        ),
      );
      expect(doc.findAllElements('c:doughnutChart'), hasLength(1));
      expect(doc.findAllElements('c:dPt'), hasLength(2));
      expect(doc.findAllElements('c:legend'), hasLength(1));
      expect(doc.findAllElements('c:valAx'), isEmpty);
      expect(
        doc.findAllElements('c:f').map((f) => f.innerText),
        [r"'Visitas'!$C$13:$D$13", r"'Visitas'!$C$20:$D$20"],
      );
    });

    test('XML bem formado, com textos escapados', () {
      final xml = chartPartXml(
        XlsxChartSpec(
          title: 'Gastos <&> "aspas"',
          kind: XlsxChartKind.bar,
          categories: XlsxChartCategories.text(
            const XlsxRange.column('Aba', 0, 0, 1),
            const ['=CMD|"/c calc"!A0', 'Táxi & cia'],
          ),
          series: const XlsxChartSeries(
            name: 'Valor',
            color: '1A66F0',
            values: [10, 40],
            range: XlsxRange.column('Aba', 1, 0, 1),
          ),
          anchor: anchor,
          showValues: true,
          hideValueAxis: true,
        ),
      );
      final doc = XmlDocument.parse(xml);
      expect(doc.findAllElements('a:t').single.innerText, 'Gastos <&> "aspas"');
      expect(
        doc.findAllElements('c:strCache').single.findAllElements('c:v').map(
          (v) => v.innerText,
        ),
        ['=CMD|"/c calc"!A0', 'Táxi & cia'],
      );
      // Eixo de valores escondido, com folga de 60% para o rótulo da maior
      // barra horizontal.
      final valAx = doc.findAllElements('c:valAx').single;
      expect(valAx.getElement('c:delete')!.getAttribute('val'), '1');
      expect(valAx.findAllElements('c:max').single.getAttribute('val'), '64');
      expect(valAx.findAllElements('c:majorGridlines'), isEmpty);
      // Filtrar a tabela não esconde dados do gráfico.
      expect(
        doc.findAllElements('c:plotVisOnly').single.getAttribute('val'),
        '0',
      );
    });

    test('colunas com eixo escondido: folga de 25% sobre a maior', () {
      final xml = chartPartXml(spec(
        values: const [3, 4],
        showValues: true,
        hideValueAxis: true,
      ));
      final max = XmlDocument.parse(xml).findAllElements('c:max').single;
      expect(max.getAttribute('val'), '5'); // 4 × 1,25
    });

    test('desenho: um gráfico por âncora, fixo ("absolute")', () {
      final doc = XmlDocument.parse(
        drawingPartXml([spec(), spec(kind: XlsxChartKind.bar)]),
      );
      final anchors = doc.findAllElements('xdr:twoCellAnchor').toList();
      expect(anchors, hasLength(2));
      expect(anchors.every((a) => a.getAttribute('editAs') == 'absolute'),
          isTrue);
      expect(
        doc.findAllElements('c:chart').map((c) => c.getAttribute('r:id')),
        ['rId1', 'rId2'],
      );
    });
  });

  group('montagem do pacote', () {
    test('gráficos em várias abas: um desenho próprio por aba, nomes livres, '
        'sem o desenho vazio do modelo', () {
      final excel = Excel.createExcel();
      excel.rename(excel.getDefaultSheet()!, 'Um');
      for (final name in ['Um', 'Dois']) {
        excel[name].updateCell(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
          TextCellValue('A'),
        );
        excel[name].updateCell(
          CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 0),
          IntCellValue(1),
        );
      }
      XlsxChartSpec grafico(String aba) => XlsxChartSpec(
        title: aba,
        kind: XlsxChartKind.column,
        categories: XlsxChartCategories.text(
          XlsxRange.column(aba, 0, 0, 0),
          const ['A'],
        ),
        series: XlsxChartSeries(
          name: 'V',
          color: '1A66F0',
          values: const [1],
          range: XlsxRange.column(aba, 1, 0, 0),
        ),
        anchor: const XlsxAnchor(3, 0, 8, 10),
      );
      final bytes = applySheetViewOptions(excel.encode()!, {
        'Um': SheetViewOptions(charts: [grafico('Um')]),
        'Dois': SheetViewOptions(charts: [grafico('Dois')]),
      });
      verifyXlsxPackage(bytes);
      final names = {
        for (final f in ZipDecoder().decodeBytes(bytes).files) f.name,
      };
      expect(
        names.where((n) => RegExp(r'^xl/drawings/drawing\d+\.xml$').hasMatch(n)),
        hasLength(2),
      );
      expect(names.where((n) => n.startsWith('xl/charts/')), hasLength(2));
    });

    Set<String> partes(List<int> bytes) => {
      for (final f in ZipDecoder().decodeBytes(bytes).files) f.name,
    };

    test('aba que deixou de citar o desenho vazio do modelo: ele sai', () {
      final excel = Excel.createExcel();
      excel.rename(excel.getDefaultSheet()!, 'Um');
      final bytes = applySheetViewOptions(excel.encode()!, {
        'Um': const SheetViewOptions(showGridLines: false),
      });
      verifyXlsxPackage(bytes);
      expect(partes(bytes).where((n) => n.contains('drawing')), isEmpty);
    });

    test('aba que ainda cita o desenho do modelo: ele fica (é legítimo)', () {
      final bytes = applySheetViewOptions(Excel.createExcel().encode()!, {
        'Sheet1': const SheetViewOptions(showGridLines: false),
      });
      verifyXlsxPackage(bytes);
      expect(partes(bytes), contains('xl/drawings/drawing1.xml'));
    });

    test('aba que citava o desenho do modelo e ganhou gráfico: só o novo '
        'fica', () {
      final excel = Excel.createExcel();
      excel['Sheet1']
        ..updateCell(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
          TextCellValue('A'),
        )
        ..updateCell(
          CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 0),
          IntCellValue(1),
        );
      final bytes = applySheetViewOptions(excel.encode()!, {
        'Sheet1': SheetViewOptions(
          charts: [
            XlsxChartSpec(
              title: 'T',
              kind: XlsxChartKind.column,
              categories: XlsxChartCategories.text(
                const XlsxRange.column('Sheet1', 0, 0, 0),
                const ['A'],
              ),
              series: const XlsxChartSeries(
                name: 'V',
                color: '1A66F0',
                values: [1],
                range: XlsxRange.column('Sheet1', 1, 0, 0),
              ),
              anchor: const XlsxAnchor(3, 0, 8, 10),
            ),
          ],
        ),
      });
      verifyXlsxPackage(bytes);
      final drawings = partes(bytes)
          .where((n) => RegExp(r'^xl/drawings/drawing\d+\.xml$').hasMatch(n))
          .toList();
      expect(drawings, hasLength(1));
      final zip = ZipDecoder().decodeBytes(bytes);
      final rels = utf8.decode(
        zip.findFile('xl/worksheets/_rels/sheet1.xml.rels')!.content
            as List<int>,
      );
      expect(RegExp('relationships/drawing"').allMatches(rels), hasLength(1));
    });
  });

  group('verifyXlsxPackage barra pacotes defeituosos', () {
    final valido = buildFairReportXlsx(
      FairReport.of(
        FairReportSnapshot(
          generatedAt: DateTime(2026, 10, 30),
          favorites: const [],
          visits: const [
            ReportVisit(expositorId: 'E1', name: 'E1', visited: true,
                category: 'Decoração'),
          ],
          expenses: [
            ReportExpense(
              id: 1,
              description: 'Alimentação',
              valueCents: 100,
              registeredAt: DateTime(2026, 10, 30),
            ),
          ],
          budgetCents: 1000,
        ),
      ),
    );

    List<int> alterado(String nome, String Function(String) muda) {
      final zip = ZipDecoder().decodeBytes(valido);
      final out = Archive();
      for (final f in zip.files) {
        if (f.name == nome) {
          final bytes = utf8.encode(
            muda(utf8.decode(f.content as List<int>)),
          );
          out.addFile(ArchiveFile(f.name, bytes.length, bytes));
        } else {
          out.addFile(f);
        }
      }
      return ZipEncoder().encode(out)!;
    }

    test('o pacote gerado passa', () => verifyXlsxPackage(valido));

    test('tipo de conteúdo declarado duas vezes', () {
      final ruim = alterado('[Content_Types].xml', (s) {
        final override = RegExp(r'<Override [^>]*chart1\.xml[^>]*/>')
            .firstMatch(s)!
            .group(0)!;
        return s.replaceFirst('</Types>', '$override</Types>');
      });
      expect(() => verifyXlsxPackage(ruim), throwsStateError);
    });

    test('relação para parte inexistente', () {
      final ruim = alterado(
        'xl/drawings/_rels/drawing1.xml.rels',
        (s) => s.replaceFirst('chart1.xml', 'chart99.xml'),
      );
      expect(() => verifyXlsxPackage(ruim), throwsStateError);
    });

    test('desenho ligado a duas abas', () {
      // A aba de gastos passa a ligar também o desenho do Resumo.
      final ruim = alterado(
        'xl/worksheets/_rels/sheet3.xml.rels',
        (s) => s.replaceFirst(
          '</Relationships>',
          '<Relationship Id="rId99" Type="http://schemas.openxmlformats.org/'
              'officeDocument/2006/relationships/drawing" '
              'Target="../drawings/drawing1.xml"/></Relationships>',
        ),
      );
      expect(() => verifyXlsxPackage(ruim), throwsStateError);
    });

    test('aba citando r:id que não existe', () {
      final ruim = alterado(
        'xl/worksheets/sheet1.xml',
        (s) => s.replaceFirst(RegExp(r'<drawing r:id="rId\d+"'),
            '<drawing r:id="rId99"'),
      );
      expect(() => verifyXlsxPackage(ruim), throwsStateError);
    });

    test('XML mal formado', () {
      final ruim = alterado(
        'xl/charts/chart1.xml',
        (s) => s.replaceFirst('</c:chartSpace>', ''),
      );
      expect(() => verifyXlsxPackage(ruim), throwsStateError);
    });
  });
}
