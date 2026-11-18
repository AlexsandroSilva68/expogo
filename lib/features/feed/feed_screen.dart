import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/navigation_session_controller.dart';
import '../common/expogo_messages.dart';
import '../common/navy_header.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/account/buyer_account.dart';
import '../../data/api/api_client.dart';
import '../../data/feed/feed_service.dart';
import '../../data/feed/seller_service.dart';
import '../../data/metrics/metrics_queue.dart';
import '../../data/user/minha_feira_store.dart';
import '../common/store_feedback.dart';
import '../account/account_screen.dart';
import '../seller/seller_screens.dart';
import '../shell/app_shell.dart' show AppShellScope, ExpoGoAppScope;

/// Novidades dos expositores da edição em uso (o feed do backend), no
/// formato das redes sociais: cartão com a empresa, legenda, fotos em
/// carrossel, reações, comentários e "Como chegar".
///
/// Só leitura sem conta; reagir e comentar pedem a conta do comprador.
/// Indisponibilidade do servidor mostra uma mensagem e nunca atrapalha a
/// navegação. "Como chegar" abre a rota até o expositor pelo catálogo
/// local da edição; se ele não estiver no mapa, avisa em vez de criar uma
/// rota errada. Nada é simulado: reação e comentário só aparecem depois da
/// confirmação do servidor.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key, required this.controller});

  final NavigationSessionController controller;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  FeedService? _service;
  final List<FeedPost> _items = [];
  String? _next;
  bool _loading = false;
  String? _error;
  bool _loaded = false;

  /// "Salvos" em vez de "Para você".
  bool _savedView = false;

  NavigationSessionController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final api = c.apiClient;
    if (api != null) _service = FeedService(api, c.account);
    c.account.addListener(_onAccount);
  }

  @override
  void dispose() {
    c.account.removeListener(_onAccount);
    super.dispose();
  }

  void _onAccount() {
    if (!c.account.signedIn) _savedView = false;
    if (mounted && _loaded) _refresh();
  }

  Future<void> _showSaved(bool saved) async {
    if (saved == _savedView) return;
    if (saved && !c.account.signedIn) {
      await askToSignIn(context, c, 'ver as publicações salvas');
      return;
    }
    setState(() => _savedView = saved);
    await _refresh();
  }

  Future<void> _refresh() async {
    _items.clear();
    _next = null;
    await _loadMore();
  }

  Future<void> _loadMore() async {
    final service = _service;
    final edition = c.activeEditionId;
    if (service == null || edition == null || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = _savedView
          ? await service.saved(edition)
          : await service.page(edition, before: _next);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _next = page.nextBefore;
        _loaded = true;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.unavailable
            ? 'Sem conexão com o servidor. As novidades aparecem quando houver internet; '
                'o mapa e as rotas continuam funcionando.'
            : 'Não foi possível carregar as novidades (${e.message}).');
      }
    } on FormatException {
      if (mounted) setState(() => _error = 'Resposta inválida do servidor.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _replace(FeedPost post) {
    final i = _items.indexWhere((p) => p.id == post.id);
    if (i >= 0) setState(() => _items[i] = post);
  }

  Future<void> _compose() async {
    await openSellerPublications(context, c, compose: true);
    if (mounted) await _refresh();
  }

  Future<void> _myPosts() async {
    await openSellerPublications(context, c);
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded && _service != null && !_loading && _error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
    }
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NavyHeader(
            title: 'Novidades',
            subtitle: c.activeEditionName == null
                ? 'Publicações dos expositores'
                : 'Publicações dos expositores · ${c.activeEditionName}',
          ),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_service == null) {
      return const _Message(
          icon: Icons.cloud_off_rounded,
          title: 'Novidades indisponíveis',
          text: 'Este aplicativo não está ligado a um servidor. O mapa, a busca e as '
              'rotas funcionam normalmente.');
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.only(top: ExpoGoSpacing.sm, bottom: ExpoGoSpacing.xl),
        children: [
          // Vendedor da edição em uso: "O que há de novo?" no topo do feed,
          // como nas redes (as regras são do backend).
          ListenableBuilder(
            listenable: c.account,
            builder: (context, _) => c.account.sellerLinks(c.activeEditionId).isEmpty
                ? const SizedBox.shrink()
                : _ComposerPrompt(
                    company: c.account.sellerLinks(c.activeEditionId).first.exhibitorName,
                    onTap: _compose,
                    onMine: _myPosts),
          ),
          _FeedTabs(saved: _savedView, onChanged: _showSaved),
          if (_error != null)
            _Message(icon: Icons.wifi_off_rounded, title: 'Novidades indisponíveis',
                text: _error!, onRetry: _refresh),
          if (_loaded && _items.isEmpty && _error == null)
            _savedView
                ? const _Message(icon: Icons.bookmark_border_rounded,
                    title: 'Nenhuma publicação salva',
                    text: 'Toque no marcador de uma publicação para guardá-la aqui.')
                : const _Message(icon: Icons.campaign_outlined, title: 'Nenhuma novidade',
                    text: 'Os expositores desta edição ainda não publicaram nada.'),
          for (final post in _items)
            PostCard(
              key: Key('feed-${post.id}'),
              post: post,
              service: _service!,
              controller: c,
              onChanged: (p) {
                // Retirada dos salvos na aba Salvos: sai da lista.
                if (_savedView && p.savedByMe == false) {
                  setState(() => _items.removeWhere((i) => i.id == p.id));
                } else {
                  _replace(p);
                }
              },
              onReload: _refresh,
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(ExpoGoSpacing.lg),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_next != null)
            Padding(
              padding: const EdgeInsets.all(ExpoGoSpacing.lg),
              child: OutlinedButton(onPressed: _loadMore, child: const Text('Carregar mais')),
            ),
        ],
      ),
    );
  }
}

