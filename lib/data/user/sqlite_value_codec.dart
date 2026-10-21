/// Funções **puras** de reconstrução tipada de valores do S0 e de
/// serialização canônica de `S0.app` (F5.3.2B2.2b-2).
///
/// Sem IO, sem SQLite, sem relógio, sem estado global. Opera diretamente
/// sobre os modelos da B1 ([SnapshotValue], [AppSnapshot]) sem alterá-los.
///
/// A fidelidade **depois** de um `INSERT` (afinidade de coluna, bytes de
/// TEXT, `rowid`, `sqlite_sequence`) não é verificada aqui: é da B2.2b-3.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'user_database_snapshot.dart';

// ---------------------------------------------------------------------------
// Reconstrução tipada
// ---------------------------------------------------------------------------

/// Valor SQLite reconstruído: conjunto fechado e imutável.
///
/// Bijeção com os tipos de `typeof()`: `null` ↔ [SqliteNull], `int` ↔
/// [SqliteInteger], `double` ↔ [SqliteReal], `String` ↔ [SqliteText],
/// `Uint8List` ↔ [SqliteBlob].
sealed class SqliteValue {
  const SqliteValue();

  /// `'null' | 'integer' | 'real' | 'text' | 'blob'` — como `typeof()`.
  String get sqliteType;

  /// Valor para um parâmetro do sqflite (`null`, `int`, `double`, `String`
  /// ou um `Uint8List` **novo** a cada chamada, no caso do BLOB).
  Object? get argument;
}

final class SqliteNull extends SqliteValue {
  const SqliteNull();

  @override
  String get sqliteType => 'null';

  @override
  Object? get argument => null;
}

final class SqliteInteger extends SqliteValue {
  /// Inteiro assinado de 64 bits (o `int` do Dart nativo).
  final int value;
  const SqliteInteger(this.value);

  @override
  String get sqliteType => 'integer';

  @override
  Object? get argument => value;
}

final class SqliteReal extends SqliteValue {
  final double value;
  const SqliteReal(this.value);

  @override
  String get sqliteType => 'real';

  @override
  Object? get argument => value;
}

final class SqliteText extends SqliteValue {
  final String value;
  const SqliteText(this.value);

  @override
  String get sqliteType => 'text';

  @override
  Object? get argument => value;
}

final class SqliteBlob extends SqliteValue {
  final Uint8List _bytes;

  /// Copia [bytes]: nenhuma estrutura é compartilhada com quem chamou.
  SqliteBlob(List<int> bytes) : _bytes = Uint8List.fromList(bytes);

  int get length => _bytes.length;

  /// Cópia nova dos bytes.
  Uint8List get bytes => Uint8List.fromList(_bytes);

  @override
  String get sqliteType => 'blob';

  @override
  Object? get argument => Uint8List.fromList(_bytes);
}

/// Motivo de uma reconstrução recusada.
enum SqliteValueRejection {
  /// `sqliteType` fora de `null/integer/real/text/blob`.
  tipoDesconhecido,

  /// Tipo não nulo com `canonical == null`.
  canonicoAusente,

  /// Tipo `null` com `canonical != null` (inclusive `''` e `'null'`).
  canonicoInesperado,

  /// Texto que não tem a forma do tipo (BLOB não hexadecimal, REAL não
  /// numérico, INTEGER com caracteres inválidos).
  formatoInvalido,

  /// INTEGER fora de −2⁶³ … 2⁶³−1.
  foraDaFaixa,

  /// Forma aceita pelo tipo, mas diferente da forma canônica que a B1
  /// produz (`+1`, `01`, `1E+21`, BLOB em maiúsculas…).
  naoCanonico,

  /// Valor que o SQLite não guarda como o tipo declarado (`NaN` em REAL).
  naoArmazenavel,
}

/// A reconstrução foi recusada; nenhum valor aproximado é devolvido.
class SqliteValueReconstructionException implements Exception {
  final SqliteValueRejection reason;
  final String sqliteType;
  final String? canonical;

  const SqliteValueReconstructionException(
    this.reason,
    this.sqliteType,
    this.canonical,
  );

