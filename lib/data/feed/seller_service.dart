import 'dart:typed_data';

import '../account/buyer_account.dart';
import '../api/api_client.dart';

/// Uma publicação do vendedor, como o backend a devolve
/// (`/api/v1/exhibitors/{space}/publicacoes`).
class SellerPost {
  const SellerPost({
    required this.id,
    required this.title,
    required this.body,
    required this.status,
    required this.moderated,
    required this.images,
    required this.canManage,
    required this.likes,
    required this.comments,
    this.imageIds = const [],
  });

  /// As fotos da publicação (para editar: retirar uma delas).
  final List<int> imageIds;

  final String id;
  final String title;
  final String body;

  /// `rascunho`, `publicada` ou `retirada`.
  final String status;

  /// Retirada pela organização do evento: só ela libera.
  final bool moderated;
  final int images;
  final bool canManage;
  final int likes;
  final int comments;

  bool get published => status == 'publicada';

  /// A legenda (título na frente, se o texto não começar por ele).
  /// A legenda, como nas redes: só o texto da publicação. O título é o
  /// nome interno (painel); só aparece quando não há texto.
  String get caption {
    final b = body.trim();
    return b.isEmpty ? title.trim() : b;
  }

  static SellerPost? parse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], title = raw['title'], status = raw['status'];
    if (id is! String || title is! String || status is! String) return null;
    int n(Object? v) => v is int ? v : 0;
    return SellerPost(
      id: id,
      title: title,
      body: raw['body'] is String ? raw['body'] as String : '',
      status: status,
      moderated: raw['moderated'] == true,
      images: n(raw['images']),
      canManage: raw['can_manage'] == true,
      likes: n(raw['likes']),
      comments: n(raw['comments']),
      imageIds: [
        if (raw['image_ids'] is List) ...(raw['image_ids'] as List).whereType<int>(),
      ],
    );
  }
}

class SellerPage {
  const SellerPage({required this.canCreate, required this.items, required this.maxImages});

  final bool canCreate;
  final List<SellerPost> items;
  final int maxImages;
}

/// Uma foto escolhida para a publicação (JPEG ou PNG).
class SellerImage {
  const SellerImage(this.bytes, this.contentType);

  final Uint8List bytes;
  final String contentType;
}

/// Publicações do vendedor pelo app. Usa só a sessão do app (conta com
/// e-mail verificado). Quem pode o quê é decidido pelo backend em cada
/// chamada, com as mesmas regras do Painel dos Expositores; um 401 encerra
/// a sessão local.
class SellerService {
  SellerService(this.api, this.account);

  final ApiClient api;
  final BuyerAccount account;

  List<String> _base(String spaceId) => ['exhibitors', spaceId, 'publicacoes'];

  Future<T> _authed<T>(Future<T> Function(String token) call) async {
    final token = account.token;
    if (token == null) {
      throw const ApiException('entre na sua conta', status: 401);
    }
    try {
      return await call(token);
    } on ApiException catch (e) {
      if (e.unauthorized) await account.sessionRejected();
      rethrow;
    }
  }

  Future<SellerPage> list(String spaceId) => _authed((token) async {
        final json = await api.getJson(_base(spaceId), token: token);
        if (json is! Map) throw const ApiException('resposta inválida');
        final items = json['items'];
        final limits = json['limits'];
        return SellerPage(
          canCreate: json['can_create'] == true,
          items: [
            if (items is List)
              for (final raw in items) ?SellerPost.parse(raw),
          ],
          maxImages: limits is Map && limits['images'] is int ? limits['images'] as int : 6,
        );
      });

  Future<SellerPost> create(String spaceId,
          {required String title,
          required String body,
          required bool publish,
          List<SellerImage> images = const []}) =>
      _authed((token) async {
        final json = await api.postMultipart(_base(spaceId),
            fields: {'titulo': title, 'texto': body, 'publicar': publish ? 'true' : 'false'},
            files: [
              for (var i = 0; i < images.length; i++)
                MultipartFile('imagens',
                    'foto$i.${images[i].contentType == 'image/png' ? 'png' : 'jpg'}',
                    images[i].contentType, images[i].bytes),
            ],
            token: token);
        return SellerPost.parse(json) ?? (throw const ApiException('resposta inválida'));
      });

  /// Edita: legenda, fotos retiradas ([removeImages], ids) e fotos novas.
  Future<SellerPost> update(String spaceId, String id,
          {required String title,
          required String body,
          List<int> removeImages = const [],
          List<SellerImage> images = const []}) =>
      _authed((token) async {
        final json = await api.postMultipart([..._base(spaceId), id, 'editar'],
            fields: {'titulo': title, 'texto': body},
            repeated: {'remover': [for (final r in removeImages) '$r']},
            files: [
              for (var i = 0; i < images.length; i++)
                MultipartFile('imagens',
                    'foto$i.${images[i].contentType == 'image/png' ? 'png' : 'jpg'}',
                    images[i].contentType, images[i].bytes),
            ],
            token: token);
        return SellerPost.parse(json) ?? (throw const ApiException('resposta inválida'));
      });

  Future<SellerPost> _act(String spaceId, String id, String action) => _authed((token) async {
        final json = await api.postJson([..._base(spaceId), id, action], null, token: token);
        return SellerPost.parse(json) ?? (throw const ApiException('resposta inválida'));
      });

  Future<SellerPost> publish(String spaceId, String id) => _act(spaceId, id, 'publicar');

  Future<SellerPost> withdraw(String spaceId, String id) => _act(spaceId, id, 'retirar');

  Future<void> delete(String spaceId, String id) =>
      _authed((token) => api.deleteJson([..._base(spaceId), id], token: token));
}