// ================================================================ reações

/// Uma reação da feira. A primeira é a do toque curto.
class FeedReaction {
  const FeedReaction(this.key, this.emoji, this.label, this.color);

  final String key;
  final String emoji;
  final String label;
  final Color color;
}

const feedReactionsCount = 5;

const feedReactions = [
  FeedReaction('curtir', '👍', 'Curtir', ExpoGoColors.primary),
  FeedReaction('amei', '❤️', 'Amei', Color(0xFFE0245E)),
  FeedReaction('quero_ver', '🤩', 'Quero ver', Color(0xFFB26A00)),
  FeedReaction('parabens', '👏', 'Parabéns', Color(0xFF1E8E5A)),
  FeedReaction('uau', '😮', 'Uau', Color(0xFF7B5CE6)),
];

FeedReaction reactionOf(String? key) =>
    feedReactions.firstWhere((r) => r.key == key, orElse: () => feedReactions.first);

/// "agora", "há 5 min", "há 2 h", "ontem", "há 3 dias" ou a data.
String relativeTime(DateTime? when, {DateTime? now}) {
  if (when == null) return '';
  final diff = (now ?? DateTime.now()).difference(when.toLocal());
  if (diff.inMinutes < 1) return 'agora';
  if (diff.inMinutes < 60) return 'há ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'há ${diff.inHours} h';
  if (diff.inDays == 1) return 'ontem';
  if (diff.inDays < 7) return 'há ${diff.inDays} dias';
  final d = when.toLocal();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

/// Cor estável por empresa para o avatar (sempre a mesma para o mesmo nome).
Color avatarColor(String name) {
  const palette = [
    Color(0xFF0B2545), Color(0xFF1A66F0), Color(0xFF1E8E5A), Color(0xFF7B5CE6),
    Color(0xFFB26A00), Color(0xFFE0245E), Color(0xFF00838F), Color(0xFF5D4037),
  ];
  var h = 0;
  for (final unit in name.codeUnits) {
    h = (h * 31 + unit) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {this.radius = 20});

  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: radius,
        backgroundColor: avatarColor(name),
        child: Text(_initials(name),
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800,
                fontSize: radius * 0.72)),
      );
}

// ============================================================ publicação

/// Faixa "O que há de novo no seu estande?" para o vendedor.
class _ComposerPrompt extends StatelessWidget {
  const _ComposerPrompt({required this.company, required this.onTap, required this.onMine});

  final String company;
  final VoidCallback onTap;

  /// "Minhas publicações": a lista para editar, publicar ou excluir.
  final VoidCallback onMine;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ExpoGoColors.surface,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
      InkWell(
        key: const Key('feed-publicar'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ExpoGoSpacing.md),
          child: Row(children: [
            _Avatar(company),
            const SizedBox(width: ExpoGoSpacing.md),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: ExpoGoColors.borderStrong),
                ),
                child: Text('O que há de novo no seu estande?',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: ExpoGoColors.textSecondary)),
              ),
            ),
            const SizedBox(width: ExpoGoSpacing.sm),
            const Icon(Icons.add_photo_alternate_outlined, color: ExpoGoColors.success),
          ]),
        ),
      ),
      const Divider(height: 1, indent: ExpoGoSpacing.md, endIndent: ExpoGoSpacing.md),
      InkWell(
        key: const Key('feed-minhas-publicacoes'),
        onTap: onMine,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: ExpoGoSpacing.lg, vertical: ExpoGoSpacing.sm + 2),
          child: Row(children: [
            const Icon(Icons.edit_note_rounded, color: ExpoGoColors.primary, size: 22),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: Text('Minhas publicações',
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: ExpoGoColors.primaryDark)),
            ),
            Text('Editar, publicar ou excluir',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: ExpoGoColors.textSecondary)),
            const Icon(Icons.chevron_right_rounded, color: ExpoGoColors.textSecondary),
          ]),
        ),
      ),
      ]),
    );
  }
}

/// Cartão de uma publicação, como nas redes.
class PostCard extends StatefulWidget {
  const PostCard({super.key, required this.post, required this.service,
      required this.controller, required this.onChanged, this.expanded = false,
      this.onReload});

  /// Depois de editar ou excluir a publicação (o feed recarrega).
  final Future<void> Function()? onReload;

  final FeedPost post;
  final FeedService service;
  final NavigationSessionController controller;
  final ValueChanged<FeedPost> onChanged;

