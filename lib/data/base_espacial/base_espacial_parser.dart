import 'package:csv/csv.dart';

import 'base_espacial_parse_error.dart';
import 'base_espacial_rows.dart';
import 'base_espacial_types.dart';
import 'catalogo_rows.dart';

/// Resultado de interpretar um dos CSVs da base espacial.
///
/// Carrega as linhas que puderam ser lidas **e** todos os problemas
/// encontrados. Quem chama nunca deve usar [rows] ignorando [errors]: a
/// presença de qualquer erro reprova a validação inteira (Fase 1).
class BaseEspacialParseResult<T> {
  final List<T> rows;
  final List<BaseEspacialParseError> errors;

  const BaseEspacialParseResult({required this.rows, required this.errors});

  bool get hasErrors => errors.isNotEmpty;
}

/// Interpreta os CSVs da base espacial da ABCasa.
///
/// Usa um parser de CSV de verdade (pacote `csv`) em vez de separar por
/// vírgula: `nos.csv` tem campos entre aspas contendo vírgulas — por
/// exemplo a coluna `avenida` de um POI com várias vias
/// (`"Avenida H, Avenida I, Rua 15, Rua 14"`). Separar na mão desalinharia
/// as colunas dessas linhas sem gerar erro visível.
///
/// Nenhuma linha malformada é silenciada: cada problema vira um
/// [BaseEspacialParseError] com arquivo, linha e motivo.
class BaseEspacialParser {
  const BaseEspacialParser();

  static const String nodesFileName = 'nos.csv';
  static const String edgesFileName = 'arestas.csv';
  static const String expositoresFileName = 'expositores.csv';
  static const String poisFileName = 'pois.csv';
  static const String referenciasFileName = 'referencias_ponto.csv';
  static const String edgeGeometryFileName = 'arestas_geometria.csv';

  static const List<String> _expectedEdgeGeometryHeader = [
    'id_aresta',
    'ordem',
    'x',
    'y',
  ];

  static const List<String> _expectedExpositorHeader = [
    'id_expositor',
    'nome',
    'categoria',
    'regiao',
    'referencia_proxima',
  ];

  static const List<String> _expectedPoiHeader = [
    'id_poi',
    'nome',
    'nome_curto',
    'tipo_funcional',
    'zona',
    'modelo_wc',
    'via_acesso',
    'rua',
    'avenida',
  ];

  static const List<String> _expectedReferenciaHeader = [
    'id_no',
    'id_ponto',
    'id_expositor',
    'via',
    'lado',
    'rotulo_app',
  ];

  static const List<String> _expectedNodeHeader = [
    'id',
    'tipo',
    'rotulo',
    'x',
    'y',
    'rua',
    'avenida',
    'id_expositor',
    'lado',
    'modelo_wc',
    'zona',
  ];

  static const List<String> _expectedEdgeHeader = [
    'id',
    'origem',
    'destino',
    'peso',
    'tipo',
    'via',
    'sentido',
  ];

