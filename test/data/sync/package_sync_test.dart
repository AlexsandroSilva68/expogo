import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/core/app_constants.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/active_revision.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/data/package/package_store.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:expogo/data/sync/package_updater.dart';
import 'package:expogo/features/more/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ADR-F53-001, Fase 8: sincronização do pacote com um servidor HTTP local
/// que imita a consulta pública da retaguarda (a FastAPI real fica no teste
/// ponta a ponta). Só pastas temporárias; os arquivos certificados nunca
/// são alterados.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // O binding de teste troca o HttpClient por um falso (sempre 400): a
    // sincronização precisa do real, contra o servidor local abaixo.
    HttpOverrides.global = null;
  });

  final planPath = PackageManifest.parse(File(kManifestPath).readAsStringSync()).planta.arquivo;
  final semPlanta = File(planPath).existsSync() ? null : 'planta local ausente (fora do git)';

  /// Os arquivos reais com [version] no manifesto e, com [renomear], um
  /// expositor renomeado (manifesto refeito com os hashes da cópia). Sem
  /// nenhum dos dois, é o pacote embutido, byte a byte.
  Map<String, Uint8List> pacote(int version, {bool renomear = false}) {
    final files = <String, Uint8List>{
      for (final path in kPackageCsvPaths) path: File(path).readAsBytesSync(),
      planPath: File(planPath).readAsBytesSync(),
    };
    if (version == 1 && !renomear) {
      return {...files, kManifestPath: File(kManifestPath).readAsBytesSync()};
    }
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
    return files;
  }

  late Directory dir;
  late String dbPath;
  late String userDbPath;
  late Uint8List userBytes;
  late PackageStore store;
  late _FakeServer server;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_fase8_');
    dbPath = p.join(dir.path, 'expogo.db');
    store = PackageStore(p.join(dir.path, 'expogo_pacotes'));
    // O banco do visitante, ao lado, nunca é tocado (item 12).
    userDbPath = p.join(dir.path, 'expogo_usuario.db');
    userBytes = Uint8List.fromList(List.generate(8192, (i) => (i * 7) % 253));
    File(userDbPath).writeAsBytesSync(userBytes);
    server = await _FakeServer.start();
  });
  tearDown(() async {
    await server.close();
    expect(File(userDbPath).readAsBytesSync(), userBytes);
    expect(Directory(p.join(store.root, 'baixando')).existsSync(), isFalse,
        reason: 'download incompleto deixado no disco');
    await dir.delete(recursive: true);
  });

  PackageServerClient client([Uri? base]) => PackageServerClient(
        PackageServerConfig.parse('${base ?? server.base}', release: false,
            timeout: const Duration(seconds: 5)),
      );

  Future<NavigationSessionController> boot({PackageServerClient? updates, bool fechar = true}) async {
    final c = NavigationSessionController(
      openDatabase: () => AppDatabase.open(dbPath),
      updateClient: updates ?? client(),
    );
    await c.initialize();
    expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
    await c.packageUpdater!.check(c.activeRevision!);
    if (fechar) await c.database?.close();
    return c;
  }

  Future<String?> nomeNoBanco(String id) async {
    final db = await databaseFactoryFfi.openDatabase(dbPath,
        options: OpenDatabaseOptions(singleInstance: false));
    try {
      final rows = await db.query('catalogo_expositores', where: 'id_expositor = ?', whereArgs: [id]);
      return rows.single['nome'] as String?;
    } finally {
      await db.close();
    }
  }

  PackageUpdater updater() => PackageUpdater(
        client: client(),
        store: store,
        editionId: 'abcasa-2026',
        appVersionCode: AppConstants.versionCode,
        supportedSchema: AppDatabase.schemaVersion,
      );

  const embutida = ActiveRevision(
    editionId: 'abcasa-2026', packageVersion: 1, packageHash: '', planSha256: '');

  test('1. nenhuma atualização: o publicado é o pacote em uso', () async {
    server.publish(pacote(1));
    final c = await boot();
    expect(c.packageUpdater!.lastOutcome, PackageUpdateOutcome.upToDate);
    expect(c.packageUpdater!.state, PackageUpdateState.upToDate);
    expect(server.fileRequests, 0);
    expect(await store.pendingHash(), isNull);
  }, skip: semPlanta);

  test('2, 3, 9, 11. revisão nova: baixa, confere, prepara; já pendente não repete; '
      'ativa no boot seguinte', () async {
    final v2 = pacote(2, renomear: true);
    final hash = server.publish(v2);
    final c = await boot();
    expect(c.packageUpdater!.lastOutcome, PackageUpdateOutcome.prepared);
    expect(c.packageUpdater!.state, PackageUpdateState.prepared);
    expect(await store.pendingHash(), hash);
    expect(c.activeRevision!.packageVersion, 1, reason: 'a revisão em uso não muda');
    expect(await nomeNoBanco('EXP001'), '3UD PLASTIC');
    expect(server.fileRequests, v2.length - 1);
    // Os bytes guardados são os publicados.
    for (final entry in v2.entries) {
      expect(File(p.join(store.root, 'revisoes', hash, entry.key)).readAsBytesSync(), entry.value);
    }

    // Já pendente: nada é baixado de novo.
    expect(await c.packageUpdater!.check(c.activeRevision!), PackageUpdateOutcome.alreadyPending);
    expect(server.fileRequests, v2.length - 1);

    // Próxima abertura: ativada pelo boot seguro; a indicação diz "aplicada".
    final depois = await boot();
    expect(depois.activeRevision!.packageVersion, 2);
    expect(depois.activeRevision!.packageHash, hash);
    expect(depois.packageUpdater!.state, PackageUpdateState.applied);
    expect(await store.pendingHash(), isNull);
    expect(await nomeNoBanco('EXP001'), '3UD PLASTIC REVISADO');
  }, skip: semPlanta);

  test('4. hash ou tamanho divergente: nada é preparado', () async {
    for (final adulterar in [
      (Uint8List b) => Uint8List.fromList([...b]..[10] ^= 1), // mesmo tamanho
      (Uint8List b) => Uint8List.fromList([...b, 10]), // um byte a mais
    ]) {
      server.publish(pacote(2, renomear: true),
          tamper: {BaseEspacialLoader.expositoresAssetPath: adulterar});
      final u = updater();
      expect(await u.check(embutida), PackageUpdateOutcome.invalid);
      expect(u.state, PackageUpdateState.failed);
      expect(u.detail, anyOf(contains('SHA-256'), contains('maior que o esperado')));
      expect(await store.pendingHash(), isNull);
      expect(Directory(p.join(store.root, 'revisoes')).existsSync(), isFalse);
    }
  }, skip: semPlanta);

  test('5. servidor indisponível: o app segue com a revisão local', () async {
    final fechado = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final porta = fechado.port;
    await fechado.close();
    final c = await boot(updates: client(Uri.parse('http://127.0.0.1:$porta')));
    expect(c.status, NavigationSessionStatus.ready);
    expect(c.packageUpdater!.state, PackageUpdateState.unavailable);
    expect(c.activeRevision!.packageVersion, 1);
    expect(await store.pendingHash(), isNull);
  }, skip: semPlanta);

  test('6. download interrompido: sem pendente e sem resíduo', () async {
    server.publish(pacote(2, renomear: true), cut: {planPath});
    final u = updater();
    expect(await u.check(embutida), PackageUpdateOutcome.unavailable);
    expect(await store.pendingHash(), isNull);
    expect(Directory(p.join(store.root, 'revisoes')).existsSync(), isFalse);
  }, skip: semPlanta);

  test('7. mesma versão com outro conteúdo: recusada sem baixar', () async {
    server.publish(pacote(1, renomear: true));
    final c = await boot();
    expect(c.packageUpdater!.lastOutcome, PackageUpdateOutcome.sameVersionConflict);
    expect(c.packageUpdater!.state, PackageUpdateState.failed);
    expect(server.fileRequests, 0);
  }, skip: semPlanta);

  test('8. versão inferior e outra edição: nada é baixado', () async {
    server.publish(pacote(1));
    final maisNova = ActiveRevision(
        editionId: 'abcasa-2026', packageVersion: 3, packageHash: 'f' * 64, planSha256: '');
    expect(await updater().check(maisNova), PackageUpdateOutcome.olderVersion);
    final outra = ActiveRevision(
        editionId: 'abcasa-2027', packageVersion: 1, packageHash: 'f' * 64, planSha256: '');
    expect(await updater().check(outra), PackageUpdateOutcome.otherEdition);
    expect(server.fileRequests, 0);
  }, skip: semPlanta);

  test('10. atualização durante a navegação: prepara sem tocar a rota nem a base', () async {
    final c = await boot(fechar: false);
    addTearDown(() => c.database?.close());
    final catalog = c.placeCatalog!;
    await c.selectOrigin((await catalog.placeById('referencia:P|PA0003'))!);
    await c.selectDestination((await catalog.placeById('expositor:EXP001'))!);
    await c.calculateRoute();
    c.startNavigation();
    final rota = c.route;
    final sessao = c.checkpointSession;
    expect(rota, isNotNull);
    expect(sessao, isNotNull);

    final hash = server.publish(pacote(2, renomear: true));
    expect(await c.packageUpdater!.check(c.activeRevision!), PackageUpdateOutcome.prepared);
    expect(identical(c.route, rota), isTrue);
    expect(identical(c.checkpointSession, sessao), isTrue);
    expect(c.activeRevision!.packageVersion, 1);
    expect(await store.pendingHash(), hash);
    // Mesmo um novo boot com a rota ativa não troca a base (Fase 4).
    await c.retry();
    // O boot dispara a verificação em segundo plano; o teste espera por ela
    // (a mesma Future) antes de apagar a pasta.
    await c.packageUpdater!.check(c.activeRevision!);
    expect(c.activeRevision!.packageVersion, 1);
    expect(await store.pendingHash(), hash);
  }, skip: semPlanta);

  testWidgets('indicação discreta no Perfil, sem diálogo', (tester) async {
    server.publish(pacote(2, renomear: true));
    final c = (await tester.runAsync(() => boot()))!;
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(controller: c)));
    // Rodapé discreto: a feira e a revisão, e o aviso só porque importa.
    expect(find.byKey(const Key('mais-dados-da-feira')), findsOneWidget);
    expect(find.textContaining('dados da revisão 1'), findsOneWidget);
    expect(find.text('Atualização pronta: será aplicada na próxima abertura'),
        findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  }, skip: semPlanta != null);

  test('INT-D: preparação interrompida antes da marca é retomada, sem baixar', () async {
    final hash = server.publish(pacote(2, renomear: true));
    // A pasta chegou a revisoes/<hash>, mas a marca `pendente` não.
    expect(await updater().check(embutida), PackageUpdateOutcome.prepared);
    await store.clearPending();
    final baixados = server.fileRequests;
    expect(await store.stateOf(hash), StoredPackageState.stored);

    final u = updater();
    expect(await u.check(embutida), PackageUpdateOutcome.prepared);
    expect(await store.pendingHash(), hash);
    expect(server.fileRequests, baixados, reason: 'a cópia guardada é reaproveitada');
  }, skip: semPlanta);

  test('INT-D: só um registro de falha é recusa; recusado não é tentado de novo', () async {
    final hash = server.publish(pacote(2, renomear: true));
    expect(await updater().check(embutida), PackageUpdateOutcome.prepared);
    await store.failPending(hash, 'ativação recusada (teste)');
    expect(await store.stateOf(hash), StoredPackageState.rejected);
    final baixados = server.fileRequests;
    expect(await updater().check(embutida), PackageUpdateOutcome.previouslyRejected);
    expect(await store.pendingHash(), isNull);
    expect(server.fileRequests, baixados);
  }, skip: semPlanta);

  for (final (nome, modo) in [
    ('redirecionamento com corpo sem fim', 'redirect'),
    ('resposta gotejada sem fim', 'trickle'),
  ]) {
    test('INT-E: $nome não segura a sincronização', () async {
      if (modo == 'redirect') server.endlessRedirect = true;
      if (modo == 'trickle') server.trickle = true;
      final u = PackageUpdater(
        client: PackageServerClient(PackageServerConfig.parse('${server.base}', release: false,
            timeout: const Duration(seconds: 2), totalTimeout: const Duration(seconds: 3))),
        store: store,
        editionId: 'abcasa-2026',
        appVersionCode: AppConstants.versionCode,
        supportedSchema: AppDatabase.schemaVersion,
      );
      final relogio = Stopwatch()..start();
      final outcome = await u.check(embutida).timeout(const Duration(seconds: 20));
      expect(relogio.elapsed, lessThan(const Duration(seconds: 10)));
      expect(outcome, modo == 'redirect' ? PackageUpdateOutcome.invalid : PackageUpdateOutcome.unavailable);
      expect(u.state, isNot(PackageUpdateState.checking));
    });
  }

  test('INT-F: manifesto em UTF-8 inválido vira falha não bloqueante', () async {
    final files = pacote(2, renomear: true);
    files[kManifestPath] = Uint8List.fromList([0x7B, 0xFF, 0xFE, 0x7D]); // "{", inválido, "}"
    server.publish(files, version: 2);
    final u = updater();
    expect(await u.check(embutida), PackageUpdateOutcome.invalid);
    expect(u.state, PackageUpdateState.failed);
    expect(u.detail, contains('UTF-8'));
    expect(await store.pendingHash(), isNull);

    // No boot: o app fica pronto, com a revisão local e a falha discreta.
    final c = await boot();
    expect(c.activeRevision!.packageVersion, 1);
    expect(c.packageUpdater!.state, PackageUpdateState.failed);
  }, skip: semPlanta);

  test('redirecionamento para outra origem é recusado, sem segui-lo', () async {
    final outro = await _FakeServer.start();
    addTearDown(outro.close);
    outro.publish(pacote(2, renomear: true));
    server.redirectTo = outro.base;
    final u = updater();
    expect(await u.check(embutida), PackageUpdateOutcome.invalid);
    expect(u.detail, contains('redirecionamento'));
    expect(outro.requests, 0);
  }, skip: semPlanta);

  test('índice com dados inválidos ou de outra edição é recusado', () async {
    server.index = {'editionId': 'abcasa-2027', 'packageVersion': 2, 'packageHash': 'a' * 64};
    expect(await updater().check(embutida), PackageUpdateOutcome.invalid);
    server.index = {'editionId': 'abcasa-2026', 'packageVersion': 2, 'packageHash': '../x'};
    expect(await updater().check(embutida), PackageUpdateOutcome.invalid);
  });

  test('endereço do servidor: HTTPS em produção; HTTP só local em desenvolvimento', () {
    expect(PackageServerConfig.parse('https://painel.expogo.app', release: true).baseUrl.host,
        'painel.expogo.app');
    expect(PackageServerConfig.parse('http://127.0.0.1:8000', release: false).baseUrl.port, 8000);
    for (final (raw, release) in [
      ('http://127.0.0.1:8000', true),
      ('http://painel.expogo.app', false),
      ('ftp://painel.expogo.app', false),
      ('https://u:s@painel.expogo.app', true),
      ('https://painel.expogo.app?x=1', true),
      ('painel.expogo.app', true),
    ]) {
      expect(() => PackageServerConfig.parse(raw, release: release), throwsArgumentError,
          reason: raw);
    }
    expect(isPackagePath(kManifestPath), isTrue);
    expect(isPackagePath('assets/map/planta_abcasa_2026.png'), isTrue);
    for (final bad in ['../expogo.db', 'assets/map/../x.png', '/etc/passwd', 'assets/base_espacial/x.csv']) {
      expect(isPackagePath(bad), isFalse, reason: bad);
    }
  });
}

