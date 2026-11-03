import 'dart:io';

import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/data/user/user_database_inspector.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2B1 — classificador inerte. Só bancos fictícios em pastas
/// temporárias, abertos e fechados pelo próprio teste; nenhuma factory
/// global, nenhum caminho real do app.
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_b1_');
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

  Future<UserDatabaseInspection> inspect({String? sqliteVersion}) async {
    final db = await openTemporaryUserDb(path);
    try {
      return await UserDatabaseInspector(
        sqliteVersionOverride: sqliteVersion,
      ).inspect(db);
    } finally {
      await db.close();
    }
  }

  /// Esquema v0 com substituições pontuais no SQL de uma tabela.
  List<String> v0With({
    Map<String, String Function(String)> change = const {},
    List<String> extra = const [],
  }) => [
    for (final entry in legacySchema.entries)
      (change[entry.key] ?? (s) => s)(entry.value),
    ...extra,
  ];

  const androidMetadata = [
    'CREATE TABLE android_metadata (locale TEXT)',
    "INSERT INTO android_metadata VALUES ('en_US')",
  ];

  group('classes aceitas', () {
    test('banco vazio legítimo → vazia', () async {
      await run(const []);
      final r = await inspect();
      expect(r.classe, UserDatabaseClass.vazia, reason: '$r');
      expect(r.comMetadataDaPlataforma, isFalse);
    });

    test('banco vazio só com android_metadata válida → vazia', () async {
      await run(androidMetadata);
      final r = await inspect();
      expect(r.classe, UserDatabaseClass.vazia, reason: '$r');
      expect(r.comMetadataDaPlataforma, isTrue);
    });

    test('legado v0 completo (fixture) → v0Completo', () async {
      await createLegacyFixture(path);
      final r = await inspect();
      expect(r.classe, UserDatabaseClass.v0Completo, reason: '$r');
      expect(r.tabelasV0, ['favoritos', 'visitas', 'gastos', 'preferencias']);
    });

    test('legado v0 completo com android_metadata → v0Completo', () async {
      await createLegacyFixture(path);
      await run(androidMetadata);
      final r = await inspect();
      expect(r.classe, UserDatabaseClass.v0Completo, reason: '$r');
      expect(r.comMetadataDaPlataforma, isTrue);
    });

    test('v0 criado pelo MinhaFeiraStore real (SQL com IF NOT EXISTS) → '
        'v0Completo', () async {
      final store = MinhaFeiraStore(
        openDatabase: () => openTemporaryUserDb(path),
      );
      await store.load();
      await store.close();
      final r = await inspect();
      expect(r.classe, UserDatabaseClass.v0Completo, reason: '$r');
    });
  });

  group('classes recusadas', () {
    test('legado parcial → v0Parcial, com as tabelas presentes', () async {
      await createLegacyFixture(path, shape: LegacyShape.partial);
      final r = await inspect();
      expect(r.classe, UserDatabaseClass.v0Parcial, reason: '$r');
      expect(r.tabelasV0, ['favoritos']);
    });

    test('legado com coluna e tabela desconhecidas → desconhecido', () async {
      await createLegacyFixture(path, shape: LegacyShape.unknown);
      expect((await inspect()).classe, UserDatabaseClass.desconhecido);
    });

    test('user_version 2 → futura', () async {
      await createLegacyFixture(path);
      await run(const [], version: 2);
      expect((await inspect()).classe, UserDatabaseClass.futura);
    });

    test('user_version −1 → versaoInvalida', () async {
      await createLegacyFixture(path);
      await run(const ['PRAGMA user_version = -1']);
      expect((await inspect()).classe, UserDatabaseClass.versaoInvalida);
    });

    test('user_version 1 com esquema v0 → v1Divergente (nunca "v1 válido")',
        () async {
      await createLegacyFixture(path);
      await run(const [], version: 1);
      expect((await inspect()).classe, UserDatabaseClass.v1Divergente);
    });

    test('versão do SQLite não reconhecida → naoValidavel', () async {
      await createLegacyFixture(path);
      final r = await inspect(sqliteVersion: 'versão-estranha');
      expect(r.classe, UserDatabaseClass.naoValidavel, reason: '$r');
    });

    test('páginas corrompidas → ilegivel', () async {
      await createLegacyFixture(path);
      final file = File(path);
      final bytes = await file.readAsBytes();
      // Corrompe páginas de dados (a partir da 2ª), preservando o cabeçalho.
      for (var i = 4096; i < bytes.length; i += 7) {
        bytes[i] = 0xA5;
      }
      await file.writeAsBytes(bytes, flush: true);
      final r = await inspect();
      expect(r.classe, UserDatabaseClass.ilegivel, reason: '$r');
    });
  });

  group('fixtures adversariais → desconhecido', () {
    final casos = <String, List<String> Function()>{
      'gastos sem AUTOINCREMENT': () => v0With(
        change: {'gastos': (s) => s.replaceFirst(' AUTOINCREMENT', '')},
      ),
      'gastos sem CHECK': () => v0With(
        change: {
          'gastos': (s) => s.replaceFirst(' CHECK (valor_centavos > 0)', ''),
        },
      ),
      'CHECK alterado (>= em vez de >)': () => v0With(
        change: {
          'gastos': (s) => s.replaceFirst('valor_centavos > 0', 'valor_centavos >= 0'),
        },
      ),
      'trigger inesperada': () => v0With(
        extra: [
          'CREATE TRIGGER t_extra AFTER INSERT ON favoritos BEGIN SELECT 1; END',
        ],
      ),
      'índice inesperado': () => v0With(
        extra: ['CREATE INDEX idx_extra ON gastos (criado_em)'],
      ),
      'índice único inesperado': () => v0With(
        extra: ['CREATE UNIQUE INDEX idx_unico ON visitas (ordem)'],
      ),
      'view': () => v0With(extra: ['CREATE VIEW v AS SELECT * FROM gastos']),
      'tabela extra': () => v0With(extra: ['CREATE TABLE extra (a TEXT)']),
      'foreign key': () => v0With(
        change: {
          'favoritos': (s) => s.replaceFirst(
            'categoria TEXT,',
            'categoria TEXT REFERENCES preferencias(chave),',
          ),
        },
      ),
      'tipo de coluna trocado': () => v0With(
        change: {'visitas': (s) => s.replaceFirst('ordem INTEGER', 'ordem TEXT')},
      ),
      'NOT NULL removido': () => v0With(
        change: {
          'favoritos': (s) => s.replaceFirst('nome TEXT NOT NULL', 'nome TEXT'),
        },
      ),
      'padrão alterado': () => v0With(
        change: {'visitas': (s) => s.replaceFirst('DEFAULT 0', 'DEFAULT 1')},
      ),
      'WITHOUT ROWID': () => v0With(
        change: {'preferencias': (s) => '$s WITHOUT ROWID'},
      ),
      'nome com outra caixa': () => v0With(
        change: {
          'favoritos': (s) => s.replaceFirst('TABLE favoritos', 'TABLE Favoritos'),
        },
      ),
      'nome entre aspas': () => v0With(
        change: {
          'preferencias': (s) =>
              s.replaceFirst('TABLE preferencias', 'TABLE "preferencias"'),
        },
      ),
      'sqlite_stat1 (ANALYZE)': () => v0With(extra: ['ANALYZE']),
      'entrada inesperada em sqlite_sequence': () => v0With(
        extra: ["INSERT INTO sqlite_sequence (name, seq) VALUES ('outra', 5)"],
      ),
      'objetos sem tabelas convencionais (só uma view)': () => [
        'CREATE VIEW so_view AS SELECT 1 AS um',
      ],
      'tabela desconhecida sozinha': () => ['CREATE TABLE qualquer (a TEXT)'],
    };

    casos.forEach((caso, statements) {
      test(caso, () async {
        await run(statements());
        final before = await _rawDump(path);
        final r = await inspect();
        expect(r.classe, UserDatabaseClass.desconhecido, reason: '$r');
        // A inspeção não altera o estado lógico (retrato bruto genérico:
        // funciona também com WITHOUT ROWID, que o S0 não suporta).
        expect(await _rawDump(path), before);
      });
    });
  });

  group('android_metadata: só a estrutura exata', () {
    final casos = <String, List<String>>{
      'coluna extra': [
        'CREATE TABLE android_metadata (locale TEXT, extra TEXT)',
      ],
      'duas linhas': [
        'CREATE TABLE android_metadata (locale TEXT)',
        "INSERT INTO android_metadata VALUES ('en_US')",
        "INSERT INTO android_metadata VALUES ('pt_BR')",
      ],
      'tipo INTEGER': ['CREATE TABLE android_metadata (locale INTEGER)'],
      'valor não textual': [
        'CREATE TABLE android_metadata (locale TEXT)',
        'INSERT INTO android_metadata VALUES (NULL)',
      ],
      'NOT NULL': ['CREATE TABLE android_metadata (locale TEXT NOT NULL)'],
      'nome parecido (android_metadata2)': [
        'CREATE TABLE android_metadata2 (locale TEXT)',
      ],
      'índice sobre a metadata': [
        ...androidMetadata,
        'CREATE INDEX idx_locale ON android_metadata (locale)',
      ],
    };
    casos.forEach((caso, statements) {
      test(caso, () async {
        await createLegacyFixture(path);
        await run(statements);
        final r = await inspect();
        expect(r.classe, UserDatabaseClass.desconhecido, reason: '$r');
      });
    });
  });

  group('caminho alternativo (SQLite sem table_xinfo, como no Android 7)', () {
    final casos = <String, (Future<void> Function(), UserDatabaseClass)>{
      'vazia': (() => run(const []), UserDatabaseClass.vazia),
      'vazia com metadata': (() => run(androidMetadata), UserDatabaseClass.vazia),
      'v0 completo': (() => createLegacyFixture(path), UserDatabaseClass.v0Completo),
      'v0 parcial': (
        () => createLegacyFixture(path, shape: LegacyShape.partial),
        UserDatabaseClass.v0Parcial,
      ),
      'desconhecido': (
        () => createLegacyFixture(path, shape: LegacyShape.unknown),
        UserDatabaseClass.desconhecido,
      ),
      'sem AUTOINCREMENT': (
        () => run(v0With(
          change: {'gastos': (s) => s.replaceFirst(' AUTOINCREMENT', '')},
        )),
        UserDatabaseClass.desconhecido,
      ),
      'sem CHECK': (
        () => run(v0With(
          change: {
            'gastos': (s) => s.replaceFirst(' CHECK (valor_centavos > 0)', ''),
          },
        )),
        UserDatabaseClass.desconhecido,
      ),
      'trigger': (
        () => run(v0With(
          extra: ['CREATE TRIGGER t AFTER INSERT ON gastos BEGIN SELECT 1; END'],
        )),
        UserDatabaseClass.desconhecido,
      ),
    };
    casos.forEach((caso, entrada) {
      test(caso, () async {
        await entrada.$1();
        final principal = await inspect();
        final alternativo = await inspect(sqliteVersion: '3.9.2');
        expect(alternativo.capability!.hasTableXinfo, isFalse);
        expect(principal.capability!.hasTableXinfo, isTrue);
        expect(alternativo.classe, entrada.$2, reason: '$alternativo');
        expect(principal.classe, entrada.$2, reason: '$principal');
      });
    });
  });

  test('capacidade: table_xinfo só a partir do 3.26.0', () {
    expect(SqliteCapability.parse('3.25.9')!.hasTableXinfo, isFalse);
    expect(SqliteCapability.parse('3.26.0')!.hasTableXinfo, isTrue);
    expect(SqliteCapability.parse('3.9.2')!.hasTableXinfo, isFalse);
    expect(SqliteCapability.parse('4.0.0')!.hasTableXinfo, isTrue);
    expect(SqliteCapability.parse('3.26'), isNull);
    expect(SqliteCapability.parse('x'), isNull);
  });
}

/// Esquema, versão e conteúdo de todas as tabelas, sem depender de `rowid`.
Future<Object> _rawDump(String path) async {
  final db = await openTemporaryUserDb(path);
  try {
    final objects = await db.rawQuery(
      'SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name',
    );
    return {
      'version': await db.getVersion(),
      'objects': objects,
      for (final o in objects.where((o) => o['type'] == 'table'))
        'rows:${o['name']}': await db.rawQuery(
          'SELECT * FROM "${(o['name'] as String).replaceAll('"', '""')}"',
        ),
    };
  } finally {
    await db.close();
  }
}