  /// Interpreta o conteúdo de `nos.csv`.
  BaseEspacialParseResult<BaseEspacialNodeRow> parseNodes(String content) {
    final errors = <BaseEspacialParseError>[];
    final rows = <BaseEspacialNodeRow>[];
    const file = nodesFileName;

    final table = _toTable(content);
    if (!_validateHeader(table, _expectedNodeHeader, file, errors)) {
      return BaseEspacialParseResult(rows: rows, errors: errors);
    }

    final seenIds = <String>{};

    for (var i = 1; i < table.length; i++) {
      // +1 porque a linha 1 do arquivo é o cabeçalho e `i` já é base 0.
      final lineNumber = i + 1;
      final cells = table[i];

      if (cells.length != _expectedNodeHeader.length) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'esperava ${_expectedNodeHeader.length} colunas, '
              'encontrou ${cells.length}',
        ));
        continue;
      }

      final id = _text(cells[0]);
      if (id == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coluna "id" vazia',
        ));
        continue;
      }

      if (!seenIds.add(id)) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'id duplicado: "$id"',
        ));
        continue;
      }

      final tipoText = _text(cells[1]);
      final tipo =
          tipoText == null ? null : BaseEspacialNodeType.fromCsv(tipoText);
      if (tipo == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'tipo de nó desconhecido: "${cells[1]}" '
              '(esperados: ${BaseEspacialNodeType.values.map((t) => t.csvValue).join(", ")})',
        ));
        continue;
      }

      final x = _parseDouble(cells[3]);
      if (x == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coordenada x inválida: "${cells[3]}"',
        ));
        continue;
      }

      final y = _parseDouble(cells[4]);
      if (y == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coordenada y inválida: "${cells[4]}"',
        ));
        continue;
      }

      rows.add(BaseEspacialNodeRow(
        id: id,
        tipo: tipo,
        rotulo: _text(cells[2]) ?? '',
        x: x,
        imageY: y,
        rua: _text(cells[5]),
        avenida: _text(cells[6]),
        idExpositor: _text(cells[7]),
        lado: _text(cells[8]),
        modeloWc: _text(cells[9]),
        zona: _text(cells[10]),
      ));
    }

    return BaseEspacialParseResult(rows: rows, errors: errors);
  }

  /// Interpreta o conteúdo de `arestas.csv`.
  BaseEspacialParseResult<BaseEspacialEdgeRow> parseEdges(String content) {
    final errors = <BaseEspacialParseError>[];
    final rows = <BaseEspacialEdgeRow>[];
    const file = edgesFileName;

    final table = _toTable(content);
    if (!_validateHeader(table, _expectedEdgeHeader, file, errors)) {
      return BaseEspacialParseResult(rows: rows, errors: errors);
    }

    final seenIds = <String>{};

    for (var i = 1; i < table.length; i++) {
      final lineNumber = i + 1;
      final cells = table[i];

      if (cells.length != _expectedEdgeHeader.length) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'esperava ${_expectedEdgeHeader.length} colunas, '
              'encontrou ${cells.length}',
        ));
        continue;
      }

      final id = _text(cells[0]);
      if (id == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coluna "id" vazia',
        ));
        continue;
      }

      if (!seenIds.add(id)) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'id duplicado: "$id"',
        ));
        continue;
      }

      final origem = _text(cells[1]);
      final destino = _text(cells[2]);
      if (origem == null || destino == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'aresta sem origem e/ou destino '
              '(origem: "${cells[1]}", destino: "${cells[2]}")',
        ));
        continue;
      }

      if (origem == destino) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'aresta liga o nó "$origem" a ele mesmo',
        ));
        continue;
      }

      final peso = _parseDouble(cells[3]);
      if (peso == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'peso inválido: "${cells[3]}"',
        ));
        continue;
      }

      // Peso é custo relativo (CLAUDE.md §7.1) — mas continua precisando
      // ser positivo para o roteamento fazer sentido.
      if (peso <= 0) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'peso deve ser positivo, encontrou $peso',
        ));
        continue;
      }

      final tipoText = _text(cells[4]);
      final tipo =
          tipoText == null ? null : BaseEspacialEdgeType.fromCsv(tipoText);
      if (tipo == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'tipo de aresta desconhecido: "${cells[4]}" '
              '(esperados: ${BaseEspacialEdgeType.values.map((t) => t.csvValue).join(", ")})',
        ));
        continue;
      }

      rows.add(BaseEspacialEdgeRow(
        id: id,
        origemId: origem,
        destinoId: destino,
        peso: peso,
        tipo: tipo,
        via: _text(cells[5]),
        sentido: _text(cells[6]) ?? '',
      ));
    }

    return BaseEspacialParseResult(rows: rows, errors: errors);
  }

  /// Interpreta o conteúdo de `expositores.csv`.
  BaseEspacialParseResult<ExpositorCatalogRow> parseExpositores(String content) {
    return _parseCatalog(
      content: content,
      file: expositoresFileName,
      expectedHeader: _expectedExpositorHeader,
      idColumn: 0,
      build: (cells) => ExpositorCatalogRow(
        idExpositor: _text(cells[0])!,
        nome: _text(cells[1]) ?? '',
        categoria: _text(cells[2]),
        regiao: _text(cells[3]),
        referenciaProxima: _text(cells[4]),
      ),
    );
  }

  /// Interpreta o conteúdo de `pois.csv` — fonte canônica cadastral de
  /// `modelo_wc`.
  BaseEspacialParseResult<PoiCatalogRow> parsePois(String content) {
    return _parseCatalog(
      content: content,
      file: poisFileName,
      expectedHeader: _expectedPoiHeader,
      idColumn: 0,
      build: (cells) => PoiCatalogRow(
        idPoi: _text(cells[0])!,
        nome: _text(cells[1]) ?? '',
        nomeCurto: _text(cells[2]),
        tipoFuncional: _text(cells[3]),
        zona: _text(cells[4]),
        modeloWc: _text(cells[5]),
        viaAcesso: _text(cells[6]),
        rua: _text(cells[7]),
        avenida: _text(cells[8]),
      ),
    );
  }

  /// Interpreta o conteúdo de `referencias_ponto.csv`.
  ///
  /// A chave única aqui é `id_no`: cada nó de aproximação tem um rótulo.
  BaseEspacialParseResult<ReferenciaPontoRow> parseReferencias(String content) {
    return _parseCatalog(
      content: content,
      file: referenciasFileName,
      expectedHeader: _expectedReferenciaHeader,
      idColumn: 0,
      build: (cells) => ReferenciaPontoRow(
        idNo: _text(cells[0])!,
        idPonto: _text(cells[1]) ?? '',
        idExpositor: _text(cells[2]),
        via: _text(cells[3]),
        lado: _text(cells[4]),
        rotuloApp: _text(cells[5]) ?? '',
      ),
    );
  }

  /// Interpreta `arestas_geometria.csv` (M3.2.3A): pontos intermediários
  /// do traçado físico das arestas, em coordenada de imagem.
  ///
  /// Reprova, linha a linha: número de colunas errado, `id_aresta` vazio,
  /// `ordem` que não seja inteiro ≥ 1, coordenada que não seja número
  /// finito, e `ordem` repetida na mesma aresta. Se a aresta existe é
  /// conferido pelo loader, que conhece `arestas.csv`. Arquivo só com o
  /// cabeçalho = nenhuma aresta com traçado.
  BaseEspacialParseResult<BaseEspacialEdgeGeometryRow> parseEdgeGeometry(
    String content,
  ) {
    final errors = <BaseEspacialParseError>[];
    final rows = <BaseEspacialEdgeGeometryRow>[];
    const file = edgeGeometryFileName;

    final table = _toTable(content);
    if (!_validateHeader(table, _expectedEdgeGeometryHeader, file, errors)) {
      return BaseEspacialParseResult(rows: rows, errors: errors);
    }

    final seen = <(String, int)>{};

    for (var i = 1; i < table.length; i++) {
      final lineNumber = i + 1;
      final cells = table[i];

      if (cells.length != _expectedEdgeGeometryHeader.length) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'esperava ${_expectedEdgeGeometryHeader.length} colunas, '
              'encontrou ${cells.length}',
        ));
        continue;
      }

      final idAresta = _text(cells[0]);
      if (idAresta == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coluna "id_aresta" vazia',
        ));
        continue;
      }

      final ordemText = _text(cells[1]);
      final ordem = ordemText == null ? null : int.tryParse(ordemText);
      if (ordem == null || ordem < 1) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coluna "ordem" precisa ser inteiro ≥ 1, encontrou '
              '"${ordemText ?? ''}"',
        ));
        continue;
      }

      final xText = _text(cells[2]);
      final yText = _text(cells[3]);
      final x = xText == null ? null : double.tryParse(xText);
      final y = yText == null ? null : double.tryParse(yText);
      if (x == null || y == null || !x.isFinite || !y.isFinite) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coordenada inválida: x="${xText ?? ''}", y="${yText ?? ''}"',
        ));
        continue;
      }

      if (!seen.add((idAresta, ordem))) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'ordem $ordem repetida na aresta "$idAresta"',
        ));
        continue;
      }

      rows.add(BaseEspacialEdgeGeometryRow(
        idAresta: idAresta,
        ordem: ordem,
        imageX: x,
        imageY: y,
      ));
    }

    return BaseEspacialParseResult(rows: rows, errors: errors);
  }

  /// Esqueleto comum dos três catálogos: cabeçalho exato, número de colunas
  /// exato, id obrigatório e único. Mesmas garantias do grafo — linha
  /// malformada nunca é silenciada.
  BaseEspacialParseResult<T> _parseCatalog<T>({
    required String content,
    required String file,
    required List<String> expectedHeader,
    required int idColumn,
    required T Function(List<dynamic> cells) build,
  }) {
    final errors = <BaseEspacialParseError>[];
    final rows = <T>[];

    final table = _toTable(content);
    if (!_validateHeader(table, expectedHeader, file, errors)) {
      return BaseEspacialParseResult(rows: rows, errors: errors);
    }

    final seenIds = <String>{};

    for (var i = 1; i < table.length; i++) {
      final lineNumber = i + 1;
      final cells = table[i];

      if (cells.length != expectedHeader.length) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'esperava ${expectedHeader.length} colunas, '
              'encontrou ${cells.length}',
        ));
        continue;
      }

      final id = _text(cells[idColumn]);
      if (id == null) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'coluna "${expectedHeader[idColumn]}" vazia',
        ));
        continue;
      }

      if (!seenIds.add(id)) {
        errors.add(BaseEspacialParseError(
          file: file,
          line: lineNumber,
          reason: 'id duplicado: "$id"',
        ));
        continue;
      }

      rows.add(build(cells));
    }

    return BaseEspacialParseResult(rows: rows, errors: errors);
  }

  /// Converte o texto em tabela, normalizando quebras de linha (os
  /// arquivos vêm com CRLF) e deixando todos os campos como texto — a
  /// conversão numérica é feita aqui, campo a campo, para poder reportar
  /// qual coluna falhou e em que linha.
  List<List<dynamic>> _toTable(String content) {
    final normalized = content.replaceAll('\r\n', '\n');
    return const CsvToListConverter(
      eol: '\n',
      shouldParseNumbers: false,
    ).convert(normalized);
  }

  bool _validateHeader(
    List<List<dynamic>> table,
    List<String> expected,
    String file,
    List<BaseEspacialParseError> errors,
  ) {
    if (table.isEmpty) {
      errors.add(BaseEspacialParseError(
        file: file,
        line: 1,
        reason: 'arquivo vazio',
      ));
      return false;
    }

    final header = table.first.map((c) => c.toString().trim()).toList();
    if (header.length != expected.length ||
        !List.generate(expected.length, (i) => header[i] == expected[i])
            .every((ok) => ok)) {
      errors.add(BaseEspacialParseError(
        file: file,
        line: 1,
        reason: 'cabeçalho inesperado.\n'
            '  esperado: ${expected.join(",")}\n'
            '  obtido:   ${header.join(",")}',
      ));
      return false;
    }
    return true;
  }

  /// Texto da célula, ou `null` quando vazia — distingue "campo ausente"
  /// de "string vazia", sem transformar um no outro silenciosamente.
  String? _text(dynamic cell) {
    final text = cell?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  double? _parseDouble(dynamic cell) {
    final text = _text(cell);
    if (text == null) return null;
    return double.tryParse(text);
  }
}
