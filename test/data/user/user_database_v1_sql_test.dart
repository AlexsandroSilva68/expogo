import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/core/fair_edition.dart';
import 'package:expogo/data/user/user_database_v1_sql.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Cópia independente do gerador das sondas N16/H8 (`sql.dart`, SHA-256
/// 6a34d740…961d). Só existe aqui: o código do app usa o texto literal.
String _edicaoValida(String x) => 'typeof($x) = \'text\'\n'
    '      AND instr($x, char(0)) = 0\n'
    '      AND length($x) BETWEEN 1 AND 64\n'
    '      AND $x NOT GLOB \'*[^a-z0-9-]*\'\n'
    '      AND $x NOT GLOB \'-*\'\n'
    '      AND $x NOT GLOB \'*-\'\n'
    '      AND $x NOT GLOB \'*--*\'';

String _condicaoGastos() => """
      ${_edicaoValida('NEW.edition_id')}
      AND typeof(NEW.descricao) = 'text'
      AND (NEW.id_expositor IS NULL OR typeof(NEW.id_expositor) = 'text')
      AND (NEW.nome_expositor IS NULL OR typeof(NEW.nome_expositor) = 'text')
      AND typeof(NEW.valor_centavos) = 'integer'
      AND NEW.valor_centavos > 0
      AND typeof(NEW.criado_em) = 'integer'""";

String _gatilho(String nome, String evento) => '''
CREATE TRIGGER $nome AFTER $evento ON gastos
WHEN coalesce(
${_condicaoGastos()}, 0) = 0
BEGIN SELECT RAISE(ABORT, 'gastos: registro invalido'); END''';

/// SHA-256 de `criacaoNova().join('\n;\n')` nas sondas (4065 bytes).
const _sha256DdlDasSondas =
    '30777e36687ab991e703b01cdd7a354a77a0968b01827f1d7f37440a16196645';

void main() {
  group('DDL literal × gerador das sondas', () {
    test('favoritos, visitas e orcamentos', () {
      expect(v1FavoritosDdl, '''
CREATE TABLE favoritos (
  edition_id TEXT NOT NULL CHECK (coalesce(
      ${_edicaoValida('edition_id')}, 0)),
  tipo TEXT NOT NULL CHECK (coalesce(tipo IN ('expositor', 'poi'), 0)),
  id TEXT NOT NULL CHECK (coalesce(typeof(id) = 'text' AND length(id) > 0, 0)),
  nome TEXT NOT NULL CHECK (coalesce(typeof(nome) = 'text', 0)),
  categoria TEXT CHECK (categoria IS NULL OR typeof(categoria) = 'text'),
  criado_em INTEGER NOT NULL CHECK (coalesce(typeof(criado_em) = 'integer', 0)),
  PRIMARY KEY (edition_id, tipo, id)
)''');
      expect(v1VisitasDdl, '''
CREATE TABLE visitas (
  edition_id TEXT NOT NULL CHECK (coalesce(
      ${_edicaoValida('edition_id')}, 0)),
  id_expositor TEXT NOT NULL CHECK (coalesce(typeof(id_expositor) = 'text' AND length(id_expositor) > 0, 0)),
  nome TEXT NOT NULL CHECK (coalesce(typeof(nome) = 'text', 0)),
  categoria TEXT CHECK (categoria IS NULL OR typeof(categoria) = 'text'),
  ordem INTEGER NOT NULL CHECK (coalesce(typeof(ordem) = 'integer', 0)),
  visitado INTEGER NOT NULL DEFAULT 0 CHECK (coalesce(typeof(visitado) = 'integer' AND visitado IN (0, 1), 0)),
  PRIMARY KEY (edition_id, id_expositor)
)''');
      expect(v1OrcamentosDdl, '''
CREATE TABLE orcamentos (
  edition_id TEXT NOT NULL PRIMARY KEY CHECK (coalesce(
      ${_edicaoValida('edition_id')}, 0)),
  valor_centavos INTEGER NOT NULL CHECK (coalesce(typeof(valor_centavos) = 'integer' AND valor_centavos > 0, 0))
)''');
    });

    test('gatilhos de gastos', () {
      expect(v1GatilhoInsertDdl, _gatilho('gastos_valida_insert', 'INSERT'));
      expect(v1GatilhoUpdateDdl, _gatilho('gastos_valida_update', 'UPDATE'));
    });

    test('ordem e SHA-256 do DDL de criação iguais aos das sondas', () {
      final joined = utf8.encode(v1CreationDdl.join('\n;\n'));
      expect(joined.length, 4065);
      expect(sha256.convert(joined).toString(), _sha256DdlDasSondas);
    });
  });

  test('SQL do app sem interpolação: só strings cruas ou sem "\$"', () {
    final source = File('lib/data/user/user_database_v1_sql.dart')
        .readAsStringSync();
    // Nenhuma interpolação em todo o arquivo (as strings r"""…""" não
    // interpolam; nas demais, um `$` seria interpolação).
    final code = source.replaceAll(RegExp(r'r"""[\s\S]*?"""'), '');
    expect(code.contains(r'$'), isFalse);
  });

  test('a edição literal só existe em FairEdition', () {
    final hits = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('abcasa-2026'))
        .map((f) => f.path.replaceAll(r'\', '/'))
        .toList();
    expect(hits, ['lib/core/fair_edition.dart']);
  });

  test('FairEdition.isValidId coincide com o CHECK do SQLite', () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    try {
      await db.execute(v1OrcamentosDdl);
      final candidates = [
        FairEdition.currentId, 'a', '2026', 'abcasa-2027', 'a-b-c',
        'a' * 64, 'a' * 65, '', 'ABCasa', '-x', 'x-', 'a--b', 'a b',
        'a_b', 'á', 'abc\u0000x', 'abcasa-2026\n', ' abcasa',
      ];
      for (final c in candidates) {
        await db.delete('orcamentos');
        var accepted = true;
        try {
          await db.insert('orcamentos', {'edition_id': c, 'valor_centavos': 1});
        } on DatabaseException {
          accepted = false;
        }
        expect(FairEdition.isValidId(c), accepted, reason: jsonEncode(c));
      }
    } finally {
      await db.close();
    }
  });
}
