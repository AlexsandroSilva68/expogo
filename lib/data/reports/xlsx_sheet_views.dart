import 'dart:convert' show utf8;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'xlsx_charts.dart';

/// Tabela nativa do Excel (ListObject): filtro, ordenação e linhas
/// alternadas que se mantêm ao ordenar.
class XlsxTableSpec {
  /// Nome único no arquivo, sem espaços (`TabelaVisitas`).
  final String name;

  /// Faixa com o cabeçalho (`A5:F12`); precisa de ao menos uma linha de
  /// dados.
  final String ref;

  /// Nomes das colunas, **iguais** ao texto das células do cabeçalho.
  final List<String> columns;

  const XlsxTableSpec({
    required this.name,
    required this.ref,
    required this.columns,
  });
}

/// Opções de exibição e conteúdo extra de uma aba que o pacote `excel`
/// (4.0.6) não grava.
class SheetViewOptions {
  /// Linhas congeladas no topo (0 = nenhuma).
  final int frozenRows;

  /// Filtro automático simples (`A4:F10`). Não use junto com [table].
  final String? autoFilterRef;

  final bool showGridLines;

  /// Impressão em paisagem, ajustada à largura de uma página.
  final bool landscapeFitToWidth;

  /// Cor da guia da aba (RRGGBB).
  final String? tabColor;

  final XlsxTableSpec? table;
  final List<XlsxChartSpec> charts;

  const SheetViewOptions({
    this.frozenRows = 0,
    this.autoFilterRef,
    this.showGridLines = true,
    this.landscapeFitToWidth = false,
    this.tabColor,
    this.table,
    this.charts = const [],
  }) : assert(table == null || autoFilterRef == null);
}

/// Nome do estilo de tabela do ExpoGo, registrado em `styles.xml`: linhas
/// alternadas `#F8FAFD` e bordas `#E4E9F2`, como as listas do painel.
const String kExpoGoTableStyle = 'ExpoGo Tabela';

const _nsRel =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _nsPkgRel = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _nsMain = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _relDrawing = '$_nsRel/drawing';
const _relChart = '$_nsRel/chart';
const _relTable = '$_nsRel/table';
const _ctDrawing = 'application/vnd.openxmlformats-officedocument.drawing+xml';
const _ctChart =
    'application/vnd.openxmlformats-officedocument.drawingml.chart+xml';
const _ctTable =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.table+xml';

/// Ordem dos filhos de `<worksheet>` exigida pelo esquema (CT_Worksheet).
const _worksheetOrder = [
  'sheetPr', 'dimension', 'sheetViews', 'sheetFormatPr', 'cols', //
  'sheetData', 'sheetCalcPr', 'sheetProtection', 'protectedRanges',
  'scenarios', 'autoFilter', 'sortState', 'dataConsolidate',
  'customSheetViews', 'mergeCells', 'phoneticPr', 'conditionalFormatting',
  'dataValidations', 'hyperlinks', 'printOptions', 'pageMargins',
  'pageSetup', 'headerFooter', 'rowBreaks', 'colBreaks',
  'customProperties', 'cellWatches', 'ignoredErrors', 'smartTags',
  'drawing', 'legacyDrawing', 'legacyDrawingHF', 'drawingHF', 'picture',
  'oleObjects', 'controls', 'webPublishItems', 'tableParts', 'extLst',
];

/// Ordem dos filhos de `<styleSheet>` (CT_Stylesheet).
const _stylesOrder = [
  'numFmts', 'fonts', 'fills', 'borders', 'cellStyleXfs', 'cellXfs', //
  'cellStyles', 'dxfs', 'tableStyles', 'colors', 'extLst',
];

/// Ordem dos filhos de `<workbook>` relevantes (CT_Workbook).
const _workbookOrder = [
  'fileVersion', 'fileSharing', 'workbookPr', 'workbookProtection', //
  'bookViews', 'sheets', 'functionGroups', 'externalReferences',
  'definedNames', 'calcPr', 'oleSize', 'customWorkbookViews',
  'pivotCaches', 'smartTagPr', 'smartTagTypes', 'webPublishing',
  'fileRecoveryPr', 'webPublishObjects', 'extLst',
];

