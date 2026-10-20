/// Analisador léxico de SQL para **comparação estrutural** de esquemas
/// (F5.3.2B1).
///
/// Não interpreta SQL: só separa o texto em tokens para que duas instruções
/// `CREATE` possam ser comparadas sem depender de espaços, quebras de linha,
/// comentários ou caixa das palavras-chave, e **sem** confundir o que muda o
/// significado:
///
/// - literais de texto (`'a b'` ≠ `'a  b'`; `''` é escape de aspas);
/// - identificadores entre aspas (`"x"`, `[x]`, `` `x` ``), comparados
///   exatamente e distintos de um identificador sem aspas;
/// - números e operadores compostos (`>=` ≠ `>`; `<>` ≠ `!=`).
///
/// Comentários (`--` e `/* */`) são descartados. Um literal, identificador ou
/// comentário não terminado lança [SqlTokenizeException]: o chamador deve
/// tratar a estrutura como não validável, nunca como equivalente.
library;

/// Tipo de token, parte da identidade na comparação.
enum SqlTokenKind {
  /// Palavra-chave ou identificador sem aspas (comparado sem caixa).
  word,

  /// Identificador entre aspas duplas, colchetes ou crases (exato).
  quotedIdentifier,

  /// Literal de texto entre aspas simples (exato, já sem o escape `''`).
  string,

  /// Literal numérico (texto exato).
  number,

  /// Literal BLOB `X'..'` (exato, hexadecimal em maiúsculas).
  blob,

  /// Operador ou pontuação.
  operator,
}

/// Um token normalizado.
class SqlToken {
  final SqlTokenKind kind;

  /// Texto normalizado: maiúsculas para [SqlTokenKind.word] e
  /// [SqlTokenKind.blob]; exato para os demais.
  final String text;

  const SqlToken(this.kind, this.text);

  @override
  bool operator ==(Object other) =>
      other is SqlToken && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => switch (kind) {
    SqlTokenKind.word => text,
    SqlTokenKind.quotedIdentifier => '"${text.replaceAll('"', '""')}"',
    SqlTokenKind.string => "'${text.replaceAll("'", "''")}'",
    SqlTokenKind.number => text,
    SqlTokenKind.blob => "X'$text'",
    SqlTokenKind.operator => text,
  };
}

/// O texto não pôde ser separado em tokens com segurança.
class SqlTokenizeException implements Exception {
  final String message;
  final int offset;

  const SqlTokenizeException(this.message, this.offset);

  @override
  String toString() => 'SqlTokenizeException($offset): $message';
}

/// Operadores com mais de um caractere, testados antes dos de um caractere.
const List<String> _multiCharOperators = [
  '||',
  '<<',
  '>>',
  '<=',
  '>=',
  '==',
  '!=',
  '<>',
];

const String _singleCharOperators = '(),;+-*/%<>=&|~.';

