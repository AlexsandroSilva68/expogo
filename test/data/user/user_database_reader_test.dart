import 'dart:io';

import 'package:expogo/data/user/user_database_gate.dart';
import 'package:expogo/data/user/user_database_inspector.dart';
import 'package:expogo/data/user/user_database_reader.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:expogo/data/user/user_database_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B2.2a — leitor inerte somente leitura. Só bancos fictícios em
/// pastas temporárias (FFI); falhas simuladas por fakes.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b22a_');
    path = p.join(directory.path, 'ficticio.db');
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<void> run(List<String> statements, {int? version}) async {
    final db = await openTemporaryUserDb(path);
    try {
      for (final s in statements) {
        await db.execute(s);
      }
      if (version != null) await db.setVersion(version);
    } finally {
      await db.close();
    }
  }

  /// Arquivos do banco (principal e auxiliares) com seus bytes.
  Future<Map<String, List<int>>> files() async => {
    for (final f in directory.listSync().whereType<File>())
      p.basename(f.path): await f.readAsBytes(),
  };

  group('leitura aceita', () {
    test('legado v0 completo → StepSucceeded com classificação e S0; conexão '
        'fechada; nenhuma escrita', () async {
      await createLegacyFixture(path);
      final before = await files();
      final factory = _RecordingFactory();

      final result = await UserDatabaseReader(factory: factory).read(path);

      expect(result, isA<StepSucceeded<UserDatabaseReadCapture>>());
      final capture = (result as StepSucceeded<UserDatabaseReadCapture>).value;
      expect(capture.classe, UserDatabaseClass.v0Completo);
      expect(capture.snapshot.app.rows['gastos']!.keys, [7, 23]);
      expect(capture.snapshot.app.rows['sqlite_sequence'], hasLength(1));
      expect(capture.snapshot.app.rows['preferencias'], hasLength(3));

      factory.expectSingleReadOnlyOpen(path);
      expect(factory.opened.single.closeCalls, 1);
      expect(factory.opened.single.inner.isOpen, isFalse,
          reason: 'o resultado não leva conexão aberta');
      expect(factory.opened.single.nonReadCalls, isEmpty);
      expect(await files(), before, reason: 'nenhum arquivo criado ou alterado');
    });

    test('banco vazio → StepSucceeded (vazia)', () async {
      await run(const []);
      final result = await UserDatabaseReader(factory: _RecordingFactory())
          .read(path);
      expect(
        (result as StepSucceeded<UserDatabaseReadCapture>).value.classe,
        UserDatabaseClass.vazia,
      );
    });

    test('v0 com android_metadata → StepSucceeded (v0Completo)', () async {
      await createLegacyFixture(path);
      await run(const [
        'CREATE TABLE android_metadata (locale TEXT)',
        "INSERT INTO android_metadata VALUES ('pt_BR')",
      ]);
      final result = await UserDatabaseReader(factory: _RecordingFactory())
          .read(path);
      final capture = (result as StepSucceeded<UserDatabaseReadCapture>).value;
      expect(capture.classe, UserDatabaseClass.v0Completo);
      expect(capture.snapshot.plat.locales, ['pt_BR']);
    });
  });

  group('classes recusadas → StepRefused, sem captura de S0, conexão fechada',
      () {
    final casos = <String, (Future<void> Function(), UserDatabaseClass)>{
      'legado parcial': (
        () => createLegacyFixture(path, shape: LegacyShape.partial),
        UserDatabaseClass.v0Parcial,
      ),
      'estrutura desconhecida': (
        () => createLegacyFixture(path, shape: LegacyShape.unknown),
        UserDatabaseClass.desconhecido,
      ),
      'versão futura': (
        () async {
          await createLegacyFixture(path);
          await run(const [], version: 2);
        },
        UserDatabaseClass.futura,
      ),
      'user_version 1 com esquema v0 (v1 divergente)': (
        () async {
          await createLegacyFixture(path);
          await run(const [], version: 1);
        },
        UserDatabaseClass.v1Divergente,
      ),
    };
    casos.forEach((caso, entrada) {
      test(caso, () async {
        await entrada.$1();
        var captures = 0;
        final factory = _RecordingFactory();
        final result = await UserDatabaseReader(
          factory: factory,
          capture: (db) {
            captures++;
            return UserDatabaseSnapshot.capture(db);
          },
        ).read(path);
        expect(result, isA<StepRefused<UserDatabaseReadCapture>>()
            .having((r) => r.motivo, 'motivo', contains(entrada.$2.name)));
        expect(captures, 0, reason: 'S0 só para classes admitidas');
        expect(factory.opened.single.closeCalls, 1);
        expect(factory.opened.single.inner.isOpen, isFalse);
      });
    });
  });

  group('falhas', () {
    test('arquivo inexistente: abertura somente leitura falha → StepRefused, '
        'e o arquivo NÃO é criado', () async {
      final result = await UserDatabaseReader(factory: _RecordingFactory())
          .read(path);
      expect(result, isA<StepRefused<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('abertura')));
      expect(File(path).existsSync(), isFalse);
      expect(directory.listSync(), isEmpty);
    });

    test('abertura lança (fake) → StepRefused, nenhuma conexão', () async {
      await createLegacyFixture(path);
      final factory = _RecordingFactory(openThrows: true);
      final result = await UserDatabaseReader(factory: factory).read(path);
      expect(result, isA<StepRefused<UserDatabaseReadCapture>>());
      expect(factory.opened, isEmpty);
    });

    test('falha durante a classificação → StepRetryable, conexão fechada',
        () async {
      await createLegacyFixture(path);
      final factory = _RecordingFactory();
      final result = await UserDatabaseReader(
        factory: factory,
        inspect: (_) async => throw StateError('falha simulada na B1'),
      ).read(path);
      expect(result, isA<StepRetryable<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('falha simulada')));
      expect(factory.opened.single.closeCalls, 1);
    });

    test('falha comum durante a captura do S0 → StepRetryable', () async {
      await createLegacyFixture(path);
      final factory = _RecordingFactory();
      final result = await UserDatabaseReader(
        factory: factory,
        capture: (_) async => throw StateError('leitura interrompida'),
      ).read(path);
      expect(result, isA<StepRetryable<UserDatabaseReadCapture>>());
      expect(factory.opened.single.closeCalls, 1);
    });

    test('captura estruturalmente impossível (SnapshotCaptureException) → '
        'StepRefused', () async {
      await createLegacyFixture(path);
      final result = await UserDatabaseReader(
        factory: _RecordingFactory(),
        capture: (_) async =>
            throw const SnapshotCaptureException('extra', 'rowid escondido'),
      ).read(path);
      expect(result, isA<StepRefused<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('rowid escondido')));
    });

    test('divergência entre as duas capturas (escritor concorrente simulado) '
        '→ StepRetryable, sem acesso gravável pelo leitor', () async {
      await createLegacyFixture(path);
      var calls = 0;
      final factory = _RecordingFactory();
      final result = await UserDatabaseReader(
        factory: factory,
        capture: (db) async {
          calls++;
          if (calls == 2) {
            // Um escritor EXTERNO ao leitor altera o banco entre as capturas.
            final writer = await openTemporaryUserDb(path);
            await writer.execute(
              "INSERT INTO preferencias VALUES ('nova', 'x')",
            );
            await writer.close();
          }
          return UserDatabaseSnapshot.capture(db);
        },
      ).read(path);
      expect(result, isA<StepRetryable<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('divergiu')));
      factory.expectSingleReadOnlyOpen(path);
      expect(factory.opened.single.nonReadCalls, isEmpty);
    });

    test('classificação que muda entre as capturas → StepRetryable', () async {
      await createLegacyFixture(path);
      var calls = 0;
      const real = UserDatabaseInspector();
      final result = await UserDatabaseReader(
        factory: _RecordingFactory(),
        inspect: (db) async {
          calls++;
          final r = await real.inspect(db);
          return calls == 1
              ? r
              : UserDatabaseInspection(classe: UserDatabaseClass.vazia);
        },
      ).read(path);
      expect(result, isA<StepRetryable<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('classificação')));
    });
  });

  group('ordem: a 2ª captura só acontece se a 2ª classificação continuar '
      'admitida e igual', () {
    test('1ª v0Completo, 2ª desconhecido → StepRetryable, exatamente UMA '
        'captura, conexão fechada, nenhuma abertura gravável', () async {
      await createLegacyFixture(path);
      var inspections = 0;
      var captures = 0;
      const real = UserDatabaseInspector();
      final factory = _RecordingFactory();
      final result = await UserDatabaseReader(
        factory: factory,
        inspect: (db) async {
          inspections++;
          return inspections == 1
              ? real.inspect(db)
              : UserDatabaseInspection(
                  classe: UserDatabaseClass.desconhecido,
                  motivos: const ['simulado'],
                );
        },
        capture: (db) {
          captures++;
          return UserDatabaseSnapshot.capture(db);
        },
      ).read(path);

      expect(result, isA<StepRetryable<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('v0Completo → desconhecido')));
      expect(captures, 1);
      expect(inspections, 2);
      expect(factory.opened.single.closeCalls, 1);
      expect(factory.opened.single.inner.isOpen, isFalse);
      factory.expectSingleReadOnlyOpen(path);
      expect(factory.opened.single.nonReadCalls, isEmpty);
    });

    test('2ª classe recusada que faria a captura lançar '
        'SnapshotCaptureException: a 2ª captura não roda, e o resultado é '
        'StepRetryable (não Refused)', () async {
      await createLegacyFixture(path);
      var inspections = 0;
      var captures = 0;
      const real = UserDatabaseInspector();
      final result = await UserDatabaseReader(
        factory: _RecordingFactory(),
        inspect: (db) async {
          inspections++;
          if (inspections == 2) {
            // Escritor externo cria uma tabela cujas colunas escondem os três
            // nomes do rowid: a B1 a classifica como desconhecido, e uma
            // captura de S0 lançaria SnapshotCaptureException.
            final writer = await openTemporaryUserDb(path);
            await writer.execute(
              'CREATE TABLE extra (rowid INTEGER, _rowid_ INTEGER, '
              'oid INTEGER, valor TEXT)',
            );
            await writer.execute("INSERT INTO extra VALUES (1, 1, 1, 'A')");
            await writer.close();
          }
          return real.inspect(db);
        },
        capture: (db) {
          captures++;
          return UserDatabaseSnapshot.capture(db);
        },
      ).read(path);

      expect(result, isA<StepRetryable<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('desconhecido')));
      expect(captures, 1, reason: 'a captura que lançaria não foi executada');
    });

    test('fechamento que lança depois da 2ª classificação divergente → '
        'StepUncertain (precedência preservada)', () async {
      await createLegacyFixture(path);
      var inspections = 0;
      const real = UserDatabaseInspector();
      final result = await UserDatabaseReader(
        factory: _RecordingFactory(closeThrows: true),
        inspect: (db) async {
          inspections++;
          return inspections == 1
              ? real.inspect(db)
              : UserDatabaseInspection(classe: UserDatabaseClass.desconhecido);
        },
      ).read(path);
      expect(result, isA<StepUncertain<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('recuperável')));
    });
  });

  group('imutabilidade profunda do retrato', () {
    Future<UserDatabaseReadCapture> readOk({
      InspectDatabase? inspect,
      CaptureSnapshot? capture,
    }) async {
      final result = await UserDatabaseReader(
        factory: _RecordingFactory(),
        inspect: inspect,
        capture: capture,
      ).read(path);
      return (result as StepSucceeded<UserDatabaseReadCapture>).value;
    }

    setUp(() async {
      await createLegacyFixture(path);
      // BLOB num valor de preferência (afinidade TEXT não converte BLOB) e
      // metadata da plataforma, para cobrir esses casos.
      final db = await openTemporaryUserDb(path);
      await db.execute(
        "INSERT INTO preferencias VALUES ('blob_ficticio', x'00ff10')",
      );
      await db.execute('CREATE TABLE android_metadata (locale TEXT)');
      await db.execute("INSERT INTO android_metadata VALUES ('pt_BR')");
      await db.close();
    });

    test('mapas de registros (tabela, rowid e coluna) não podem ser '
        'modificados', () async {
      final c = await readOk();
      final rows = c.snapshot.app.rows;
      expect(() => rows.remove('gastos'), throwsUnsupportedError);
      expect(() => rows['nova'] = {}, throwsUnsupportedError);
      expect(() => rows['gastos']!.remove(7), throwsUnsupportedError);
      expect(() => rows['gastos']![99] = {}, throwsUnsupportedError);
      expect(
        () => rows['gastos']![7]!['valor_centavos'] =
            const SnapshotValue('integer', '1'),
        throwsUnsupportedError,
      );
      expect(() => rows['gastos']![7]!.clear(), throwsUnsupportedError);
    });

    test('listas (motivos, tabelas v0, locales) não podem ser modificadas',
        () async {
      final c = await readOk();
      expect(() => c.inspection.tabelasV0.add('x'), throwsUnsupportedError);
      expect(() => c.inspection.motivos.add('x'), throwsUnsupportedError);
      expect(() => c.snapshot.plat.locales.add('x'), throwsUnsupportedError);
      expect(() => c.snapshot.plat.locales[0] = 'en_US',
          throwsUnsupportedError);
    });

    test('esquema e metadata não podem ser modificados', () async {
      final c = await readOk();
      final schema = c.snapshot.app.schema;
      expect(() => schema['table:x:x'] = 'CREATE TABLE x (a)',
          throwsUnsupportedError);
      expect(() => schema.remove(schema.keys.first), throwsUnsupportedError);
      expect(c.snapshot.plat.locales, ['pt_BR']);
      expect(c.inspection.comMetadataDaPlataforma, isTrue);
    });

    test('BLOB: tipo e valor preservados; representado como texto '
        'hexadecimal imutável (forma do S0 da B1), sem bytes mutáveis '
        'expostos', () async {
      final c = await readOk();
      final blob = c.snapshot.app.rows['preferencias']!.values
          .singleWhere((r) => r['chave']!.canonical == 'blob_ficticio')['valor']!;
      expect(blob.sqliteType, 'blob');
      expect(blob.canonical, '00ff10');
      expect(blob.canonical, isA<String>());
    });

    test('alterar as estruturas ORIGINAIS da PRIMEIRA captura (as usadas no '
        'resultado) depois da leitura não muda o resultado', () async {
      // Só as referências da PRIMEIRA inspeção e da PRIMEIRA captura são
      // guardadas: são elas que o leitor usa para construir o resultado. A
      // segunda chamada não sobrescreve nada.
      UserDatabaseSnapshot? firstSnapshot;
      UserDatabaseInspection? firstInspection;
      List<String>? firstMotivos;
      List<String>? firstTabelas;
      const real = UserDatabaseInspector();
      final c = await readOk(
        inspect: (db) async {
          final i = await real.inspect(db);
          if (firstInspection != null) return i;
          // Listas mutáveis, para provar que não são compartilhadas.
          firstMotivos = ['motivo original'];
          firstTabelas = [...i.tabelasV0];
          return firstInspection = UserDatabaseInspection(
            classe: i.classe,
            motivos: firstMotivos!,
            userVersion: i.userVersion,
            capability: i.capability,
            comMetadataDaPlataforma: i.comMetadataDaPlataforma,
            tabelasV0: firstTabelas!,
          );
        },
        capture: (db) async {
          final s = await UserDatabaseSnapshot.capture(db);
          return firstSnapshot ??= s;
        },
      );
      final referencia = await readOk();
      final original = firstSnapshot!;

      // Nenhuma estrutura do resultado é a mesma da primeira captura.
      expect(identical(c.snapshot, original), isFalse);
      expect(identical(c.snapshot.app.rows, original.app.rows), isFalse);
      expect(
        identical(c.snapshot.app.rows['gastos'], original.app.rows['gastos']),
        isFalse,
      );
      expect(
        identical(
          c.snapshot.app.rows['gastos']![23],
          original.app.rows['gastos']![23],
        ),
        isFalse,
      );
      expect(identical(c.snapshot.app.schema, original.app.schema), isFalse);
      expect(identical(c.snapshot.plat.locales, original.plat.locales), isFalse);
      expect(identical(c.inspection, firstInspection), isFalse);
      expect(identical(c.inspection.motivos, firstMotivos), isFalse);
      expect(identical(c.inspection.tabelasV0, firstTabelas), isFalse);

      // Mutações nos originais da PRIMEIRA captura (mutáveis na B1).
      original.app.rows['gastos']!.remove(7);
      original.app.rows['gastos']![23]!['descricao'] =
          const SnapshotValue('text', 'adulterado');
      original.app.rows.remove('preferencias');
      original.app.schema.clear();
      original.plat.locales.add('en_US');
      firstMotivos!.add('adulterado');
      firstTabelas!.clear();
      // As mutações pegaram de fato nos originais.
      expect(original.app.rows['gastos']!.keys, [23]);
      expect(original.app.schema, isEmpty);

      expect(c.snapshot.app.rows['gastos']!.keys, [7, 23]);
      expect(c.snapshot.app.rows['gastos']![23]!['descricao']!.canonical, 'Água');
      expect(c.snapshot.app.rows['preferencias'], hasLength(4));
      expect(c.snapshot.app.schema, isNotEmpty);
      expect(c.snapshot.plat.locales, ['pt_BR']);
      expect(c.inspection.motivos, ['motivo original']);
      expect(c.inspection.tabelasV0, hasLength(4));
      // E continua equivalente a uma leitura independente.
      final cmp = c.snapshot.compareWith(referencia.snapshot);
      expect(cmp.equivalente, isTrue, reason: '$cmp');
      expect(cmp.toleradas, isEmpty);
    });

    test('a cópia conserva todos os valores e tipos (equivalente ao S0 '
        'da PRIMEIRA captura, nos dois sentidos) e os dados da primeira '
        'inspeção', () async {
      UserDatabaseSnapshot? firstSnapshot;
      UserDatabaseInspection? firstInspection;
      const real = UserDatabaseInspector();
      final c = await readOk(
        inspect: (db) async {
          final i = await real.inspect(db);
          return firstInspection ??= i;
        },
        capture: (db) async {
          final s = await UserDatabaseSnapshot.capture(db);
          return firstSnapshot ??= s;
        },
      );
      final original = firstSnapshot!;
      final originalInspection = firstInspection!;
      expect(identical(c.snapshot, original), isFalse);
      expect(identical(c.inspection, originalInspection), isFalse);
      final ida = c.snapshot.compareWith(original);
      final volta = original.compareWith(c.snapshot);
      expect(ida.equivalente && ida.toleradas.isEmpty, isTrue, reason: '$ida');
      expect(volta.equivalente && volta.toleradas.isEmpty, isTrue,
          reason: '$volta');
      expect(c.snapshot.app.userVersion, original.app.userVersion);
      expect(c.snapshot.app.schema, original.app.schema);
      expect(c.snapshot.plat.present, original.plat.present);
      expect(c.snapshot.plat.structureValid, original.plat.structureValid);
      expect(c.inspection.classe, originalInspection.classe);
      expect(c.inspection.userVersion, originalInspection.userVersion);
      expect(c.inspection.capability.toString(),
          originalInspection.capability.toString());
      expect(c.inspection.tabelasV0, originalInspection.tabelasV0);
      // Tipos SQLite variados preservados.
      final tipos = {
        for (final t in c.snapshot.app.rows.values)
          for (final r in t.values)
            for (final v in r.values) v.sqliteType,
      };
      expect(tipos, containsAll(['integer', 'text', 'null', 'blob']));
    });
  });

  group('fechamento que falha → StepUncertain, nunca Refused nem Retryable',
      () {
    test('depois de uma leitura bem-sucedida', () async {
      await createLegacyFixture(path);
      final factory = _RecordingFactory(closeThrows: true);
      final result = await UserDatabaseReader(factory: factory).read(path);
      expect(result, isA<StepUncertain<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('sucesso')));
      expect(factory.opened.single.closeCalls, 1);
    });

    test('depois de uma classe recusada', () async {
      await createLegacyFixture(path, shape: LegacyShape.partial);
      final result = await UserDatabaseReader(
        factory: _RecordingFactory(closeThrows: true),
      ).read(path);
      expect(result, isA<StepUncertain<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('recusa')));
    });

    test('depois de uma falha recuperável', () async {
      await createLegacyFixture(path);
      final result = await UserDatabaseReader(
        factory: _RecordingFactory(closeThrows: true),
        capture: (_) async => throw StateError('x'),
      ).read(path);
      expect(result, isA<StepUncertain<UserDatabaseReadCapture>>()
          .having((r) => r.motivo, 'motivo', contains('recuperável')));
    });
  });

  group('somente leitura', () {
    test('opções: readOnly true, singleInstance false, sem versão e sem '
        'callbacks', () {
      final o = UserDatabaseReader.openOptions;
      expect(o.readOnly, isTrue);
      expect(o.singleInstance, isFalse);
      expect(o.version, isNull);
      expect(o.onConfigure, isNull);
      expect(o.onCreate, isNull);
      expect(o.onUpgrade, isNull);
      expect(o.onDowngrade, isNull);
      expect(o.onOpen, isNull);
    });

    test('todas as consultas do leitor são de leitura (SELECT/PRAGMA sem '
        'atribuição); nenhuma chamada gravável', () async {
      await createLegacyFixture(path);
      final factory = _RecordingFactory();
      await UserDatabaseReader(factory: factory).read(path);
      final db = factory.opened.single;
      expect(db.sql, isNotEmpty);
      for (final sql in db.sql) {
        final s = sql.trimLeft().toUpperCase();
        expect(
          s.startsWith('SELECT') || (s.startsWith('PRAGMA') && !s.contains('=')),
          isTrue,
          reason: sql,
        );
      }
      expect(db.nonReadCalls, isEmpty);
    });

    test('a conexão aberta é de fato somente leitura (escrita direta '
        'falha)', () async {
      await createLegacyFixture(path);
      final db = await databaseFactoryFfi.openDatabase(
        path,
        options: UserDatabaseReader.openOptions,
      );
      try {
        await expectLater(
          db.execute("INSERT INTO preferencias VALUES ('x', 'y')"),
          throwsA(anything),
        );
      } finally {
        await db.close();
      }
    });
  });

  test('integração com o gate da B2.1: sucesso → entregue; os dados podem '
      'ser liberados com encerramento confirmado', () async {
    await createLegacyFixture(path);
    final gate = UserDatabaseGate(
      identity: const ProcessIdentity('teste'),
      clock: () => Duration.zero,
    );
    final reader = UserDatabaseReader(factory: _RecordingFactory());
    final outcome = await gate.prepare((_) => reader.read(path));
    expect(outcome, isA<PreparationAccepted<UserDatabaseReadCapture>>());
    expect(gate.state, PreparationState.entregue);
    gate.releaseDelivery(closeConfirmed: true);
    expect(gate.state, PreparationState.livre);
  });
}