/// Acrescenta a um XLSX já gerado o que o pacote `excel` não grava:
/// congelamento, linhas de grade, impressão, cor da guia, filtro, tabelas
/// nativas e gráficos.
///
/// É um ajuste **no pacote**, sem mexer em valores nem estilos de células:
/// cada aba é localizada pelo nome (via `xl/workbook.xml` e as relações
/// dele), os elementos entram na ordem do esquema, e cada parte nova
/// (gráfico, desenho, tabela) ganha relação e tipo de conteúdo.
///
/// No fim, [verifyXlsxPackage] confere a integridade do resultado. Qualquer
/// inconsistência é **erro**: o arquivo nunca é entregue pela metade nem
/// sem um gráfico pedido.
Uint8List applySheetViewOptions(
  List<int> xlsx,
  Map<String, SheetViewOptions> optionsBySheet,
) {
  final pkg = _Package(ZipDecoder().decodeBytes(xlsx));
  final workbook = pkg.xml('xl/workbook.xml');
  final rels = pkg.xml('xl/_rels/workbook.xml.rels');
  final targets = {
    for (final r in rels.findAllElements('Relationship'))
      r.getAttribute('Id'): r.getAttribute('Target'),
  };
  final contentTypes = pkg.xml('[Content_Types].xml');

  final filters = <XmlElement>[];
  final sheets = workbook.findAllElements('sheet').toList();
  final sheetPaths = [
    for (final s in sheets)
      _resolve(
        'xl',
        targets[s.attributes.firstWhere((a) => a.name.local == 'id').value]!,
      ),
  ];
  // O modelo do pacote `excel` traz um desenho vazio ligado à primeira aba.
  // Se ela não o usa mais, ele sai antes de tudo: senão um desenho novo
  // poderia repetir o nome dele e o tipo de conteúdo, e o Excel recusaria o
  // arquivo.
  _dropOrphanDrawings(pkg, contentTypes, sheetPaths);
  var needsTableStyle = false;

  for (final entry in optionsBySheet.entries) {
    final index = sheets.indexWhere((s) => s.getAttribute('name') == entry.key);
    if (index < 0) throw StateError('Aba "${entry.key}" não encontrada.');
    final relId = sheets[index].attributes
        .firstWhere((a) => a.name.local == 'id')
        .value;
    final path = _resolve('xl', targets[relId]!);
    final doc = pkg.xml(path);
    final ws = doc.rootElement;
    final options = entry.value;
    _ensureRelNamespace(ws);

    if (options.frozenRows > 0 || !options.showGridLines) {
      _sheetView(ws, options.frozenRows, options.showGridLines);
    }
    if (options.tabColor != null || options.landscapeFitToWidth) {
      _sheetPr(ws, options.tabColor, options.landscapeFitToWidth);
    }
    if (options.landscapeFitToWidth) {
      _insertOrdered(
        ws,
        XmlElement(XmlName('pageSetup'), [
          XmlAttribute(XmlName('paperSize'), '9'),
          XmlAttribute(XmlName('orientation'), 'landscape'),
          XmlAttribute(XmlName('fitToWidth'), '1'),
          XmlAttribute(XmlName('fitToHeight'), '0'),
        ]),
        _worksheetOrder,
      );
    }
    final filterRef = options.autoFilterRef;
    if (filterRef != null) {
      _insertOrdered(
        ws,
        XmlElement(XmlName('autoFilter'), [
          XmlAttribute(XmlName('ref'), filterRef),
        ]),
        _worksheetOrder,
      );
      filters.add(
        XmlElement(
          XmlName('definedName'),
          [
            XmlAttribute(XmlName('name'), '_xlnm._FilterDatabase'),
            XmlAttribute(XmlName('localSheetId'), '$index'),
            XmlAttribute(XmlName('hidden'), '1'),
          ],
          [XmlText('${_quoteSheet(entry.key)}!${_absolute(filterRef)}')],
        ),
      );
    }

    final sheetRels = _SheetRels(pkg, path);
    final table = options.table;
    if (table != null) {
      needsTableStyle = true;
      final n = pkg.freeIndex('xl/tables/table', '.xml');
      final tablePath = 'xl/tables/table$n.xml';
      pkg.put(tablePath, _tableXml(n, table));
      _override(contentTypes, '/$tablePath', _ctTable);
      final rid = sheetRels.add(_relTable, '../tables/table$n.xml');
      _insertOrdered(
        ws,
        XmlElement(
          XmlName('tableParts'),
          [XmlAttribute(XmlName('count'), '1')],
          [
            XmlElement(XmlName('tablePart'), [
              XmlAttribute(XmlName('id', 'r'), rid),
            ]),
          ],
        ),
        _worksheetOrder,
      );
    }

    if (options.charts.isNotEmpty) {
      final d = pkg.freeIndex('xl/drawings/drawing', '.xml');
      final drawingPath = 'xl/drawings/drawing$d.xml';
      pkg.put(drawingPath, drawingPartXml(options.charts));
      _override(contentTypes, '/$drawingPath', _ctDrawing);
      final drawingRels = StringBuffer(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="$_nsPkgRel">',
      );
      for (var i = 0; i < options.charts.length; i++) {
        final n = pkg.freeIndex('xl/charts/chart', '.xml');
        final chartPath = 'xl/charts/chart$n.xml';
        pkg.put(chartPath, chartPartXml(options.charts[i]));
        _override(contentTypes, '/$chartPath', _ctChart);
        drawingRels.write(
          '<Relationship Id="rId${i + 1}" Type="$_relChart" '
          'Target="../charts/chart$n.xml"/>',
        );
      }
      drawingRels.write('</Relationships>');
      pkg.put('xl/drawings/_rels/drawing$d.xml.rels', drawingRels.toString());
      final rid = sheetRels.add(_relDrawing, '../drawings/drawing$d.xml');
      _insertOrdered(
        ws,
        XmlElement(XmlName('drawing'), [XmlAttribute(XmlName('id', 'r'), rid)]),
        _worksheetOrder,
      );
    }
    sheetRels.save();
    pkg.put(path, doc.toXmlString());
  }

  if (filters.isNotEmpty) {
    var defined = workbook.rootElement.getElement('definedNames');
    if (defined == null) {
      defined = XmlElement(XmlName('definedNames'));
      _insertOrdered(workbook.rootElement, defined, _workbookOrder);
    }
    defined.children.addAll(filters);
    pkg.put('xl/workbook.xml', workbook.toXmlString());
  }
  if (needsTableStyle) _addTableStyle(pkg);
  // Uma aba que já citava um desenho e ganhou gráficos passou a citar o
  // novo: o antigo sai.
  _dropOrphanDrawings(pkg, contentTypes, sheetPaths);
  pkg.put('[Content_Types].xml', contentTypes.toXmlString());

  final out = pkg.encode();
  verifyXlsxPackage(out);
  return out;
}