/// Separa [sql] em tokens. Lança [SqlTokenizeException] em qualquer
/// construção não terminada ou caractere não reconhecido.
List<SqlToken> tokenizeSql(String sql) {
  final tokens = <SqlToken>[];
  var i = 0;
  final n = sql.length;

  bool isWordStart(int c) =>
      (c >= 0x41 && c <= 0x5A) || // A-Z
      (c >= 0x61 && c <= 0x7A) || // a-z
      c == 0x5F || // _
      c > 0x7F; // letras não ASCII, como o SQLite aceita
  bool isWordPart(int c) => isWordStart(c) || (c >= 0x30 && c <= 0x39) || c == 0x24;
  bool isDigit(int c) => c >= 0x30 && c <= 0x39;

  String readQuoted(String close, int start, String what) {
    final buffer = StringBuffer();
    var j = start + 1;
    while (true) {
      if (j >= n) {
        throw SqlTokenizeException('$what não terminado', start);
      }
      final ch = sql[j];
      if (ch == close) {
        // Fechamento dobrado é escape (exceto em colchetes).
        if (close != ']' && j + 1 < n && sql[j + 1] == close) {
          buffer.write(close);
          j += 2;
          continue;
        }
        i = j + 1;
        return buffer.toString();
      }
      buffer.write(ch);
      j++;
    }
  }

  while (i < n) {
    final c = sql.codeUnitAt(i);
    final ch = sql[i];

    // Espaços só separam tokens.
    if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == '\f') {
      i++;
      continue;
    }

    // Comentário de linha.
    if (sql.startsWith('--', i)) {
      final end = sql.indexOf('\n', i);
      i = end == -1 ? n : end + 1;
      continue;
    }

    // Comentário de bloco.
    if (sql.startsWith('/*', i)) {
      final end = sql.indexOf('*/', i + 2);
      if (end == -1) {
        throw SqlTokenizeException('comentário não terminado', i);
      }
      i = end + 2;
      continue;
    }

    // BLOB X'..'.
    if ((ch == 'x' || ch == 'X') && i + 1 < n && sql[i + 1] == "'") {
      final start = i;
      i++;
      final hex = readQuoted("'", i, 'literal BLOB');
      if (!RegExp(r'^[0-9A-Fa-f]*$').hasMatch(hex) || hex.length.isOdd) {
        throw SqlTokenizeException('literal BLOB inválido', start);
      }
      tokens.add(SqlToken(SqlTokenKind.blob, hex.toUpperCase()));
      continue;
    }

    if (ch == "'") {
      tokens.add(SqlToken(SqlTokenKind.string, readQuoted("'", i, 'literal')));
      continue;
    }
    if (ch == '"') {
      tokens.add(
        SqlToken(SqlTokenKind.quotedIdentifier, readQuoted('"', i, 'identificador')),
      );
      continue;
    }
    if (ch == '`') {
      tokens.add(
        SqlToken(SqlTokenKind.quotedIdentifier, readQuoted('`', i, 'identificador')),
      );
      continue;
    }
    if (ch == '[') {
      tokens.add(
        SqlToken(SqlTokenKind.quotedIdentifier, readQuoted(']', i, 'identificador')),
      );
      continue;
    }

    // Número: dígitos, parte decimal e expoente opcionais; ou .5.
    if (isDigit(c) || (ch == '.' && i + 1 < n && isDigit(sql.codeUnitAt(i + 1)))) {
      final match = RegExp(
        r'(0[xX][0-9A-Fa-f]+|[0-9]*\.?[0-9]+([eE][+-]?[0-9]+)?|[0-9]+\.)',
      ).matchAsPrefix(sql, i);
      if (match == null) {
        throw SqlTokenizeException('número inválido', i);
      }
      tokens.add(SqlToken(SqlTokenKind.number, match.group(0)!));
      i = match.end;
      continue;
    }

    if (isWordStart(c)) {
      var j = i + 1;
      while (j < n && isWordPart(sql.codeUnitAt(j))) {
        j++;
      }
      tokens.add(SqlToken(SqlTokenKind.word, sql.substring(i, j).toUpperCase()));
      i = j;
      continue;
    }

    final multi = _multiCharOperators.where((op) => sql.startsWith(op, i));
    if (multi.isNotEmpty) {
      tokens.add(SqlToken(SqlTokenKind.operator, multi.first));
      i += multi.first.length;
      continue;
    }
    if (_singleCharOperators.contains(ch)) {
      tokens.add(SqlToken(SqlTokenKind.operator, ch));
      i++;
      continue;
    }

    throw SqlTokenizeException('caractere não reconhecido: "$ch"', i);
  }
  return tokens;
}

/// Tokens de uma instrução `CREATE`, prontos para comparação estrutural.
///
/// Única normalização além da léxica: remove `IF NOT EXISTS` logo após
/// `CREATE [TEMP|TEMPORARY] {TABLE|INDEX|VIEW|TRIGGER}`, porque o SQLite pode
/// guardar a instrução com ou sem essa cláusula e ela não muda o esquema.
/// Um `;` final também é descartado.
List<SqlToken> normalizedCreateTokens(String sql) {
  final tokens = tokenizeSql(sql);
  if (tokens.isNotEmpty &&
      tokens.last == const SqlToken(SqlTokenKind.operator, ';')) {
    tokens.removeLast();
  }
  const ifToken = SqlToken(SqlTokenKind.word, 'IF');
  const notToken = SqlToken(SqlTokenKind.word, 'NOT');
  const existsToken = SqlToken(SqlTokenKind.word, 'EXISTS');
  for (var k = 0; k + 2 < tokens.length && k < 5; k++) {
    if (tokens[k] == ifToken &&
        tokens[k + 1] == notToken &&
        tokens[k + 2] == existsToken) {
      tokens.removeRange(k, k + 3);
      break;
    }
  }
  return tokens;
}

/// Compara duas instruções `CREATE` pelos tokens normalizados.
bool sameCreateStatement(String a, String b) {
  final ta = normalizedCreateTokens(a);
  final tb = normalizedCreateTokens(b);
  if (ta.length != tb.length) return false;
  for (var k = 0; k < ta.length; k++) {
    if (ta[k] != tb[k]) return false;
  }
  return true;
}