/// Servidor local com a consulta pública da retaguarda: o índice e os
/// arquivos por hash. Permite adulterar ([tamper]), cortar ([cut]) e
/// redirecionar ([redirectTo]) respostas.
class _FakeServer {
  _FakeServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<_FakeServer> start() async =>
      _FakeServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  Map<String, Object?>? index;
  Map<String, Uint8List> _files = {};
  Map<String, Uint8List Function(Uint8List)> _tamper = {};
  Set<String> _cut = {};
  String? _hash;
  Uri? redirectTo;
  int requests = 0;
  int fileRequests = 0;

  /// Publica [files]; devolve o packageHash (SHA-256 do manifesto).
  String publish(
    Map<String, Uint8List> files, {
    Map<String, Uint8List Function(Uint8List)> tamper = const {},
    Set<String> cut = const {},
    int? version,
  }) {
    _files = files;
    _tamper = tamper;
    _cut = cut;
    _hash = sha256.convert(files[kManifestPath]!).toString();
    final manifest = version == null
        ? jsonDecode(utf8.decode(files[kManifestPath]!)) as Map<String, dynamic>
        : {'editionId': 'abcasa-2026', 'packageVersion': version};
    index = {
      'editionId': manifest['editionId'],
      'packageVersion': manifest['packageVersion'],
      'packageHash': _hash,
      // URLs de outra origem: o cliente as ignora e monta as suas.
      'arquivos': [
        for (final path in files.keys) {'caminho': path, 'url': 'https://outro.exemplo/$path'},
      ],
    };
    return _hash!;
  }