/// Confere a integridade de um XLSX: todo XML é bem formado, toda relação
/// interna aponta para uma parte que existe, e toda parte de gráfico,
/// desenho ou tabela tem tipo de conteúdo declarado. Lança [StateError] na
/// primeira inconsistência.
void verifyXlsxPackage(List<int> xlsx) {
  final archive = ZipDecoder().decodeBytes(xlsx);
  final names = {for (final f in archive.files) f.name};
  String read(String name) =>
      utf8.decode(archive.findFile(name)!.content as List<int>);

  for (final name in names) {
    if (name.endsWith('.xml') || name.endsWith('.rels')) {
      try {
        XmlDocument.parse(read(name));
      } catch (e) {
        throw StateError('XLSX com XML inválido em $name: $e');
      }
    }
  }
  for (final relsName in names.where((n) => n.endsWith('.rels'))) {
    // `xl/drawings/_rels/drawing1.xml.rels` descreve `xl/drawings/...`.
    final dir = relsName.contains('/_rels/')
        ? relsName.substring(0, relsName.indexOf('/_rels/'))
        : '';
    for (final r in XmlDocument.parse(read(relsName))
        .findAllElements('Relationship')) {
      if (r.getAttribute('TargetMode') == 'External') continue;
      final target = _resolve(dir, r.getAttribute('Target')!);
      if (!names.contains(target)) {
        throw StateError('Relação em $relsName aponta para $target, ausente.');
      }
    }
  }
  final overrideList = [
    for (final o in XmlDocument.parse(read('[Content_Types].xml'))
        .findAllElements('Override'))
      o.getAttribute('PartName')!.substring(1),
  ];
  final overrides = overrideList.toSet();
  if (overrides.length != overrideList.length) {
    throw StateError('Tipo de conteúdo declarado mais de uma vez.');
  }
  // Toda referência `r:id` numa aba existe nas relações dela, nenhuma aba
  // liga duas vezes a mesma parte, e cada desenho ou tabela pertence a uma
  // aba só.
  final ownedParts = <String>{};
  for (final sheet in names.where(
    (n) => RegExp(r'^xl/worksheets/[^/]+\.xml$').hasMatch(n),
  )) {
    final relsName = sheet.replaceFirst(
      RegExp(r'([^/]+)$'),
      '_rels/${sheet.split('/').last}.rels',
    );
    final rels = names.contains(relsName)
        ? XmlDocument.parse(read(relsName)).findAllElements('Relationship')
        : const <XmlElement>[];
    final ids = {for (final r in rels) r.getAttribute('Id')};
    final relTargets = [for (final r in rels) r.getAttribute('Target')];
    if (relTargets.toSet().length != relTargets.length) {
      throw StateError('$relsName liga a mesma parte mais de uma vez.');
    }
    final sheetDir = sheet.substring(0, sheet.lastIndexOf('/'));
    for (final r in rels) {
      final type = r.getAttribute('Type');
      if (type == _relDrawing || type == _relTable) {
        final part = _resolve(sheetDir, r.getAttribute('Target')!);
        if (!ownedParts.add(part)) {
          throw StateError('$part está ligada a mais de uma aba.');
        }
      }
    }
    for (final e in XmlDocument.parse(read(sheet)).descendantElements) {
      final rid = e.attributes
          .where((a) => a.name.local == 'id' && a.name.prefix == 'r')
          .firstOrNull
          ?.value;
      if (rid != null && !ids.contains(rid)) {
        throw StateError('$sheet usa $rid, ausente em $relsName.');
      }
    }
  }
  for (final name in names) {
    final needsType =
        name.startsWith('xl/charts/') ||
        name.startsWith('xl/tables/') ||
        (name.startsWith('xl/drawings/') && !name.contains('/_rels/'));
    if (needsType && !overrides.contains(name)) {
      throw StateError('Parte $name sem tipo de conteúdo.');
    }
  }
  for (final part in overrides) {
    if (!names.contains(part)) {
      throw StateError('Tipo de conteúdo para $part, que não existe.');
    }
  }
}

