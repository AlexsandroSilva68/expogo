/// Gráficos nativos do Excel (DrawingML) para os relatórios.
///
/// O pacote `excel` 4.0.6 não gera gráficos. Aqui se monta o XML de cada
/// gráfico (`xl/charts/chartN.xml`) e do desenho que o posiciona na aba
/// (`xl/drawings/drawingN.xml`); a ligação desses arquivos ao pacote
/// (relações e tipos de conteúdo) fica em `xlsx_sheet_views.dart`.
///
/// - Só os tipos que os relatórios usam, bem suportados no Excel desktop e
///   móvel: colunas, barras horizontais e rosca.
/// - Cada série aponta para as células da tabela que a origina **e** leva
///   uma cópia dos valores (cache): o gráfico aparece mesmo em visualizadores
///   que não recalculam, e os testes conferem que cópia e células batem.
/// - As referências são montadas aqui, a partir de nomes de aba fixos e
///   índices — nunca de texto digitado pelo visitante. Não há fórmula em
///   célula nenhuma.
/// - `plotVisOnly = 0`: filtrar uma tabela não esconde dados dos gráficos.
library;

/// Tipo de gráfico.
enum XlsxChartKind { column, bar, doughnut }

/// Faixa de células numa aba, numa coluna ou numa linha (índices a partir
/// de 0, inclusive).
class XlsxRange {
  final String sheet;
  final int firstColumn;
  final int firstRow;
  final int lastColumn;
  final int lastRow;

  /// Células de uma coluna, de [firstRow] a [lastRow].
  const XlsxRange.column(this.sheet, int column, this.firstRow, this.lastRow)
    : firstColumn = column,
      lastColumn = column,
      assert(firstRow <= lastRow);

  /// Células de uma linha, de [firstColumn] a [lastColumn].
  const XlsxRange.row(this.sheet, int row, this.firstColumn, this.lastColumn)
    : firstRow = row,
      lastRow = row,
      assert(firstColumn <= lastColumn);

  int get length => (lastRow - firstRow + 1) * (lastColumn - firstColumn + 1);

  /// `'Gastos e orçamento'!$C$20:$C$22`.
  String get formula =>
      "'${sheet.replaceAll("'", "''")}'!"
      '\$${columnLetter(firstColumn)}\$${firstRow + 1}:'
      '\$${columnLetter(lastColumn)}\$${lastRow + 1}';
}

/// Categorias do gráfico: textos, ou datas (eixo de texto com `dd/mm`).
class XlsxChartCategories {
  final XlsxRange range;

  /// Rótulos em texto (categorias de texto).
  final List<String>? labels;

  /// Datas (categorias de data), em ordem.
  final List<DateTime>? dates;

  const XlsxChartCategories.text(this.range, List<String> this.labels)
    : dates = null;

  const XlsxChartCategories.dates(this.range, List<DateTime> this.dates)
    : labels = null;

  int get length => labels?.length ?? dates!.length;
}

/// Série de valores, lida das células de [range].
class XlsxChartSeries {
  final String name;

  /// Cor RRGGBB.
  final String color;
  final XlsxRange range;
  final List<num> values;

  const XlsxChartSeries({
    required this.name,
    required this.color,
    required this.range,
    required this.values,
  });
}

/// Posição do gráfico: das células `from` às `to` (índices a partir de 0).
class XlsxAnchor {
  final int fromColumn;
  final int fromRow;
  final int toColumn;
  final int toRow;

  const XlsxAnchor(this.fromColumn, this.fromRow, this.toColumn, this.toRow);
}

/// Um gráfico completo.
class XlsxChartSpec {
  final String title;
  final XlsxChartKind kind;
  final XlsxChartCategories categories;
  final XlsxChartSeries series;
  final XlsxAnchor anchor;

  /// Formato dos valores (eixo e cache).
  final String valueFormat;

  /// Mostrar o valor sobre cada barra / fatia.
  final bool showValues;

  /// Formato dos rótulos de valor (padrão: [valueFormat]).
  final String? labelFormat;

  /// Esconder o eixo de valores e as linhas de grade: o valor já aparece em
  /// cada barra ([showValues]). Evita rótulos de moeda amontoados em barras
  /// horizontais.
  final bool hideValueAxis;

  /// Cores por ponto (rosca), na ordem das categorias.
  final List<String>? pointColors;