  @override
  String toString() =>
      'SqliteValueReconstructionException(${reason.name}, $sqliteType, '
      '${canonical == null ? 'null' : '"$canonical"'})';
}

final RegExp _integerCanonical = RegExp(r'^(0|-?[1-9][0-9]*)$');
final RegExp _blobCanonical = RegExp(r'^(?:[0-9a-f]{2})*$');

/// Reconstrói o valor tipado de [v] (um valor do S0 da B1).
///
/// Estrita e pura: aceita só a forma canônica que a B1 produz e garante
/// `canonicalOfSqliteValue(reconstructSqliteValue(v)) == v.canonical`.
/// Qualquer outra entrada lança [SqliteValueReconstructionException].
///
/// - **INTEGER:** decimal canônico (`0` ou `-?[1-9][0-9]*`, sem `+`, sem
///   zeros à esquerda, sem `-0`), dentro de 64 bits; lido com `int.parse`,
///   **sem passar por `double`**.
/// - **REAL:** `double.parse` cujo `toString()` reproduz exatamente o texto
///   (forma curta do Dart, que garante ida e volta). `-0.0`, subnormais,
///   extremos e `±Infinity` são aceitos; `NaN` é recusado (o SQLite não o
///   guarda como REAL).
/// - **TEXT:** o próprio texto, sem coerção (`''` e `'null'` são TEXT).
/// - **BLOB:** hexadecimal minúsculo de comprimento par (vazio permitido).
/// - **NULL:** só com `canonical == null`.
SqliteValue reconstructSqliteValue(SnapshotValue v) {
  final type = v.sqliteType;
  final c = v.canonical;
  Never reject(SqliteValueRejection r) =>
      throw SqliteValueReconstructionException(r, type, c);

  switch (type) {
    case 'null':
      if (c != null) reject(SqliteValueRejection.canonicoInesperado);
      return const SqliteNull();

    case 'integer':
      if (c == null) reject(SqliteValueRejection.canonicoAusente);
      if (!_integerCanonical.hasMatch(c)) {
        reject(
          RegExp(r'^[+-]?[0-9]+$').hasMatch(c)
              ? SqliteValueRejection.naoCanonico
              : SqliteValueRejection.formatoInvalido,
        );
      }
      final value = int.tryParse(c);
      // Com o formato já conferido, a única falha possível é estouro.
      if (value == null) reject(SqliteValueRejection.foraDaFaixa);
      if (value.toString() != c) reject(SqliteValueRejection.foraDaFaixa);
      return SqliteInteger(value);

    case 'real':
      if (c == null) reject(SqliteValueRejection.canonicoAusente);
      if (c == 'NaN') reject(SqliteValueRejection.naoArmazenavel);
      final value = double.tryParse(c);
      if (value == null) reject(SqliteValueRejection.formatoInvalido);
      if (value.isNaN) reject(SqliteValueRejection.naoArmazenavel);
      if (value.toString() != c) reject(SqliteValueRejection.naoCanonico);
      return SqliteReal(value);

    case 'text':
      if (c == null) reject(SqliteValueRejection.canonicoAusente);
      return SqliteText(c);

    case 'blob':
      if (c == null) reject(SqliteValueRejection.canonicoAusente);
      if (!_blobCanonical.hasMatch(c)) {
        reject(
          RegExp(r'^[0-9a-fA-F]*$').hasMatch(c) && c.length.isEven
              ? SqliteValueRejection.naoCanonico
              : SqliteValueRejection.formatoInvalido,
        );
      }
      final bytes = Uint8List(c.length ~/ 2);
      for (var i = 0; i < bytes.length; i++) {
        bytes[i] = int.parse(c.substring(2 * i, 2 * i + 2), radix: 16);
      }
      return SqliteBlob(bytes);

    default:
      reject(SqliteValueRejection.tipoDesconhecido);
  }
}