  /// Na tela da publicação: legenda inteira e sem abrir a própria tela.
  final bool expanded;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> with SingleTickerProviderStateMixin {
  bool _more = false;
  bool _busy = false;
  late final AnimationController _burst = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));

  FeedPost get post => widget.post;

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  void _open() {
    if (widget.expanded) return;
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
      builder: (_) => FeedPostScreen(post: post, service: widget.service,
          controller: widget.controller, onChanged: widget.onChanged),
    ));
  }

  /// Reage com [kind], ou retira a reação (`null`).
  Future<void> _react(String? kind) async {
    if (!widget.controller.account.signedIn) {
      await askToSignIn(context, widget.controller, 'reagir às publicações');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await widget.service.react(post.id, kind);
      widget.onChanged(post.copyWith(likes: r.likes, reactions: r.reactions,
          likedByMe: r.reaction != null, myReaction: r.reaction,
          clearReaction: r.reaction == null));
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.unavailable
                ? 'Sem conexão: a reação não foi registrada.'
                : 'A reação não foi registrada (${e.message}).')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _tapReact() => _react(post.myReaction == null ? feedReactions.first.key : null);

  Future<void> _pickReaction(BuildContext anchor) async {
    final kind = await showReactionPicker(anchor, selected: post.myReaction);
    if (kind != null) await _react(kind);
  }

  // Segurar "Reagir" e arrastar o dedo pelos emojis, como no Facebook.
  ReactionDrag? _drag;

  void _dragStart(BuildContext anchor) {
    if (!widget.controller.account.signedIn) {
      askToSignIn(context, widget.controller, 'reagir às publicações');
      return;
    }
    if (_busy) return;
    HapticFeedback.mediumImpact();
    _drag = ReactionDrag.show(anchor, selected: post.myReaction);
  }

  void _dragMove(Offset global) => _drag?.update(global);

  void _dragEnd(BuildContext anchor) {
    final drag = _drag;
    _drag = null;
    if (drag == null) return;
    final kind = drag.finish();
    if (kind != null) {
      _react(kind);
    } else if (!drag.moved) {
      // Segurou e soltou sem arrastar: a barra fica aberta para tocar.
      _pickReaction(anchor);
    }
  }

  Future<void> _toggleSaved() async {
    if (!widget.controller.account.signedIn) {
      await askToSignIn(context, widget.controller, 'salvar publicações');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final save = post.savedByMe != true;
    try {
      final saved = await widget.service.setSaved(post.id, save);
      widget.onChanged(post.copyWith(savedByMe: saved));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(saved ? 'Publicação salva. Veja em "Salvos".'
                : 'Publicação retirada dos salvos.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.unavailable
          ? 'Sem conexão: não foi possível salvar.'
          : 'Não foi possível salvar (${e.message}).')));
    }
  }

  Future<void> _addToVisits() async {
    final messenger = ScaffoldMessenger.of(context);
    final store = ExpoGoAppScope.storeOf(context);
    final code = post.exhibitorCode;
    final place = code == null
        ? null
        : await widget.controller.placeCatalog?.placeById('expositor:$code');
    if (!mounted) return;
    if (store == null || code == null || place == null) {
      messenger.showSnackBar(const SnackBar(content: Text(
          'Este expositor não está no mapa da edição em uso: não dá para '
          'colocá-lo nas visitas.')));
      return;
    }
    final saved = SavedPlace(kind: SavedPlaceKind.expositor, id: code,
        name: place.displayName, category: post.exhibitorCategory);
    // Nos dois sentidos: tocar em "Nas visitas" tira das visitas (um toque
    // sem querer se desfaz ali mesmo, sem ir à Minha feira).
    if (store.isInVisits(code)) {
      final removed = await saveWithFeedback(context, () => store.removeVisit(code));
      if (!removed || !mounted) return;
      setState(() {});
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          persist: false,
          duration: const Duration(seconds: 4),
          content: Text('${post.exhibitorName} saiu das suas visitas.'),
          action: SnackBarAction(
            label: 'Desfazer',
            onPressed: () async {
              try {
                await store.addVisit(saved);
              } on MinhaFeiraStoreException {
                // não voltou; o botão mostra o estado real
              }
              if (mounted) setState(() {});
            },
          ),
        ));
      return;
    }
    final ok = await saveWithFeedback(context, () => store.addVisit(saved));
    if (!ok || !mounted) return;
    setState(() {});
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        duration: const Duration(seconds: 4),
        content: Text('${post.exhibitorName} adicionado às suas visitas.'),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () async {
            try {
              await store.removeVisit(code);
            } on MinhaFeiraStoreException {
              // a visita fica; nada a desfazer
            }
            if (mounted) setState(() {});
          },
        ),
      ));
  }

  /// A empresa da publicação entre as da conta (vendedor), se houver.
  ExhibitorLink? get _myCompany {
    if (post.mine != true || post.spaceId == null) return null;
    for (final l in widget.controller.account.sellerLinks(widget.controller.activeEditionId)) {
      if (l.spaceId == post.spaceId) return l;
    }
    return null;
  }

  Future<void> _edit() async {
    final company = _myCompany;
    final api = widget.controller.apiClient;
    if (company == null || api == null) return;
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(MaterialPageRoute(
      builder: (_) => NewPublicationScreen(
        service: SellerService(api, widget.controller.account),
        link: company,
        editing: PublicationDraft(id: post.id, caption: post.caption,
            imageIds: [for (final i in post.images) i.id]),
        loadImage: widget.service.image,
      ),
    ));
    if (saved == true) await widget.onReload?.call();
  }

  Future<void> _delete() async {
    final company = _myCompany;
    final api = widget.controller.apiClient;
    if (company == null || api == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Excluir publicação?'),
        content: const Text('Ela sai do feed, com as reações e os comentários. '
            'Não dá para desfazer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancelar')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ExpoGoColors.error),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await SellerService(api, widget.controller.account).delete(company.spaceId, post.id);
      messenger.showSnackBar(const SnackBar(content: Text('Publicação excluída.')));
      if (widget.expanded && navigator.canPop()) navigator.pop();
      await widget.onReload?.call();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível excluir (${e.message}).')));
    }
  }

  void _menu(String action) {
    switch (action) {
      case 'rota':
        goToExhibitor(context, widget.controller, post);
      case 'abrir':
        _open();
      case 'visitas':
        _addToVisits();
      case 'salvar':
        _toggleSaved();
      case 'editar':
        _edit();
      case 'excluir':
        _delete();
    }
  }

  void _doubleTap() {
    _burst.forward(from: 0);
    if (post.myReaction == null) _react(feedReactions.first.key);
  }

  Future<void> _comments() async {
    await showCommentsSheet(context, post: post, service: widget.service,
        controller: widget.controller, onChanged: widget.onChanged);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = post.caption;
    final long = caption.length > 180 || '\n'.allMatches(caption).length > 3;
    final showAll = widget.expanded || _more || !long;
    return Container(
      margin: const EdgeInsets.only(bottom: ExpoGoSpacing.sm),
      color: ExpoGoColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(post: post, onMenu: _menu, mine: _myCompany != null,
              onSave: _toggleSaved),
          if (caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, 0, ExpoGoSpacing.lg,
                  ExpoGoSpacing.sm),
              child: GestureDetector(
                onTap: long && !showAll ? () => setState(() => _more = true) : _open,
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: showAll ? caption : _cut(caption)),
                    if (!showAll)
                      const TextSpan(text: ' …ver mais',
                          style: TextStyle(color: ExpoGoColors.textSecondary,
                              fontWeight: FontWeight.w600)),
                  ]),
                  key: Key('legenda-${post.id}'),
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4,
                      color: ExpoGoColors.textPrimary),
                ),
              ),
            ),
          if (post.images.isNotEmpty)
            GestureDetector(
              onDoubleTap: _doubleTap,
              onTap: _open,
              child: Stack(alignment: Alignment.center, children: [
                _Carousel(service: widget.service, images: post.images),
                // Coração dos dois toques, como nas redes.
                IgnorePointer(
                  child: ScaleTransition(
                    scale: CurvedAnimation(parent: _burst, curve: Curves.elasticOut),
                    child: FadeTransition(
                      opacity: TweenSequence([
                        TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 20),
                        TweenSequenceItem(tween: ConstantTween(1.0), weight: 50),
                        TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 30),
                      ]).animate(_burst),
                      child: Text(reactionOf(post.myReaction).emoji,
                          style: const TextStyle(fontSize: 88,
                              shadows: [Shadow(blurRadius: 18, color: Colors.black38)])),
                    ),
                  ),
                ),
              ]),
            ),
          _RouteStrip(post: post,
              onRoute: () => goToExhibitor(context, widget.controller, post)),
          _Summary(post: post, onComments: _comments),
          const Divider(height: 1, indent: ExpoGoSpacing.lg, endIndent: ExpoGoSpacing.lg),
          FeedActionBar(
            post: post,
            busy: _busy,
            inVisits: post.exhibitorCode != null &&
                (ExpoGoAppScope.storeOf(context)?.isInVisits(post.exhibitorCode!) ?? false),
            onReact: _tapReact,
            onDragStart: _dragStart,
            onDragMove: _dragMove,
            onDragEnd: _dragEnd,
            onComment: _comments,
            onVisit: _addToVisits,
          ),
        ],
      ),
    );
  }

  static String _cut(String text) {
    final lines = text.split('\n');
    var out = lines.take(3).join('\n');
    if (out.length > 180) out = out.substring(0, 180);
    return out.trimRight();
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.post, required this.onMenu, required this.mine,
      required this.onSave});

  final FeedPost post;
  final ValueChanged<String> onMenu;
  final bool mine;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stands = post.stands.map((s) => s.code).join(', ');
    final info = [
      if (stands.isNotEmpty) 'Estande $stands',
      if (post.exhibitorCategory != null) post.exhibitorCategory!,
      if (post.publishedAt != null) relativeTime(post.publishedAt),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.md, 4, ExpoGoSpacing.sm),
      child: Row(children: [
        _Avatar(post.exhibitorName, radius: 21),
        const SizedBox(width: ExpoGoSpacing.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(post.exhibitorName,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            if (info.isNotEmpty)
              Text(info, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: ExpoGoColors.textSecondary)),
          ]),
        ),
        IconButton(
          key: Key('salvar-${post.id}'),
          tooltip: post.savedByMe == true ? 'Retirar dos salvos' : 'Salvar publicação',
          onPressed: onSave,
          icon: Icon(post.savedByMe == true ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
              color: post.savedByMe == true ? ExpoGoColors.primary : ExpoGoColors.textSecondary),
        ),
        PopupMenuButton<String>(
          key: Key('menu-${post.id}'),
          tooltip: 'Mais opções',
          icon: const Icon(Icons.more_horiz_rounded, color: ExpoGoColors.textSecondary),
          onSelected: onMenu,
          itemBuilder: (_) => [
            if (mine) ...[
              const PopupMenuItem(value: 'editar', child: ListTile(
                  leading: Icon(Icons.edit_outlined), title: Text('Editar publicação'),
                  contentPadding: EdgeInsets.zero)),
              const PopupMenuItem(value: 'excluir', child: ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: ExpoGoColors.error),
                  title: Text('Excluir publicação',
                      style: TextStyle(color: ExpoGoColors.error)),
                  contentPadding: EdgeInsets.zero)),
              const PopupMenuDivider(),
            ],
            PopupMenuItem(value: 'salvar', child: ListTile(
                leading: Icon(post.savedByMe == true
                    ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
                title: Text(post.savedByMe == true ? 'Retirar dos salvos' : 'Salvar publicação'),
                contentPadding: EdgeInsets.zero)),
            const PopupMenuItem(value: 'visitas', child: ListTile(
                leading: Icon(Icons.playlist_add_rounded),
                title: Text('Adicionar às minhas visitas'),
                contentPadding: EdgeInsets.zero)),
            const PopupMenuItem(value: 'rota', child: ListTile(
                leading: Icon(Icons.directions_rounded), title: Text('Como chegar ao estande'),
                contentPadding: EdgeInsets.zero)),
            const PopupMenuItem(value: 'abrir', child: ListTile(
                leading: Icon(Icons.open_in_full_rounded), title: Text('Abrir publicação'),
                contentPadding: EdgeInsets.zero)),
          ],
        ),
      ]),
    );
  }
}

