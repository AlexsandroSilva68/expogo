import 'package:flutter/material.dart';


import '../../app/navigation_session_controller.dart';
import '../common/expogo_messages.dart';
import '../common/navy_header.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/api/api_client.dart';
import '../../data/feed/feed_service.dart';
import '../../data/metrics/metrics_queue.dart';
import '../account/account_screen.dart';
import '../seller/seller_screens.dart';
import '../shell/app_shell.dart';

/// Novidades dos expositores da edição em uso (o feed do backend).
///
/// Só leitura sem conta; curtir e comentar pedem a conta do comprador.
/// Indisponibilidade do servidor mostra uma mensagem e nunca atrapalha a
/// navegação. "Como chegar" abre a rota até o expositor pelo catálogo
/// local da edição; se ele não estiver no mapa, avisa em vez de criar uma
/// rota errada.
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
  String? _edition;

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
    if (mounted && _loaded) _refresh();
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
      final page = await service.page(edition, before: _next);
      if (!mounted) return;
      setState(() {
        _edition = edition;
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

  @override
  Widget build(BuildContext context) {
    if (!_loaded && _service != null && !_loading && _error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
    }
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      // Vendedor da edição em uso: publica pelo app (as regras são do
      // backend, as mesmas do Painel dos Expositores).
      floatingActionButton: ListenableBuilder(
        listenable: c.account,
        builder: (context, _) =>
            c.account.sellerLinks(c.activeEditionId).isEmpty || _service == null
                ? const SizedBox.shrink()
                : FloatingActionButton.extended(
                    key: const Key('feed-publicar'),
                    onPressed: () async {
                      await openSellerPublications(context, c);
                      if (mounted) await _refresh();
                    },
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Publicar'),
                  ),
      ),
      // Mesmo cabeçalho das outras abas; a edição em uso como subtítulo.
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
    return _service == null
          ? const _Message(
              icon: Icons.cloud_off_rounded,
              title: 'Novidades indisponíveis',
              text: 'Este aplicativo não está ligado a um servidor. O mapa, a busca e as '
                  'rotas funcionam normalmente.')
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                // Espaço no fim para o botão "Publicar" não cobrir o último
                // cartão.
                padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.lg,
                    ExpoGoSpacing.lg, 96),
                children: [
                  if (_error != null)
                    _Message(icon: Icons.wifi_off_rounded, title: 'Novidades indisponíveis',
                        text: _error!, onRetry: _refresh),
                  if (_loaded && _items.isEmpty && _error == null)
                    const _Message(icon: Icons.campaign_outlined, title: 'Nenhuma novidade',
                        text: 'Os expositores desta edição ainda não publicaram nada.'),
                  for (final post in _items)
                    _PostCard(
                      key: Key('feed-${post.id}'),
                      post: post,
                      service: _service!,
                      controller: c,
                      onChanged: _replace,
                    ),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(ExpoGoSpacing.lg),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_next != null)
                    OutlinedButton(onPressed: _loadMore, child: const Text('Carregar mais')),
                  if (_edition != null && _loaded)
                    Padding(
                      padding: const EdgeInsets.only(top: ExpoGoSpacing.sm),
                      child: Text('Publicações da edição em uso ($_edition).',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                ],
              ),
            );
  }
}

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

class _PostCard extends StatelessWidget {
  const _PostCard({super.key, required this.post, required this.service,
      required this.controller, required this.onChanged});

