import 'dart:typed_data';

import '../account/buyer_account.dart';
import '../api/api_client.dart';

/// Estande de uma publicação, como o feed o informa.
class FeedStand {
  const FeedStand({required this.code, this.label, this.arrivalNodeId});

  final String code;
  final String? label;
  final String? arrivalNodeId;
}

class FeedImage {
  const FeedImage({required this.id, required this.width, required this.height});

  final int id;
  final int width;
  final int height;
}

/// Publicação de um expositor no feed (`GET /api/v1/feed/{edicao}`,
/// docs/ExpoGo_Painel_Expositores.md §4). Só publicadas, de empresas
/// ativas, da edição pedida: o servidor filtra; aqui só se lê.
class FeedPost {
  const FeedPost({
    required this.id,
    required this.title,
    required this.body,
    required this.publishedAt,
    required this.images,
    required this.exhibitorName,
    required this.exhibitorCategory,
    required this.exhibitorCode,
    required this.stands,
    required this.likes,
    required this.comments,
    required this.likedByMe,
    this.reactions = const {},
    this.myReaction,
    this.spaceId,
    this.savedByMe,
    this.mine,
  });

  /// Espaço da empresa (para o vendedor editar/excluir pelo feed).
  final String? spaceId;

  /// `null` sem sessão do app.
  final bool? savedByMe;

  /// Publicação escrita por esta conta (`null` sem sessão).
  final bool? mine;

  final String id;
  final String title;
  final String body;
  final DateTime? publishedAt;
  final List<FeedImage> images;
  final String exhibitorName;
  final String? exhibitorCategory;

  /// Código do expositor no catálogo do app ("Como chegar"); `null` se a
  /// empresa ainda não tem cadastro associado no pacote.
  final String? exhibitorCode;
  final List<FeedStand> stands;
  final int likes;
  final int comments;

  /// `null` sem sessão do app.
  final bool? likedByMe;

  /// Reações por tipo (`curtir`, `amei`, `quero_ver`, `parabens`, `uau`),
  /// só as que têm registro. [likes] é o total.
  final Map<String, int> reactions;

  /// A reação desta conta, ou `null`.
  final String? myReaction;

  /// A legenda, como nas redes: o texto completo. Publicações feitas no
  /// painel têm título e texto separados; aí o título vem na frente.
  /// A legenda, como nas redes: só o texto da publicação. O título é o
  /// nome interno (painel); só aparece quando não há texto.
  String get caption {
    final b = body.trim();
    return b.isEmpty ? title.trim() : b;
  }

  FeedPost copyWith({int? likes, bool? likedByMe, int? comments,
          Map<String, int>? reactions, String? myReaction, bool clearReaction = false,
          bool? savedByMe}) =>
      FeedPost(
        spaceId: spaceId, mine: mine, savedByMe: savedByMe ?? this.savedByMe,
        id: id, title: title, body: body, publishedAt: publishedAt, images: images,
        exhibitorName: exhibitorName, exhibitorCategory: exhibitorCategory,
        exhibitorCode: exhibitorCode, stands: stands,
        likes: likes ?? this.likes, comments: comments ?? this.comments,
        likedByMe: likedByMe ?? this.likedByMe,
        reactions: reactions ?? this.reactions,
        myReaction: clearReaction ? null : (myReaction ?? this.myReaction),
      );

  /// Lança [FormatException] para um item malformado.
  static FeedPost parse(Object? json) {
    if (json is! Map) throw const FormatException('publicação inválida');
    String str(Object? v, {bool allowEmpty = false}) {
      if (v is! String || (!allowEmpty && v.isEmpty)) {
        throw const FormatException('campo de texto inválido');
      }
      return v;
    }

    final exhibitor = json['exhibitor'];
    if (exhibitor is! Map) throw const FormatException('expositor ausente');
    final images = json['images'];
    final stands = exhibitor['stands'];
    return FeedPost(
      id: str(json['id']),
      title: str(json['title']),
      body: str(json['body'], allowEmpty: true),
      publishedAt: json['published_at'] is String
          ? DateTime.tryParse(json['published_at'] as String)
          : null,
      images: [
        if (images is List)
          for (final i in images)
            if (i is Map && i['id'] is int)
              FeedImage(id: i['id'] as int, width: (i['width'] as num?)?.toInt() ?? 0,
                  height: (i['height'] as num?)?.toInt() ?? 0),
      ],
      exhibitorName: str(exhibitor['name']),
      exhibitorCategory: exhibitor['category'] as String?,
      exhibitorCode: exhibitor['code'] as String?,
      stands: [
        if (stands is List)
          for (final s in stands)
            if (s is Map && s['code'] is String)
              FeedStand(code: s['code'] as String, label: s['label'] as String?,
                  arrivalNodeId: s['arrival_node_id'] as String?),
      ],
      likes: (json['likes'] as num?)?.toInt() ?? 0,
      comments: (json['comments'] as num?)?.toInt() ?? 0,
      likedByMe: json['liked_by_me'] as bool?,
      reactions: _counts(json['reactions']),
      spaceId: exhibitor['space_id'] as String?,
      savedByMe: json['saved_by_me'] as bool?,
      mine: json['mine'] as bool?,
      myReaction: json['my_reaction'] is String
          ? json['my_reaction'] as String
          : (json['liked_by_me'] == true ? 'curtir' : null),
    );
  }

  static Map<String, int> _counts(Object? raw) => {
        if (raw is Map)
          for (final e in raw.entries)
            if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt(),
      };
}

/// Resultado de uma reação confirmada pelo servidor.
class ReactionResult {
  const ReactionResult(this.reaction, this.likes, this.reactions);

  final String? reaction;
  final int likes;
  final Map<String, int> reactions;
}