/// Fotos em carrossel, com "1/3" e pontinhos.
class _Carousel extends StatefulWidget {
  const _Carousel({required this.service, required this.images});

  final FeedService service;
  final List<FeedImage> images;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    final first = images.first;
    final ratio = first.width > 0 && first.height > 0
        ? (first.width / first.height).clamp(0.8, 1.91)
        : 4 / 3;
    return AspectRatio(
      aspectRatio: ratio.toDouble(),
      child: Stack(children: [
        PageView.builder(
          itemCount: images.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) => _NetImage(service: widget.service, id: images[i].id),
        ),
        if (images.length > 1) ...[
          Positioned(
            top: 10, right: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: Colors.black54,
                  borderRadius: BorderRadius.circular(999)),
              child: Text('${_page + 1}/${images.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 12,
                      fontWeight: FontWeight.w700)),
            ),
          ),
          Positioned(
            bottom: 10, left: 0, right: 0,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < images.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 18 : 7, height: 7,
                  decoration: BoxDecoration(
                    color: i == _page ? Colors.white : Colors.white70,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)],
                  ),
                ),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// "👍❤️ 12            3 comentários"
class _Summary extends StatelessWidget {
  const _Summary({required this.post, required this.onComments});

  final FeedPost post;
  final VoidCallback onComments;

