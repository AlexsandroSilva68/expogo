import 'package:csv/csv.dart';

import 'base_espacial_parse_error.dart';
import 'base_espacial_rows.dart';
import 'base_espacial_types.dart';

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