/// Forma canônica de [v], **idêntica** à que o S0 da B1 produz
/// (`UserDatabaseSnapshot._canonical`): `null`; `int`/`double` por
/// `toString()`; o próprio texto; BLOB em hexadecimal minúsculo, 2 dígitos
/// por byte.
String? canonicalOfSqliteValue(SqliteValue v) => switch (v) {
  SqliteNull() => null,
  SqliteInteger(:final value) => value.toString(),
  SqliteReal(:final value) => value.toString(),
  SqliteText(:final value) => value,
  SqliteBlob() =>
    v._bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
};

// ---------------------------------------------------------------------------
// Serialização canônica de S0.app
// ---------------------------------------------------------------------------

/// Identificador do formato canônico.
const String s0AppCanonicalFormat = 'expogo-s0app-canonical';

/// Versão do formato canônico.
const String s0AppCanonicalVersion = '1';

/// A serialização foi recusada: algum valor do S0 não é reconstruível.
class S0CanonicalEncodingException implements Exception {
  final String message;
  final Object? cause;

  const S0CanonicalEncodingException(this.message, [this.cause]);

  @override
  String toString() =>
      'S0CanonicalEncodingException: $message'
      '${cause == null ? '' : ' ($cause)'}';
}

/// Serializa [app] num documento canônico, determinístico e versionado
/// (`expogo-s0app-canonical`, versão `1`).
///
/// É o **resumo lógico** do conteúdo — não é hash de arquivo nem selo.
///
/// ## Formato
///
/// Primitiva: `S(x) = <n>:<bytes>`, com `bytes = utf8.encode(x)` e `n` o
/// número de **bytes** em decimal. Toda sequência tem contagem explícita e
/// os marcadores são um único byte ASCII: o documento é livre de prefixos,
/// sem delimitador que um nome ou valor possa imitar.
///
/// ```
/// DOC   = S(formato) S(versão) S(userVersion)
///         S(nº de objetos) { S(chave) ( "N" | "V" S(sql) ) }*
///         S(nº de tabelas) { S(tabela) S(nº de linhas)
///             { S(rowid) S(nº de colunas) { S(coluna) VALOR }* }* }*
/// VALOR = "n" | "i" S(c) | "r" S(c) | "t" S(c) | "b" S(c)
/// ```
///
/// - Chaves do esquema, tabelas e colunas: ordem lexicográfica dos **bytes
///   UTF-8** (não o `compareTo` do Dart, que compara unidades UTF-16).
///   `rowid`: ordem numérica com sinal.
/// - A chave do esquema do S0 (`tipo:nome:tabela`) é tratada como **opaca**.
/// - Entram `userVersion`, o esquema normalizado do S0 e **todas** as linhas
///   de todas as tabelas de `rows` (inclusive `sqlite_sequence`). Não entram
///   a plataforma (tolerada por desenho na B1) nem o SQL original do
///   catálogo (comparado à parte).
/// - Cada valor é validado com [reconstructSqliteValue]; um valor inválido
///   lança [S0CanonicalEncodingException], sem documento parcial.
/// - **UTF-16 estrito:** todo campo textual (chaves e SQL do esquema, nomes
///   de tabelas e colunas, valores TEXT) precisa ser UTF-16 bem formado.
///   Um substituto alto ou baixo não pareado lança
///   [S0CanonicalEncodingException] — nunca é trocado em silêncio por
///   `U+FFFD`, o que faria strings distintas (`'\uD800'` e `'�'`)
///   gerarem os mesmos bytes. Pares válidos e o `U+FFFD` legítimo são
///   aceitos. A validação de **todos** os campos acontece antes de qualquer
///   ordenação ou codificação.
Uint8List encodeS0AppCanonical(AppSnapshot app) {
  _validateAllText(app);

  final out = BytesBuilder(copy: false);

  void s(String x) {
    final bytes = _strictUtf8(x, 'campo serializado');
    out
      ..add(ascii.encode('${bytes.length}:'))
      ..add(bytes);
  }

  void tag(String t) => out.add(ascii.encode(t));

  s(s0AppCanonicalFormat);
  s(s0AppCanonicalVersion);
  s(app.userVersion.toString());

  final keys = _sortedUtf8(app.schema.keys);
  s(keys.length.toString());
  for (final key in keys) {
    s(key);
    final sql = app.schema[key];
    if (sql == null) {
      tag('N');
    } else {
      tag('V');
      s(sql);
    }
  }

  final tables = _sortedUtf8(app.rows.keys);
  s(tables.length.toString());
  for (final table in tables) {
    s(table);
    final rows = app.rows[table]!;
    final rowids = rows.keys.toList()..sort();
    s(rowids.length.toString());
    for (final rowid in rowids) {
      s(rowid.toString());
      final row = rows[rowid]!;
      final columns = _sortedUtf8(row.keys);
      s(columns.length.toString());
      for (final column in columns) {
        s(column);
        final value = row[column]!;
        try {
          reconstructSqliteValue(value);
        } on SqliteValueReconstructionException catch (e) {
          throw S0CanonicalEncodingException(
            'valor inválido em "$table", rowid $rowid, coluna "$column"',
            e,
          );
        }
        final c = value.canonical;
        switch (value.sqliteType) {
          case 'null':
            tag('n');
          case 'integer':
            tag('i');
            s(c!);
          case 'real':
            tag('r');
            s(c!);
          case 'text':
            tag('t');
            s(c!);
          case 'blob':
            tag('b');
            s(c!);
        }
      }
    }
  }
  return out.takeBytes();
}