  @override
  Widget build(BuildContext context) {
    if (post.likes == 0 && post.comments == 0) return const SizedBox(height: ExpoGoSpacing.sm);
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: ExpoGoColors.textSecondary);
    final top = post.reactions.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final emojis = [
      for (final e in top.take(3)) reactionOf(e.key).emoji,
      if (top.isEmpty && post.likes > 0) feedReactions.first.emoji,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.sm, ExpoGoSpacing.lg,
          ExpoGoSpacing.sm),
      child: Row(children: [
        if (post.likes > 0) ...[
          Text(emojis.join(), key: Key('reacoes-${post.id}'), style: const TextStyle(fontSize: 15)),
          const SizedBox(width: 6),
          Text(_who(post), style: style),
        ],
        const Spacer(),
        if (post.comments > 0)
          InkWell(
            onTap: onComments,
            child: Text(post.comments == 1 ? '1 comentário' : '${post.comments} comentários',
                style: style),
          ),
      ]),
    );
  }

  static String _who(FeedPost post) {
    if (post.myReaction == null) return '${post.likes}';
    final others = post.likes - 1;
    if (others <= 0) return 'Você';
    return 'Você e mais $others';
  }
}

/// Faixa de destaque "Como chegar", como o botão de ação dos anúncios das
/// redes: o estande e o botão, logo abaixo das fotos.
class _RouteStrip extends StatelessWidget {
  const _RouteStrip({required this.post, required this.onRoute});

  final FeedPost post;
  final VoidCallback onRoute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stands = post.stands.map((s) => s.code).join(', ');
    return Container(
      color: ExpoGoColors.background,
      padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, 10, ExpoGoSpacing.md, 10),
      child: Row(children: [
        const Icon(Icons.storefront_rounded, size: 20, color: ExpoGoColors.textSecondary),
        const SizedBox(width: ExpoGoSpacing.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(post.exhibitorName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800,
                    color: ExpoGoColors.textPrimary)),
            Text(stands.isEmpty ? 'Visite o estande na feira' : 'Estande $stands',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: ExpoGoColors.textSecondary)),
          ]),
        ),
        FilledButton.icon(
          key: Key('como-chegar-${post.id}'),
          onPressed: onRoute,
          style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
          icon: const Icon(Icons.directions_rounded, size: 18),
          label: const Text('Como chegar'),
        ),
      ]),
    );
  }
}

/// Barra de ações da publicação: Reagir (toque curte; segurar e arrastar
/// escolhe a reação), Comentar e Visitar.
class FeedActionBar extends StatelessWidget {
  const FeedActionBar({super.key, required this.post, required this.busy, required this.inVisits,
      required this.onReact, required this.onDragStart, required this.onDragMove,
      required this.onDragEnd, required this.onComment, required this.onVisit});

