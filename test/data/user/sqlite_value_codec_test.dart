import 'dart:convert';
import 'dart:typed_data';

import 'package:expogo/data/user/sqlite_value_codec.dart';
import 'package:expogo/data/user/user_database_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

/// F5.3.2B2.2b-2 — funções puras: nenhum SQLite, nenhum arquivo, nenhum IO.
void main() {
  SnapshotValue sv(String type, String? canonical) =>
      SnapshotValue(type, canonical);

  Matcher rejected(SqliteValueRejection reason) => throwsA(
    isA<SqliteValueReconstructionException>()
        .having((e) => e.reason, 'reason', reason),
  );

  /// Ida e volta (I1): reconstrói e recanoniza.
  void roundTrip(String type, String? canonical) {
    final v = reconstructSqliteValue(sv(type, canonical));
    expect(v.sqliteType, type, reason: '$type $canonical');
    expect(canonicalOfSqliteValue(v), canonical, reason: '$type $canonical');
  }

  group('NULL', () {
    test('null com canonical null → SqliteNull, argumento null', () {
      final v = reconstructSqliteValue(sv('null', null));
      expect(v, isA<SqliteNull>());
      expect(v.argument, isNull);
      roundTrip('null', null);
    });

    test("NULL é distinto de TEXT '' e de TEXT 'null'", () {
      expect(() => reconstructSqliteValue(sv('null', '')),
          rejected(SqliteValueRejection.canonicoInesperado));
      expect(() => reconstructSqliteValue(sv('null', 'null')),
          rejected(SqliteValueRejection.canonicoInesperado));
      expect((reconstructSqliteValue(sv('text', '')) as SqliteText).value, '');
      expect((reconstructSqliteValue(sv('text', 'null')) as SqliteText).value,
          'null');
    });
  });

  group('INTEGER (64 bits, sem passar por double)', () {
    test('limites e valores comuns', () {
      for (final c in [
        '0',
        '-1',
        '1',
        '90',
        '9007199254740993', // 2^53 + 1: não representável em double
        '9223372036854775807',
        '-9223372036854775808',
      ]) {
        roundTrip('integer', c);
      }
      final big = reconstructSqliteValue(sv('integer', '9007199254740993'));
      expect((big as SqliteInteger).value, 9007199254740993);
      expect(big.argument, isA<int>());
    });

    test('fora da faixa de 64 bits', () {
      expect(() => reconstructSqliteValue(sv('integer', '9223372036854775808')),
          rejected(SqliteValueRejection.foraDaFaixa));
      expect(
          () => reconstructSqliteValue(sv('integer', '-9223372036854775809')),
          rejected(SqliteValueRejection.foraDaFaixa));
    });

    test('formas não canônicas e inválidas', () {
      for (final c in ['+1', '01', '-0', '00']) {
        expect(() => reconstructSqliteValue(sv('integer', c)),
            rejected(SqliteValueRejection.naoCanonico), reason: c);
      }
      for (final c in ['', ' 1', '1 ', '1.0', '1e3', 'abc', '0x10', '1_000']) {
        expect(() => reconstructSqliteValue(sv('integer', c)),
            rejected(SqliteValueRejection.formatoInvalido), reason: c);
      }
      expect(() => reconstructSqliteValue(sv('integer', null)),
          rejected(SqliteValueRejection.canonicoAusente));
    });
  });

  group('REAL', () {
    test('valores aceitos, inclusive extremos, subnormais e infinitos', () {
      for (final c in [
        '0.0',
        '-0.0',
        '1.0',
        '1.5',
        '0.30000000000000004',
        '5e-324', // menor subnormal
        '2.2250738585072014e-308', // menor normal
        '1.7976931348623157e+308', // maior finito
        '1e+21',
        '-1e-7',
        'Infinity',
        '-Infinity',
      ]) {
        roundTrip('real', c);
      }
    });

    test('-0.0 preserva o sinal', () {
      final v = reconstructSqliteValue(sv('real', '-0.0')) as SqliteReal;
      expect(v.value, 0.0);
      expect(v.value.isNegative, isTrue);
      expect(v.argument, isA<double>());
    });

    test('NaN não é armazenável como REAL', () {
      expect(() => reconstructSqliteValue(sv('real', 'NaN')),
          rejected(SqliteValueRejection.naoArmazenavel));
    });

    test('formas não canônicas e inválidas', () {
      for (final c in ['1', '1.50', '1E+21', '.5', ' 1.0', '1.0 ', '1e400',
          '+1.0', '0.1000']) {
        expect(() => reconstructSqliteValue(sv('real', c)),
            rejected(SqliteValueRejection.naoCanonico), reason: c);
      }
      for (final c in ['', 'abc', '1,5', 'inf']) {
        expect(() => reconstructSqliteValue(sv('real', c)),
            rejected(SqliteValueRejection.formatoInvalido), reason: c);
      }
      expect(() => reconstructSqliteValue(sv('real', null)),
          rejected(SqliteValueRejection.canonicoAusente));
    });
  });

  group('TEXT (sem coerção)', () {
    test('Unicode, vazio, números como texto, NUL embutido', () {
      for (final c in [
        '',
        'null',
        '123',
        '1.0',
        '  espaços  ',
        'Água, São João — "aspas"',
        '😀 emoji (par substituto)',
        'é', // combinação
        'עברית',
        'a\u0000b',
      ]) {
        final v = reconstructSqliteValue(sv('text', c)) as SqliteText;
        expect(v.value, c);
        expect(v.value.length, c.length);
        expect(v.argument, isA<String>());
        roundTrip('text', c);
      }
    });

    test('canonical ausente é rejeitado', () {
      expect(() => reconstructSqliteValue(sv('text', null)),
          rejected(SqliteValueRejection.canonicoAusente));
    });
  });

  group('BLOB', () {
    test('vazio, bytes comuns e grande', () {
      final empty = reconstructSqliteValue(sv('blob', '')) as SqliteBlob;
      expect(empty.length, 0);
      expect(empty.argument, isA<Uint8List>());
      expect(empty.argument as Uint8List, isEmpty);

      final v = reconstructSqliteValue(sv('blob', '00ff10')) as SqliteBlob;
      expect(v.bytes, [0x00, 0xff, 0x10]);

      final hex = List.generate(65536, (i) => (i % 256)
          .toRadixString(16).padLeft(2, '0')).join();
      final big = reconstructSqliteValue(sv('blob', hex)) as SqliteBlob;
      expect(big.length, 65536);
      roundTrip('blob', '');
      roundTrip('blob', '00ff10');
      roundTrip('blob', hex);
    });

    test('rejeições', () {
      expect(() => reconstructSqliteValue(sv('blob', 'FF')),
          rejected(SqliteValueRejection.naoCanonico));
      expect(() => reconstructSqliteValue(sv('blob', '00Ff')),
          rejected(SqliteValueRejection.naoCanonico));
      for (final c in ['f', 'abc', 'zz', '0g', ' 00']) {
        expect(() => reconstructSqliteValue(sv('blob', c)),
            rejected(SqliteValueRejection.formatoInvalido), reason: c);
      }
      expect(() => reconstructSqliteValue(sv('blob', null)),
          rejected(SqliteValueRejection.canonicoAusente));
    });

    test('cópia defensiva: os bytes devolvidos não alteram o valor', () {
      final v = reconstructSqliteValue(sv('blob', '0102')) as SqliteBlob;
      final a1 = v.argument as Uint8List;
      a1[0] = 0xff;
      final b1 = v.bytes;
      b1[1] = 0xff;
      expect(v.bytes, [1, 2]);
      expect(identical(v.argument, v.argument), isFalse);
      expect(canonicalOfSqliteValue(v), '0102');

      final source = [7, 8];
      final own = SqliteBlob(source);
      source[0] = 0;
      expect(own.bytes, [7, 8], reason: 'a entrada também é copiada');
    });
  });

  test('tipo desconhecido', () {
    for (final t in ['numeric', 'REAL', 'Integer', '', 'any']) {
      expect(() => reconstructSqliteValue(sv(t, '1')),
          rejected(SqliteValueRejection.tipoDesconhecido), reason: t);
    }
  });

  test('a entrada não é alterada (SnapshotValue imutável e reutilizável)',
      () {
    final v = sv('blob', '0a0b');
    reconstructSqliteValue(v);
    reconstructSqliteValue(v);
    expect(v, const SnapshotValue('blob', '0a0b'));
  });

  // -------------------------------------------------------------------------

  group('serialização canônica de S0.app', () {
    AppSnapshot app({
      int userVersion = 0,
      Map<String, String?> schema = const {},
      Map<String, Map<int, Map<String, SnapshotValue>>> rows = const {},
    }) => AppSnapshot(userVersion: userVersion, schema: schema, rows: rows);

    String enc(AppSnapshot a) => latin1.decode(encodeS0AppCanonical(a));

    test('exemplo da especificação (bytes exatos)', () {
      final doc = encodeS0AppCanonical(app(
        schema: {'table:t:t': 'CREATE TABLE T ( A TEXT )'},
        rows: {
          't': {1: {'a': sv('text', 'x')}},
        },
      ));
      expect(
        utf8.decode(doc),
        '22:expogo-s0app-canonical1:11:01:19:table:t:tV25:CREATE TABLE T ( A '
        'TEXT )1:11:t1:11:11:11:at1:x',
      );
    });

    test('cabeçalho e versão', () {
      final doc = utf8.decode(encodeS0AppCanonical(app()));
      expect(doc, startsWith('22:expogo-s0app-canonical1:1'));
      expect(s0AppCanonicalFormat, 'expogo-s0app-canonical');
      expect(s0AppCanonicalVersion, '1');
      expect(doc, '22:expogo-s0app-canonical1:11:01:01:0', reason: 'S0 vazio');
    });

    test('determinismo: ordens de inserção diferentes → bytes idênticos', () {
      final a = app(
        schema: {'table:b:b': 'B', 'table:a:a': 'A', 'index:x:a': null},
        rows: {
          'b': {
            2: {'z': sv('integer', '1'), 'y': sv('text', 'q')},
            1: {'y': sv('null', null), 'z': sv('real', '1.5')},
          },
          'a': {5: {'c': sv('blob', '')}},
        },
      );
      final b = app(
        schema: {'index:x:a': null, 'table:a:a': 'A', 'table:b:b': 'B'},
        rows: {
          'a': {5: {'c': sv('blob', '')}},
          'b': {
            1: {'z': sv('real', '1.5'), 'y': sv('null', null)},
            2: {'y': sv('text', 'q'), 'z': sv('integer', '1')},
          },
        },
      );
      expect(encodeS0AppCanonical(a), encodeS0AppCanonical(b));
      expect(encodeS0AppCanonical(a), encodeS0AppCanonical(a));
    });

    test('sensibilidade: qualquer mudança isolada altera os bytes', () {
      final base = app(
        userVersion: 0,
        schema: {'table:t:t': 'CREATE TABLE T ( A )', 'index:i:t': null},
        rows: {
          't': {
            1: {'a': sv('integer', '1')},
            2: {'a': sv('text', '')},
          },
          'sqlite_sequence': {1: {'name': sv('text', 't'), 'seq': sv('integer', '90')}},
        },
      );
      final variantes = <String, AppSnapshot>{
        'userVersion': app(userVersion: 1, schema: base.schema, rows: base.rows),
        'sql nulo × vazio': app(
          schema: {'table:t:t': 'CREATE TABLE T ( A )', 'index:i:t': ''},
          rows: base.rows,
        ),
        'rowid': app(schema: base.schema, rows: {
          't': {
            3: {'a': sv('integer', '1')},
            2: {'a': sv('text', '')},
          },
          'sqlite_sequence': base.rows['sqlite_sequence']!,
        }),
        'nome de coluna': app(schema: base.schema, rows: {
          't': {
            1: {'b': sv('integer', '1')},
            2: {'a': sv('text', '')},
          },
          'sqlite_sequence': base.rows['sqlite_sequence']!,
        }),
        'integer 1 × text 1': app(schema: base.schema, rows: {
          't': {
            1: {'a': sv('text', '1')},
            2: {'a': sv('text', '')},
          },
          'sqlite_sequence': base.rows['sqlite_sequence']!,
        }),
        "null × text ''": app(schema: base.schema, rows: {
          't': {
            1: {'a': sv('integer', '1')},
            2: {'a': sv('null', null)},
          },
          'sqlite_sequence': base.rows['sqlite_sequence']!,
        }),
        "text '' × blob ''": app(schema: base.schema, rows: {
          't': {
            1: {'a': sv('integer', '1')},
            2: {'a': sv('blob', '')},
          },
          'sqlite_sequence': base.rows['sqlite_sequence']!,
        }),
        'sqlite_sequence 90 → 91': app(schema: base.schema, rows: {
          't': base.rows['t']!,
          'sqlite_sequence': {1: {'name': sv('text', 't'), 'seq': sv('integer', '91')}},
        }),
        'nome de tabela': app(schema: base.schema, rows: {
          'u': base.rows['t']!,
          'sqlite_sequence': base.rows['sqlite_sequence']!,
        }),
        'linha a menos': app(schema: base.schema, rows: {
          't': {1: {'a': sv('integer', '1')}},
          'sqlite_sequence': base.rows['sqlite_sequence']!,
        }),
      };
      final original = encodeS0AppCanonical(base);
      variantes.forEach((caso, variante) {
        expect(encodeS0AppCanonical(variante), isNot(original), reason: caso);
      });
    });

    test('sem colisão por concatenação ou delimitadores', () {
      final pares = <String, (AppSnapshot, AppSnapshot)>{
        'tabela a/coluna bc × tabela ab/coluna c': (
          app(rows: {'a': {1: {'bc': sv('text', 'x')}}}),
          app(rows: {'ab': {1: {'c': sv('text', 'x')}}}),
        ),
        'chave com ":" do S0': (
          app(schema: {'table:a:b:c': 'X'}),
          app(schema: {'table:a:b': ':cV1:X'}),
        ),
        'valor que imita a codificação': (
          app(rows: {'t': {1: {'a': sv('text', '1:x'), 'b': sv('text', 'y')}}}),
          app(rows: {'t': {1: {'a': sv('text', '1:xt1:y')}}}),
        ),
        'dígitos no nome × contagem': (
          app(rows: {'t1': {1: {'a': sv('null', null)}}}),
          app(rows: {'t': {11: {'a': sv('null', null)}}}),
        ),
      };
      pares.forEach((caso, par) {
        expect(encodeS0AppCanonical(par.$1), isNot(encodeS0AppCanonical(par.$2)),
            reason: caso);
      });
    });

    test('ordenação por bytes UTF-8 (≠ compareTo do Dart) e rowid numérico',
        () {
      // '～' (U+FF5E) < '😀' (U+1F600) em UTF-8; o compareTo do Dart diria o
      // contrário (unidade UTF-16 0xD83D < 0xFF5E).
      expect('😀'.compareTo('～') < 0, isTrue, reason: 'premissa do teste');
      final doc = enc(app(rows: {
        '😀': {1: {'a': sv('null', null)}},
        '～': {1: {'a': sv('null', null)}},
      }));
      expect(doc.indexOf(latin1.decode(utf8.encode('～'))),
          lessThan(doc.indexOf(latin1.decode(utf8.encode('😀')))));

      final numeric = enc(app(rows: {
        't': {
          10: {'a': sv('null', null)},
          -5: {'a': sv('null', null)},
          2: {'a': sv('null', null)},
        },
      }));
      expect(numeric.indexOf('2:-5'), lessThan(numeric.indexOf('1:2')));
      expect(numeric.indexOf('1:2'), lessThan(numeric.indexOf('2:10')));
    });

    test('Unicode e comprimento em bytes (não em unidades UTF-16)', () {
      final doc = utf8.decode(encodeS0AppCanonical(app(rows: {
        't': {1: {'a': sv('text', 'Água😀')}},
      })));
      // 'Água😀' = 1 + 2 ... : Á(2) g(1) u(1) a(1) 😀(4) = 9 bytes
      expect(doc, endsWith('1:at9:Água😀'));
    });

    test('valor inválido no S0 → exceção, sem documento parcial', () {
      for (final bad in [
        sv('integer', '01'),
        sv('real', 'NaN'),
        sv('blob', 'FF'),
        sv('null', ''),
        sv('numeric', '1'),
      ]) {
        expect(
          () => encodeS0AppCanonical(app(rows: {'t': {1: {'a': bad}}})),
          throwsA(isA<S0CanonicalEncodingException>()
              .having((e) => e.message, 'message', contains('"t", rowid 1'))),
          reason: '$bad',
        );
      }
    });

    test('imutabilidade: entrada intacta e saída nova a cada chamada', () {
      final rows = {
        't': {1: {'a': sv('text', 'x')}},
      };
      final schema = <String, String?>{'table:t:t': 'S'};
      final a = app(schema: schema, rows: rows);
      final out1 = encodeS0AppCanonical(a);
      final out2 = encodeS0AppCanonical(a);
      expect(identical(out1, out2), isFalse);
      out1[0] = 0;
      expect(encodeS0AppCanonical(a), out2, reason: 'saída não é compartilhada');
      expect(rows['t']![1]!['a'], const SnapshotValue('text', 'x'));
      expect(schema, {'table:t:t': 'S'});
    });

    group('UTF-16 estrito (sem troca silenciosa por U+FFFD)', () {
      Matcher malformed(String where) => throwsA(
        isA<S0CanonicalEncodingException>()
            .having((e) => e.message, 'message', contains('UTF-16 malformado'))
            .having((e) => e.message, 'message', contains(where)),
      );

      test(r'substituto alto isolado (\uD800) em valor TEXT é rejeitado', () {
        expect(
          () => encodeS0AppCanonical(app(rows: {
            't': {1: {'a': sv('text', 'x\uD800y')}},
          })),
          malformed('valor TEXT em "t", rowid 1, coluna "a"'),
        );
      });

      test(r'substituto baixo isolado (\uDC00) em valor TEXT é rejeitado', () {
        expect(
          () => encodeS0AppCanonical(app(rows: {
            't': {1: {'a': sv('text', '\uDC00')}},
          })),
          malformed('valor TEXT'),
        );
      });

      test('pares invertidos e alto no fim também são rejeitados', () {
        for (final bad in ['\uDC00\uD800', 'abc\uD83D', '\uD83D😀x']) {
          expect(
            () => encodeS0AppCanonical(app(rows: {
              't': {1: {'a': sv('text', bad)}},
            })),
            malformed('valor TEXT'),
            reason: bad.codeUnits.toString(),
          );
        }
      });

      test('pares válidos, emoji e U+FFFD legítimo são aceitos', () {
        final doc = encodeS0AppCanonical(app(rows: {
          't': {
            1: {'a': sv('text', '😀')},
            2: {'a': sv('text', '😀𝄞')}, // 😀 𝄞
            3: {'a': sv('text', '�')},
          },
        }));
        final text = utf8.decode(doc);
        expect(text, contains('t4:😀'));
        expect(text, contains('t8:😀𝄞'));
        expect(text, contains('t3:�'));
      });

      test(r'U+FFFD legítimo × \uD800 malformado: não colidem — o malformado '
          'é rejeitado em vez de virar U+FFFD', () {
        final legit = encodeS0AppCanonical(app(rows: {
          't': {1: {'a': sv('text', '�')}},
        }));
        expect(legit, isNotEmpty);
        expect(
          () => encodeS0AppCanonical(app(rows: {
            't': {1: {'a': sv('text', '\uD800')}},
          })),
          malformed('valor TEXT'),
        );
      });

      test('nomes de tabela e de coluna, chave e SQL do esquema', () {
        expect(
          () => encodeS0AppCanonical(app(rows: {
            't\uD800': {1: {'a': sv('null', null)}},
          })),
          malformed('nome da tabela'),
        );
        expect(
          () => encodeS0AppCanonical(app(rows: {
            't': {1: {'a\uDC00': sv('null', null)}},
          })),
          malformed('nome da coluna'),
        );
        expect(
          () => encodeS0AppCanonical(app(schema: {'table:\uD800:x': 'S'})),
          malformed('chave do esquema'),
        );
        expect(
          () => encodeS0AppCanonical(app(schema: {'table:t:t': 'CREATE \uDC00'})),
          malformed('SQL do objeto "table:t:t"'),
        );
      });

      test('campos usados na ordenação são validados antes de ordenar: '
          'malformado junto de nomes válidos é rejeitado', () {
        // Sem a validação prévia, '\uD800' e '�' ordenariam como iguais.
        expect(
          () => encodeS0AppCanonical(app(rows: {
            '�': {1: {'a': sv('null', null)}},
            '\uD800': {1: {'a': sv('null', null)}},
          })),
          malformed('nome da tabela'),
        );
        expect(
          () => encodeS0AppCanonical(app(rows: {
            't': {1: {'�': sv('null', null), '\uD800': sv('null', null)}},
          })),
          malformed('nome da coluna'),
        );
      });

      test('exceção sem documento parcial (nada é devolvido)', () {
        Uint8List? doc;
        Object? erro;
        try {
          doc = encodeS0AppCanonical(app(rows: {
            'a': {1: {'x': sv('text', 'ok')}},
            'b': {1: {'x': sv('text', '\uD800')}},
          }));
        } catch (e) {
          erro = e;
        }
        expect(doc, isNull);
        expect(erro, isA<S0CanonicalEncodingException>());
      });

      test('entradas válidas: formato versão 1 inalterado (bytes exatos)', () {
        expect(
          utf8.decode(encodeS0AppCanonical(app(
            schema: {'table:t:t': 'CREATE TABLE T ( A TEXT )'},
            rows: {
              't': {1: {'a': sv('text', 'x')}},
            },
          ))),
          '22:expogo-s0app-canonical1:11:01:19:table:t:tV25:CREATE TABLE T ( A '
          'TEXT )1:11:t1:11:11:11:at1:x',
        );
      });
    });

    test('plataforma não entra no resumo (só AppSnapshot é serializado)', () {
      final s1 = UserDatabaseSnapshot(
        app(rows: {'t': {1: {'a': sv('integer', '1')}}}),
        const PlatformSnapshot(present: true, structureValid: true,
            locales: ['pt_BR']),
      );
      final s2 = UserDatabaseSnapshot(
        app(rows: {'t': {1: {'a': sv('integer', '1')}}}),
        const PlatformSnapshot(present: false, structureValid: true,
            locales: []),
      );
      expect(encodeS0AppCanonical(s1.app), encodeS0AppCanonical(s2.app));
    });
  });
}
