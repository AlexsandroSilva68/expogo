import 'package:sqflite/sqflite.dart';

/// Bytes **originais** das células TEXT de um banco, como o SQLite os guarda
/// (F5.3.2B2.2b-3).
///
/// Profundamente imutável. Só células cujo `typeof()` é `text` aparecem.
class TextBytesCapture {
  /// `PRAGMA encoding` do banco (`UTF-8`, `UTF-16le`, `UTF-16be`).
  final String encoding;

  /// Tabela → rowid → coluna → `hex(CAST(coluna AS BLOB))` (maiúsculas, como
  /// o `hex()` do SQLite devolve; `''` para TEXT vazio).
  final Map<String, Map<int, Map<String, String>>> cells;

  const TextBytesCapture._(this.encoding, this.cells);

  /// Cópia profundamente imutável de [cells] (por exemplo, a expectativa
  /// derivada do S0 que é comparada com a captura real).
  factory TextBytesCapture.fromCells(
    String encoding,
    Map<String, Map<int, Map<String, String>>> cells,
  ) => TextBytesCapture._(
    encoding,
    Map.unmodifiable({
      for (final t in cells.entries)
        t.key: Map<int, Map<String, String>>.unmodifiable({
          for (final r in t.value.entries)
            r.key: Map<String, String>.unmodifiable(r.value),
        }),
    }),
  );

  /// Igualdade completa: codificação e o mesmo conjunto de células com os
  /// mesmos bytes, nos dois sentidos.
  bool sameAs(TextBytesCapture other) {
    if (encoding != other.encoding) return false;
    if (cells.length != other.cells.length) return false;
    for (final t in cells.entries) {
      final o = other.cells[t.key];
      if (o == null || o.length != t.value.length) return false;
      for (final r in t.value.entries) {
        final or = o[r.key];
        if (or == null || or.length != r.value.length) return false;
        for (final c in r.value.entries) {
          if (or[c.key] != c.value) return false;
        }
      }
    }
    return true;
  }
}

/// A captura falhou; nenhum resultado parcial é devolvido.
class TextBytesCaptureException implements Exception {
  final String message;
  final Object? cause;

  const TextBytesCaptureException(this.message, [this.cause]);

  @override
  String toString() =>
      'TextBytesCaptureException: $message${cause == null ? '' : ' ($cause)'}';
}

/// Captura **somente leitura** dos bytes originais de TEXT (F5.3.2B2.2b-3).
///
/// Recebe um [DatabaseExecutor] do chamador e não abre, fecha nem possui
/// conexões. Só executa `SELECT` e `PRAGMA` de leitura. Identifica cada
/// célula por tabela, `rowid` (lido por um nome interno que nenhuma coluna
/// declarada esconde) e coluna.
class SqliteTextBytesCapture {
  const SqliteTextBytesCapture();

  static const List<String> _internalRowidNames = ['rowid', '_rowid_', 'oid'];

  Future<TextBytesCapture> capture(
    DatabaseExecutor db, {
    required Iterable<String> tables,
  }) async {
    try {
      final encoding =
          (await db.rawQuery('PRAGMA encoding')).single.values.single;
      if (encoding is! String) {
        throw const TextBytesCaptureException('PRAGMA encoding inesperado');
      }
      final cells = <String, Map<int, Map<String, String>>>{};
      for (final table in tables) {
        cells[table] = await _captureTable(db, table);
      }
      return TextBytesCapture.fromCells(encoding, cells);
    } on TextBytesCaptureException {
      rethrow;
    } catch (e) {
      throw TextBytesCaptureException('leitura dos bytes de TEXT falhou', e);
    }
  }

  Future<Map<int, Map<String, String>>> _captureTable(
    DatabaseExecutor db,
    String table,
  ) async {
    final quoted = _quote(table);
    final columns = [
      for (final c in await db.rawQuery('PRAGMA table_info($quoted)'))
        c['name'] as String,
    ];
    if (columns.isEmpty) {
      throw TextBytesCaptureException('tabela "$table" inexistente ou vazia');
    }
    final declared = {for (final c in columns) c.toLowerCase()};
    final rowidName = _internalRowidNames
        .where((n) => !declared.contains(n))
        .firstOrNull;
    if (rowidName == null) {
      throw TextBytesCaptureException(
        'rowid interno de "$table" escondido por colunas declaradas',
      );
    }
    final select = [
      '$rowidName AS "__rowid"',
      for (var k = 0; k < columns.length; k++)
        "CASE WHEN typeof(${_quote(columns[k])}) = 'text' "
            'THEN hex(CAST(${_quote(columns[k])} AS BLOB)) END AS "__h$k"',
    ].join(', ');
    final rows = await db.rawQuery(
      'SELECT $select FROM $quoted ORDER BY $rowidName',
    );
    final count = (await db.rawQuery(
      'SELECT count(*) AS n FROM $quoted',
    )).single['n'];
    if (count != rows.length) {
      throw TextBytesCaptureException(
        'linhas lidas (${rows.length}) diferentes de count(*) ($count) em '
        '"$table"',
      );
    }
    final out = <int, Map<String, String>>{};
    for (final r in rows) {
      final id = r['__rowid'];
      if (id is! int) {
        throw TextBytesCaptureException('rowid não inteiro em "$table": $id');
      }
      if (out.containsKey(id)) {
        throw TextBytesCaptureException('rowid repetido em "$table": $id');
      }
      final cellsOfRow = <String, String>{};
      for (var k = 0; k < columns.length; k++) {
        final hex = r['__h$k'];
        if (hex == null) continue;
        if (hex is! String) {
          throw TextBytesCaptureException('hex inesperado em "$table": $hex');
        }
        cellsOfRow[columns[k]] = hex;
      }
      out[id] = cellsOfRow;
    }
    return out;
  }

  static String _quote(String identifier) =>
      '"${identifier.replaceAll('"', '""')}"';
}