  /// Resposta que nunca termina: um redirecionamento com corpo infinito
  /// (INT-E) ou um 200 gotejado byte a byte.
  bool endlessRedirect = false;
  bool trickle = false;

  Future<void> _handle(HttpRequest request) async {
    requests++;
    final response = request.response;
    if (endlessRedirect || trickle) {
      response.statusCode = endlessRedirect ? HttpStatus.found : HttpStatus.ok;
      if (endlessRedirect) response.headers.set(HttpHeaders.locationHeader, 'https://outro.exemplo/');
      response.bufferOutput = false;
      try {
        while (true) {
          response.add([0x20]);
          await response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      } on Object {
        return; // o cliente encerrou a conexão
      }
    }
    if (redirectTo != null) {
      response.statusCode = HttpStatus.found;
      response.headers.set(HttpHeaders.locationHeader, redirectTo!.resolve(request.uri.path).toString());
      await response.close();
      return;
    }
    final path = request.uri.path;
    if (path == '/api/v1/edicoes/abcasa-2026/publicada' && index != null) {
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(index));
      await response.close();
      return;
    }
    final prefix = '/api/v1/pacotes/$_hash/';
    if (_hash != null && path.startsWith(prefix)) {
      final file = path.substring(prefix.length);
      final data = _files[file];
      if (data != null) {
        if (file != kManifestPath) fileRequests++;
        final body = _tamper[file]?.call(data) ?? data;
        if (_cut.contains(file)) {
          // Cabeçalho com o tamanho todo, metade do corpo e a conexão cai.
          response.contentLength = body.length;
          final socket = await response.detachSocket();
          socket.add(body.sublist(0, body.length ~/ 2));
          await socket.flush();
          socket.destroy();
          return;
        }
        response.add(body);
        await response.close();
        return;
      }
    }
    response.statusCode = HttpStatus.notFound;
    await response.close();
  }

  Future<void> close() => _server.close(force: true);
}