  final FeedPost post;
  final bool busy;
  final bool inVisits;
  final VoidCallback onReact;
  final void Function(BuildContext anchor) onDragStart;
  final ValueChanged<Offset> onDragMove;
  final void Function(BuildContext anchor) onDragEnd;
  final VoidCallback onComment;
  final VoidCallback onVisit;

  @override
  Widget build(BuildContext context) {
    final mine = post.myReaction == null ? null : reactionOf(post.myReaction);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.xs, vertical: 2),
      child: Row(children: [
        Expanded(
          child: Builder(
            builder: (anchor) => GestureDetector(
              onLongPressStart: busy ? null : (_) => onDragStart(anchor),
              onLongPressMoveUpdate: busy ? null : (d) => onDragMove(d.globalPosition),
              onLongPressEnd: busy ? null : (_) => onDragEnd(anchor),
              child: _BarButton(
                key: Key('like-${post.id}'),
                onTap: busy ? null : onReact,
                color: mine?.color,
                icon: mine == null
                    ? const Icon(Icons.thumb_up_alt_outlined, size: 20)
                    : Text(mine.emoji, style: const TextStyle(fontSize: 18)),
                label: mine?.label ?? 'Reagir',
                tooltip: 'Toque para curtir; segure e arraste para escolher a reação',
              ),
            ),
          ),
        ),
        Expanded(
          child: _BarButton(
            key: Key('comentar-${post.id}'),
            onTap: onComment,
            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
            label: 'Comentar',
          ),
        ),
        Expanded(
          child: _BarButton(
            key: Key('visitar-${post.id}'),
            onTap: onVisit,
            color: inVisits ? ExpoGoColors.success : null,
            icon: Icon(inVisits ? Icons.playlist_add_check_rounded : Icons.playlist_add_rounded,
                size: 22),
            label: inVisits ? 'Nas visitas' : 'Visitar',
            tooltip: inVisits ? 'Tirar das minhas visitas' : 'Adicionar às minhas visitas',
          ),
        ),
      ]),
    );
  }
}

/// A barra de reações enquanto o dedo está pressionado: o emoji sob o dedo
/// cresce e mostra o nome; soltar escolhe.
class ReactionDrag {
  ReactionDrag._(this._entry, this._hover, this._left, this._top);

  static const _cell = 52.0, _pad = 8.0, _height = 60.0;

  final OverlayEntry _entry;
  final ValueNotifier<int?> _hover;
  final double _left, _top;
  bool moved = false;

  static ReactionDrag show(BuildContext anchor, {String? selected}) {
    final overlay = Overlay.of(anchor, rootOverlay: true);
    final box = anchor.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final width = MediaQuery.sizeOf(anchor).width;
    const pickerWidth = feedReactionsCount * _cell + 2 * _pad;
    final left = origin.dx.clamp(8.0, width - pickerWidth - 8);
    final top = (origin.dy - _height - 16).clamp(8.0, double.infinity);
    final hover = ValueNotifier<int?>(null);
    late final OverlayEntry entry;
    entry = OverlayEntry(builder: (context) => Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: Material(
          elevation: 10,
          shadowColor: Colors.black45,
          borderRadius: BorderRadius.circular(999),
          color: ExpoGoColors.surface,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _pad, vertical: 6),
            child: ValueListenableBuilder<int?>(
              valueListenable: hover,
              builder: (_, current, _) => Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < feedReactions.length; i++)
                  SizedBox(
                    width: _cell,
                    height: 48,
                    child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                      AnimatedSlide(
                        duration: const Duration(milliseconds: 120),
                        offset: Offset(0, current == i ? -0.45 : 0),
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 120),
                          scale: current == i ? 1.7 : (current == null &&
                              feedReactions[i].key == selected ? 1.2 : 1),
                          child: Text(feedReactions[i].emoji,
                              style: const TextStyle(fontSize: 28)),
                        ),
                      ),
                      if (current == i)
                        Positioned(
                          top: -46,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: Colors.black87,
                                borderRadius: BorderRadius.circular(999)),
                            child: Text(feedReactions[i].label,
                                style: const TextStyle(color: Colors.white, fontSize: 12,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ),
                    ]),
                  ),
              ]),
            ),
          ),
        ),
      ),
    ));
    overlay.insert(entry);
    return ReactionDrag._(entry, hover, left, top);
  }

  void update(Offset global) {
    moved = true;
    final x = global.dx - _left - _pad;
    final inside = global.dy > _top - 80 && global.dy < _top + _height + 90 &&
        x >= 0 && x < feedReactionsCount * _cell;
    final next = inside ? (x ~/ _cell).clamp(0, feedReactionsCount - 1) : null;
    if (next != _hover.value) {
      if (next != null) HapticFeedback.selectionClick();
      _hover.value = next;
    }
  }

  /// Fecha a barra e devolve a reação sob o dedo (ou `null`).
  String? finish() {
    final index = _hover.value;
    _entry.remove();
    _hover.dispose();
    return index == null ? null : feedReactions[index].key;
  }
}

/// Abas do feed: "Para você" e "Salvos".
class _FeedTabs extends StatelessWidget {
  const _FeedTabs({required this.saved, required this.onChanged});