  final FeedPost post;
  final FeedService service;
  final NavigationSessionController controller;
  final ValueChanged<FeedPost> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: ExpoGoSpacing.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
          builder: (_) => FeedPostScreen(post: post, service: service,
              controller: controller, onChanged: onChanged),
        )),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(post: post),
            if (post.images.isNotEmpty)
              AspectRatio(aspectRatio: 4 / 3,
                  child: _NetImage(service: service, id: post.images.first.id)),
            Padding(
              padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.md,
                  ExpoGoSpacing.lg, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(post.title, style: theme.textTheme.titleMedium),
                  if (post.body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(post.body, maxLines: 3, overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium),
                  ],
                ],
              ),
            ),
            _Actions(post: post, service: service, controller: controller,
                onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.post});

  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    final stands = post.stands.map((s) => s.code).join(', ');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.lg),
      leading: CircleAvatar(
        backgroundColor: ExpoGoColors.navy,
        child: Text(post.exhibitorName.isEmpty ? '?' : post.exhibitorName[0],
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ),
      title: Text(post.exhibitorName,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: ExpoGoColors.textPrimary, fontWeight: FontWeight.w700)),
      subtitle: Text([
        if (stands.isNotEmpty) 'Estande $stands',
        if (post.exhibitorCategory != null) post.exhibitorCategory!,
      ].join(' · ').ifEmpty('Estande não informado')),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _Actions extends StatefulWidget {
  const _Actions({required this.post, required this.service, required this.controller,
      required this.onChanged});

  final FeedPost post;
  final FeedService service;
  final NavigationSessionController controller;
  final ValueChanged<FeedPost> onChanged;

  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> {
  bool _busy = false;

  Future<void> _toggleLike() async {
    final account = widget.controller.account;
    if (!account.signedIn) {
      await askToSignIn(context, widget.controller, 'curtir publicações');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await widget.service.setLike(widget.post.id, !(widget.post.likedByMe ?? false));
      widget.onChanged(widget.post.copyWith(likes: r.likes, likedByMe: r.liked));
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.unavailable
                ? 'Sem conexão: a curtida não foi registrada.'
                : 'A curtida não foi registrada (${e.message}).')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final liked = post.likedByMe ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.sm, vertical: 4),
      child: Row(
        children: [
          TextButton.icon(
            key: Key('like-${post.id}'),
            style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: ExpoGoColors.textSecondary),
            onPressed: _busy ? null : _toggleLike,
            icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: liked ? ExpoGoColors.error : null),
            label: Text('${post.likes}'),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: ExpoGoColors.textSecondary),
            onPressed: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
              builder: (_) => FeedPostScreen(post: post, service: widget.service,
                  controller: widget.controller, onChanged: widget.onChanged),
            )),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: Text('${post.comments}'),
          ),
          const Spacer(),
          FilledButton.icon(
            key: Key('como-chegar-${post.id}'),
            onPressed: () => goToExhibitor(context, widget.controller, post),
            icon: const Icon(Icons.directions_rounded),
            label: const Text('Como chegar'),
          ),
        ],
      ),
    );
  }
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
        if (snap.hasData) return Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true);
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

/// Detalhe da publicação: texto completo, imagens, comentários.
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
      if (mounted) setState(() => _comments = list);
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
    return Scaffold(
      appBar: AppBar(title: Text(_post.exhibitorName)),
      body: ListView(
        children: [
          _Header(post: _post),
          for (final image in _post.images)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: AspectRatio(
                aspectRatio: image.width > 0 && image.height > 0
                    ? image.width / image.height : 4 / 3,
                child: _NetImage(service: widget.service, id: image.id),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(ExpoGoSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_post.title, style: theme.textTheme.titleLarge),
                const SizedBox(height: ExpoGoSpacing.sm),
                Text(_post.body.isEmpty ? 'Sem descrição.' : _post.body),
              ],
            ),
          ),
          _Actions(post: _post, service: widget.service, controller: widget.controller,
              onChanged: _changed),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.md),
            child: ExpoGoSectionTitle('Comentários (${_post.comments})'),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(ExpoGoSpacing.md), child: Text(_error!))
          else if (_comments == null)
            const Padding(padding: EdgeInsets.all(ExpoGoSpacing.md),
                child: Center(child: CircularProgressIndicator()))
          else if (_comments!.isEmpty)
            const ExpoGoEmptyState(
                compact: true,
                icon: Icons.chat_bubble_outline_rounded,
                title: 'Nenhum comentário ainda.')
          else
            for (final comment in _comments!)
              ListTile(
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: ExpoGoColors.primarySoft,
                  child: Text(comment.author.isEmpty ? '?' : comment.author[0].toUpperCase(),
                      style: const TextStyle(
                          color: ExpoGoColors.primaryDark, fontWeight: FontWeight.w700)),
                ),
                title: Text(comment.author),
                subtitle: Text(comment.body),
                trailing: comment.mine
                    ? IconButton(
                        tooltip: 'Apagar o meu comentário',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => _delete(comment))
                    : null,
              ),
          Padding(
            padding: const EdgeInsets.all(ExpoGoSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: widget.controller.account.signedIn
                          ? 'Escreva um comentário'
                          : 'Entre na sua conta para comentar',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Publicar comentário',
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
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
