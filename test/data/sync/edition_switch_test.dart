import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/data/api/api_client.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/active_revision.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/data/package/package_store.dart';
import 'package:expogo/data/sync/edition_catalog.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// App do comprador: catálogo de edições (`GET /api/v1/edicoes`), edição
/// padrão e troca de edição. A troca só acontece no boot seguro, com o
/// pacote completo e validado da edição; nada pela metade substitui a
/// edição em uso. Servidor HTTP local que imita a API; pastas temporárias.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    HttpOverrides.global = null;
  });

  final planPath = PackageManifest.parse(File(kManifestPath).readAsStringSync()).planta.arquivo;
  final semPlanta = File(planPath).existsSync() ? null : 'planta local ausente (fora do git)';

  /// O pacote real, como edição [edition] na versão [version] (manifesto
  /// refeito; os arquivos são os mesmos, só a identidade muda).
  Map<String, Uint8List> pacote(String edition, int version) {
    final files = <String, Uint8List>{
      for (final path in kPackageCsvPaths) path: File(path).readAsBytesSync(),
      planPath: File(planPath).readAsBytesSync(),
    };
    if (edition == 'abcasa-2026' && version == 1) {
      return {...files, kManifestPath: File(kManifestPath).readAsBytesSync()};
    }
    final manifest = jsonDecode(File(kManifestPath).readAsStringSync()) as Map<String, dynamic>;
    manifest['editionId'] = edition;
    manifest['packageVersion'] = version;
    if (edition == 'abcasa-2027') (manifest['nomes'] as Map)['edicao'] = 'ABCasa 2027';
    files[kManifestPath] = utf8.encode('${const JsonEncoder.withIndent('  ').convert(manifest)}\n');
    return files;
  }

  late Directory dir;
  late String dbPath;
  late PackageStore store;
  late _Api server;
  NavigationSessionController? atual;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_edicoes_');
    dbPath = p.join(dir.path, 'expogo.db');
    store = PackageStore(p.join(dir.path, 'expogo_pacotes'));
    server = await _Api.start();
  });
  tearDown(() async {
    await server.close();
    await dir.delete(recursive: true);
  });

  PackageServerConfig config([Uri? base]) => PackageServerConfig.parse('${base ?? server.base}', release: false,
      timeout: const Duration(seconds: 5));

  Future<NavigationSessionController> boot() async {
    final c = NavigationSessionController(
      openDatabase: () => AppDatabase.open(dbPath),
      updateClient: PackageServerClient(config()),
      apiClient: ApiClient(config()),
    );
    await c.initialize();
    expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
    atual = c;
    return c;
  }

  Future<void> esperar(Future<bool> Function() cond) async {
    for (var i = 0; i < 1200; i++) {
      if (await cond()) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('condição não atingida: ${atual?.packageUpdater?.editionId} '
        '${atual?.packageUpdater?.lastOutcome} ${atual?.packageUpdater?.detail}');
  }

  Future<void> fechar(NavigationSessionController c) async {
    // Espera o catálogo em segundo plano (que grava expogo_edicao.json e
    // pode iniciar outra verificação) e a verificação em andamento terminarem
    // antes de fechar o banco: sem isso, o tearDown podia apagar a pasta no
    // meio da gravação do catálogo (falha intermitente, errno 32).
    await c.backgroundWork();
    await c.packageUpdater?.check(c.activeRevision!);
    await c.database?.close();
  }

  test('a edição padrão do catálogo é baixada e ativada no boot seguinte; 2026 continua', () async {
    server.publish(pacote('abcasa-2026', 1), name: 'ABCasa 2026');
    server.publish(pacote('abcasa-2027', 1), name: 'ABCasa 2027', isDefault: true);
    final c1 = await boot();
    expect(c1.activeEditionId, 'abcasa-2026', reason: 'primeiro boot: a embutida');
    await esperar(() async => await store.pendingHash() == server.hashOf('abcasa-2027'));
    expect(c1.catalog!.defaultId, 'abcasa-2027');
    expect(c1.targetEditionId, 'abcasa-2027');
    expect(c1.activeEditionId, 'abcasa-2026', reason: 'nunca troca no meio do uso');
    await fechar(c1);

    final c2 = await boot();
    expect(c2.activeEditionId, 'abcasa-2027');
    expect(c2.activeEditionName, 'ABCasa 2027');
    expect(await store.pendingHash(), isNull);
    // A 2026 continua guardada (pode voltar sem rede).
    expect(await store.latestStoredOf('abcasa-2026'), isNotNull);
    await fechar(c2);
  }, skip: semPlanta);

  test('o comprador escolhe outra edição e volta, mesmo sem rede', () async {
    server.publish(pacote('abcasa-2026', 1), name: 'ABCasa 2026', isDefault: true);
    server.publish(pacote('abcasa-2027', 1), name: 'ABCasa 2027');
    final c1 = await boot();
    await esperar(() async => c1.catalog != null);
    expect(c1.targetEditionId, 'abcasa-2026');
    await c1.chooseEdition('abcasa-2027');
    expect(c1.manualEditionId, 'abcasa-2027');
    await esperar(() async => await store.pendingHash() == server.hashOf('abcasa-2027'));
    await fechar(c1);
    final c2 = await boot();
    expect(c2.activeEditionId, 'abcasa-2027');
    await c2.chooseEdition(null); // volta a seguir a padrão (2026)
    await fechar(c2);

    final semRede = server.base;
    await server.close(); // sem rede
    final c3 = NavigationSessionController(
      openDatabase: () => AppDatabase.open(dbPath),
      updateClient: PackageServerClient(config(semRede)),
      apiClient: ApiClient(config(semRede)),
    );
    await c3.initialize();
    expect(c3.status, NavigationSessionStatus.ready, reason: '${c3.error}');
    expect(c3.activeEditionId, 'abcasa-2026', reason: 'cópia guardada ou embutida');
    await c3.backgroundWork();
    await c3.database?.close();
    server = await _Api.start(); // para o tearDown
  }, skip: semPlanta);

  test('pacote corrompido da edição escolhida não substitui a edição em uso', () async {
    server.publish(pacote('abcasa-2026', 1), name: 'ABCasa 2026');
    server.publish(pacote('abcasa-2027', 1), name: 'ABCasa 2027', isDefault: true,
        corrupt: kPackageCsvPaths.first);
    final c1 = await boot();
    await esperar(() async => c1.catalog != null);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await fechar(c1);
    expect(await store.pendingHash(), isNull);
    final c2 = await boot();
    expect(c2.activeEditionId, 'abcasa-2026');
    expect(await const ActiveRevisionStore().read(c2.database!), isNotNull);
    await fechar(c2);
  }, skip: semPlanta);

  test('catálogo: só formato válido; escolhida que saiu do catálogo volta à padrão', () {
    expect(() => EditionCatalog.parse({'padrao': 'x', 'edicoes': []}), throwsFormatException);
    expect(() => EditionCatalog.parse({'padrao': null, 'edicoes': [
          {'editionId': 'A B', 'nome': 'x', 'padrao': false, 'packageVersion': 1,
           'packageHash': 'a' * 64}]}), throwsFormatException);
    final cat = EditionCatalog.parse({'padrao': 'abcasa-2026', 'edicoes': [
      {'editionId': 'abcasa-2026', 'nome': 'ABCasa 2026', 'padrao': true,
       'packageVersion': 2, 'packageHash': 'b' * 64}]});
    final pref = EditionPreference('nao-usado')
      ..catalog = cat
      ..manualId = 'abcasa-2027';
    expect(pref.targetEdition('abcasa-2026'), 'abcasa-2026');
    pref.catalog = null;
    expect(pref.targetEdition('abcasa-2026'), 'abcasa-2027', reason: 'offline: mantém a escolha');
  });
}