  final bool saved;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.sm,
          ExpoGoSpacing.lg, ExpoGoSpacing.sm),
      child: Row(children: [
        ChoiceChip(
          key: const Key('feed-aba-todos'),
          label: const Text('Para você'),
          avatar: const Icon(Icons.dynamic_feed_rounded, size: 18),
          selected: !saved,
          onSelected: (_) => onChanged(false),
        ),
        const SizedBox(width: ExpoGoSpacing.sm),
        ChoiceChip(
          key: const Key('feed-aba-salvos'),
          label: const Text('Salvos'),
          avatar: const Icon(Icons.bookmark_rounded, size: 18),
          selected: saved,
          onSelected: (_) => onChanged(true),
        ),
      ]),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({super.key, required this.onTap, required this.icon, required this.label,
      this.color, this.tooltip});

  final VoidCallback? onTap;
  final Widget icon;
  final String label;
  final Color? color;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? ExpoGoColors.textSecondary;
    final child = InkWell(
      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: IconTheme(
          data: IconThemeData(color: fg),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            icon,
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13.5)),
            ),
          ]),
        ),
      ),
    );
    // Sem `Tooltip`: no Android ele também reage ao "segurar" e roubava o
    // gesto de segurar e arrastar das reações (achado no aparelho). A dica
    // vai só para o leitor de tela.
    return tooltip == null ? child : Semantics(hint: tooltip, child: child);
  }
}

/// A barra de reações que aparece acima do botão (segurar "Reagir").
/// Devolve a reação escolhida, ou `null`.
Future<String?> showReactionPicker(BuildContext anchor, {String? selected}) {
  final box = anchor.findRenderObject() as RenderBox?;
  final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
  return showGeneralDialog<String>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Fechar reações',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, _, _) {
      final width = MediaQuery.sizeOf(context).width;
      const pickerWidth = 5 * 52.0 + 16;
      final left = origin.dx.clamp(8.0, width - pickerWidth - 8);
      return Stack(children: [
        Positioned(
          left: left,
          top: (origin.dy - 64).clamp(8.0, double.infinity),
          child: Material(
            elevation: 8,
            shadowColor: Colors.black38,
            borderRadius: BorderRadius.circular(999),
            color: ExpoGoColors.surface,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final r in feedReactions)
                  Tooltip(
                    message: r.label,
                    child: InkResponse(
                      key: Key('reacao-${r.key}'),
                      radius: 26,
                      onTap: () => Navigator.of(context).pop(r.key),
                      child: SizedBox(
                        width: 52, height: 48,
                        child: Center(
                          child: AnimatedScale(
                            scale: r.key == selected ? 1.25 : 1,
                            duration: const Duration(milliseconds: 150),
                            child: Text(r.emoji, style: const TextStyle(fontSize: 30)),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]);
    },
    transitionBuilder: (context, animation, _, child) => ScaleTransition(
      scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
      alignment: Alignment.bottomLeft,
      child: child,
    ),
  );
}

// ============================================================ comentários

/// Comentários num painel que sobe de baixo, como nas redes.
Future<void> showCommentsSheet(BuildContext context,
    {required FeedPost post, required FeedService service,
    required NavigationSessionController controller,
    required ValueChanged<FeedPost> onChanged}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: ExpoGoColors.surface,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: CommentsPanel(post: post, service: service, controller: controller,
            onChanged: onChanged),
      ),
    ),
  );
}

/// Lista de comentários + campo de escrever fixo embaixo.
class CommentsPanel extends StatefulWidget {
  const CommentsPanel({super.key, required this.post, required this.service,
      required this.controller, required this.onChanged, this.header});

  /// Conteúdo acima dos comentários, rolando junto (o cartão da publicação).
  final Widget? header;

  final FeedPost post;
  final FeedService service;
  final NavigationSessionController controller;
  final ValueChanged<FeedPost> onChanged;

  @override
  State<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends State<CommentsPanel> {
  late FeedPost _post = widget.post;
  List<FeedComment>? _comments;
  String? _error;
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await widget.service.comments(_post.id);
      // Mais antigos em cima, como numa conversa.
      if (mounted) setState(() => _comments = list.reversed.toList());
    } on Object {
      if (mounted) setState(() => _error = 'Não foi possível carregar os comentários.');
    }
  }

  void _changed(FeedPost post) {
    setState(() => _post = post);
    widget.onChanged(post);
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    if (!widget.controller.account.signedIn) {
      await askToSignIn(context, widget.controller, 'comentar');
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.service.comment(_post.id, text);
      _text.clear();
      _changed(_post.copyWith(comments: _post.comments + 1));
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('O comentário não foi publicado (${e.message}).')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(FeedComment comment) async {
    try {
      await widget.service.deleteComment(_post.id, comment.id);
      _changed(_post.copyWith(comments: (_post.comments - 1).clamp(0, 1 << 30)));
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Não foi possível apagar (${e.message}).')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final signedIn = widget.controller.account.signedIn;
    final comments = _comments;
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.only(bottom: ExpoGoSpacing.sm),
          children: [
            ?widget.header,
            Padding(
              padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.sm,
                  ExpoGoSpacing.lg, ExpoGoSpacing.sm),
              child: Row(children: [
                Text('Comentários', style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(width: 8),
                Text('${_post.comments}', style: theme.textTheme.bodyMedium
                    ?.copyWith(color: ExpoGoColors.textSecondary)),
              ]),
            ),
            const Divider(height: 1),
            if (_error != null)
              Padding(padding: const EdgeInsets.all(ExpoGoSpacing.lg),
                  child: Center(child: Text(_error!)))
            else if (comments == null)
              const Padding(padding: EdgeInsets.all(ExpoGoSpacing.lg),
                  child: Center(child: CircularProgressIndicator()))
            else if (comments.isEmpty)
              const ExpoGoEmptyState(
                  compact: true,
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'Nenhum comentário ainda',
                  message: 'Seja o primeiro a comentar.')
            else
              for (final c in comments) _CommentBubble(comment: c, onDelete: _delete),
          ],
        ),
      ),
      const Divider(height: 1),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.md, ExpoGoSpacing.sm,
              ExpoGoSpacing.sm, ExpoGoSpacing.sm),
          child: Row(children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: ExpoGoColors.primarySoft,
              child: Text(_initials(widget.controller.account.name ?? '?'),
                  style: const TextStyle(color: ExpoGoColors.primaryDark,
                      fontWeight: FontWeight.w800, fontSize: 12)),
            ),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: TextField(
                key: const Key('comentario-texto'),
                controller: _text,
                maxLength: 500,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: ExpoGoColors.background,
                  hintText: signedIn ? 'Escreva um comentário…' : 'Entre na sua conta para comentar',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ),
            IconButton(
              key: const Key('comentario-enviar'),
              tooltip: 'Publicar comentário',
              color: ExpoGoColors.primary,
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? const SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send_rounded),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _CommentBubble extends StatelessWidget {
  const _CommentBubble({required this.comment, required this.onDelete});

  final FeedComment comment;
  final ValueChanged<FeedComment> onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.md, 6, ExpoGoSpacing.md, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Avatar(comment.author, radius: 17),
        const SizedBox(width: ExpoGoSpacing.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: ExpoGoColors.background,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(comment.author, style: theme.textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w800, color: ExpoGoColors.textPrimary)),
                const SizedBox(height: 2),
                Text(comment.body, style: theme.textTheme.bodyMedium?.copyWith(height: 1.35)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 4),
              child: Row(children: [
                Text(relativeTime(comment.createdAt),
                    style: theme.textTheme.bodySmall?.copyWith(color: ExpoGoColors.textSecondary)),
                if (comment.mine) ...[
                  const SizedBox(width: 14),
                  InkWell(
                    onTap: () => onDelete(comment),
                    child: Text('Apagar', style: theme.textTheme.bodySmall?.copyWith(
                        color: ExpoGoColors.error, fontWeight: FontWeight.w700)),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ================================================================ apoio

/// "Como chegar": rota até o expositor pelo catálogo local da edição.
Future<void> goToExhibitor(BuildContext context, NavigationSessionController c,
    FeedPost post) async {
  final messenger = ScaffoldMessenger.of(context);
  final shell = AppShellScope.maybeOf(context);
  final code = post.exhibitorCode;
  final place = code == null ? null : await c.placeCatalog?.placeById('expositor:$code');
  if (place == null || shell == null) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Este expositor não está no mapa da edição em uso: não há rota '
            'navegável até ele.')));
    return;
  }
  c.recordMetric(MetricKind.rotaSolicitada, place, publicationId: post.id);
  await shell.startRouteTo(place, recordRequest: false);
}

/// Pede para entrar na conta antes de uma interação.
Future<void> askToSignIn(BuildContext context, NavigationSessionController c,
    String what) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Entre na sua conta'),
      content: Text('Para $what, entre com a sua conta do ExpoGo. Ler as novidades, '
          'navegar e usar o Minha Feira não exigem conta.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Agora não')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Entrar')),
      ],
    ),
  );
  if (go == true && context.mounted) {
    await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => AccountScreen(account: c.account)));
  }
}

