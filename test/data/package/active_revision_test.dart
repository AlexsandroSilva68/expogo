import 'dart:io';
import 'dart:typed_data';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/active_revision.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/data/package/package_source.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ADR-F53-001, Fase 3: registro da revisão ativa em `base_metadata`, na
/// mesma transação da importação, sem mudança de esquema e sem tocar no
/// banco do visitante.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final r1 = ActiveRevision(
    editionId: 'abcasa-2026',
    packageVersion: 1,
    packageHash: 'a' * 64,
    planSha256: 'b' * 64,
  );

  group('decideActivation', () {
    test('sem registro: registrar; igual: nada; posterior: atualizar', () {
      expect(decideActivation(null, r1), RevisionDecision.register);
      expect(decideActivation(r1, r1), RevisionDecision.unchanged);
      final r2 = ActiveRevision(
          editionId: 'abcasa-2026', packageVersion: 2, packageHash: 'c' * 64, planSha256: 'b' * 64);
      expect(decideActivation(r1, r2), RevisionDecision.upgrade);
    });

    test('mesma edição e versão com outro conteúdo, versão anterior ou outra edição: recusa', () {
      final outroPacote = ActiveRevision(
          editionId: 'abcasa-2026', packageVersion: 1, packageHash: 'd' * 64, planSha256: 'b' * 64);
      final outraPlanta = ActiveRevision(
          editionId: 'abcasa-2026', packageVersion: 1, packageHash: 'a' * 64, planSha256: 'e' * 64);
      final anterior = ActiveRevision(
          editionId: 'abcasa-2026', packageVersion: 1, packageHash: 'a' * 64, planSha256: 'b' * 64);
      final r3 = ActiveRevision(
          editionId: 'abcasa-2026', packageVersion: 3, packageHash: 'f' * 64, planSha256: 'b' * 64);
      final outraEdicao = ActiveRevision(
          editionId: 'abcasa-2027', packageVersion: 1, packageHash: 'a' * 64, planSha256: 'b' * 64);
      expect(() => decideActivation(r1, outroPacote), throwsA(isA<ActiveRevisionConflict>()));
      expect(() => decideActivation(r1, outraPlanta), throwsA(isA<ActiveRevisionConflict>()));
      expect(() => decideActivation(r3, anterior), throwsA(isA<ActiveRevisionConflict>()));
      expect(() => decideActivation(r1, outraEdicao), throwsA(isA<ActiveRevisionConflict>()));
    });
  });

  group('boot', () {
    late Directory dir;
    late String dbPath;
    late String userDbPath;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('expogo_fase3_');
      dbPath = p.join(dir.path, 'expogo.db');
      // Um "banco do visitante" vizinho: o boot nunca o toca.
      userDbPath = p.join(dir.path, 'expogo_usuario.db');
      File(userDbPath).writeAsBytesSync(Uint8List.fromList(List.generate(4096, (i) => i % 251)));
    });
    tearDown(() async => dir.delete(recursive: true));

    Future<NavigationSessionController> boot({
      BaseEspacialLoader? loader,
      PackageSource source = const BundledPackageSource(),
    }) async {
      final c = NavigationSessionController(
        openDatabase: () => AppDatabase.open(dbPath),
        loader: loader ?? const BaseEspacialLoader(),
        packageSource: source,
      );
      await c.initialize();
      await c.database?.close();
      return c;
    }

    Future<Map<String, String>> metadata() async {
      final db = await databaseFactoryFfi.openDatabase(dbPath);
      try {
        return {
          for (final r in await db.query('base_metadata')) r['chave'] as String: r['valor'] as String,
        };
      } finally {
        await db.close();
      }
    }

    Future<int> count(String table) async {
      final db = await databaseFactoryFfi.openDatabase(dbPath);
      try {
        return Sqflite.firstIntValue(await db.rawQuery('SELECT count(*) FROM $table'))!;
      } finally {
        await db.close();
      }
    }

    Future<void> sql(String statement) async {
      final db = await databaseFactoryFfi.openDatabase(dbPath);
      try {
        await db.execute(statement);
      } finally {
        await db.close();
      }
    }

    final manifest = PackageManifest.parse(File(kManifestPath).readAsStringSync());

    test('1. primeiro boot: importa e registra a revisão na mesma transação', () async {
      final c = await boot();
      expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
      final m = await metadata();
      expect(m[ActiveRevision.editionIdKey], 'abcasa-2026');
      expect(m[ActiveRevision.packageVersionKey], '1');
      expect(m[ActiveRevision.packageHashKey], c.spatialPackage!.packageHash);
      expect(m[ActiveRevision.planSha256Key], manifest.planta.sha256Hex);
      expect(m[GraphRepository.datasetFingerprintKey], await const BaseEspacialLoader().computeAssetsFingerprint());
      expect(c.activeRevision, c.spatialPackage!.revision);
      // A identidade do pacote não é o fingerprint da reimportação.
      expect(c.activeRevision!.packageHash, isNot(m[GraphRepository.datasetFingerprintKey]));
      expect(await count('nodes'), 1100);
    });

    test('2. banco da Fase 2 (sem registro): preenche o registro sem reimportar', () async {
      await boot();
      await sql("DELETE FROM base_metadata WHERE chave IN ('edition_id', 'package_version', "
          "'package_hash', 'plan_sha256')");
      await sql("INSERT INTO nodes (id, nome, tipo, x, y) "
          "SELECT 'MARCA|FASE2', nome, tipo, x, y FROM nodes LIMIT 1");
      final loader = _CountingLoader();
      final c = await boot(loader: loader);
      expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
      expect(loader.loads, 0, reason: 'mesmos CSVs: nada é reimportado');
      expect(await count('nodes'), 1101, reason: 'dados existentes preservados (marca intacta)');
      expect(c.activeRevision, c.spatialPackage!.revision);
      expect((await metadata())[ActiveRevision.packageHashKey], c.spatialPackage!.packageHash);
    });

    test('3. reinício com a mesma revisão: nada reimportado nem regravado', () async {
      await boot();
      final antes = await metadata();
      final loader = _CountingLoader();
      final c = await boot(loader: loader);
      expect(c.status, NavigationSessionStatus.ready);
      expect(loader.loads, 0);
      expect(await metadata(), antes);
    });

    test('4. mesma edição e versão com conteúdo divergente: recusa, nada muda', () async {
      await boot();
      await sql("UPDATE base_metadata SET valor = '${'9' * 64}' WHERE chave = 'package_hash'");
      final antes = await metadata();
      final c = await boot();
      expect(c.status, NavigationSessionStatus.error);
      expect(c.error, isA<ActiveRevisionConflict>());
      expect('${c.error}', contains('outro conteúdo'));
      expect(c.activeRevision, isNull);
      expect(c.graph, isNull);
      expect(await metadata(), antes, reason: 'o registro e o fingerprint ficam como estavam');
      expect(await count('nodes'), 1100);
    });

    test('5. falha durante a importação: nem dados, nem fingerprint, nem registro', () async {
      // Banco criado pelo app, com um gatilho que derruba a última gravação
      // da transação (o registro da revisão).
      final db = await AppDatabase.open(dbPath);
      await db.execute("CREATE TRIGGER falha_simulada BEFORE INSERT ON base_metadata "
          "WHEN NEW.chave = 'plan_sha256' BEGIN SELECT RAISE(ABORT, 'falha simulada'); END");
      await db.close();
      final c = await boot();
      expect(c.status, NavigationSessionStatus.error);
      expect('${c.error}', contains('falha simulada'));
      expect(await metadata(), isEmpty);
      expect(await count('nodes'), 0);
      expect(await count('edges'), 0);
    });

    test('6. dados pessoais: o banco do visitante não é tocado', () async {
      final antes = File(userDbPath).readAsBytesSync();
      final mtime = File(userDbPath).lastModifiedSync();
      await boot();
      await boot();
      expect(File(userDbPath).readAsBytesSync(), antes);
      expect(File(userDbPath).lastModifiedSync(), mtime);
    });

    test('7. pacote inválido: recusado antes de abrir o banco, sem registro', () async {
      final files = <String, Uint8List>{
        kManifestPath: File(kManifestPath).readAsBytesSync(),
        for (final path in kPackageCsvPaths) path: File(path).readAsBytesSync(),
        manifest.planta.arquivo: File(manifest.planta.arquivo).readAsBytesSync(),
      };
      files[BaseEspacialLoader.poisAssetPath]![0] ^= 0x01;
      final c = await boot(source: _MemorySource(files));
      expect(c.status, NavigationSessionStatus.error);
      expect(File(dbPath).existsSync(), isFalse, reason: 'o banco nem é aberto');
      expect(c.activeRevision, isNull);
    }, skip: File('assets/map/planta_abcasa_2026.png').existsSync()
        ? null
        : 'planta local ausente (fora do git)');

    test('registro incompleto é recusado (nunca usado pela metade)', () async {
      await boot();
      await sql("DELETE FROM base_metadata WHERE chave = 'plan_sha256'");
      final c = await boot();
      expect(c.status, NavigationSessionStatus.error);
      expect(c.error, isA<ActiveRevisionCorrupt>());
    });
  });
}

class _CountingLoader extends BaseEspacialLoader {
  int loads = 0;

  @override
  Future<BaseEspacialLoadResult> loadFromAssets() {
    loads++;
    return super.loadFromAssets();
  }
}

class _MemorySource implements PackageSource {
  _MemorySource(this.files);

  final Map<String, Uint8List> files;

  @override
  Future<Uint8List?> read(String path) async => files[path];

  @override
  ImageProvider planImage(String path) => MemoryImage(files[path]!);
}