  XlsxChartSpec({
    required this.title,
    required this.kind,
    required this.categories,
    required this.series,
    required this.anchor,
    this.valueFormat = 'General',
    this.showValues = false,
    this.labelFormat,
    this.hideValueAxis = false,
    this.pointColors,
  }) {
    if (hideValueAxis && !showValues) {
      throw ArgumentError('Gráfico "$title": sem eixo e sem rótulos.');
    }
    if (categories.length == 0) {
      throw ArgumentError('Gráfico "$title" sem categorias.');
    }
    if (categories.range.length != categories.length) {
      throw ArgumentError('Gráfico "$title": categorias e faixa divergem.');
    }
    if (series.values.length != categories.length) {
      throw ArgumentError(
        'Gráfico "$title": ${series.values.length} valores para '
        '${categories.length} categorias.',
      );
    }
    if (series.range.length != series.values.length) {
      throw ArgumentError('Gráfico "$title": faixa e valores divergem.');
    }
    if (pointColors != null && pointColors!.length != categories.length) {
      throw ArgumentError('Gráfico "$title": cores por ponto divergem.');
    }
  }
}

/// `0 → A`, `25 → Z`, `26 → AA`.
String columnLetter(int index) {
  var n = index + 1;
  var letters = '';
  while (n > 0) {
    letters = String.fromCharCode(65 + (n - 1) % 26) + letters;
    n = (n - 1) ~/ 26;
  }
  return letters;
}

/// Número de série de data do Excel (dias desde 30/12/1899) de uma data
/// local, sem fuso: só ano, mês e dia contam.
int excelDateSerial(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day)
        .difference(DateTime.utc(1899, 12, 30))
        .inDays;

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// Número no formato do XML (ponto decimal, sem notação científica para os
/// valores dos relatórios).
String _num(num v) {
  if (v is int) return '$v';
  final d = v.toDouble();
  if (d == d.roundToDouble()) return d.toInt().toString();
  return d.toString();
}

const _nsC = 'http://schemas.openxmlformats.org/drawingml/2006/chart';
const _nsA = 'http://schemas.openxmlformats.org/drawingml/2006/main';
const _nsR =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _nsXdr =
    'http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing';

const _textColor = '5A6478';
const _titleColor = '0B2545';
const _gridColor = 'E4E9F2';

String _solid(String color) =>
    '<a:solidFill><a:srgbClr val="$color"/></a:solidFill>';

String _txPr(int size, String color, {bool bold = false}) =>
    '<c:txPr><a:bodyPr/><a:lstStyle/><a:p><a:pPr>'
    '<a:defRPr sz="$size" b="${bold ? 1 : 0}">${_solid(color)}</a:defRPr>'
    '</a:pPr><a:endParaRPr lang="pt-BR"/></a:p></c:txPr>';

String _title(String title) =>
    '<c:title><c:tx><c:rich><a:bodyPr/><a:lstStyle/><a:p><a:pPr>'
    '<a:defRPr sz="1100" b="1">${_solid(_titleColor)}</a:defRPr></a:pPr>'
    '<a:r><a:rPr lang="pt-BR" sz="1100" b="1">${_solid(_titleColor)}</a:rPr>'
    '<a:t>${_esc(title)}</a:t></a:r></a:p></c:rich></c:tx>'
    '<c:overlay val="0"/></c:title>';

String _categories(XlsxChartCategories c) {
  final count = c.length;
  if (c.labels != null) {
    final pts = [
      for (var i = 0; i < count; i++)
        '<c:pt idx="$i"><c:v>${_esc(c.labels![i])}</c:v></c:pt>',
    ].join();
    return '<c:cat><c:strRef><c:f>${_esc(c.range.formula)}</c:f>'
        '<c:strCache><c:ptCount val="$count"/>$pts</c:strCache>'
        '</c:strRef></c:cat>';
  }
  final pts = [
    for (var i = 0; i < count; i++)
      '<c:pt idx="$i"><c:v>${excelDateSerial(c.dates![i])}</c:v></c:pt>',
  ].join();
  return '<c:cat><c:numRef><c:f>${_esc(c.range.formula)}</c:f>'
      '<c:numCache><c:formatCode>dd/mm/yyyy</c:formatCode>'
      '<c:ptCount val="$count"/>$pts</c:numCache></c:numRef></c:cat>';
}

String _values(XlsxChartSeries s, String format) {
  final count = s.values.length;
  final pts = [
    for (var i = 0; i < count; i++)
      '<c:pt idx="$i"><c:v>${_num(s.values[i])}</c:v></c:pt>',
  ].join();
  return '<c:val><c:numRef><c:f>${_esc(s.range.formula)}</c:f>'
      '<c:numCache><c:formatCode>${_esc(format)}</c:formatCode>'
      '<c:ptCount val="$count"/>$pts</c:numCache></c:numRef></c:val>';
}