class FeedPage {
  const FeedPage(this.items, this.nextBefore);

  final List<FeedPost> items;
  final String? nextBefore;
}

class FeedComment {
  const FeedComment({required this.id, required this.author, required this.body,
      required this.createdAt, required this.mine});

  final int id;
  final String author;
  final String body;
  final DateTime? createdAt;
  final bool mine;
}

/// Acesso ao feed. Leitura pública; curtir e comentar só com a sessão do
/// app ([BuyerAccount]). Nada é simulado: uma curtida ou comentário só
/// aparece depois da confirmação do servidor, com o total que ele
/// devolveu. Um 401 encerra a sessão local.
class FeedService {
  FeedService(this.api, this.account);

  final ApiClient api;
  final BuyerAccount account;

  final _images = _LruCache<int, Uint8List>(40);

  Future<FeedPage> page(String editionId, {String? before}) async {
    final json = await api.getJson(['feed', editionId],
        query: {'limit': '20', 'before': ?before},
        token: account.token);
    if (json is! Map || json['items'] is! List) throw const FormatException('feed inválido');
    return FeedPage([for (final i in json['items'] as List) FeedPost.parse(i)],
        json['next_before'] as String?);
  }

  Future<Uint8List> image(int id) async {
    final cached = _images.get(id);
    if (cached != null) return cached;
    // As imagens também só saem com a sessão do app.
    final bytes = await api.getBytes(['feed', 'imagens', '$id'], token: account.token);
    _images.put(id, bytes);
    return bytes;
  }

  Future<T> _authed<T>(Future<T> Function(String token) call) async {
    final token = account.token;
    if (token == null) {
      throw const ApiException('entre na sua conta para interagir', status: 401);
    }
    try {
      return await call(token);
    } on ApiException catch (e) {
      if (e.unauthorized) await account.sessionRejected();
      rethrow;
    }
  }

  /// Curte ([like] = true) ou desfaz. Devolve o estado confirmado pelo
  /// servidor.
  Future<({bool liked, int likes})> setLike(String postId, bool like) => _authed((token) async {
        final json = like
            ? await api.postJson(['feed', 'publicacoes', postId, 'curtida'], null, token: token)
            : await api.deleteJson(['feed', 'publicacoes', postId, 'curtida'], token: token);
        if (json is! Map || json['liked'] is! bool || json['likes'] is! int) {
          throw const ApiException('resposta inválida do servidor');
        }
        return (liked: json['liked'] as bool, likes: json['likes'] as int);
      });

  /// Salva ([save] = true) ou retira dos salvos. Devolve o estado
  /// confirmado pelo servidor.
  Future<bool> setSaved(String postId, bool save) => _authed((token) async {
        final json = save
            ? await api.postJson(['feed', 'publicacoes', postId, 'salvar'], null, token: token)
            : await api.deleteJson(['feed', 'publicacoes', postId, 'salvar'], token: token);
        if (json is! Map || json['saved'] is! bool) {
          throw const ApiException('resposta inválida do servidor');
        }
        return json['saved'] as bool;
      });

  /// As publicações salvas pela conta, nesta edição.
  Future<FeedPage> saved(String editionId) => _authed((token) async {
        final json = await api.getJson(['feed', editionId, 'salvos'], token: token);
        if (json is! Map || json['items'] is! List) {
          throw const FormatException('salvos inválidos');
        }
        return FeedPage([for (final i in json['items'] as List) FeedPost.parse(i)], null);
      });

  /// Reage com [kind] (`curtir`, `amei`, `quero_ver`, `parabens`, `uau`) ou
  /// retira a reação (`null`). Devolve o estado confirmado pelo servidor;
  /// nada é simulado.
  Future<ReactionResult> react(String postId, String? kind) => _authed((token) async {
        final json = kind != null
            ? await api.postJson(['feed', 'publicacoes', postId, 'curtida'],
                {'reacao': kind}, token: token)
            : await api.deleteJson(['feed', 'publicacoes', postId, 'curtida'], token: token);
        if (json is! Map || json['likes'] is! int) {
          throw const ApiException('resposta inválida do servidor');
        }
        return ReactionResult(
            json['reaction'] is String ? json['reaction'] as String : null,
            json['likes'] as int,
            FeedPost._counts(json['reactions']));
      });

  Future<List<FeedComment>> comments(String postId) async {
    final json = await api.getJson(['feed', 'publicacoes', postId, 'comentarios'],
        token: account.token);
    if (json is! Map || json['comments'] is! List) {
      throw const FormatException('comentários inválidos');
    }
    return [
      for (final c in json['comments'] as List)
        if (c is Map && c['id'] is int && c['body'] is String)
          FeedComment(
            id: c['id'] as int,
            author: (c['author'] as String?) ?? 'Visitante',
            body: c['body'] as String,
            createdAt: c['created_at'] is String ? DateTime.tryParse(c['created_at'] as String) : null,
            mine: c['mine'] == true,
          ),
    ];
  }

  Future<void> comment(String postId, String text) => _authed((token) =>
      api.postJson(['feed', 'publicacoes', postId, 'comentarios'], {'body': text}, token: token));

  Future<void> deleteComment(String postId, int commentId) => _authed((token) =>
      api.deleteJson(['feed', 'publicacoes', postId, 'comentarios', '$commentId'], token: token));
}

class _LruCache<K, V> {
  _LruCache(this.capacity);

  final int capacity;
  final _map = <K, V>{};

  V? get(K key) {
    final value = _map.remove(key);
    if (value != null) _map[key] = value;
    return value;
  }

  void put(K key, V value) {
    _map.remove(key);
    _map[key] = value;
    if (_map.length > capacity) _map.remove(_map.keys.first);
  }
}