// --------------------------------------------------------------- partes

/// O pacote em edição: partes originais, alteradas e novas.
class _Package {
  final Archive _archive;
  final Map<String, String> _changed = {};
  final Set<String> _removed = {};

  _Package(this._archive);

  bool has(String name) =>
      !_removed.contains(name) &&
      (_changed.containsKey(name) || _archive.findFile(name) != null);

  void remove(String name) {
    _changed.remove(name);
    _removed.add(name);
  }

  /// Menor `N` com `<prefix>N<suffix>` livre no pacote.
  int freeIndex(String prefix, String suffix) {
    var n = 1;
    while (has('$prefix$n$suffix')) {
      n++;
    }
    return n;
  }

  String read(String name) {
    if (_removed.contains(name)) throw StateError('Parte $name removida.');
    final changed = _changed[name];
    if (changed != null) return changed;
    final file = _archive.findFile(name);
    if (file == null) throw StateError('XLSX sem $name.');
    return utf8.decode(file.content as List<int>);
  }

  XmlDocument xml(String name) => XmlDocument.parse(read(name));

  void put(String name, String content) {
    _removed.remove(name);
    _changed[name] = content;
  }

  Uint8List encode() {
    final out = Archive();
    for (final f in _archive.files) {
      if (_removed.contains(f.name)) continue;
      final content = _changed.remove(f.name);
      if (content == null) {
        out.addFile(f);
      } else {
        final bytes = utf8.encode(content);
        out.addFile(ArchiveFile(f.name, bytes.length, bytes));
      }
    }
    for (final MapEntry(key: name, value: content) in _changed.entries) {
      final bytes = utf8.encode(content);
      out.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    final encoded = ZipEncoder().encode(out);
    if (encoded == null) throw StateError('Falha ao recompactar o XLSX.');
    return Uint8List.fromList(encoded);
  }
}

/// Relações de uma aba (`xl/worksheets/_rels/sheetN.xml.rels`), criadas se
/// ainda não existirem.
class _SheetRels {
  final _Package pkg;
  final String path;
  late final XmlDocument doc;
  bool _dirty = false;