/// Factory FFI que registra as aberturas e embrulha as conexões.
class _RecordingFactory implements DatabaseFactory {
  _RecordingFactory({this.openThrows = false, this.closeThrows = false});

  final bool openThrows;
  final bool closeThrows;
  final List<_RecordingDb> opened = [];
  final List<(String, OpenDatabaseOptions?)> openCalls = [];

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    openCalls.add((path, options));
    if (openThrows) throw StateError('abertura simulada falhou');
    final inner = await databaseFactoryFfi.openDatabase(path, options: options);
    final db = _RecordingDb(inner, closeThrows: closeThrows);
    opened.add(db);
    return db;
  }

  void expectSingleReadOnlyOpen(String path) {
    expect(openCalls, hasLength(1));
    final (openedPath, options) = openCalls.single;
    expect(openedPath, path);
    expect(options!.readOnly, isTrue);
    expect(options.singleInstance, isFalse);
    expect(options.version, isNull);
    expect(options.onCreate, isNull);
    expect(options.onUpgrade, isNull);
    expect(options.onDowngrade, isNull);
    expect(options.onConfigure, isNull);
    expect(options.onOpen, isNull);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('DatabaseFactory.${invocation.memberName}');
}

/// Conexão que registra o SQL lido, conta os fechamentos e recusa qualquer
/// outra operação (que seria uma tentativa de escrita ou de uso inesperado).
class _RecordingDb implements Database {
  _RecordingDb(this.inner, {required this.closeThrows});

  final Database inner;
  final bool closeThrows;
  final List<String> sql = [];
  final List<Symbol> nonReadCalls = [];
  int closeCalls = 0;

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    this.sql.add(sql);
    return inner.rawQuery(sql, arguments);
  }

  @override
  Future<void> close() async {
    closeCalls++;
    await inner.close(); // o recurso real é solto mesmo no teste de falha
    if (closeThrows) throw StateError('close simulado falhou');
  }

  @override
  bool get isOpen => inner.isOpen;

  @override
  String get path => inner.path;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    nonReadCalls.add(invocation.memberName);
    throw UnsupportedError('Database.${invocation.memberName}');
  }
}
