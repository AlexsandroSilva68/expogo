import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/core/app_constants.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/active_revision.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/data/package/package_source.dart';
import 'package:expogo/data/package/package_store.dart';
import 'package:expogo/data/package/spatial_package.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ADR-F53-001, Fase 4: preparação e ativação segura de pacotes, com a
/// revisão anterior completa preservada e recuperação de falhas. Só pastas
/// temporárias; os arquivos certificados do projeto nunca são alterados.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final planPath = PackageManifest.parse(File(kManifestPath).readAsStringSync()).planta.arquivo;
  final semPlanta = File(planPath).existsSync() ? null : 'planta local ausente (fora do git)';

  /// Pacote em memória a partir dos arquivos reais: [version] no manifesto
  /// e, com [renomear], o nome de um expositor trocado (os CSVs mudam e a
  /// ativação reimporta). O manifesto é refeito com os hashes da cópia.
  _MemorySource pacote(int version, {bool renomear = false}) {
    final files = <String, Uint8List>{
      for (final path in kPackageCsvPaths) path: File(path).readAsBytesSync(),
      planPath: File(planPath).readAsBytesSync(),
    };
    if (renomear) {
      final texto = utf8.decode(files[BaseEspacialLoader.expositoresAssetPath]!);
      files[BaseEspacialLoader.expositoresAssetPath] =
          utf8.encode(texto.replaceFirst('3UD PLASTIC', '3UD PLASTIC REVISADO'));
    }
    final manifest = jsonDecode(File(kManifestPath).readAsStringSync()) as Map<String, dynamic>;
    manifest['packageVersion'] = version;
    for (final entry in manifest['arquivos'] as List) {
      final f = entry as Map<String, dynamic>;
      final bytes = files[f['caminho']]!;
      f['bytes'] = bytes.length;
      f['sha256'] = sha256.convert(bytes).toString();
    }
    files[kManifestPath] = utf8.encode('${const JsonEncoder.withIndent('  ').convert(manifest)}\n');
    return _MemorySource(files);
  }

  late Directory dir;
  late String dbPath;
  late String userDbPath;
  late PackageStore store;
  late Uint8List userBytes;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_fase4_');
    dbPath = p.join(dir.path, 'expogo.db');
    store = PackageStore(p.join(dir.path, 'expogo_pacotes'));
    userDbPath = p.join(dir.path, 'expogo_usuario.db');
    userBytes = Uint8List.fromList(List.generate(8192, (i) => (i * 7) % 253));
    File(userDbPath).writeAsBytesSync(userBytes);
  });
  tearDown(() async {
    // O banco do visitante nunca é tocado, em nenhum cenário (item 9).
    expect(File(userDbPath).readAsBytesSync(), userBytes);
    await dir.delete(recursive: true);
  });

  Future<NavigationSessionController> boot({bool fechar = true}) async {
    final c = NavigationSessionController(openDatabase: () => AppDatabase.open(dbPath));
    await c.initialize();
    if (fechar) await c.database?.close();
    return c;
  }

  Future<ActiveRevision?> ativaNoBanco() async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      return await const ActiveRevisionStore().read(db);
    } finally {
      await db.close();
    }
  }

  Future<String?> nomeDoExpositor(String id) async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await db.query('catalogo_expositores', where: 'id_expositor = ?', whereArgs: [id]);
      return rows.isEmpty ? null : rows.first['nome'] as String;
    } finally {
      await db.close();
    }
  }

  Future<void> sql(String statement) async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await db.execute(statement);
    } finally {
      await db.close();
    }
  }

  Future<ActiveRevision> preparar(PackageSource source) => store.prepare(
        source,
        appVersionCode: AppConstants.versionCode,
        supportedSchema: AppDatabase.schemaVersion,
      );

  List<String> falhas() {
    final d = Directory(p.join(store.root, 'falhas'));
    return d.existsSync() ? d.listSync().map((e) => e.path).toList() : const [];
  }

  test('1. primeiro boot: revisão embutida ativa e guardada completa', () async {
    final c = await boot();
    expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
    expect(c.activeRevision!.packageVersion, 1);
    expect(store.sourceFor(c.activeRevision!.packageHash), isNotNull);
    expect(await store.pendingHash(), isNull);
  }, skip: semPlanta);

  test('2. preparação de pacote válido: marca pendente, revisão ativa intacta', () async {
    final v1 = (await boot()).activeRevision!;
    final v2 = await preparar(pacote(2, renomear: true));
    expect(v2.packageVersion, 2);
    expect(await store.pendingHash(), v2.packageHash);
    expect(store.sourceFor(v2.packageHash), isNotNull);
    expect(await ativaNoBanco(), v1, reason: 'preparar não ativa');
    expect(await nomeDoExpositor('EXP001'), '3UD PLASTIC');
  }, skip: semPlanta);

  test('3. ativação da revisão mais recente no boot seguinte', () async {
    final v1 = (await boot()).activeRevision!;
    final v2 = await preparar(pacote(2, renomear: true));
    final c = await boot();
    expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
    expect(c.activeRevision, v2);
    expect(c.spatialPackage!.manifest.packageVersion, 2);
    expect(await nomeDoExpositor('EXP001'), '3UD PLASTIC REVISADO');
    expect(await store.pendingHash(), isNull);
    expect(store.sourceFor(v1.packageHash), isNotNull, reason: 'revisão anterior preservada');
  }, skip: semPlanta);

  test('4. pacote inválido não é preparado nem ativado', () async {
    final v1 = (await boot()).activeRevision!;
    // Hash divergente: um CSV alterado depois do manifesto.
    final adulterado = pacote(2);
    adulterado.files[BaseEspacialLoader.poisAssetPath]![0] ^= 0x01;
    await expectLater(preparar(adulterado), throwsA(isA<SpatialPackageException>()));
    // Incompleto: sem a planta.
    final incompleto = pacote(2)..files.remove(planPath);
    await expectLater(preparar(incompleto), throwsA(isA<SpatialPackageException>()));
    // Regra espacial (conferência completa): maxImageY declarado errado.
    final regra = pacote(2);
    final m = jsonDecode(utf8.decode(regra.files[kManifestPath]!)) as Map<String, dynamic>;
    (m['convencaoEspacial'] as Map)['maxImageY'] = 2820;
    regra.files[kManifestPath] = utf8.encode(jsonEncode(m));
    await expectLater(preparar(regra), throwsA(isA<SpatialPackageException>()));
    expect(await store.pendingHash(), isNull);
    // Cópia guardada adulterada depois de preparada: recusada no boot.
    final v2 = await preparar(pacote(2, renomear: true));
    final guardado = File(p.join(store.root, 'revisoes', v2.packageHash, BaseEspacialLoader.nodesAssetPath));
    final bytes = guardado.readAsBytesSync()..[5] ^= 0x01;
    guardado.writeAsBytesSync(bytes);
    final c = await boot();
    expect(c.status, NavigationSessionStatus.ready);
    expect(c.activeRevision, v1);
    expect(falhas(), hasLength(1));
    expect(await store.pendingHash(), isNull);
  }, skip: semPlanta);

  test('5 e 10. falha na importação: recuperação na revisão anterior, navegação offline', () async {
    final v1 = (await boot()).activeRevision!;
    await preparar(pacote(2, renomear: true));
    await sql("CREATE TRIGGER falha_simulada BEFORE INSERT ON base_metadata "
        "WHEN NEW.chave = 'plan_sha256' BEGIN SELECT RAISE(ABORT, 'falha simulada'); END");
    final c = await boot(fechar: false);
    addTearDown(() => c.database?.close());
    expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
    expect(c.activeRevision, v1);
    expect(await nomeDoExpositor('EXP001'), '3UD PLASTIC', reason: 'nada da revisão 2 ficou');
    expect(falhas(), hasLength(1));
    expect(await store.pendingHash(), isNull, reason: 'não fica tentando a cada boot');
    // Navegação offline sobre a revisão recuperada.
    final catalog = c.placeCatalog!;
    await c.selectOrigin((await catalog.placeById('referencia:P|PA0003'))!);
    await c.selectDestination((await catalog.placeById('expositor:EXP001'))!);
    await c.calculateRoute();
    expect(c.routeStatus, RouteRequestStatus.ready);
    expect(c.route!.instructionTexts, isNotEmpty);
  }, skip: semPlanta);

  test('6. encerramento durante a preparação: resíduo ignorado e limpo', () async {
    final v1 = (await boot()).activeRevision!;
    // Cópia pela metade em `preparando/` (sem marca).
    final residuo = File(p.join(store.root, 'preparando', 'abc123', BaseEspacialLoader.nodesAssetPath));
    residuo.parent.createSync(recursive: true);
    residuo.writeAsStringSync('id,tipo\n');
    // Pacote publicado, mas encerrado antes da marca: não é ativado.
    final v2 = await preparar(pacote(2, renomear: true));
    await store.clearPending();
    final c = await boot();
    expect(c.activeRevision, v1);
    expect(Directory(p.join(store.root, 'preparando')).existsSync(), isFalse);
    expect(store.sourceFor(v2.packageHash), isNotNull);
  }, skip: semPlanta);

  test('7. encerramento durante a ativação: refaz, ou só conclui', () async {
    (await boot()).activeRevision!;
    final v2 = await preparar(pacote(2, renomear: true));
    // a) Encerrado antes do commit: o banco ficou na revisão 1 (rollback) e
    //    a marca continua. O boot seguinte refaz a ativação.
    final c = await boot();
    expect(c.activeRevision, v2);
    // b) Encerrado depois do commit e antes de retirar a marca.
    File(p.join(store.root, 'pendente')).writeAsStringSync(v2.packageHash);
    final d = await boot();
    expect(d.activeRevision, v2);
    expect(await store.pendingHash(), isNull);
    expect(falhas(), isEmpty);
  }, skip: semPlanta);

  test('8. APK mais antigo que o banco: usa a cópia guardada, nunca rebaixa', () async {
    (await boot()).activeRevision!;
    final v2 = await preparar(pacote(2, renomear: true));
    expect((await boot()).activeRevision, v2);
    // O APK continua trazendo a revisão 1: o boot segue na 2, pela cópia.
    final c = await boot();
    expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
    expect(c.activeRevision, v2);
    expect(c.spatialPackage!.manifest.packageVersion, 2);
    expect(await nomeDoExpositor('EXP001'), '3UD PLASTIC REVISADO');
    // Sem a cópia da revisão ativa: erro controlado, nada rebaixado.
    Directory(p.join(store.root, 'revisoes', v2.packageHash)).deleteSync(recursive: true);
    final e = await boot();
    expect(e.status, NavigationSessionStatus.error);
    expect(e.error, isA<ActiveRevisionConflict>());
    expect(await ativaNoBanco(), v2);
  }, skip: semPlanta);

  test('com rota ativa, o pacote preparado espera (não troca a base em uso)', () async {
    final c = await boot(fechar: false);
    addTearDown(() => c.database?.close());
    final v1 = c.activeRevision!;
    final catalog = c.placeCatalog!;
    await c.selectOrigin((await catalog.placeById('referencia:P|PA0003'))!);
    await c.selectDestination((await catalog.placeById('expositor:EXP001'))!);
    await c.calculateRoute();
    final v2 = await preparar(pacote(2, renomear: true));
    await c.retry();
    expect(c.activeRevision, v1);
    expect(await store.pendingHash(), v2.packageHash);
  }, skip: semPlanta);
}

class _MemorySource implements PackageSource {
  _MemorySource(this.files);

  final Map<String, Uint8List> files;

  @override
  Future<Uint8List?> read(String path) async => files[path];

  @override
  ImageProvider planImage(String path) => MemoryImage(files[path]!);
}