/// API local: catálogo, revisão publicada por edição e arquivos por hash.
class _Api {
  _Api._(this._server) {
    _server.listen(_handle);
  }

  static Future<_Api> start() async =>
      _Api._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  final Map<String, Map<String, Object?>> _editions = {};
  final Map<String, Map<String, Uint8List>> _packages = {};
  String? _default;

  String hashOf(String edition) => _editions[edition]!['packageHash'] as String;

  void publish(Map<String, Uint8List> files,
      {required String name, bool isDefault = false, String? corrupt}) {
    final manifest = jsonDecode(utf8.decode(files[kManifestPath]!)) as Map<String, dynamic>;
    final hash = sha256.convert(files[kManifestPath]!).toString();
    final edition = manifest['editionId'] as String;
    final served = {...files};
    if (corrupt != null) {
      served[corrupt] = Uint8List.fromList([...served[corrupt]!]..[0] ^= 0xFF);
    }
    _packages[hash] = served;
    _editions[edition] = {
      'editionId': edition, 'nome': name, 'padrao': isDefault,
      'packageVersion': manifest['packageVersion'], 'packageHash': hash,
      'publicadaEm': '2026-11-14T00:00:00+00:00',
    };
    if (isDefault) _default = edition;
  }

  Future<void> _handle(HttpRequest request) async {
    final s = request.uri.pathSegments;
    final r = request.response;
    Object? json;
    Uint8List? bytes;
    if (s.length == 3 && s[2] == 'edicoes') {
      json = {
        'padrao': _default,
        'edicoes': [
          for (final e in _editions.values) {...e, 'padrao': e['editionId'] == _default},
        ],
      };
    } else if (s.length == 5 && s[2] == 'edicoes' && s[4] == 'publicada') {
      final e = _editions[s[3]];
      if (e != null) {
        json = {
          'editionId': e['editionId'], 'packageVersion': e['packageVersion'],
          'packageHash': e['packageHash'], 'arquivos': <Object>[],
        };
      }
    } else if (s.length >= 5 && s[2] == 'pacotes') {
      bytes = _packages[s[3]]?[s.sublist(4).join('/')];
    }
    if (json != null) {
      r.headers.contentType = ContentType.json;
      r.write(jsonEncode(json));
    } else if (bytes != null) {
      r.add(bytes);
    } else {
      r.statusCode = HttpStatus.notFound;
    }
    await r.close();
  }

  Future<void> close() => _server.close(force: true);
}
