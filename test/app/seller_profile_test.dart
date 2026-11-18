import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/account/buyer_account.dart';
import 'package:expogo/data/api/api_client.dart';
import 'package:expogo/data/feed/feed_service.dart';
import 'package:expogo/data/feed/seller_service.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:expogo/features/more/more_screen.dart';
import 'package:expogo/features/seller/seller_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Login com papel (comprador ou vendedor), publicação pelo app e Perfil.
/// A API é imitada por um servidor HTTP local.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late _Api api;
  late ApiClient client;
  setUp(() async {
    api = await _Api.start();
    client = ApiClient(PackageServerConfig.parse('${api.base}', release: false,
        timeout: const Duration(seconds: 5)));
  });
  tearDown(() => api.close());

  void loginAs({required List<Map<String, Object?>> links}) {
    api.on('POST', '/api/v1/auth/login', 200, {'access_token': 'tok-v'});
    api.on('GET', '/api/v1/me', 200,
        {'name': 'Vera', 'public_name': null, 'email': 'v@a.com', 'email_verified': true});
    api.on('GET', '/api/v1/me/exhibitors', 200, {'exhibitors': links});
  }

  Map<String, Object?> link(String space, {String edition = 'abcasa-2026',
      String status = 'ativo', List<String> perms = const ['publicacoes.publicar']}) => {
        'space_id': space, 'exhibitor_name': 'Empresa $space', 'edition': edition,
        'space_status': 'ativo', 'role': 'funcionario', 'status': status, 'permissions': perms,
      };

  group('papel da conta', () {
    test('vendedor só na edição em uso, com vínculo ativo e permissão de publicar', () async {
      loginAs(links: [
        link('A'),
        link('B', edition: 'abcasa-2027'),
        link('C', status: 'suspenso'),
        link('D', perms: ['estatisticas.ver']),
        link('E', perms: ['publicacoes.gerir']),
      ]);
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      expect(a.links, hasLength(5));
      expect(a.sellerLinks('abcasa-2026').map((l) => l.spaceId), ['A', 'E']);
      expect(a.sellerLinks('abcasa-2027').map((l) => l.spaceId), ['B']);
      await a.signOut();
      expect(a.links, isEmpty);
      expect(a.sellerLinks('abcasa-2026'), isEmpty);
    });

    test('acesso expirado na edição: sem "Publicar", e explicado; outra edição segue',
        () async {
      loginAs(links: [
        {...link('A'), 'access_expired': true, 'access_ends_at': '2026-03-19T03:00:00+00:00'},
        {...link('B', edition: 'abcasa-2027'), 'access_expired': false},
      ]);
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      expect(a.sellerLinks('abcasa-2026'), isEmpty);
      expect(a.expiredSellerLinks('abcasa-2026').map((l) => l.spaceId), ['A']);
      expect(a.sellerLinks('abcasa-2027').map((l) => l.spaceId), ['B']);
      expect(a.expiredSellerLinks('abcasa-2027'), isEmpty);
    });

    test('pré-cadastro: o servidor liga a conta e o app avisa uma vez', () async {
      api.on('POST', '/api/v1/auth/login', 200,
          {'access_token': 'tok-v', 'seller_of': ['Empresa A']});
      api.on('GET', '/api/v1/me', 200,
          {'name': 'Vera', 'public_name': null, 'email': 'v@a.com', 'email_verified': true});
      api.on('GET', '/api/v1/me/exhibitors', 200,
          {'joined': <String>[], 'exhibitors': [link('A')]});
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      expect(a.joined, ['Empresa A']);
      expect(a.sellerLinks('abcasa-2026').map((l) => l.spaceId), ['A']);
      a.dismissJoined();
      expect(a.joined, isEmpty);
    });

    test('sair da equipe: chama o servidor e some o vínculo', () async {
      loginAs(links: [link('A')]);
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      api.on('POST', '/api/v1/me/exhibitors/A/leave', 204, null);
      api.on('GET', '/api/v1/me/exhibitors', 200, {'joined': <String>[], 'exhibitors': []});
      await a.leaveTeam(a.links.single);
      expect(a.sellerLinks('abcasa-2026'), isEmpty);
    });

    test('comprador: sem vínculos, nenhum acesso de vendedor', () async {
      loginAs(links: []);
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      expect(a.signedIn, isTrue);
      expect(a.sellerLinks('abcasa-2026'), isEmpty);
    });

    test('falha ao ler os vínculos não impede o login (o backend confere ao publicar)',
        () async {
      loginAs(links: []);
      api.on('GET', '/api/v1/me/exhibitors', 500, {'error': {'code': 'x', 'message': 'x'}});
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      expect(a.signedIn, isTrue);
      expect(a.links, isEmpty);
    });
  });

  group('boas-vindas', () {
    test('só com servidor, sem conta e ainda não respondida', () async {
      expect(await BuyerAccount(null, store: MemoryTokenStore()).shouldWelcome(), isFalse);
      final store = MemoryTokenStore();
      final a = BuyerAccount(client, store: store);
      expect(await a.shouldWelcome(), isTrue);
      await a.markWelcomeSeen();
      expect(await a.shouldWelcome(), isFalse);

      loginAs(links: []);
      final b = BuyerAccount(client, store: MemoryTokenStore());
      await b.signIn('v@a.com', 'senha-forte-123');
      expect(await b.shouldWelcome(), isFalse);
    });
  });

  group('publicação do vendedor', () {
    Future<BuyerAccount> vendedor() async {
      loginAs(links: [link('A')]);
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      return a;
    }

    test('cria com foto por multipart, com o token, e lê a resposta do servidor', () async {
      final a = await vendedor();
      api.on('POST', '/api/v1/exhibitors/A/publicacoes', 201, {
        'id': 'p1', 'title': 'Coleção', 'body': 'Texto', 'status': 'publicada',
        'moderated': false, 'images': 1, 'can_manage': true, 'likes': 0, 'comments': 0,
      });
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]);
      final post = await SellerService(client, a).create('A',
          title: 'Coleção', body: 'Texto', publish: true,
          images: [SellerImage(jpeg, 'image/jpeg')]);
      expect(post.published, isTrue);
      expect(post.images, 1);
      expect(api.lastAuth, 'Bearer tok-v');
      expect(api.lastContentType, startsWith('multipart/form-data; boundary='));
      final raw = latin1.decode(api.lastRaw);
      expect(raw, contains('name="titulo"\r\n\r\nColeção'.replaceAll('ç', 'Ã§').replaceAll('ã', 'Ã£')));
      expect(raw, contains('name="publicar"\r\n\r\ntrue'));
      expect(raw, contains('name="imagens"; filename="foto0.jpg"\r\nContent-Type: image/jpeg'));
      expect(api.lastRaw, containsAllInOrder(jpeg));
    });

    test('lista, publica e retira pelo backend; erro de permissão chega à tela', () async {
      final a = await vendedor();
      api.on('GET', '/api/v1/exhibitors/A/publicacoes', 200, {
        'can_create': true, 'limits': {'images': 6},
        'items': [
          {'id': 'p1', 'title': 'Rascunho', 'status': 'rascunho', 'can_manage': true},
          {'id': 'x', 'status': 'rascunho'}, // inválido: ignorado
        ],
      });
      final s = SellerService(client, a);
      final page = await s.list('A');
      expect(page.canCreate, isTrue);
      expect(page.items.map((p) => p.id), ['p1']);
      api.on('POST', '/api/v1/exhibitors/A/publicacoes/p1/retirar', 403,
          {'error': {'code': 'forbidden', 'message': 'Sem permissão para esta publicação.'}});
      await expectLater(s.withdraw('A', 'p1'), throwsA(isA<ApiException>()
          .having((e) => e.message, 'message', 'Sem permissão para esta publicação.')));
      expect(a.signedIn, isTrue);
    });

    test('401 encerra a sessão local', () async {
      final a = await vendedor();
      api.on('GET', '/api/v1/exhibitors/A/publicacoes', 401,
          {'error': {'code': 'not_authenticated', 'message': 'x'}});
      await expectLater(SellerService(client, a).list('A'), throwsA(isA<ApiException>()));
      expect(a.signedIn, isFalse);
    });
  });

  group('feed: salvar, editar e campos novos', () {
    Future<BuyerAccount> signed() async {
      loginAs(links: [link('A')]);
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await a.signIn('v@a.com', 'senha-forte-123');
      return a;
    }

    test('salvar e ler os campos do feed (salvo, minha, empresa)', () async {
      final a = await signed();
      final feed = FeedService(client, a);
      api.on('GET', '/api/v1/feed/abcasa-2026/salvos', 200, {'items': [
        {'id': 'p1', 'title': 'Coleção', 'body': 'Coleção\nNovas cores', 'published_at': null,
         'images': [], 'likes': 2, 'comments': 0, 'liked_by_me': true,
         'reactions': {'amei': 2}, 'my_reaction': 'amei', 'saved_by_me': true, 'mine': true,
         'exhibitor': {'space_id': 'A', 'name': 'Empresa A', 'category': null,
                       'code': 'EXP001', 'stands': []}},
      ], 'next_before': null});
      final page = await feed.saved('abcasa-2026');
      final p = page.items.single;
      expect((p.savedByMe, p.mine, p.spaceId, p.myReaction), (true, true, 'A', 'amei'));
      expect(p.caption, 'Coleção\nNovas cores');
      api.on('POST', '/api/v1/feed/publicacoes/p1/salvar', 200, {'saved': true});
      expect(await feed.setSaved('p1', true), isTrue);
      api.on('DELETE', '/api/v1/feed/publicacoes/p1/salvar', 200, {'saved': false});
      expect(await feed.setSaved('p1', false), isFalse);
    });

    test('editar manda a legenda, as fotos retiradas e as novas', () async {
      final a = await signed();
      api.on('POST', '/api/v1/exhibitors/A/publicacoes/p1/editar', 200, {
        'id': 'p1', 'title': 'Novo título', 'body': 'Novo título\nmais', 'status': 'publicada',
        'images': 1, 'image_ids': [7], 'can_manage': true});
      final post = await SellerService(client, a).update('A', 'p1',
          title: 'Novo título', body: 'Novo título\nmais', removeImages: [5, 6]);
      expect(post.imageIds, [7]);
      final raw = latin1.decode(api.lastRaw);
      expect(raw, contains('name="titulo"'));
      expect(RegExp('name="remover"').allMatches(raw).length, 2);
    });
  });

  group('telas', () {
    testWidgets('Perfil sem conta convida a entrar; com conta mostra Comprador', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final c = NavigationSessionController(apiClient: client);
      await tester.pumpWidget(MaterialApp(
          theme: ExpoGoTheme.light(), home: ProfileScreen(controller: c)));
      expect(find.text('Você está usando sem conta'), findsOneWidget);
      expect(find.byKey(const Key('perfil-entrar')), findsOneWidget);
      expect(find.text('Mais'), findsNothing);

      loginAs(links: []);
      await tester.runAsync(() => c.account.signIn('v@a.com', 'senha-forte-123'));
      await tester.pump();
      expect(find.text('Vera'), findsOneWidget);
      expect(find.text('Comprador'), findsOneWidget);
      expect(find.byKey(const Key('perfil-publicacoes')), findsNothing);
    });

    testWidgets('nova publicação: título curto é recusado antes de enviar; foto entra na lista',
        (tester) async {
      final a = BuyerAccount(client, store: MemoryTokenStore());
      final jpeg = base64Decode(_tinyJpeg);
      await tester.pumpWidget(MaterialApp(
        home: NewPublicationScreen(
          service: SellerService(client, a),
          link: const ExhibitorLink(spaceId: 'A', exhibitorName: 'Empresa A',
              edition: 'abcasa-2026', role: 'funcionario', active: true,
              permissions: {'publicacoes.publicar'}),
          picker: (_) async => SellerImage(jpeg, 'image/jpeg'),
        ),
      ));
      await tester.tap(find.byKey(const Key('nova-galeria')));
      await tester.pump();
      expect(find.text('Fotos · 1 de 6'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('nova-titulo')), 'ab');
      await tester.ensureVisible(find.byKey(const Key('nova-enviar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nova-enviar')));
      await tester.pump();
      expect(find.text('Escreva pelo menos 3 caracteres.'), findsOneWidget);
      expect(api.calls, isEmpty);
    });

    testWidgets('criar publicação em tela estreita e fonte grande: nada quebra; sem foto, '
        'a área "Adicionar fotos"; a barra de baixo cabe', (tester) async {
      // Achado no aparelho: o tema dá largura total aos botões de texto, e
      // "Fotos (0/6)" virava uma letra por linha na barra de baixo.
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final a = BuyerAccount(client, store: MemoryTokenStore());
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: MaterialApp(
          home: NewPublicationScreen(
            service: SellerService(client, a),
            link: const ExhibitorLink(spaceId: 'A', exhibitorName: 'Empresa A',
                edition: 'abcasa-2026', role: 'funcionario', active: true,
                permissions: {'publicacoes.publicar'}),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('nova-area-fotos')), findsOneWidget);
      expect(find.text('Adicionar à publicação'), findsOneWidget);
      // A dica do título no painel não aparece mais: é só a legenda.
      expect(find.textContaining('título no painel'), findsNothing);
      final bar = tester.getRect(find.text('Adicionar à publicação'));
      expect(bar.height, lessThan(40), reason: 'uma linha só, não uma letra por linha');
    });
  });
}

/// JPEG 1×1 válido.
const _tinyJpeg =
    '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=';

/// Servidor local: respostas por método e caminho; guarda o corpo bruto.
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
  String? lastContentType;
  Uint8List lastRaw = Uint8List(0);

  void on(String method, String path, int status, Object? body) =>
      _routes['$method $path'] = (status, body);

  Future<void> _handle(HttpRequest request) async {
    final key = '${request.method} ${request.uri.path}';
    calls.add(key);
    lastAuth = request.headers.value(HttpHeaders.authorizationHeader);
    lastContentType = request.headers.value(HttpHeaders.contentTypeHeader);
    final bytes = BytesBuilder();
    await for (final chunk in request) {
      bytes.add(chunk);
    }
    if (request.method == 'POST' && key.contains('publicacoes')) lastRaw = bytes.takeBytes();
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