  _SheetRels(this.pkg, String sheetPath)
    : path = sheetPath.replaceFirst(
        RegExp(r'([^/]+)$'),
        '_rels/${sheetPath.split('/').last}.rels',
      ) {
    doc = pkg.has(path)
        ? pkg.xml(path)
        : XmlDocument.parse(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<Relationships xmlns="$_nsPkgRel"></Relationships>',
          );
  }

  /// Acrescenta uma relação e devolve o id novo (`rIdN`, sem repetir).
  String add(String type, String target) {
    final used = {
      for (final r in doc.findAllElements('Relationship')) r.getAttribute('Id'),
    };
    var n = used.length + 1;
    while (used.contains('rId$n')) {
      n++;
    }
    doc.rootElement.children.add(
      XmlElement(XmlName('Relationship'), [
        XmlAttribute(XmlName('Id'), 'rId$n'),
        XmlAttribute(XmlName('Type'), type),
        XmlAttribute(XmlName('Target'), target),
      ]),
    );
    _dirty = true;
    return 'rId$n';
  }

  void save() {
    if (_dirty) pkg.put(path, doc.toXmlString());
  }
}

String _tableXml(int id, XlsxTableSpec t) {
  String esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
  final columns = [
    for (var i = 0; i < t.columns.length; i++)
      '<tableColumn id="${i + 1}" name="${esc(t.columns[i])}"/>',
  ].join();
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<table xmlns="$_nsMain" id="$id" name="${t.name}" '
      'displayName="${t.name}" ref="${t.ref}" totalsRowShown="0">'
      '<autoFilter ref="${t.ref}"/>'
      '<tableColumns count="${t.columns.length}">$columns</tableColumns>'
      '<tableStyleInfo name="${esc(kExpoGoTableStyle)}" showFirstColumn="0" '
      'showLastColumn="0" showRowStripes="1" showColumnStripes="0"/>'
      '</table>';
}

/// Registra o estilo de tabela do ExpoGo em `styles.xml`: dois formatos
/// diferenciais (bordas da tabela inteira; fundo das linhas alternadas) e o
/// `<tableStyle>` que os usa.
void _addTableStyle(_Package pkg) {
  const path = 'xl/styles.xml';
  final doc = pkg.xml(path);
  final sheet = doc.rootElement;
  var dxfs = sheet.getElement('dxfs');
  if (dxfs == null) {
    dxfs = XmlElement(XmlName('dxfs'), [XmlAttribute(XmlName('count'), '0')]);
    _insertOrdered(sheet, dxfs, _stylesOrder);
  }
  final first = dxfs.findElements('dxf').length;
  dxfs.children.addAll([
    XmlDocumentFragment.parse(
      '<dxf><border>'
      '<bottom style="thin"><color rgb="FFE4E9F2"/></bottom>'
      '<horizontal style="thin"><color rgb="FFE4E9F2"/></horizontal>'
      '</border></dxf>',
    ).firstElementChild!.copy(),
    XmlDocumentFragment.parse(
      '<dxf><fill><patternFill patternType="solid">'
      '<bgColor rgb="FFF8FAFD"/></patternFill></fill></dxf>',
    ).firstElementChild!.copy(),
  ]);
  dxfs.setAttribute('count', '${first + 2}');

  final styles = sheet.getElement('tableStyles');
  styles?.remove();
  _insertOrdered(
    sheet,
    XmlDocumentFragment.parse(
      '<tableStyles count="1" defaultTableStyle="TableStyleMedium2" '
      'defaultPivotStyle="PivotStyleLight16">'
      '<tableStyle name="$kExpoGoTableStyle" pivot="0" count="2">'
      '<tableStyleElement type="wholeTable" dxfId="$first"/>'
      '<tableStyleElement type="firstRowStripe" dxfId="${first + 1}"/>'
      '</tableStyle></tableStyles>',
    ).firstElementChild!.copy(),
    _stylesOrder,
  );
  pkg.put(path, doc.toXmlString());
}

/// Remove as relações de desenho que a aba não usa (a aba não tem
/// `<drawing>`, ou o `<drawing>` dela aponta para outra relação) e as partes
/// de desenho que ficarem sem nenhuma referência, com as relações e o tipo
/// de conteúdo delas.
///
/// Roda antes de tudo (o modelo do pacote `excel` liga um desenho vazio à
/// primeira aba) e de novo no fim (uma aba que já citava um desenho e
/// ganhou gráficos passa a citar o novo).
void _dropOrphanDrawings(
  _Package pkg,
  XmlDocument contentTypes,
  List<String> sheetPaths,
) {
  final orphans = <String>{};
  final stillUsed = <String>{};
  for (final sheetPath in sheetPaths) {
    final relsPath = sheetPath.replaceFirst(
      RegExp(r'([^/]+)$'),
      '_rels/${sheetPath.split('/').last}.rels',
    );
    if (!pkg.has(relsPath)) continue;
    final usedId = pkg
        .xml(sheetPath)
        .rootElement
        .getElement('drawing')
        ?.attributes
        .where((a) => a.name.local == 'id')
        .firstOrNull
        ?.value;
    final rels = pkg.xml(relsPath);
    final dir = sheetPath.substring(0, sheetPath.lastIndexOf('/'));
    var changed = false;
    for (final r in [
      for (final r in rels.findAllElements('Relationship'))
        if (r.getAttribute('Type') == _relDrawing) r,
    ]) {
      final target = _resolve(dir, r.getAttribute('Target')!);
      if (r.getAttribute('Id') == usedId) {
        stillUsed.add(target);
      } else {
        orphans.add(target);
        r.remove();
        changed = true;
      }
    }
    if (changed) {
      if (rels.findAllElements('Relationship').isEmpty) {
        pkg.remove(relsPath);
      } else {
        pkg.put(relsPath, rels.toXmlString());
      }
    }
  }
  for (final part in orphans.difference(stillUsed)) {
    pkg.remove(part);
    pkg.remove(
      part.replaceFirst(RegExp(r'([^/]+)$'), '_rels/${part.split('/').last}.rels'),
    );
    contentTypes.rootElement.children.removeWhere(
      (n) =>
          n is XmlElement &&
          n.name.local == 'Override' &&
          n.getAttribute('PartName') == '/$part',
    );
  }
}

/// Declara o tipo de conteúdo de uma parte — substituindo uma declaração
/// anterior da mesma parte, nunca duplicando.
void _override(XmlDocument contentTypes, String partName, String type) {
  contentTypes.rootElement.children.removeWhere(
    (n) =>
        n is XmlElement &&
        n.name.local == 'Override' &&
        n.getAttribute('PartName') == partName,
  );
  contentTypes.rootElement.children.add(
    XmlElement(XmlName('Override'), [
      XmlAttribute(XmlName('PartName'), partName),
      XmlAttribute(XmlName('ContentType'), type),
    ]),
  );
}

// ------------------------------------------------------------- elementos

/// `<sheetView>` com linhas de grade e, se pedido, `<pane state="frozen">`.
void _sheetView(XmlElement worksheet, int rows, bool gridLines) {
  var views = worksheet.getElement('sheetViews');
  if (views == null) {
    views = XmlElement(XmlName('sheetViews'));
    _insertOrdered(worksheet, views, _worksheetOrder);
  }
  var view = views.getElement('sheetView');
  if (view == null) {
    view = XmlElement(XmlName('sheetView'), [
      XmlAttribute(XmlName('workbookViewId'), '0'),
    ]);
    views.children.add(view);
  }
  if (!gridLines) view.setAttribute('showGridLines', '0');
  if (rows <= 0) return;
  view.children.removeWhere(
    (n) =>
        n is XmlElement &&
        (n.name.local == 'pane' || n.name.local == 'selection'),
  );
  final topLeft = 'A${rows + 1}';
  view.children.insertAll(0, [
    XmlElement(XmlName('pane'), [
      XmlAttribute(XmlName('ySplit'), '$rows'),
      XmlAttribute(XmlName('topLeftCell'), topLeft),
      XmlAttribute(XmlName('activePane'), 'bottomLeft'),
      XmlAttribute(XmlName('state'), 'frozen'),
    ]),
    XmlElement(XmlName('selection'), [
      XmlAttribute(XmlName('pane'), 'bottomLeft'),
      XmlAttribute(XmlName('activeCell'), topLeft),
      XmlAttribute(XmlName('sqref'), topLeft),
    ]),
  ]);
}

/// `<sheetPr>` com cor da guia e ajuste à página (na ordem do esquema:
/// `tabColor`, `outlinePr`, `pageSetUpPr`).
void _sheetPr(XmlElement worksheet, String? tabColor, bool fitToPage) {
  var pr = worksheet.getElement('sheetPr');
  if (pr == null) {
    pr = XmlElement(XmlName('sheetPr'));
    _insertOrdered(worksheet, pr, _worksheetOrder);
  }
  pr.children.removeWhere(
    (n) =>
        n is XmlElement &&
        (n.name.local == 'tabColor' || n.name.local == 'pageSetUpPr'),
  );
  if (tabColor != null) {
    pr.children.insert(
      0,
      XmlElement(XmlName('tabColor'), [
        XmlAttribute(XmlName('rgb'), 'FF$tabColor'),
      ]),
    );
  }
  if (fitToPage) {
    pr.children.add(
      XmlElement(XmlName('pageSetUpPr'), [
        XmlAttribute(XmlName('fitToPage'), '1'),
      ]),
    );
  }
}

/// Insere [child] antes do primeiro irmão que vem depois dele na [order]
/// do esquema (ou no fim). Um elemento do mesmo nome é substituído.
void _insertOrdered(XmlElement parent, XmlElement child, List<String> order) {
  final rank = order.indexOf(child.name.local);
  assert(rank >= 0, child.name.local);
  parent.children.removeWhere(
    (n) => n is XmlElement && n.name.local == child.name.local,
  );
  final i = parent.children.indexWhere(
    (n) => n is XmlElement && order.indexOf(n.name.local) > rank,
  );
  if (i < 0) {
    parent.children.add(child);
  } else {
    parent.children.insert(i, child);
  }
}

void _ensureRelNamespace(XmlElement worksheet) {
  final has = worksheet.attributes.any(
    (a) => a.name.prefix == 'xmlns' && a.name.local == 'r',
  );
  if (!has) {
    worksheet.attributes.add(XmlAttribute(XmlName('r', 'xmlns'), _nsRel));
  }
}

/// Caminho de uma parte a partir da pasta [dir] e do alvo de uma relação
/// (relativo, com `../`, ou absoluto).
String _resolve(String dir, String target) {
  if (target.startsWith('/')) return target.substring(1);
  final parts = [
    if (dir.isNotEmpty) ...dir.split('/'),
    ...target.split('/'),
  ];
  final out = <String>[];
  for (final p in parts) {
    if (p == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else if (p != '.' && p.isNotEmpty) {
      out.add(p);
    }
  }
  return out.join('/');
}

/// `'Gastos e orçamento'` (aspas simples dobradas dentro do nome).
String _quoteSheet(String name) => "'${name.replaceAll("'", "''")}'";

/// `A4:F10` → `$A$4:$F$10`.
String _absolute(String ref) => ref
    .split(':')
    .map(
      (c) => c.replaceFirstMapped(
        RegExp(r'^([A-Z]+)(\d+)$'),
        (m) => '\$${m[1]}\$${m[2]}',
      ),
    )
    .join(':');