String _dataLabels(String format, {String color = _textColor}) =>
    '<c:dLbls><c:numFmt formatCode="${_esc(format)}" sourceLinked="0"/>'
    '<c:spPr><a:noFill/><a:ln><a:noFill/></a:ln></c:spPr>'
    '${_txPr(900, color, bold: true)}'
    '<c:showLegendKey val="0"/><c:showVal val="1"/><c:showCatName val="0"/>'
    '<c:showSerName val="0"/><c:showPercent val="0"/>'
    '<c:showBubbleSize val="0"/></c:dLbls>';

const _catAxisId = 50010;
const _valAxisId = 50020;

/// Teto do eixo de valores escondido, acima da maior barra, para o rótulo
/// da barra mais longa caber fora dela: 25% nas colunas; 60% nas barras
/// horizontais, que dividem a largura com os nomes das categorias e levam
/// rótulos mais longos (reais).
String _hiddenAxisMax(XlsxChartSpec spec) {
  if (!spec.hideValueAxis) return '';
  final top = spec.series.values.fold(
    0.0,
    (m, v) => v.toDouble() > m ? v.toDouble() : m,
  );
  final room = spec.kind == XlsxChartKind.bar ? 1.6 : 1.25;
  return top > 0 ? '<c:max val="${_num(top * room)}"/><c:min val="0"/>' : '';
}

String _axes(XlsxChartSpec spec) {
  final horizontal = spec.kind == XlsxChartKind.bar;
  final dateCats = spec.categories.dates != null;
  // Barras horizontais: a primeira categoria no topo (eixo invertido) e o
  // eixo de valores embaixo.
  final catOrientation = horizontal ? 'maxMin' : 'minMax';
  final catPos = horizontal ? 'l' : 'b';
  final valPos = horizontal ? 'b' : 'l';
  final valCrosses = horizontal ? 'max' : 'autoZero';
  final catFormat = dateCats
      ? '<c:numFmt formatCode="dd/mm" sourceLinked="0"/>'
      : '<c:numFmt formatCode="General" sourceLinked="1"/>';
  final gridLines = spec.hideValueAxis
      ? ''
      : '<c:majorGridlines><c:spPr><a:ln w="6350">${_solid(_gridColor)}'
            '</a:ln></c:spPr></c:majorGridlines>';
  return '<c:catAx><c:axId val="$_catAxisId"/>'
      '<c:scaling><c:orientation val="$catOrientation"/></c:scaling>'
      '<c:delete val="0"/><c:axPos val="$catPos"/>$catFormat'
      '<c:majorTickMark val="none"/><c:minorTickMark val="none"/>'
      '<c:tickLblPos val="nextTo"/>'
      '<c:spPr><a:ln w="9525">${_solid(_gridColor)}</a:ln></c:spPr>'
      '${_txPr(900, _textColor)}'
      '<c:crossAx val="$_valAxisId"/><c:crosses val="autoZero"/>'
      // Eixo de texto mesmo com datas: um ponto por dia com registro, sem
      // abrir espaço para os dias sem gasto.
      '<c:auto val="0"/><c:lblAlgn val="ctr"/><c:lblOffset val="100"/>'
      '<c:noMultiLvlLbl val="0"/></c:catAx>'
      '<c:valAx><c:axId val="$_valAxisId"/>'
      '<c:scaling><c:orientation val="minMax"/>${_hiddenAxisMax(spec)}'
      '</c:scaling>'
      '<c:delete val="${spec.hideValueAxis ? 1 : 0}"/><c:axPos val="$valPos"/>'
      '$gridLines'
      '<c:numFmt formatCode="${_esc(spec.valueFormat)}" sourceLinked="0"/>'
      '<c:majorTickMark val="none"/><c:minorTickMark val="none"/>'
      '<c:tickLblPos val="nextTo"/>'
      '<c:spPr><a:ln><a:noFill/></a:ln></c:spPr>'
      '${_txPr(900, _textColor)}'
      '<c:crossAx val="$_catAxisId"/><c:crosses val="$valCrosses"/>'
      '<c:crossBetween val="between"/></c:valAx>';
}

