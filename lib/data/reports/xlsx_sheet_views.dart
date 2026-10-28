import 'dart:convert' show utf8;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Opções de exibição de uma aba que o pacote `excel` (4.0.6) não grava.
class SheetViewOptions {
  /// Linhas congeladas no topo (o cabeçalho continua visível ao rolar).
  final int frozenRows;

  /// Faixa do filtro automático (`A4:F10`), ou `null` sem filtro.
  final String? autoFilterRef;

  const SheetViewOptions({this.frozenRows = 0, this.autoFilterRef});
}

/// Acrescenta cabeçalho congelado (`<pane>`) e filtro automático
/// (`<autoFilter>`) às abas de um XLSX já gerado.
///
/// Existe porque o pacote `excel` não oferece essas duas opções. É um
/// ajuste **pontual** no XML das abas, sem mexer em células, estilos ou
/// valores:
///
/// - localiza o arquivo de cada aba pelo nome, via `xl/workbook.xml` e as
///   relações dele (nunca pela posição);
/// - insere os elementos na ordem exigida pelo esquema do SpreadsheetML;
/// - registra o nome oculto `_xlnm._FilterDatabase` de cada filtro, como o
///   próprio Excel faz.
///
/// Uma aba pedida que não exista é erro: o arquivo não é entregue pela
/// metade.
Uint8List applySheetViewOptions(
  List<int> xlsx,
  Map<String, SheetViewOptions> optionsBySheet,
) {
  final archive = ZipDecoder().decodeBytes(xlsx);
  ArchiveFile file(String name) =>
      archive.findFile(name) ?? (throw StateError('XLSX sem $name.'));
  String read(String name) => utf8.decode(file(name).content as List<int>);

  final workbook = XmlDocument.parse(read('xl/workbook.xml'));
  final rels = XmlDocument.parse(read('xl/_rels/workbook.xml.rels'));
  final targets = {
    for (final r in rels.findAllElements('Relationship'))
      r.getAttribute('Id'): r.getAttribute('Target'),
  };

  final changed = <String, String>{};
  final filters = <XmlElement>[];
  final sheets = workbook.findAllElements('sheet').toList();
  for (final entry in optionsBySheet.entries) {
    final index = sheets.indexWhere((s) => s.getAttribute('name') == entry.key);
    if (index < 0) throw StateError('Aba "${entry.key}" não encontrada.');
    final relId = sheets[index].attributes
        .firstWhere((a) => a.name.local == 'id')
        .value;
    final target = targets[relId]!;
    final path = target.startsWith('/')
        ? target.substring(1)
        : 'xl/${target.replaceFirst(RegExp(r'^\./'), '')}';
    final doc = XmlDocument.parse(read(path));
    final options = entry.value;
    if (options.frozenRows > 0) _freezeRows(doc.rootElement, options.frozenRows);
    final ref = options.autoFilterRef;
    if (ref != null) {
      _addAutoFilter(doc.rootElement, ref);
      filters.add(
        XmlElement(
          XmlName('definedName'),
          [
            XmlAttribute(XmlName('name'), '_xlnm._FilterDatabase'),
            XmlAttribute(XmlName('localSheetId'), '$index'),
            XmlAttribute(XmlName('hidden'), '1'),
          ],
          [XmlText('${_quoteSheet(entry.key)}!${_absolute(ref)}')],
        ),
      );
    }
    changed[path] = doc.toXmlString();
  }
  if (filters.isNotEmpty) {
    _addDefinedNames(workbook.rootElement, filters);
    changed['xl/workbook.xml'] = workbook.toXmlString();
  }

  final out = Archive();
  for (final f in archive.files) {
    final content = changed[f.name];
    if (content == null) {
      out.addFile(f);
    } else {
      final bytes = utf8.encode(content);
      out.addFile(ArchiveFile(f.name, bytes.length, bytes));
    }
  }
  final encoded = ZipEncoder().encode(out);
  if (encoded == null) throw StateError('Falha ao recompactar o XLSX.');
  return Uint8List.fromList(encoded);
}

/// `<sheetView>` com `<pane state="frozen">` abaixo de [rows] linhas.
void _freezeRows(XmlElement worksheet, int rows) {
  var views = worksheet.getElement('sheetViews');
  if (views == null) {
    views = XmlElement(XmlName('sheetViews'));
    _insertBefore(worksheet, views, const [
      'sheetFormatPr',
      'cols',
      'sheetData',
    ]);
  }
  var view = views.getElement('sheetView');
  if (view == null) {
    view = XmlElement(XmlName('sheetView'), [
      XmlAttribute(XmlName('workbookViewId'), '0'),
    ]);
    views.children.add(view);
  }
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

/// `<autoFilter>` logo depois de `sheetData` (e dos elementos que o
/// esquema põe entre os dois), antes de `mergeCells`, `pageMargins` etc.
void _addAutoFilter(XmlElement worksheet, String ref) {
  worksheet.children.removeWhere(
    (n) => n is XmlElement && n.name.local == 'autoFilter',
  );
  final filter = XmlElement(XmlName('autoFilter'), [
    XmlAttribute(XmlName('ref'), ref),
  ]);
  _insertAfterLast(worksheet, filter, const [
    'sheetData',
    'sheetCalcPr',
    'sheetProtection',
    'protectedRanges',
    'scenarios',
  ]);
}

/// `<definedNames>` depois de `sheets` (e dos que o esquema põe entre os
/// dois), antes de `calcPr`.
void _addDefinedNames(XmlElement workbook, List<XmlElement> names) {
  var defined = workbook.getElement('definedNames');
  if (defined == null) {
    defined = XmlElement(XmlName('definedNames'));
    _insertAfterLast(workbook, defined, const [
      'sheets',
      'functionGroups',
      'externalReferences',
    ]);
  }
  defined.children.addAll(names);
}

void _insertBefore(XmlElement parent, XmlElement child, List<String> names) {
  final i = parent.children.indexWhere(
    (n) => n is XmlElement && names.contains(n.name.local),
  );
  if (i < 0) {
    parent.children.add(child);
  } else {
    parent.children.insert(i, child);
  }
}

void _insertAfterLast(XmlElement parent, XmlElement child, List<String> names) {
  final i = parent.children.lastIndexWhere(
    (n) => n is XmlElement && names.contains(n.name.local),
  );
  if (i < 0) throw StateError('Elemento ${names.first} ausente no XLSX.');
  parent.children.insert(i + 1, child);
}

/// `'Gastos e orçamento'` (aspas simples dobradas dentro do nome).
String _quoteSheet(String name) => "'${name.replaceAll("'", "''")}'";

/// `A4:F10` → `$A$4:$F$10`.
String _absolute(String ref) => ref
    .split(':')
    .map((c) => c.replaceFirstMapped(
          RegExp(r'^([A-Z]+)(\d+)$'),
          (m) => '\$${m[1]}\$${m[2]}',
        ))
    .join(':');
