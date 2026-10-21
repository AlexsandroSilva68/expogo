import 'package:sqflite/sqflite.dart';

/// Um objeto do catálogo do SQLite (`sqlite_master`), **exatamente** como foi
/// observado (F5.3.2B2.2b-1).
///
/// Todos os campos são imutáveis (`String`, `int`, `null`).
class SqliteCatalogEntry {
  /// `rowid` da linha em `sqlite_master` — o critério da ordem observada.
  final int schemaRowid;

  /// `table`, `index`, `view` ou `trigger`, sem conversão.
  final String type;
  final String name;
  final String tblName;

  /// Texto **original** devolvido pelo SQLite, sem nenhuma normalização
  /// (caixa, aspas, espaços, quebras de linha e comentários preservados).
  /// `null` é um valor legítimo — por exemplo, nos índices automáticos das
  /// PKs (`sqlite_autoindex_*`) —, não um erro.
  final String? sql;

  const SqliteCatalogEntry({
    required this.schemaRowid,
    required this.type,
    required this.name,
    required this.tblName,
    required this.sql,
  });

  @override
  bool operator ==(Object other) =>
      other is SqliteCatalogEntry &&
      other.schemaRowid == schemaRowid &&
      other.type == type &&
      other.name == name &&
      other.tblName == tblName &&
      other.sql == sql;

  @override
  int get hashCode => Object.hash(schemaRowid, type, name, tblName, sql);

  @override
  String toString() =>
      'SqliteCatalogEntry($schemaRowid, $type, $name, $tblName, $sql)';
}

/// Catálogo observado: as entradas de `sqlite_master` na ordem
/// [orderCriterion].
///
/// **Profundamente imutável:** a lista é uma cópia não modificável e cada
/// entrada só tem campos imutáveis.
///
/// É **só uma observação** de um instante:
///
/// - não é um snapshot transacional;
/// - a ordem **não** é a ordem histórica de criação (é o `rowid` atual de
///   `sqlite_master`, que pode ser reaproveitado depois de um `DROP`);
/// - não prova integridade nem recuperabilidade;
/// - nem toda entrada é executável: `sql` pode ser `null` (índices
///   automáticos), e objetos internos como `sqlite_sequence` não podem ser
///   recriados com o próprio SQL.
class SqliteCatalog {
  final List<SqliteCatalogEntry> entries;

  const SqliteCatalog._(this.entries);

  /// Critério explícito e determinístico da ordem de [entries].
  static const String orderCriterion =
      'rowid de sqlite_master, crescente (ordem observada; não é a ordem '
      'histórica de criação)';

  /// Entradas de um tipo (`table`, `index`, `view`, `trigger`), na mesma
  /// ordem. Devolve uma lista não modificável.
  List<SqliteCatalogEntry> ofType(String type) =>
      List<SqliteCatalogEntry>.unmodifiable(entries.where((e) => e.type == type));

  /// A entrada de nome [name] (comparação exata), ou `null`.
  SqliteCatalogEntry? byName(String name) {
    for (final e in entries) {
      if (e.name == name) return e;
    }
    return null;
  }
}

/// A captura falhou; **nenhum** catálogo — nem parcial — é devolvido.
class SqliteCatalogCaptureException implements Exception {
  final String message;
  final Object? cause;

  const SqliteCatalogCaptureException(this.message, [this.cause]);

  @override
  String toString() =>
      'SqliteCatalogCaptureException: $message'
      '${cause == null ? '' : ' ($cause)'}';
}

/// Captura **somente leitura** do catálogo do SQLite (F5.3.2B2.2b-1).
///
/// Ferramenta de observação, inerte:
///
/// - recebe um [DatabaseExecutor] do chamador e **não** abre, fecha nem
///   possui conexões;
/// - executa **uma única** consulta de leitura em `sqlite_master` (nome
///   aceito em todas as versões do SQLite, inclusive a do Android 7; o
///   apelido `sqlite_schema` só existe a partir do 3.33);
/// - **nunca** executa o SQL capturado;
/// - preserva o texto devolvido pelo SQLite sem normalização;
/// - em qualquer erro de consulta ou linha inesperada, lança
///   [SqliteCatalogCaptureException] sem devolver dados parciais.
class SqliteCatalogCapture {
  const SqliteCatalogCapture();

  /// A consulta usada — a única que o componente executa.
  static const String query =
      'SELECT rowid AS schema_rowid, type, name, tbl_name, sql '
      'FROM sqlite_master ORDER BY rowid';

  Future<SqliteCatalog> capture(DatabaseExecutor db) async {
    final List<Map<String, Object?>> rows;
    try {
      rows = await db.rawQuery(query);
    } catch (e) {
      throw SqliteCatalogCaptureException('consulta ao catálogo falhou', e);
    }

    final entries = <SqliteCatalogEntry>[];
    final seenRowids = <int>{};
    int? previous;
    for (final r in rows) {
      final rowid = r['schema_rowid'];
      final type = r['type'];
      final name = r['name'];
      final tblName = r['tbl_name'];
      final sql = r['sql'];
      if (rowid is! int ||
          type is! String ||
          name is! String ||
          tblName is! String ||
          (sql != null && sql is! String)) {
        throw SqliteCatalogCaptureException('linha inesperada do catálogo: $r');
      }
      if (!seenRowids.add(rowid)) {
        throw SqliteCatalogCaptureException(
          'rowid repetido no catálogo: $rowid',
        );
      }
      if (previous != null && rowid < previous) {
        throw SqliteCatalogCaptureException(
          'catálogo fora da ordem pedida: $previous → $rowid',
        );
      }
      previous = rowid;
      entries.add(
        SqliteCatalogEntry(
          schemaRowid: rowid,
          type: type,
          name: name,
          tblName: tblName,
          sql: sql as String?,
        ),
      );
    }
    return SqliteCatalog._(List<SqliteCatalogEntry>.unmodifiable(entries));
  }
}