String _plot(XlsxChartSpec spec) {
  final cats = _categories(spec.categories);
  final s = spec.series;
  final labels = spec.showValues
      ? _dataLabels(
          spec.labelFormat ?? spec.valueFormat,
          color: spec.kind == XlsxChartKind.doughnut ? 'FFFFFF' : _textColor,
        )
      : '';
  if (spec.kind == XlsxChartKind.doughnut) {
    final points = [
      for (var i = 0; i < (spec.pointColors?.length ?? 0); i++)
        '<c:dPt><c:idx val="$i"/><c:bubble3D val="0"/>'
            '<c:spPr>${_solid(spec.pointColors![i])}'
            '<a:ln w="19050">${_solid('FFFFFF')}</a:ln></c:spPr></c:dPt>',
    ].join();
    return '<c:doughnutChart><c:varyColors val="1"/>'
        '<c:ser><c:idx val="0"/><c:order val="0"/>'
        '<c:tx><c:v>${_esc(s.name)}</c:v></c:tx>$points$labels'
        '$cats${_values(s, spec.valueFormat)}</c:ser>'
        '<c:firstSliceAng val="0"/><c:holeSize val="58"/></c:doughnutChart>';
  }
  final dir = spec.kind == XlsxChartKind.bar ? 'bar' : 'col';
  return '<c:barChart><c:barDir val="$dir"/><c:grouping val="clustered"/>'
      '<c:varyColors val="0"/>'
      '<c:ser><c:idx val="0"/><c:order val="0"/>'
      '<c:tx><c:v>${_esc(s.name)}</c:v></c:tx>'
      '<c:spPr>${_solid(s.color)}</c:spPr><c:invertIfNegative val="0"/>'
      '$labels$cats${_values(s, spec.valueFormat)}</c:ser>'
      '<c:gapWidth val="80"/>'
      '<c:axId val="$_catAxisId"/><c:axId val="$_valAxisId"/>'
      '</c:barChart>${_axes(spec)}';
}

/// `xl/charts/chartN.xml` de um gráfico.
String chartPartXml(XlsxChartSpec spec) {
  // Legenda só na rosca (uma fatia por categoria); nas barras, o título e
  // os rótulos bastam.
  final legend = spec.kind == XlsxChartKind.doughnut
      ? '<c:legend><c:legendPos val="b"/><c:overlay val="0"/>'
            '${_txPr(900, _textColor)}</c:legend>'
      : '';
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<c:chartSpace xmlns:c="$_nsC" xmlns:a="$_nsA" xmlns:r="$_nsR">'
      '<c:lang val="pt-BR"/><c:roundedCorners val="0"/>'
      '<c:chart>${_title(spec.title)}<c:autoTitleDeleted val="0"/>'
      '<c:plotArea><c:layout/>${_plot(spec)}'
      '<c:spPr><a:noFill/><a:ln><a:noFill/></a:ln></c:spPr></c:plotArea>'
      '$legend<c:plotVisOnly val="0"/><c:dispBlanksAs val="gap"/></c:chart>'
      '<c:spPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill>'
      '<a:ln w="9525">${_solid(_gridColor)}</a:ln></c:spPr>'
      '${_txPr(900, _textColor)}'
      '</c:chartSpace>';
}

/// `xl/drawings/drawingN.xml` com os gráficos de uma aba; o gráfico `i`
/// usa a relação `rId{i + 1}` do desenho.
String drawingPartXml(List<XlsxChartSpec> charts) {
  final anchors = StringBuffer();
  for (var i = 0; i < charts.length; i++) {
    final a = charts[i].anchor;
    anchors.write(
      // "absolute": não se move nem muda de tamanho quando linhas são
      // escondidas pelo filtro ou colunas mudam de largura.
      '<xdr:twoCellAnchor editAs="absolute">'
      '<xdr:from><xdr:col>${a.fromColumn}</xdr:col><xdr:colOff>0</xdr:colOff>'
      '<xdr:row>${a.fromRow}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>'
      '<xdr:to><xdr:col>${a.toColumn}</xdr:col><xdr:colOff>0</xdr:colOff>'
      '<xdr:row>${a.toRow}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>'
      '<xdr:graphicFrame macro="">'
      '<xdr:nvGraphicFramePr><xdr:cNvPr id="${i + 2}" '
      'name="Gráfico ${i + 1}" descr="${_esc(charts[i].title)}"/>'
      '<xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr>'
      '<xdr:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></xdr:xfrm>'
      '<a:graphic><a:graphicData uri="$_nsC">'
      '<c:chart xmlns:c="$_nsC" r:id="rId${i + 1}"/>'
      '</a:graphicData></a:graphic></xdr:graphicFrame>'
      '<xdr:clientData/></xdr:twoCellAnchor>',
    );
  }
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<xdr:wsDr xmlns:xdr="$_nsXdr" xmlns:a="$_nsA" xmlns:r="$_nsR">'
      '$anchors</xdr:wsDr>';
}
