import 'dart:io';

import 'package:expogo/data/user/sqlite_text_bytes_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B2.2b-3 — captura somente leitura dos bytes originais de TEXT.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b22b3_tb_');
    path = p.join(directory.path, 'ficticio.db');
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<TextBytesCapture> capture(
    List<String> statements,
    List<String> tables,
  ) async {
    final w = await openTemporaryUserDb(path);
    for (final s in statements) {
      await w.execute(s);
    }
    await w.close();
    final before = File(path).readAsBytesSync();
    final db = await openTemporaryUserDb(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      return await const SqliteTextBytesCapture().capture(db, tables: tables);
    } finally {
      await db.close();
      expect(File(path).readAsBytesSync(), before, reason: 'só leitura');
    }
  }

  test('só células TEXT, em hex maiúsculo, por rowid; vazio é ""', () async {
    final c = await capture([
      'CREATE TABLE t (a, b TEXT)',
      "INSERT INTO t (rowid, a, b) VALUES (-4, 'ã', ''), (9, 1, NULL), "
          "(10, x'00', CAST(x'FF' AS TEXT))",
    ], ['t']);
    expect(c.encoding, 'UTF-8');
    expect(c.cells, {
      't': {
        -4: {'a': 'C3A3', 'b': ''},
        9: <String, String>{},
        10: {'b': 'FF'},
      },
    });
    expect(() => c.cells['t']![1] = {}, throwsUnsupportedError);
  });

  test('rowid escondido por colunas declaradas usa outro nome interno',
      () async {
    final c = await capture([
      'CREATE TABLE t (rowid TEXT, oid TEXT)',
      "INSERT INTO t (_rowid_, rowid, oid) VALUES (5, 'x', 'y')",
    ], ['t']);
    expect(c.cells['t'], {
      5: {'rowid': '78', 'oid': '79'},
    });
  });

  test('três nomes internos escondidos → exceção, sem resultado parcial',
      () async {
    expect(
      () => capture([
        'CREATE TABLE t (rowid, _rowid_, oid)',
        'INSERT INTO t VALUES (1, 1, 1)',
      ], ['t']),
      throwsA(isA<TextBytesCaptureException>()),
    );
  });

  test('banco UTF-16 devolve os bytes na codificação do banco', () async {
    final c = await capture([
      "PRAGMA encoding = 'UTF-16le'",
      'CREATE TABLE t (a TEXT)',
      "INSERT INTO t VALUES ('ã')",
    ], ['t']);
    expect(c.encoding, 'UTF-16le');
    expect(c.cells['t']!.values.single['a'], 'E300');
  });

  test('tabela inexistente → TextBytesCaptureException', () async {
    expect(
      () => capture(['CREATE TABLE t (a)'], ['nao_existe']),
      throwsA(isA<TextBytesCaptureException>()),
    );
  });

  test('sameAs compara codificação e células nos dois sentidos', () {
    final a = TextBytesCapture.fromCells('UTF-8', {
      't': {
        1: {'a': '61'},
      },
    });
    expect(a.sameAs(TextBytesCapture.fromCells('UTF-8', {
      't': {
        1: {'a': '61'},
      },
    })), isTrue);
    expect(a.sameAs(TextBytesCapture.fromCells('UTF-16le', a.cells)), isFalse);
    expect(a.sameAs(TextBytesCapture.fromCells('UTF-8', {
      't': {
        1: {'a': '61', 'b': '62'},
      },
    })), isFalse);
    expect(TextBytesCapture.fromCells('UTF-8', {
      't': {
        1: {'a': '61', 'b': '62'},
      },
    }).sameAs(a), isFalse);
    expect(a.sameAs(TextBytesCapture.fromCells('UTF-8', {
      't': {
        1: {'a': '61'},
      },
      'u': {},
    })), isFalse);
  });
}