/// Posição do primeiro substituto não pareado em [s], ou `null` se [s] é
/// UTF-16 bem formado.
int? _firstUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF) {
      // Alto: precisa ser seguido de um baixo.
      if (i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        i++;
        continue;
      }
      return i;
    }
    if (u >= 0xDC00 && u <= 0xDFFF) return i; // baixo sem alto antes
  }
  return null;
}

/// Lança [S0CanonicalEncodingException] se [s] não for UTF-16 bem formado.
void _requireWellFormed(String s, String where) {
  final at = _firstUnpairedSurrogate(s);
  if (at != null) {
    throw S0CanonicalEncodingException(
      'UTF-16 malformado em $where: substituto não pareado '
      '0x${s.codeUnitAt(at).toRadixString(16).toUpperCase()} na posição $at',
    );
  }
}

/// UTF-8 de [s], **só** depois de confirmar que é UTF-16 bem formado (o
/// `utf8.encode` do Dart trocaria um substituto isolado por `U+FFFD`).
List<int> _strictUtf8(String s, String where) {
  _requireWellFormed(s, where);
  return utf8.encode(s);
}

/// Valida **todos** os campos textuais de [app] antes de qualquer ordenação
/// ou codificação, com o contexto de cada um.
void _validateAllText(AppSnapshot app) {
  for (final entry in app.schema.entries) {
    _requireWellFormed(entry.key, 'chave do esquema "${entry.key}"');
    final sql = entry.value;
    if (sql != null) {
      _requireWellFormed(sql, 'SQL do objeto "${entry.key}"');
    }
  }
  for (final table in app.rows.entries) {
    _requireWellFormed(table.key, 'nome da tabela "${table.key}"');
    for (final row in table.value.entries) {
      for (final cell in row.value.entries) {
        _requireWellFormed(
          cell.key,
          'nome da coluna "${cell.key}" ("${table.key}", rowid ${row.key})',
        );
        final value = cell.value;
        final c = value.canonical;
        if (value.sqliteType == 'text' && c != null) {
          _requireWellFormed(
            c,
            'valor TEXT em "${table.key}", rowid ${row.key}, '
            'coluna "${cell.key}"',
          );
        }
      }
    }
  }
}

/// Ordena por bytes UTF-8 (lexicográfico; prefixo antes do mais longo). Só
/// recebe strings já validadas; a codificação estrita é defesa adicional.
List<String> _sortedUtf8(Iterable<String> values) {
  final encoded = [
    for (final v in values) (v, _strictUtf8(v, 'campo ordenado')),
  ];
  encoded.sort((a, b) => _compareBytes(a.$2, b.$2));
  return [for (final e in encoded) e.$1];
}

int _compareBytes(List<int> a, List<int> b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final d = a[i] - b[i];
    if (d != 0) return d;
  }
  return a.length - b.length;
}
