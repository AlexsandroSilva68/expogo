import 'dart:io';

import 'package:expogo/core/fair_edition.dart';
import 'package:expogo/data/user/user_database_backup.dart';
import 'package:expogo/data/user/user_database_gate.dart';
import 'package:expogo/data/user/user_database_inspector.dart';
import 'package:expogo/data/user/user_database_marker.dart';
import 'package:expogo/data/user/user_database_schema.dart';
import 'package:expogo/data/user/user_database_seal.dart';
import 'package:expogo/data/user/user_database_v1_migrator.dart';
import 'package:expogo/data/user/user_database_v1_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures/legacy_user_database.dart';

/// F5.3.2C — protocolo de preparação v1 (decisão, política e orquestração
/// isolada). Só bancos e marcadores fictícios em pastas temporárias.
void main() {
  setUpAll(sqfliteFfiInit);

  const s0 = 'ab12000000000000000000000000000000000000000000000000000000000000';

  InstallationMarker marker({
    MarkerState estado = MarkerState.preparando,
    MarkerOrigin origem = MarkerOrigin.migracao,
    int tentativas = 1,
    int interrupcoes = 0,
    MarkerAttemptResult resultado = MarkerAttemptResult.emAndamento,
    int migrador = InstallationMarker.currentMigratorVersion,
  }) => InstallationMarker(
    estado: estado,
    origem: origem,
    s0: origem == MarkerOrigin.migracao ? s0 : null,
    tentativas: tentativas,
    interrupcoesSeguidas: interrupcoes,
    ultimoResultado: resultado,
    migrador: migrador,
    atualizadoEm: '2026-11-02T12:00:00.000Z',
  );

  MarkerValid valid(InstallationMarker m) => MarkerValid(m, m.encode());

  group('decisão de boot (tabela do contrato §4)', () {
    final pronto = valid(marker(
      estado: MarkerState.pronto,
      resultado: MarkerAttemptResult.concluida,
    ));
    final prepMig = valid(marker());
    final prepNova = valid(marker(origem: MarkerOrigin.nova));
    const invalido = MarkerInvalid('lixo');

    final casos = <String, (UserDatabaseClass?, MarkerRead, bool, Type, String?)>{
      'ausente + sem marcador + sem backup → criar':
          (null, const MarkerAbsent(), false, V1CreateDecision, null),
      'vazio + preparando(nova) → repetir criação':
          (UserDatabaseClass.vazia, prepNova, false, V1CreateDecision, null),
      'vazio + pronto → bloqueia (banco perdido)':
          (UserDatabaseClass.vazia, pronto, false, V1BlockDecision, 'bancoPerdido'),
      'vazio + preparando(migracao) → bloqueia':
          (UserDatabaseClass.vazia, prepMig, false, V1BlockDecision, 'bancoPerdido'),
      'vazio + backup → bloqueia':
          (null, const MarkerAbsent(), true, V1BlockDecision, 'backupSemBanco'),
      'v0 + sem marcador → migrar':
          (UserDatabaseClass.v0Completo, const MarkerAbsent(), false, V1MigrateDecision, null),
      'v0 + sem marcador + backup → migrar (backup reaproveitado)':
          (UserDatabaseClass.v0Completo, const MarkerAbsent(), true, V1MigrateDecision, null),
      'v0 + preparando(migracao) + backup → nova tentativa':
          (UserDatabaseClass.v0Completo, prepMig, true, V1MigrateDecision, null),
      'v0 + preparando(migracao) sem backup → bloqueia':
          (UserDatabaseClass.v0Completo, prepMig, false, V1BlockDecision, 'backupAusente'),
      'v0 + pronto → bloqueia (v0 depois de v1)':
          (UserDatabaseClass.v0Completo, pronto, true, V1BlockDecision, 'v0Inesperado'),
      'v0 + preparando(nova) → bloqueia':
          (UserDatabaseClass.v0Completo, prepNova, false, V1BlockDecision, 'v0Inesperado'),
      'v1 + pronto → abrir':
          (UserDatabaseClass.v1Completo, pronto, false, V1OpenDecision, null),
      'v1 + preparando → finalizar':
          (UserDatabaseClass.v1Completo, prepMig, true, V1FinalizeDecision, null),
      'v1 + sem marcador → reconstituir':
          (UserDatabaseClass.v1Completo, const MarkerAbsent(), false, V1ReconstituteDecision, null),
      'v1 + marcador inválido → bloqueia, sem reconstituir':
          (UserDatabaseClass.v1Completo, invalido, false, V1BlockDecision, 'marcadorInvalido'),
      'v0 + marcador inválido → bloqueia':
          (UserDatabaseClass.v0Completo, invalido, false, V1BlockDecision, 'marcadorInvalido'),
      'marcador ilegível → bloqueia nesta sessão':
          (UserDatabaseClass.v1Completo, const MarkerUnreadable('E/S'), false, V1BlockDecision, 'marcadorIlegivel'),
      'v1 divergente → bloqueia':
          (UserDatabaseClass.v1Divergente, pronto, false, V1BlockDecision, 'classe_v1Divergente'),
      'v0 parcial → bloqueia':
          (UserDatabaseClass.v0Parcial, const MarkerAbsent(), false, V1BlockDecision, 'classe_v0Parcial'),
      'versão futura → bloqueia':
          (UserDatabaseClass.futura, const MarkerAbsent(), false, V1BlockDecision, 'classe_futura'),
    };
    casos.forEach((caso, c) {
      test(caso, () {
        final d = decideV1Boot(classe: c.$1, marker: c.$2, backupPresente: c.$3);
        expect(d.runtimeType, c.$4, reason: '$d');
        if (c.$5 != null) expect((d as V1BlockDecision).block.codigo, c.$5);
      });
    });
  });

  group('política de tentativas (aprovada)', () {
    const policy = V1AttemptPolicy();
    V1Block? eval(InstallationMarker m, {bool manual = false}) =>
        policy.evaluate(m, manualRetry: manual);

    test('transitória e incerta: sempre nova tentativa', () {
      expect(eval(marker(resultado: MarkerAttemptResult.transitoria, tentativas: 9)), isNull);
      expect(eval(marker(resultado: MarkerAttemptResult.incerta, tentativas: 9)), isNull);
    });

    test('interrupção: tenta até a terceira seguida; depois só manual', () {
      expect(eval(marker(interrupcoes: 0)), isNull);
      expect(eval(marker(tentativas: 2, interrupcoes: 1)), isNull);
      final b = eval(marker(tentativas: 3, interrupcoes: 2));
      expect(b?.codigo, 'interrupcoesRepetidas');
      expect(b!.manualRetryAllowed, isTrue);
      expect(eval(marker(tentativas: 3, interrupcoes: 2), manual: true), isNull);
    });

    test('estrutural: não repete com o mesmo migrador; repete com outro ou manual', () {
      final m = marker(resultado: MarkerAttemptResult.estrutural);
      expect(eval(m)?.codigo, 'falhaEstrutural');
      expect(eval(m, manual: true), isNull);
      expect(
        eval(marker(resultado: MarkerAttemptResult.estrutural, migrador: 99)),
        isNull,
      );
    });

    test('nenhum bloqueio só por contador de tentativas', () {
      expect(
        eval(marker(resultado: MarkerAttemptResult.transitoria, tentativas: 1000)),
        isNull,
      );
    });
  });

  group('preparação de ponta a ponta (bancos fictícios)', () {
    late Directory directory;
    late String dbPath;
    late InstallationMarkerStore markers;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('expogo_prep_');
      dbPath = p.join(directory.path, 'expogo_usuario.db');
      markers = InstallationMarkerStore(
        p.join(directory.path, UserDatabaseBackup.stagingParentName),
      );
    });
    tearDown(() async => directory.delete(recursive: true));

    UserDatabaseV1Preparation prep({
      UserDatabaseV1Migrator Function()? migrator,
    }) => UserDatabaseV1Preparation(
      factory: databaseFactoryFfi,
      databasePath: dbPath,
      backupDir: directory.path,
      markerStore: markers,
      now: () => DateTime.utc(2026, 11, 2, 12),
      migratorFactory: migrator,
    );

    UserDatabaseV1Migrator failing(V1Step at, {String? edition}) =>
        UserDatabaseV1Migrator(
          factory: databaseFactoryFfi,
          path: dbPath,
          editionId: edition ?? FairEdition.currentId,
          afterStep: (s) async {
            if (s == at) throw StateError('falha injetada');
          },
        );

    Future<UserDatabaseClass> classe() async {
      final db = await openTemporaryUserDb(dbPath);
      try {
        return (await const UserDatabaseInspector().inspect(db)).classe;
      } finally {
        await db.close();
      }
    }

    Future<Map<String, Object?>> raw() async {
      final db = await openTemporaryUserDb(dbPath);
      try {
        return await legacySnapshot(db);
      } finally {
        await db.close();
      }
    }

    Future<InstallationMarker> current() async =>
        (await markers.read() as MarkerValid).marker;

    Future<String> publishBackup() async {
      final r = await UserDatabaseBackup(
        factory: databaseFactoryFfi,
        sourcePath: dbPath,
        backupDir: directory.path,
      ).run();
      return (r as StepSucceeded<PublishedBackup>).value.seal.s0AppSha256;
    }

    Future<void> writeMarker(InstallationMarker m) async {
      final r = await markers.write(m, expected: await markers.read());
      expect(r, isA<MarkerWritten>());
    }

    InstallationMarker prepMigracao(String hash, {
      int tentativas = 1,
      int interrupcoes = 0,
      MarkerAttemptResult resultado = MarkerAttemptResult.emAndamento,
    }) => InstallationMarker(
      estado: MarkerState.preparando,
      origem: MarkerOrigin.migracao,
      s0: hash,
      tentativas: tentativas,
      interrupcoesSeguidas: interrupcoes,
      ultimoResultado: resultado,
      atualizadoEm: '2026-11-02T11:00:00.000Z',
    );

    test('banco novo: v1 criado e marcador pronto(nova); reabrir só abre', () async {
      final r = await prep().run();
      expect(r, isA<V1Ready>(), reason: '$r');
      expect((r as V1Ready).origem, MarkerOrigin.nova);
      expect(await classe(), UserDatabaseClass.v1Completo);
      final m = await current();
      expect((m.estado, m.origem, m.tentativas), (MarkerState.pronto, MarkerOrigin.nova, 1));
      final bytes = (await markers.read() as MarkerValid).bytes;

      expect(await prep().run(), isA<V1Ready>());
      expect((await markers.read() as MarkerValid).bytes, bytes);
    });

    test('migração: backup selado, marcador pronto(migracao) com o S0 do selo', () async {
      await createLegacyFixture(dbPath);
      final r = await prep().run();
      expect(r, isA<V1Ready>(), reason: '$r');
      expect((r as V1Ready).budget, const LegacyBudget(LegacyBudgetClass.aceito, 50001));
      expect(await classe(), UserDatabaseClass.v1Completo);

      final container = p.join(directory.path, UserDatabaseBackup.containerName);
      final seal = decodeSeal(
        await File(p.join(container, UserDatabaseBackup.sealName)).readAsBytes(),
      );
      expect(
        await verifySeal(seal, p.join(container, UserDatabaseBackup.bakName)),
        isA<StepSucceeded<void>>(),
      );
      final m = await current();
      expect((m.estado, m.origem, m.s0), (MarkerState.pronto, MarkerOrigin.migracao, seal.s0AppSha256));
    });

    test('pré-validação falha: nada é escrito (nem backup, nem marcador)', () async {
      await createLegacyFixture(dbPath);
      final db = await openTemporaryUserDb(dbPath);
      await db.execute("INSERT INTO visitas VALUES ('X', 'n', NULL, 1, 2)");
      await db.close();
      final before = await raw();
      final r = await prep().run();
      expect((r as V1Blocked).block.codigo, 'preValidacao');
      expect(await raw(), before);
      expect(await markers.read(), isA<MarkerAbsent>());
      expect(
        await Directory(p.join(directory.path, UserDatabaseBackup.containerName)).exists(),
        isFalse,
      );
    });

    test('falha transitória registrada; o próximo boot tenta de novo', () async {
      await createLegacyFixture(dbPath);
      final before = await raw();
      final r = await prep(migrator: () => failing(V1Step.conferencias)).run();
      expect((r as V1Blocked).block.codigo, 'excecao');
      expect(await raw(), before);
      final m = await current();
      expect((m.estado, m.ultimoResultado, m.tentativas),
          (MarkerState.preparando, MarkerAttemptResult.transitoria, 1));

      final again = await prep().run();
      expect(again, isA<V1Ready>(), reason: '$again');
      expect((await current()).tentativas, 2);
    });

    test('falha estrutural: sem tentativa automática; manual tenta', () async {
      await createLegacyFixture(dbPath);
      final r = await prep(migrator: () => failing(V1Step.validacaoFinal, edition: 'X')).run();
      expect((r as V1Blocked).block.codigo, 'edicaoInvalida');
      expect((await current()).ultimoResultado, MarkerAttemptResult.estrutural);

      final blocked = await prep().run();
      expect((blocked as V1Blocked).block.codigo, 'falhaEstrutural');
      expect(blocked.block.manualRetryAllowed, isTrue);
      expect(await classe(), UserDatabaseClass.v0Completo);

      expect(await prep().run(manualRetry: true), isA<V1Ready>());
    });

    test('reabertura após interrupção antes do commit: nova tentativa', () async {
      await createLegacyFixture(dbPath);
      final hash = await publishBackup();
      await writeMarker(prepMigracao(hash));
      final r = await prep().run();
      expect(r, isA<V1Ready>(), reason: '$r');
      final m = await current();
      expect((m.estado, m.tentativas), (MarkerState.pronto, 2));
    });

    test('três interrupções seguidas: bloqueia até ação manual', () async {
      await createLegacyFixture(dbPath);
      final hash = await publishBackup();
      await writeMarker(prepMigracao(hash, tentativas: 3, interrupcoes: 2));
      final before = await raw();
      final r = await prep().run();
      expect((r as V1Blocked).block.codigo, 'interrupcoesRepetidas');
      expect(await raw(), before);
      expect(await prep().run(manualRetry: true), isA<V1Ready>());
    });

    test('interrupção depois do commit: o boot seguinte finaliza o marcador', () async {
      await createLegacyFixture(dbPath);
      final hash = await publishBackup();
      await writeMarker(prepMigracao(hash));
      final o = await UserDatabaseV1Migrator(
        factory: databaseFactoryFfi,
        path: dbPath,
      ).migrate(expectedS0AppSha256: hash);
      expect(o, isA<V1Migrated>());
      // Processo "morreu" aqui: o marcador ainda diz preparando.
      final r = await prep().run();
      expect(r, isA<V1Ready>(), reason: '$r');
      final m = await current();
      expect((m.estado, m.origem, m.tentativas), (MarkerState.pronto, MarkerOrigin.migracao, 1));
    });

    test('v1 sem marcador: reconstituído', () async {
      await UserDatabaseV1Migrator(factory: databaseFactoryFfi, path: dbPath).createNew();
      final r = await prep().run();
      expect((r as V1Ready).origem, MarkerOrigin.reconstituido);
      expect((await current()).origem, MarkerOrigin.reconstituido);
    });

    test('v1 com marcador inválido: bloqueia e preserva tudo', () async {
      await UserDatabaseV1Migrator(factory: databaseFactoryFfi, path: dbPath).createNew();
      await Directory(markers.directory).create(recursive: true);
      await File(markers.path).writeAsString('{"formato":1');
      final before = await raw();
      final r = await prep().run();
      expect((r as V1Blocked).block.codigo, 'marcadorInvalido');
      expect(await File(markers.path).readAsString(), '{"formato":1');
      expect(await raw(), before);
    });

    test('v0 com marcador pronto (inconsistente): bloqueia sem tocar', () async {
      await createLegacyFixture(dbPath);
      await writeMarker(InstallationMarker(
        estado: MarkerState.pronto,
        origem: MarkerOrigin.nova,
        tentativas: 1,
        ultimoResultado: MarkerAttemptResult.concluida,
        atualizadoEm: '2026-11-02T11:00:00.000Z',
      ));
      final before = await raw();
      final r = await prep().run();
      expect((r as V1Blocked).block.codigo, 'v0Inesperado');
      expect(await raw(), before);
    });

    group('a ação manual não ignora nenhuma verificação', () {
      test('marcador inválido continua bloqueando, intocado', () async {
        await createLegacyFixture(dbPath);
        await Directory(markers.directory).create(recursive: true);
        await File(markers.path).writeAsString('lixo');
        final before = await raw();
        final r = await prep().run(manualRetry: true);
        expect((r as V1Blocked).block.codigo, 'marcadorInvalido');
        expect(await File(markers.path).readAsString(), 'lixo');
        expect(await raw(), before);
      });

      test('v1 divergente continua bloqueando', () async {
        await UserDatabaseV1Migrator(factory: databaseFactoryFfi, path: dbPath).createNew();
        final db = await openTemporaryUserDb(dbPath);
        await db.execute('CREATE TABLE extra (x)');
        await db.close();
        final before = await raw();
        final r = await prep().run(manualRetry: true);
        expect((r as V1Blocked).block.codigo, 'classe_v1Divergente');
        expect(await raw(), before);
      });

      test('pré-validação continua recusando, sem backup nem marcador', () async {
        await createLegacyFixture(dbPath);
        final db = await openTemporaryUserDb(dbPath);
        await db.execute("INSERT INTO favoritos VALUES ('outro', 'X', 'n', NULL, 1)");
        await db.close();
        final before = await raw();
        final r = await prep().run(manualRetry: true);
        expect((r as V1Blocked).block.codigo, 'preValidacao');
        expect(await raw(), before);
        expect(await markers.read(), isA<MarkerAbsent>());
      });

      test('backup de outra origem continua bloqueando', () async {
        await createLegacyFixture(dbPath);
        await publishBackup();
        await writeMarker(prepMigracao('c' * 64, resultado: MarkerAttemptResult.estrutural));
        final r = await prep().run(manualRetry: true);
        expect((r as V1Blocked).block.codigo, 'backupDivergente');
        expect(await classe(), UserDatabaseClass.v0Completo);
      });
    });

    group('contador de interrupções (persistente)', () {
      test('incrementa a cada interrupção e zera ao registrar resultado', () async {
        await createLegacyFixture(dbPath);
        final hash = await publishBackup();
        await writeMarker(prepMigracao(hash, tentativas: 2, interrupcoes: 1));
        // Nova tentativa (interrompida de novo: falha sem registrar nada é
        // simulada lendo o marcador gravado ANTES do migrador).
        late InstallationMarker during;
        final r = await prep(
          migrator: () => UserDatabaseV1Migrator(
            factory: databaseFactoryFfi,
            path: dbPath,
            afterStep: (s) async {
              if (s == V1Step.renomearFavoritos) {
                during = (await markers.read() as MarkerValid).marker;
                throw StateError('falha injetada');
              }
            },
          ),
        ).run();
        expect(r, isA<V1Blocked>());
        expect((during.tentativas, during.interrupcoesSeguidas, during.ultimoResultado),
            (3, 2, MarkerAttemptResult.emAndamento));
        // O resultado registrado (transitória) zera o contador.
        final after = await current();
        expect((after.interrupcoesSeguidas, after.ultimoResultado),
            (0, MarkerAttemptResult.transitoria));
      });

      test('ação manual não zera: nova interrupção volta a bloquear', () async {
        await createLegacyFixture(dbPath);
        final hash = await publishBackup();
        await writeMarker(prepMigracao(hash, tentativas: 3, interrupcoes: 2));
        // Ação manual autoriza uma tentativa; o processo "morre" nela
        // (o marcador emAndamento fica, com o contador em 3).
        final m = InstallationMarker(
          estado: MarkerState.preparando,
          origem: MarkerOrigin.migracao,
          s0: hash,
          tentativas: 4,
          interrupcoesSeguidas: 3,
          ultimoResultado: MarkerAttemptResult.emAndamento,
          atualizadoEm: '2026-11-03T10:00:00.000Z',
        );
        await writeMarker(m);
        final r = await prep().run();
        expect((r as V1Blocked).block.codigo, 'interrupcoesRepetidas');
        expect(await classe(), UserDatabaseClass.v0Completo);
      });

      test('conclusão grava pronto com o contador zerado', () async {
        await createLegacyFixture(dbPath);
        final hash = await publishBackup();
        await writeMarker(prepMigracao(hash, tentativas: 2, interrupcoes: 1));
        expect(await prep().run(), isA<V1Ready>());
        final m = await current();
        expect((m.estado, m.interrupcoesSeguidas, m.tentativas), (MarkerState.pronto, 0, 3));
      });
    });

    test('origem com journal PERSIST de transação concluída: migra', () async {
      await createLegacyFixture(dbPath);
      final db = await openTemporaryUserDb(dbPath);
      await db.rawQuery('PRAGMA journal_mode=PERSIST');
      await db.insert('preferencias', {'chave': 'persist', 'valor': '1'});
      await db.close();
      expect(File('$dbPath-journal').lengthSync(), greaterThan(0));
      final r = await prep().run();
      expect(r, isA<V1Ready>(), reason: '$r');
      expect(await classe(), UserDatabaseClass.v1Completo);
    });

    group('ensaios P8: original ausente ou recriado, com backup', () {
      Map<String, List<int>> containerBytes() => {
        for (final f in Directory(p.join(directory.path, UserDatabaseBackup.containerName))
            .listSync()
            .whereType<File>())
          p.basename(f.path): f.readAsBytesSync(),
      };

      test('original apagado depois da migração: recusa controlada, backup intacto', () async {
        await createLegacyFixture(dbPath);
        expect(await prep().run(), isA<V1Ready>());
        final antes = containerBytes();
        final marcador = await File(markers.path).readAsBytes();
        File(dbPath).deleteSync();
        final r = await prep().run();
        expect(r, isA<V1Blocked>());
        expect((r as V1Blocked).block.codigo, 'backupSemBanco');
        expect(r.block.manualRetryAllowed, isFalse);
        expect(File(dbPath).existsSync(), isFalse, reason: 'nada é restaurado ou criado');
        expect(containerBytes(), antes);
        expect(await File(markers.path).readAsBytes(), marcador);
        expect(await prep().run(manualRetry: true), isA<V1Blocked>());
      });

      test('original recriado vazio: recusa controlada, nada sobrescrito', () async {
        await createLegacyFixture(dbPath);
        expect(await prep().run(), isA<V1Ready>());
        final antes = containerBytes();
        File(dbPath).writeAsBytesSync(const []);
        final r = await prep().run();
        expect((r as V1Blocked).block.codigo, 'backupSemBanco');
        expect(File(dbPath).lengthSync(), 0);
        expect(containerBytes(), antes);
      });
    });

    test('backup de outra origem numa nova tentativa: bloqueia', () async {
      await createLegacyFixture(dbPath);
      await publishBackup();
      await writeMarker(prepMigracao('c' * 64));
      final r = await prep().run();
      expect((r as V1Blocked).block.codigo, 'backupDivergente');
      expect(await classe(), UserDatabaseClass.v0Completo);
    });
  });
}
