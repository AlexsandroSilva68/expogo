import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/data/user/sqlite_catalog_capture.dart';
import 'package:expogo/data/user/sqlite_text_bytes_capture.dart';
import 'package:expogo/data/user/sqlite_value_codec.dart';
import 'package:expogo/data/user/user_database_gate.dart';
import 'package:expogo/data/user/user_database_materializer.dart';
import 'package:expogo/data/user/user_database_reader.dart';
import 'package:expogo/data/user/user_database_seal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B2.2b-4 — selo de integridade do candidato. Só bancos fictícios em
/// pastas temporárias (FFI); falhas de E/S simuladas por injeção.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late MaterializationSource src;
  late MaterializedCandidate candidate;

  Future<MaterializationSource> captureSource(String path) async {
    final read = await UserDatabaseReader(factory: databaseFactoryFfi).read(
      path,
    );
    final capture = (read as StepSucceeded<UserDatabaseReadCapture>).value;
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: UserDatabaseReader.openOptions,
    );
    try {
      return MaterializationSource(
        capture: capture,
        catalog: await const SqliteCatalogCapture().capture(db),
        textBytes: await const SqliteTextBytesCapture().capture(
          db,
          tables: capture.snapshot.app.rows.keys,
        ),
      );
    } finally {
      await db.close();
    }
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b22b4_');
    final source = p.join(directory.path, 'origem', 'ficticio.db');
    await Directory(p.dirname(source)).create();
    await createLegacyFixture(source);
    src = await captureSource(source);
    final out = await Directory(p.join(directory.path, 'destino')).create();
    final verif = await Directory(p.join(directory.path, 'verif')).create();
    final result = await UserDatabaseMaterializer(
      factory: databaseFactoryFfi,
    ).materialize(
      src,
      targetPath: p.join(out.path, 'candidato_v0.db'),
      verificationParent: verif.path,
    );
    candidate = (result as StepSucceeded<MaterializedCandidate>).value;
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<UserDatabaseSeal> seal() async {
    final r = await sealCandidate(src, candidate);
    expect(r, isA<StepSucceeded<UserDatabaseSeal>>(), reason: _why(r));
    return (r as StepSucceeded<UserDatabaseSeal>).value;
  }

  /// Nome, tamanho e mtime de tudo sob o diretório temporário.
  Map<String, (int, DateTime)> tree() => {
    for (final e in directory.listSync(recursive: true))
      if (e is File) e.path: (e.lengthSync(), e.lastModifiedSync()),
  };

  void flipByte(String path, int offset) {
    final bytes = File(path).readAsBytesSync();
    bytes[offset] ^= 0x01;
    File(path).writeAsBytesSync(bytes, flush: true);
  }

  // ======================================================================
  group('criação', () {
    test('materialização fictícia → selo → verificação com sucesso',
        () async {
      final s = await seal();
      final bytes = File(candidate.path).readAsBytesSync();
      final canonical = encodeS0AppCanonical(src.capture.snapshot.app);

      expect(s.fileName, 'candidato_v0.db');
      expect(s.fileBytes, bytes.length);
      expect(s.fileSha256, sha256.convert(bytes).toString());
      expect(s.s0AppBytes, canonical.length);
      expect(s.s0AppSha256, sha256.convert(canonical).toString());
      expect(s.classe, 'v0Completo');
      expect(s.userVersion, 0);
      expect(s.encoding, 'UTF-8');

      expect(
        await verifySeal(s, candidate.path),
        isA<StepSucceeded<void>>(),
      );
      expect(
        utf8.decode(encodeSeal(s)),
        '{"formato":"expogo-user-backup-seal","versao":1,'
        '"arquivo":{"nome":"candidato_v0.db","bytes":${bytes.length},'
        '"sha256":"${s.fileSha256}"},'
        '"s0App":{"formato":"expogo-s0app-canonical","versao":1,'
        '"bytes":${canonical.length},"sha256":"${s.s0AppSha256}"},'
        '"banco":{"classe":"v0Completo","userVersion":0,"encoding":"UTF-8"}}',
      );
      expect(decodeSeal(encodeSeal(s)), s);
    });

    test('determinismo: duas criações geram os mesmos bytes', () async {
      final a = await seal();
      final b = await seal();
      expect(a, b);
      expect(encodeSeal(a), encodeSeal(b));
    });

    test('buffer canônico alterado antes da criação → Refused', () async {
      candidate.s0AppCanonical[0] ^= 0x01;
      final r = await sealCandidate(src, candidate);
      expect(r, isA<StepRefused<UserDatabaseSeal>>());
      expect(_why(r), contains('buffer canônico'));
    });

    test('buffer canônico alterado depois da criação não afeta o selo',
        () async {
      final s = await seal();
      final encoded = encodeSeal(s);
      candidate.s0AppCanonical.fillRange(
        0,
        candidate.s0AppCanonical.length,
        0,
      );
      expect(encodeSeal(s), encoded);
      expect(await verifySeal(s, candidate.path), isA<StepSucceeded<void>>());
    });

    test('destino diferente da cópia verificada → Refused', () async {
      flipByte(candidate.verificationCopyPath, 200);
      final r = await sealCandidate(src, candidate);
      expect(r, isA<StepRefused<UserDatabaseSeal>>());
      expect(_why(r), contains('cópia'));
    });

    test('cópia verificada com tamanho diferente → Refused', () async {
      File(candidate.verificationCopyPath).writeAsBytesSync(
        [0],
        mode: FileMode.append,
      );
      expect(
        await sealCandidate(src, candidate),
        isA<StepRefused<UserDatabaseSeal>>(),
      );
    });

    for (final suffix in ['-wal', '-journal', '-shm']) {
      test('auxiliar $suffix ao lado do destino ou da cópia → Refused',
          () async {
        File('${candidate.path}$suffix').writeAsStringSync('x');
        expect(
          await sealCandidate(src, candidate),
          isA<StepRefused<UserDatabaseSeal>>(),
        );
        File('${candidate.path}$suffix').deleteSync();
        File('${candidate.verificationCopyPath}$suffix').writeAsStringSync('');
        expect(
          await sealCandidate(src, candidate),
          isA<StepRefused<UserDatabaseSeal>>(),
          reason: 'auxiliar vazio também recusa',
        );
      });
    }

    test('destino ou cópia ausentes → Refused', () async {
      File(candidate.verificationCopyPath).deleteSync();
      final r = await sealCandidate(src, candidate);
      expect(r, isA<StepRefused<UserDatabaseSeal>>());
      expect(_why(r), contains('ausente'));
    });

    test('metadados incompatíveis: outro S0 → Refused', () async {
      final otherPath = p.join(directory.path, 'origem', 'outro.db');
      final db = await openTemporaryUserDb(otherPath);
      for (final sql in legacySchema.values) {
        await db.execute(sql);
      }
      await db.close();
      final other = await captureSource(otherPath);
      final r = await sealCandidate(
        MaterializationSource(
          capture: other.capture,
          catalog: src.catalog,
          textBytes: src.textBytes,
        ),
        candidate,
      );
      expect(r, isA<StepRefused<UserDatabaseSeal>>());
      expect(_why(r), contains('buffer canônico'));
    });

    test('metadados incompatíveis: codificação ≠ UTF-8 → Refused', () async {
      final r = await sealCandidate(
        MaterializationSource(
          capture: src.capture,
          catalog: src.catalog,
          textBytes: TextBytesCapture.fromCells(
            'UTF-16le',
            src.textBytes.cells,
          ),
        ),
        candidate,
      );
      expect(r, isA<StepRefused<UserDatabaseSeal>>());
    });

    test('erro de E/S na leitura → Retryable, sem exceção', () async {
      final r = await sealCandidate(
        src,
        candidate,
        openRead: (path) =>
            Stream.error(FileSystemException('leitura simulada', path)),
      );
      expect(r, isA<StepRetryable<UserDatabaseSeal>>());
    });

    group('leitura curta (regressão da auditoria)', () {
      OpenFileRead partialFor(bool Function(String path) partial) =>
          (path) => partial(path)
              ? File(path).openRead(0, 10)
              : File(path).openRead();

      test('destino e cópia igualmente truncados em 10 bytes → Refused',
          () async {
        final r = await sealCandidate(
          src,
          candidate,
          openRead: partialFor((_) => true),
        );
        expect(r, isA<StepRefused<UserDatabaseSeal>>());
        expect(_why(r), contains('leitura parcial'));
      });

      test('só o destino com leitura parcial → Refused', () async {
        final r = await sealCandidate(
          src,
          candidate,
          openRead: partialFor((path) => path == candidate.path),
        );
        expect(r, isA<StepRefused<UserDatabaseSeal>>());
        expect(_why(r), contains('leitura parcial de ${candidate.path}'));
      });

      test('só a cópia com leitura parcial → Refused', () async {
        final r = await sealCandidate(
          src,
          candidate,
          openRead: partialFor(
            (path) => path == candidate.verificationCopyPath,
          ),
        );
        expect(r, isA<StepRefused<UserDatabaseSeal>>());
        expect(
          _why(r),
          contains('leitura parcial de ${candidate.verificationCopyPath}'),
        );
      });

      test('leitura integral injetada → mesmo selo v1, byte a byte', () async {
        final reference = await seal();
        final r = await sealCandidate(
          src,
          candidate,
          openRead: partialFor((_) => false),
        );
        final s = (r as StepSucceeded<UserDatabaseSeal>).value;
        expect(s, reference);
        expect(encodeSeal(s), encodeSeal(reference));
        expect(s.fileBytes, File(candidate.path).lengthSync());
        expect(decodeSeal(encodeSeal(s)), s);
      });
    });
  });

  // ======================================================================
  group('verificação', () {
    late UserDatabaseSeal s;
    setUp(() async => s = await seal());

    test('um byte alterado com o mesmo tamanho → Refused (SHA-256)',
        () async {
      final length = File(candidate.path).lengthSync();
      flipByte(candidate.path, length - 1);
      expect(File(candidate.path).lengthSync(), length);
      final r = await verifySeal(s, candidate.path);
      expect(r, isA<StepRefused<void>>());
      expect(_why(r), contains('SHA-256'));
    });

    test('arquivo truncado ou aumentado → Refused (tamanho)', () async {
      final original = File(candidate.path).readAsBytesSync();
      File(candidate.path).writeAsBytesSync(original.sublist(0, 4096));
      expect(_why(await verifySeal(s, candidate.path)), contains('tamanho'));
      File(candidate.path).writeAsBytesSync([...original, 0]);
      expect(_why(await verifySeal(s, candidate.path)), contains('tamanho'));
      File(candidate.path).writeAsBytesSync(original);
      expect(await verifySeal(s, candidate.path), isA<StepSucceeded<void>>());
    });

    test('arquivo ausente → Refused', () async {
      File(candidate.path).deleteSync();
      final r = await verifySeal(s, candidate.path);
      expect(r, isA<StepRefused<void>>());
      expect(_why(r), contains('ausente'));
    });

    test('diretório no lugar do arquivo → Refused', () async {
      File(candidate.path).deleteSync();
      Directory(candidate.path).createSync();
      final r = await verifySeal(s, candidate.path);
      expect(r, isA<StepRefused<void>>());
      expect(_why(r), contains('regular'));
    });

    for (final suffix in ['-wal', '-journal', '-shm']) {
      test('auxiliar $suffix presente → Refused', () async {
        File('${candidate.path}$suffix').writeAsBytesSync([]);
        final r = await verifySeal(s, candidate.path);
        expect(r, isA<StepRefused<void>>());
        expect(_why(r), contains(suffix));
      });
    }

    test('basename diferente do selado → Refused', () async {
      final renamed = p.join(p.dirname(candidate.path), 'outro_nome.db');
      File(candidate.path).copySync(renamed);
      final r = await verifySeal(s, renamed);
      expect(r, isA<StepRefused<void>>());
      expect(_why(r), contains('nome'));
    });

    test('mesmo nome noutro diretório, bytes iguais → Succeeded', () async {
      // O selo confere o arquivo, não o caminho.
      final copy = p.join(p.dirname(candidate.verificationCopyPath), 'x');
      await Directory(copy).create();
      final moved = p.join(copy, 'candidato_v0.db');
      File(candidate.path).copySync(moved);
      expect(await verifySeal(s, moved), isA<StepSucceeded<void>>());
    });

    test('erro de E/S na leitura → Retryable, sem exceção', () async {
      final r = await verifySeal(
        s,
        candidate.path,
        openRead: (path) async* {
          yield [1, 2, 3];
          throw FileSystemException('leitura simulada', path);
        },
      );
      expect(r, isA<StepRetryable<void>>());
    });

    test('leitura em stream: tamanho efetivamente lido também é conferido',
        () async {
      final r = await verifySeal(
        s,
        candidate.path,
        openRead: (path) => File(path).openRead(0, 10),
      );
      expect(r, isA<StepRefused<void>>());
      expect(_why(r), contains('tamanho lido'));
    });
  });

  // ======================================================================
  group('formato estrito', () {
    late UserDatabaseSeal s;
    late Map<String, Object?> json;
    setUp(() async {
      s = await seal();
      json = jsonDecode(utf8.decode(encodeSeal(s))) as Map<String, Object?>;
    });

    void rejects(List<int> bytes, [String? because]) => expect(
      () => decodeSeal(bytes),
      throwsA(
        isA<UserDatabaseSealFormatException>().having(
          (e) => e.toString(),
          'mensagem',
          contains(because ?? ''),
        ),
      ),
    );

    List<int> enc(Object? v) => utf8.encode(jsonEncode(v));

    Map<String, Object?> edit(
      String? section,
      void Function(Map<String, Object?> m) change,
    ) {
      final copy = jsonDecode(jsonEncode(json)) as Map<String, Object?>;
      change(
        section == null ? copy : copy[section]! as Map<String, Object?>,
      );
      return copy;
    }

    test('JSON ou UTF-8 inválidos', () {
      rejects(utf8.encode('{'), 'JSON');
      rejects([0xff, 0xfe], 'UTF-8');
      rejects(enc([1, 2]), 'objeto');
      rejects(enc(null), 'objeto');
    });

    test('campos ausentes ou extras, em cada nível', () {
      rejects(enc(edit(null, (m) => m.remove('banco'))), 'faltantes');
      rejects(enc(edit(null, (m) => m['assinatura'] = 'x')), 'extras');
      rejects(enc(edit('arquivo', (m) => m.remove('sha256'))), 'faltantes');
      rejects(enc(edit('s0App', (m) => m['extra'] = 1)), 'extras');
      rejects(enc(edit('banco', (m) => m['editionId'] = 'abcasa-2026')));
    });

    test('formato ou versão desconhecidos', () {
      rejects(enc(edit(null, (m) => m['versao'] = 2)), 'versão');
      rejects(enc(edit(null, (m) => m['formato'] = 'outro')), 'formato');
      rejects(enc(edit('s0App', (m) => m['versao'] = 2)), 's0App');
      rejects(enc(edit('s0App', (m) => m['formato'] = 'x')), 's0App');
      rejects(enc(edit(null, (m) => m['versao'] = '1')), 'inteiro');
      rejects(enc(edit(null, (m) => m['versao'] = 1.5)), 'inteiro');
    });

    test('hashes inválidos', () {
      final upper = s.fileSha256.toUpperCase();
      rejects(enc(edit('arquivo', (m) => m['sha256'] = upper)), 'sha256');
      rejects(enc(edit('arquivo', (m) => m['sha256'] = 'abc')), 'sha256');
      rejects(
        enc(edit('s0App', (m) => m['sha256'] = '${s.s0AppSha256}0')),
        'sha256',
      );
      rejects(enc(edit('s0App', (m) => m['sha256'] = 7)), 'texto');
    });

    test('tamanhos negativos ou não inteiros', () {
      rejects(enc(edit('arquivo', (m) => m['bytes'] = -1)), 'negativo');
      rejects(enc(edit('s0App', (m) => m['bytes'] = -5)), 'negativo');
      rejects(enc(edit('banco', (m) => m['userVersion'] = -1)), 'negativo');
      rejects(enc(edit('arquivo', (m) => m['bytes'] = '10')), 'inteiro');
    });

    test('metadados incompatíveis com a v1', () {
      rejects(enc(edit('banco', (m) => m['classe'] = 'vazia')), 'classe');
      rejects(enc(edit('banco', (m) => m['encoding'] = 'UTF-16le')));
      rejects(enc(edit('arquivo', (m) => m['nome'] = '../x.db')), 'nome');
      rejects(enc(edit('arquivo', (m) => m['nome'] = r'a\b.db')), 'nome');
      rejects(enc(edit('arquivo', (m) => m['nome'] = '')), 'nome');
    });

    test('forma não canônica: espaços, ordem ou chave repetida', () {
      rejects(
        utf8.encode(const JsonEncoder.withIndent(' ').convert(json)),
        'canônica',
      );
      final reordered = {
        for (final k in json.keys.toList().reversed) k: json[k],
      };
      rejects(enc(reordered), 'canônica');
      final text = utf8.decode(encodeSeal(s));
      rejects(
        utf8.encode(text.replaceFirst('"versao":1,', '"versao":1,"versao":1,')),
        'canônica',
      );
      rejects([...encodeSeal(s), 0x0a], 'canônica');
      expect(decodeSeal(encodeSeal(s)), s);
    });

    test('construtor recusa campos inválidos (só há selos válidos)', () {
      expect(
        () => UserDatabaseSeal(
          fileName: 'a.db',
          fileBytes: -1,
          fileSha256: s.fileSha256,
          s0AppBytes: 0,
          s0AppSha256: s.s0AppSha256,
          classe: 'v0Completo',
          userVersion: 0,
          encoding: 'UTF-8',
        ),
        throwsA(isA<UserDatabaseSealFormatException>()),
      );
    });
  });

  // ======================================================================
  group('inércia', () {
    test('selar e verificar não criam nem alteram arquivos', () async {
      final before = tree();
      final s = await seal();
      expect(await verifySeal(s, candidate.path), isA<StepSucceeded<void>>());
      File(candidate.path).deleteSync();
      expect(await verifySeal(s, candidate.path), isA<StepRefused<void>>());
      final after = tree()..[candidate.path] = before[candidate.path]!;
      expect(after, before);
    });

    test('o módulo não depende de SQLite (nenhuma abertura possível)', () {
      final source = File('lib/data/user/user_database_seal.dart')
          .readAsStringSync();
      expect(source, isNot(contains('package:sqflite')));
      expect(source, isNot(contains('openDatabase')));
      expect(source, isNot(contains('writeAs')));
      expect(source, isNot(contains('.create(')));
      expect(source, isNot(contains('.openWrite(')));
    });
  });
}

String _why(StepResult<Object?> r) => switch (r) {
  StepRefused(:final motivo) ||
  StepRetryable(:final motivo) ||
  StepUncertain(:final motivo) => motivo,
  StepSucceeded() => '',
};
