import 'package:expogo/data/user/sql_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

/// F5.3.2B1 — normalização de SQL por tokens: tolera só espaço, comentário,
/// caixa de palavras-chave e `IF NOT EXISTS`; nunca aceita esquemas
/// diferentes.
void main() {
  group('equivalências aceitas', () {
    test('espaços, quebras de linha, caixa e IF NOT EXISTS', () {
      expect(
        sameCreateStatement(
          'CREATE TABLE IF NOT EXISTS gastos (\n  id INTEGER PRIMARY KEY '
              'AUTOINCREMENT,\n  v INTEGER NOT NULL CHECK (v > 0)\n)',
          'create table gastos(id integer primary key autoincrement, '
              'v integer not null check(v>0));',
        ),
        isTrue,
      );
    });

    test('comentários de linha e de bloco são descartados', () {
      expect(
        sameCreateStatement(
          'CREATE TABLE t ( -- comentário\n a TEXT /* outro */ )',
          'CREATE TABLE t (a TEXT)',
        ),
        isTrue,
      );
    });
  });

  group('diferenças que mudam o esquema nunca são aceitas', () {
    final pares = <String, (String, String)>{
      'operador composto >= × >': (
        'CREATE TABLE t (v INTEGER CHECK (v >= 0))',
        'CREATE TABLE t (v INTEGER CHECK (v > 0))',
      ),
      '<> × !=': (
        'CREATE TABLE t (v TEXT CHECK (v <> \'x\'))',
        'CREATE TABLE t (v TEXT CHECK (v != \'x\'))',
      ),
      'espaços dentro de literal': (
        "CREATE TABLE t (v TEXT DEFAULT 'a b')",
        "CREATE TABLE t (v TEXT DEFAULT 'a  b')",
      ),
      'caixa dentro de literal': (
        "CREATE TABLE t (v TEXT DEFAULT 'abc')",
        "CREATE TABLE t (v TEXT DEFAULT 'ABC')",
      ),
      'identificador entre aspas × sem aspas': (
        'CREATE TABLE "t" (a TEXT)',
        'CREATE TABLE t (a TEXT)',
      ),
      'caixa dentro de identificador entre aspas': (
        'CREATE TABLE "Tabela" (a TEXT)',
        'CREATE TABLE "tabela" (a TEXT)',
      ),
      'AUTOINCREMENT ausente': (
        'CREATE TABLE t (id INTEGER PRIMARY KEY AUTOINCREMENT)',
        'CREATE TABLE t (id INTEGER PRIMARY KEY)',
      ),
      'CHECK ausente': (
        'CREATE TABLE t (v INTEGER NOT NULL CHECK (v > 0))',
        'CREATE TABLE t (v INTEGER NOT NULL)',
      ),
      'número diferente': (
        'CREATE TABLE t (v INTEGER DEFAULT 0)',
        'CREATE TABLE t (v INTEGER DEFAULT 00)',
      ),
      'WITHOUT ROWID': (
        'CREATE TABLE t (a TEXT PRIMARY KEY)',
        'CREATE TABLE t (a TEXT PRIMARY KEY) WITHOUT ROWID',
      ),
      'FK acrescentada': (
        'CREATE TABLE t (a TEXT)',
        'CREATE TABLE t (a TEXT REFERENCES u(x))',
      ),
      'literal com o texto IF NOT EXISTS não é normalizado': (
        "CREATE TABLE t (a TEXT DEFAULT 'IF NOT EXISTS x')",
        "CREATE TABLE t (a TEXT DEFAULT 'x')",
      ),
    };
    pares.forEach((caso, par) {
      test(caso, () {
        expect(sameCreateStatement(par.$1, par.$2), isFalse);
        expect(sameCreateStatement(par.$2, par.$1), isFalse);
      });
    });
  });

  group('tokens preservados', () {
    test("literal com '' (escape) e identificadores entre aspas", () {
      expect(tokenizeSql("'it''s' \"a\"\"b\" [c d] `e`"), [
        const SqlToken(SqlTokenKind.string, "it's"),
        const SqlToken(SqlTokenKind.quotedIdentifier, 'a"b'),
        const SqlToken(SqlTokenKind.quotedIdentifier, 'c d'),
        const SqlToken(SqlTokenKind.quotedIdentifier, 'e'),
      ]);
    });

    test('operadores compostos são um único token', () {
      expect(
        tokenizeSql('a>=b<>c||d!=e<=f==g<<h>>i').where(
          (t) => t.kind == SqlTokenKind.operator,
        ).map((t) => t.text),
        ['>=', '<>', '||', '!=', '<=', '==', '<<', '>>'],
      );
    });

    test('BLOB, números e palavras sem aspas em maiúsculas', () {
      expect(tokenizeSql("x'0aFf' 1.5e3 .5 abc_1"), [
        const SqlToken(SqlTokenKind.blob, '0AFF'),
        const SqlToken(SqlTokenKind.number, '1.5e3'),
        const SqlToken(SqlTokenKind.number, '.5'),
        const SqlToken(SqlTokenKind.word, 'ABC_1'),
      ]);
    });
  });

  group('construções inseguras lançam (o chamador recusa)', () {
    for (final sql in [
      "CREATE TABLE t (a TEXT DEFAULT 'sem fim)",
      'CREATE TABLE "t (a TEXT)',
      'CREATE TABLE [t (a TEXT)',
      'CREATE TABLE t (a TEXT) /* sem fim',
      "CREATE TABLE t (a BLOB DEFAULT x'0')",
      'CREATE TABLE t (a TEXT) ?',
    ]) {
      test(sql, () {
        expect(
          () => normalizedCreateTokens(sql),
          throwsA(isA<SqlTokenizeException>()),
        );
      });
    }
  });
}
