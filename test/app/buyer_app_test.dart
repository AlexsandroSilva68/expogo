import 'dart:convert';
import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/data/account/buyer_account.dart';
import 'package:expogo/data/api/api_client.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/feed/feed_service.dart';
import 'package:expogo/data/metrics/metrics_queue.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/routing/blocked_passage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// App do comprador: recálculo durante a navegação (correção de origem e
/// corredor bloqueado), conta, feed e fila de métricas. A API é imitada por
/// um servidor HTTP local; a base espacial é a real.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    HttpOverrides.global = null;
  });

  // ------------------------------------------------ recálculo na viagem

  group('recálculo durante a navegação', () {
    Future<NavigationSessionController> navegando() async {
      final dir = await Directory.systemTemp.createTemp('expogo_reroute_');
      final c = NavigationSessionController(
          openDatabase: () => AppDatabase.open(p.join(dir.path, 'expogo.db')));
      addTearDown(() async {
        await c.database?.close();
        await dir.delete(recursive: true);
      });
      await c.initialize();
      expect(c.status, NavigationSessionStatus.ready, reason: '${c.error}');
      final catalog = c.placeCatalog!;
      await c.selectOrigin((await catalog.placeById('referencia:P|PA0001'))!);
      await c.selectDestination((await catalog.placeById('expositor:EXP201'))!);
      await c.calculateRoute();
      c.startNavigation();
      expect(c.checkpointSession, isNotNull);
      return c;
    }

    Set<String> idsDaRota(NavigationSessionController c) =>
        {for (final e in c.route!.plan.edges) if (e.id != null) e.id!};

    test('corredor bloqueado: rota alternativa sem o trecho; desfazer volta', () async {
      final c = await navegando();
      final journey = c.journeyId;
      expect(journey, isNotNull);
      final trecho = {
        for (final e in c.checkpointSession!.instructions.first.segmentEdges)
          if (e.id != null) e.id!,
      };
      final antes = c.route;
      final r = await c.reroute(block: trecho);
      if (r is RecommendedRouteFound) {
        expect(idsDaRota(c).intersection(trecho), isEmpty);
        expect(c.blockedEdges, trecho);
        expect(c.route!.destination, antes!.destination);
        expect(c.journeyId, journey, reason: 'mesma jornada: o destino não mudou');
        expect(c.checkpointSession!.confirmedSteps, 0);
        final r2 = await c.reroute(unblock: trecho);
        expect(r2, isA<RecommendedRouteFound>());
        expect(c.blockedEdges, isEmpty);
      } else {
        // Sem alternativa: nada muda.
        expect(c.route, same(antes));
        expect(c.blockedEdges, isEmpty);
      }
    });

    test('sem caminho alternativo: a rota e o progresso anteriores continuam', () async {
      final c = await navegando();
      final rota = c.route;
      final sessao = c.checkpointSession;
      // Bloqueia todas as arestas da rota e as que chegam aos pontos do
      // destino: não sobra caminho.
      final destinos = await c.placeCatalog!.approachNodeIdsOfExpositor('EXP201');
      final tudo = {
        ...idsDaRota(c),
        for (final e in c.graph!.edges)
          if (e.id != null && (destinos.contains(e.nodeAId) || destinos.contains(e.nodeBId))) e.id!,
      };
      final r = await c.reroute(block: tudo);
      expect(r, isA<RecommendedRouteUnavailable>());
      expect(c.route, same(rota));
      expect(c.checkpointSession, same(sessao));
      expect(c.blockedEdges, isEmpty, reason: 'o bloqueio que falhou não fica');
      // O grafo certificado não muda.
      expect(c.graph!.edges.where((e) => tudo.contains(e.id)), isNotEmpty);
    });

    test('corrigir a localização recalcula até o mesmo destino', () async {
      final c = await navegando();
      final destino = c.route!.destination;
      final cruzamento = await c.placeCatalog!.crossingOf(rua: 'Rua 11', avenida: 'Avenida Q');
      final r = await c.reroute(newOrigin: cruzamento!.asOriginPlace);
      expect(r, isA<RecommendedRouteFound>());
      expect(c.route!.origin.technicalId, 'X|Rua 11|Avenida Q');
      expect(c.route!.destination, destino);
      expect(c.checkpointSession!.confirmedSteps, 0);
      expect(c.route!.plan.path.first.id, 'X|Rua 11|Avenida Q');
    });

    test('via bloqueada pela ajuda: parte de onde o visitante está e '
        'não usa nada da via; desfazer limpa o bloqueio', () async {
      final c = await navegando();
      final destino = c.route!.destination;
      final aqui = (await c.placeCatalog!
          .crossingOf(rua: 'Rua 11', avenida: 'Avenida Q'))!.asOriginPlace;
      // A via da primeira etapa da rota atual.
      final via = c.checkpointSession!.instructions
          .firstWhere((i) => i.via != null && i.via != 'Rua 11' && i.via != 'Avenida Q')
          .via!;
      final passage = BlockedPassage(
        via: via,
        edgeIds: edgesOfVia(c.graph!, via),
        reason: BlockReason.obra,
      );
      final r = await c.reroute(newOrigin: aqui, passage: passage);
      expect(r, isA<RecommendedRouteFound>());
      expect(c.route!.plan.path.first.id, 'X|Rua 11|Avenida Q');
      expect(c.route!.destination, destino);
      expect(c.route!.plan.edges.where((e) => e.via == via), isEmpty);
      expect(c.blockedPassages, [passage]);
      expect(c.blockedEdges, passage.edgeIds);

      final r2 = await c.reroute(unblock: c.blockedEdges);
      expect(r2, isA<RecommendedRouteFound>());
      expect(c.blockedPassages, isEmpty);
      expect(c.blockedEdges, isEmpty);
    });

    test('bloqueio sem caminho possível não fica guardado', () async {
      final c = await navegando();
      final rota = c.route;
      final destinos = await c.placeCatalog!.approachNodeIdsOfExpositor('EXP201');
      final passage = BlockedPassage(via: 'tudo', edgeIds: {
        for (final e in c.graph!.edges)
          if (e.id != null &&
              (destinos.contains(e.nodeAId) || destinos.contains(e.nodeBId)))
            e.id!,
      });
      final r = await c.reroute(passage: passage);
      expect(r, isA<RecommendedRouteUnavailable>());
      expect(c.route, same(rota));
      expect(c.blockedPassages, isEmpty);
      expect(c.blockedEdges, isEmpty);
    });

    test('ponto fora do mapa não substitui a rota', () async {
      final c = await navegando();
      final rota = c.route;
      const fora = Place(id: 'no:x', type: PlaceType.crossing, displayName: 'x',
          technicalId: 'X|Inexistente');
      final r = await c.reroute(newOrigin: fora);
      expect(r, isA<RecommendedRouteUnavailable>());
      expect(c.route, same(rota));
    });

    test('encerrar a navegação limpa bloqueios e jornada', () async {
      final c = await navegando();
      c.finishNavigation();
      expect(c.journeyId, isNull);
      expect(c.blockedEdges, isEmpty);
    });
  });

  // ------------------------------------------------- API local imitada

  late _Api api;
  late ApiClient client;
  setUp(() async {
    api = await _Api.start();
    client = ApiClient(PackageServerConfig.parse('${api.base}', release: false,
        timeout: const Duration(seconds: 5)));
  });
  tearDown(() => api.close());

  group('conta do comprador', () {
    test('entrar guarda o token; conta não verificada é recusada', () async {
      final store = MemoryTokenStore();
      final a = BuyerAccount(client, store: store);
      api.on('POST', '/api/v1/auth/login', 403,
          {'error': {'code': 'email_not_verified', 'message': 'Confirme o seu e-mail antes de entrar.'}});
      await expectLater(a.signIn('x@y.com', 'senha-forte-123'), throwsA(isA<ApiException>()));
      expect(a.signedIn, isFalse);
      expect(store.token, isNull);

      api.on('POST', '/api/v1/auth/login', 200, {'access_token': 'tok-1'});
      api.on('GET', '/api/v1/me', 200,
          {'name': 'Ana', 'public_name': null, 'email': 'x@y.com', 'email_verified': true});
      await a.signIn('x@y.com', 'senha-forte-123');
      expect(a.signedIn, isTrue);
      expect(store.token, 'tok-1');
      expect(api.lastAuth, 'Bearer tok-1');
    });

    test('sessão guardada recusada pelo servidor (401) é apagada', () async {
      final store = MemoryTokenStore()..token = 'velho';
      api.on('GET', '/api/v1/me', 401, {'error': {'code': 'not_authenticated', 'message': 'x'}});
      final a = BuyerAccount(client, store: store);
      await a.restore();
      expect(a.signedIn, isFalse);
      expect(store.token, isNull);
    });

    test('cadastro sem e-mail no servidor (503) é informado, sem conta local', () async {
      api.on('POST', '/api/v1/auth/register', 503,
          {'error': {'code': 'mailer_unavailable', 'message': 'indisponível'}});
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await expectLater(
          a.register(name: 'Ana', email: 'a@b.com', password: 'senha-forte-123'),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)));
      expect(a.signedIn, isFalse);
    });
  });

  group('feed', () {
    Map<String, Object?> item({int likes = 0, bool? liked}) => {
          'id': 'p1', 'title': 'Coleção', 'body': 'Texto', 'published_at': '2026-11-14T10:00:00+00:00',
          'images': [{'id': 7, 'width': 40, 'height': 30}],
          'exhibitor': {'space_id': 's', 'name': 'EMPRESA A', 'category': 'Decoração',
              'code': 'EXP001', 'stands': [{'code': 'A-1', 'label': null, 'arrival_node_id': 'P|PA0001'}]},
          'likes': likes, 'comments': 0, 'liked_by_me': liked,
        };

    test('lista da edição pedida; curtir sem conta não chama o servidor', () async {
      api.on('GET', '/api/v1/feed/abcasa-2026', 200, {'items': [item()], 'next_before': null});
      final account = BuyerAccount(client, store: MemoryTokenStore());
      final feed = FeedService(client, account);
      final page = await feed.page('abcasa-2026');
      expect(page.items.single.exhibitorCode, 'EXP001');
      expect(page.items.single.stands.single.code, 'A-1');
      await expectLater(feed.setLike('p1', true), throwsA(isA<ApiException>()));
      expect(api.calls.where((c) => c.contains('curtida')), isEmpty);
    });

    test('curtida mostra só o que o servidor confirmou; falha não simula', () async {
      final store = MemoryTokenStore();
      final account = BuyerAccount(client, store: store);
      api.on('POST', '/api/v1/auth/login', 200, {'access_token': 'tok'});
      api.on('GET', '/api/v1/me', 200, {'name': 'A', 'email': 'a@b.com', 'email_verified': true});
      await account.signIn('a@b.com', 'senha-forte-123');
      final feed = FeedService(client, account);
      api.on('POST', '/api/v1/feed/publicacoes/p1/curtida', 200, {'liked': true, 'likes': 3});
      final r = await feed.setLike('p1', true);
      expect((r.liked, r.likes), (true, 3));
      api.on('POST', '/api/v1/feed/publicacoes/p1/curtida', 409,
          {'error': {'code': 'concurrent_change', 'message': 'não registrada'}});
      await expectLater(feed.setLike('p1', true), throwsA(isA<ApiException>()));
      api.on('POST', '/api/v1/feed/publicacoes/p1/curtida', 401,
          {'error': {'code': 'not_authenticated', 'message': 'x'}});
      await expectLater(feed.setLike('p1', true), throwsA(isA<ApiException>()));
      expect(account.signedIn, isFalse, reason: '401 encerra a sessão local');
    });
  });

  group('fila de métricas', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('expogo_metricas_'));
    tearDown(() => dir.delete(recursive: true));

    Future<Database> abrir() => databaseFactoryFfi.openDatabase(p.join(dir.path, 'ev.db'),
        options: OpenDatabaseOptions(version: 1, onCreate: (db, _) => db.execute('''
          CREATE TABLE eventos (event_id TEXT PRIMARY KEY, edicao TEXT NOT NULL,
            tipo TEXT NOT NULL, expositor TEXT NOT NULL, publicacao TEXT, jornada TEXT,
            ocorrido_em TEXT NOT NULL)''')));

    test('sem conta nada é enviado; com conta, sai da fila só depois da resposta', () async {
      final account = BuyerAccount(client, store: MemoryTokenStore());
      final q = MetricsQueue(opener: abrir, api: client, account: account);
      await q.record(MetricKind.navegacaoIniciada, editionId: 'abcasa-2026',
          exhibitorCode: 'EXP001', journeyId: 'j1');
      await q.record(MetricKind.chegadaConfirmada, editionId: 'abcasa-2026',
          exhibitorCode: 'EXP001', journeyId: 'j1');
      await q.flush();
      expect(api.calls.where((c) => c.contains('metricas')), isEmpty);
      expect(q.pending, 2);

      api.on('POST', '/api/v1/auth/login', 200, {'access_token': 'tok'});
      api.on('GET', '/api/v1/me', 200, {'name': 'A', 'email': 'a@b.com', 'email_verified': true});
      await account.signIn('a@b.com', 'senha-forte-123');

      api.on('POST', '/api/v1/metricas/abcasa-2026/eventos', 503,
          {'error': {'code': 'x', 'message': 'fora do ar'}});
      await q.flush();
      expect(q.pending, 2, reason: 'servidor fora do ar: fica para depois');

      api.on('POST', '/api/v1/metricas/abcasa-2026/eventos', 200,
          {'accepted': 2, 'duplicates': 0, 'rejected': []});
      await q.flush();
      expect(q.pending, 0);
      final sent = api.lastBody!['events'] as List;
      expect(sent.map((e) => (e as Map)['journey_id']).toSet(), {'j1'});
      expect(sent.map((e) => (e as Map)['kind']),
          containsAll(['navegacao_iniciada', 'chegada_confirmada']));
      expect(sent.map((e) => (e as Map)['event_id']).toSet(), hasLength(2));
      expect(api.lastAuth, 'Bearer tok');
      q.dispose();
    });

    test('401 no envio encerra a sessão e mantém os eventos', () async {
      final store = MemoryTokenStore();
      final account = BuyerAccount(client, store: store);
      api.on('POST', '/api/v1/auth/login', 200, {'access_token': 'tok'});
      api.on('GET', '/api/v1/me', 200, {'name': 'A', 'email': 'a@b.com', 'email_verified': true});
      await account.signIn('a@b.com', 'senha-forte-123');
      final q = MetricsQueue(opener: abrir, api: client, account: account);
      await q.record(MetricKind.rotaSolicitada, editionId: 'abcasa-2026', exhibitorCode: 'EXP001');
      api.on('POST', '/api/v1/metricas/abcasa-2026/eventos', 401,
          {'error': {'code': 'not_authenticated', 'message': 'x'}});
      await q.flush();
      expect(account.signedIn, isFalse);
      expect(q.pending, 1);
      q.dispose();
    });

    test('uuid v4 bem formado e único', () {
      final ids = {for (var i = 0; i < 200; i++) newUuid()};
      expect(ids, hasLength(200));
      expect(ids.every(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch),
          isTrue);
    });
  });
}

/// Servidor local: respostas por método e caminho; registra as chamadas.
class _Api {
  _Api._(this._server) {
    _server.listen(_handle);
  }

  static Future<_Api> start() async =>
      _Api._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');
  final Map<String, (int, Object?)> _routes = {};
  final List<String> calls = [];
  String? lastAuth;
  Map<String, Object?>? lastBody;

  void on(String method, String path, int status, Object? body) =>
      _routes['$method $path'] = (status, body);

  Future<void> _handle(HttpRequest request) async {
    final key = '${request.method} ${request.uri.path}';
    calls.add(key);
    lastAuth = request.headers.value(HttpHeaders.authorizationHeader);
    final text = await utf8.decodeStream(request);
    if (text.isNotEmpty) {
      final json = jsonDecode(text);
      if (json is Map<String, Object?>) lastBody = json;
    }
    final route = _routes[key];
    final r = request.response;
    if (route == null) {
      r.statusCode = 404;
    } else {
      r.statusCode = route.$1;
      if (route.$2 != null) {
        r.headers.contentType = ContentType.json;
        r.write(jsonEncode(route.$2));
      }
    }
    await r.close();
  }

  Future<void> close() => _server.close(force: true);
}