class _NetImage extends StatelessWidget {
  const _NetImage({required this.service, required this.id});

  final FeedService service;
  final int id;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: service.image(id),
      builder: (context, snap) {
        if (snap.hasData) {
          return Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true,
              width: double.infinity, height: double.infinity);
        }
        return ColoredBox(
          color: ExpoGoColors.border,
          child: Center(
            child: snap.hasError
                ? const Icon(Icons.broken_image_outlined)
                : const SizedBox(width: 22, height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        );
      },
    );
  }
}

/// Uma publicação aberta: o cartão com a legenda inteira e os comentários
/// logo abaixo.
class FeedPostScreen extends StatefulWidget {
  const FeedPostScreen({super.key, required this.post, required this.service,
      required this.controller, required this.onChanged});

  final FeedPost post;
  final FeedService service;
  final NavigationSessionController controller;
  final ValueChanged<FeedPost> onChanged;

  @override
  State<FeedPostScreen> createState() => _FeedPostScreenState();
}

class _FeedPostScreenState extends State<FeedPostScreen> {
  late FeedPost _post = widget.post;

  void _changed(FeedPost post) {
    setState(() => _post = post);
    widget.onChanged(post);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ExpoGoColors.surface,
      appBar: AppBar(title: Text(_post.exhibitorName)),
      body: CommentsPanel(
        post: _post, service: widget.service, controller: widget.controller,
        onChanged: _changed,
        header: PostCard(post: _post, service: widget.service,
            controller: widget.controller, onChanged: _changed, expanded: true),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text, this.onRetry});

  final IconData icon;
  final String title;
  final String text;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    return ExpoGoEmptyState(
      icon: icon,
      title: title,
      message: text,
      action: onRetry == null
          ? null
          : OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar de novo')),
    );
  }
}
