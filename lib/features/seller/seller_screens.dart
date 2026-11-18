import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/account/buyer_account.dart';
import '../../data/api/api_client.dart';
import '../../data/feed/feed_service.dart';
import '../../data/feed/seller_service.dart';
import '../common/expogo_messages.dart';

String _apiMessage(ApiException e) {
  if (e.unauthorized) return 'Sua sessão terminou. Entre de novo na sua conta.';
  if (e.unavailable && e.status == null) {
    return 'Sem conexão com o servidor. Tente de novo com internet.';
  }
  return e.message;
}

/// Abre as publicações do vendedor. Com mais de uma empresa na edição,
/// pergunta qual.
/// [compose]: abre direto a tela de criar (o atalho do feed, como no
/// Facebook); senão, a lista "Minhas publicações".
Future<void> openSellerPublications(
    BuildContext context, NavigationSessionController controller,
    {bool compose = false}) async {
  final links = controller.account.sellerLinks(controller.activeEditionId);
  if (links.isEmpty || controller.apiClient == null) return;
  var link = links.first;
  if (links.length > 1) {
    final chosen = await showModalBottomSheet<ExhibitorLink>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('Publicar por qual empresa?')),
          for (final l in links)
            ListTile(
              leading: const Icon(Icons.storefront_rounded),
              title: Text(l.exhibitorName),
              onTap: () => Navigator.pop(context, l),
            ),
        ]),
      ),
    );
    if (chosen == null) return;
    link = chosen;
  }
  if (!context.mounted) return;
  if (compose) {
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
      builder: (_) => NewPublicationScreen(
        service: SellerService(controller.apiClient!, controller.account),
        link: link,
      ),
    ));
    return;
  }
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
    builder: (_) => SellerPublicationsScreen(
      service: SellerService(controller.apiClient!, controller.account),
      link: link,
    ),
  ));
}

/// Publicações da empresa, pelo vendedor: as próprias (ou todas, para quem
/// gerencia), com o estado de cada uma e as ações permitidas.
class SellerPublicationsScreen extends StatefulWidget {
  const SellerPublicationsScreen({super.key, required this.service, required this.link});

  final SellerService service;
  final ExhibitorLink link;

  @override
  State<SellerPublicationsScreen> createState() => _SellerPublicationsScreenState();
}

class _SellerPublicationsScreenState extends State<SellerPublicationsScreen> {
  SellerPage? _page;
  String? _error;

  /// Uma ação por vez (publicar, retirar, excluir, abrir a nova
  /// publicação ou o diálogo de exclusão). Marcado de forma **síncrona**,
  /// antes de qualquer `await`: dois toques seguidos, sem quadro entre
  /// eles, não iniciam duas requisições.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Relê a lista. Pode terminar depois que a tela foi fechada: só atualiza
  /// o estado com a tela montada.
  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _error = null);
    try {
      final page = await widget.service.list(widget.link.spaceId);
      if (mounted) setState(() => _page = page);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = _apiMessage(e));
    }
  }

  /// Marca a tela como ocupada, se estiver livre. `false`: já há uma ação
  /// em andamento, e esta é ignorada.
  bool _claim() {
    if (_busy || !mounted) return false;
    _busy = true;
    setState(() {});
    return true;
  }

  void _release() {
    _busy = false;
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    if (!_claim()) return;
    await _perform(action, done);
  }

  /// A ação com a tela já marcada como ocupada ([_claim]). Mensagens e
  /// recarga só com a tela montada: a resposta pode chegar depois que o
  /// vendedor saiu.
  Future<void> _perform(Future<void> Function() action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(done)));
      await _load();
    } on ApiException catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(_apiMessage(e))));
    } finally {
      _release();
    }
  }

  Future<void> _new() async {
    if (!_claim()) return;
    bool? created;
    try {
      created = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => NewPublicationScreen(
          service: widget.service,
          link: widget.link,
          maxImages: _page?.maxImages ?? 6,
        ),
      ));
    } finally {
      _release();
    }
    if (created == true) await _load();
  }

  Future<void> _edit(SellerPost post) async {
    if (!_claim()) return;
    bool? saved;
    try {
      final feed = FeedService(widget.service.api, widget.service.account);
      saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => NewPublicationScreen(
          service: widget.service,
          link: widget.link,
          maxImages: _page?.maxImages ?? 6,
          editing: PublicationDraft(id: post.id, caption: post.caption,
              imageIds: post.imageIds, published: post.published),
          loadImage: feed.image,
        ),
      ));
    } finally {
      _release();
    }
    if (saved == true) await _load();
  }

  Future<void> _confirmDelete(SellerPost post) async {
    if (!_claim()) return;
    // A resposta do diálogo é consumida uma única vez, por qualquer forma de
    // fechamento: os botões, o Voltar do Android ou o toque fora dele. Um
    // callback atrasado (ex.: "Excluir" acionado depois do Voltar, antes do
    // próximo quadro) só fecha o diálogo se a rota dele ainda for a atual;
    // nunca fecha a tela de publicações.
    var answered = false;
    void answer(BuildContext dialog, bool value) {
      if (answered) return;
      final route = ModalRoute.of(dialog);
      if (route == null || !route.isActive || !route.isCurrent) {
        // O diálogo já saiu (Voltar ou toque fora): a resposta não vale.
        answered = true;
        return;
      }
      answered = true;
      Navigator.of(dialog).pop(value);
    }

    bool? ok;
    try {
      ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Excluir publicação?'),
          content: Text('"${post.title}" sai do feed e da sua lista. Não dá para desfazer.'),
          actions: [
            TextButton(
                key: const Key('excluir-cancelar'),
                onPressed: () => answer(dialog, false),
                child: const Text('Cancelar')),
            FilledButton(
                key: const Key('excluir-confirmar'),
                onPressed: () => answer(dialog, true),
                child: const Text('Excluir')),
          ],
        ),
      );
    } on Object {
      answered = true;
      _release();
      rethrow;
    }
    // Fechado de qualquer forma: nenhum callback posterior vale.
    answered = true;
    if (ok != true || !mounted) {
      _release();
      return;
    }
    // A tela continua marcada como ocupada até a exclusão terminar.
    await _perform(
        () => widget.service.delete(widget.link.spaceId, post.id), 'Publicação excluída.');
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return Scaffold(
      appBar: AppBar(title: Text('Publicações · ${widget.link.exhibitorName}')),
      floatingActionButton: page?.canCreate == true
          ? FloatingActionButton.extended(
              key: const Key('vendedor-nova'),
              onPressed: _busy ? null : _new,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Nova publicação'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.screen, ExpoGoSpacing.screen, ExpoGoSpacing.screen, 96),
          children: [
            if (_error != null) ...[
              ExpoGoInlineMessage(text: _error!, tone: MessageTone.error),
              const SizedBox(height: ExpoGoSpacing.sm),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tentar de novo'),
              ),
              const SizedBox(height: ExpoGoSpacing.lg),
            ],
            if (page == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(ExpoGoSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (page != null && page.items.isEmpty)
              const ExpoGoEmptyState(
                icon: Icons.campaign_outlined,
                title: 'Nenhuma publicação ainda.',
                message: 'Toque em "Nova publicação" para mostrar uma novidade aos '
                    'compradores da feira.',
              ),
            if (page != null)
              for (final post in page.items)
                Card(
                  key: Key('vendedor-${post.id}'),
                  margin: const EdgeInsets.only(bottom: ExpoGoSpacing.md),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.lg,
                        ExpoGoSpacing.sm, ExpoGoSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                            // A legenda, como aparece no feed.
                            child: Text(post.caption, maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(height: 1.35)),
                          ),
                          const SizedBox(width: ExpoGoSpacing.sm),
                          Padding(
                            padding: const EdgeInsets.only(right: ExpoGoSpacing.sm),
                            child: _StatusChip(post: post),
                          ),
                        ]),
                        const SizedBox(height: ExpoGoSpacing.sm),
                        Semantics(
                          label: '${post.images} foto(s), ${post.likes} curtida(s), '
                              '${post.comments} comentário(s)',
                          excludeSemantics: true,
                          child: Wrap(spacing: ExpoGoSpacing.md, children: [
                            _Stat(Icons.photo_outlined, '${post.images}'),
                            _Stat(Icons.favorite_border_rounded, '${post.likes}'),
                            _Stat(Icons.chat_bubble_outline_rounded, '${post.comments}'),
                          ]),
                        ),
                        if (post.moderated)
                          const Padding(
                            padding: EdgeInsets.only(
                                top: ExpoGoSpacing.sm, right: ExpoGoSpacing.sm),
                            child: ExpoGoInlineMessage(
                                tone: MessageTone.warning,
                                text: 'Retirada pela organização do evento.'),
                          ),
                        if (post.canManage) ...[
                          const SizedBox(height: ExpoGoSpacing.xs),
                          const Divider(height: 1),
                          // Botões no tamanho do texto (o tema dá largura total).
                          Wrap(spacing: ExpoGoSpacing.xs, children: [
                            if (!post.published && !post.moderated)
                              TextButton.icon(
                                key: Key('publicar-${post.id}'),
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.service.publish(widget.link.spaceId, post.id),
                                        'Publicada no feed.'),
                                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                                icon: const Icon(Icons.publish_rounded),
                                label: const Text('Publicar'),
                              ),
                            if (post.published)
                              TextButton.icon(
                                key: Key('retirar-${post.id}'),
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.service.withdraw(widget.link.spaceId, post.id),
                                        'Retirada do feed.'),
                                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                                icon: const Icon(Icons.visibility_off_outlined),
                                label: const Text('Retirar do feed'),
                              ),
                            if (!post.moderated)
                              TextButton.icon(
                                key: Key('editar-${post.id}'),
                                onPressed: _busy ? null : () => _edit(post),
                                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Editar'),
                              ),
                            TextButton.icon(
                              key: Key('excluir-${post.id}'),
                              onPressed: _busy ? null : () => _confirmDelete(post),
                              icon: const Icon(Icons.delete_outline_rounded),
                              style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  foregroundColor: ExpoGoColors.error),
                              label: const Text('Excluir'),
                            ),
                          ]),
                        ],
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.post});

  final SellerPost post;

  @override
  Widget build(BuildContext context) {
    final (label, color, background, icon) = switch (post.status) {
      'publicada' => (
          'Publicada',
          ExpoGoColors.success,
          ExpoGoColors.successSoft,
          Icons.check_circle_outline_rounded
        ),
      'retirada' => (
          'Retirada',
          ExpoGoColors.textSecondary,
          ExpoGoColors.background,
          Icons.visibility_off_outlined
        ),
      _ => ('Rascunho', ExpoGoColors.primaryDark, ExpoGoColors.primarySoft, Icons.edit_note_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// Contagem discreta (fotos, curtidas, comentários) de uma publicação.
class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.value);

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: ExpoGoColors.textSecondary),
      const SizedBox(width: 4),
      Text(value, style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}

/// Nova publicação: título, texto e fotos (galeria ou câmera). "Publicar
/// agora" a coloca direto no feed; senão fica como rascunho.
/// Uma publicação existente, para a tela de edição.
class PublicationDraft {
  const PublicationDraft({required this.id, required this.caption,
      this.imageIds = const [], this.published = true});

  final String id;
  final String caption;
  final List<int> imageIds;
  final bool published;
}

class NewPublicationScreen extends StatefulWidget {
  const NewPublicationScreen({
    super.key,
    required this.service,
    required this.link,
    this.maxImages = 6,
    this.picker,
    this.editing,
    this.loadImage,
  });

  final SellerService service;
  final ExhibitorLink link;
  final int maxImages;

  /// Editar esta publicação (em vez de criar uma nova).
  final PublicationDraft? editing;

  /// Carrega uma foto já publicada (as da edição).
  final Future<Uint8List> Function(int id)? loadImage;

  /// Para testes.
  final Future<SellerImage?> Function(ImageSource source)? picker;

  @override
  State<NewPublicationScreen> createState() => _NewPublicationScreenState();
}

class _NewPublicationScreenState extends State<NewPublicationScreen> {
  /// A legenda (como nas redes): o texto todo. A primeira linha vira o
  /// título que o painel e o servidor usam.
  final _title = TextEditingController();
  final List<SellerImage> _images = [];
  bool _publish = true;

  /// Envio em andamento. Marcado de forma **síncrona** na entrada de
  /// [_submit], antes de qualquer `await`: dois toques seguidos, sem quadro
  /// entre eles, enviam uma única publicação.
  bool _busy = false;

  /// Galeria ou câmera aberta: um segundo toque não abre outra.
  bool _picking = false;

  /// A tela já pediu o próprio fechamento: nunca fecha outra rota.
  bool _closed = false;
  String? _error;

  /// Fotos já publicadas que continuam (edição).
  late final List<int> _kept = [...?widget.editing?.imageIds];

  bool get _editing => widget.editing != null;
  int get _total => _kept.length + _images.length;

  @override
  void initState() {
    super.initState();
    final draft = widget.editing;
    if (draft != null) {
      _title.text = draft.caption;
      _publish = draft.published;
    }
    _title.addListener(() => setState(() {}));
  }

  /// Algo foi escrito ou mudado e ainda não foi enviado.
  bool get _dirty {
    // Já enviando (ou enviada): sair não descarta nada.
    if (_closed || _busy) return false;
    final draft = widget.editing;
    if (draft == null) return _title.text.trim().isNotEmpty || _images.isNotEmpty;
    return _title.text.trim() != draft.caption.trim() || _images.isNotEmpty ||
        _kept.length != draft.imageIds.length;
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(_editing ? 'Descartar alterações?' : 'Descartar publicação?'),
        content: Text(_editing
            ? 'As mudanças que você fez nesta publicação não serão salvas.'
            : 'O texto e as fotos que você escolheu serão perdidos.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Continuar editando')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ExpoGoColors.error),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Descartar')),
        ],
      ),
    );
    if (leave == true && mounted) {
      _closed = true;
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _chooseAudience() async {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Align(alignment: Alignment.centerLeft,
                child: Text('Quem pode ver', style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800))),
          ),
          RadioGroup<bool>(
            groupValue: _publish,
            onChanged: (v) => Navigator.pop(sheet, v),
            child: const Column(children: [
              RadioListTile<bool>(
                value: true,
                secondary: Icon(Icons.public_rounded),
                title: Text('Feed da feira'),
                subtitle: Text('Todos os visitantes veem assim que você publicar.'),
              ),
              RadioListTile<bool>(
                value: false,
                secondary: Icon(Icons.edit_note_rounded),
                title: Text('Rascunho'),
                subtitle: Text('Só a sua empresa vê; você publica depois.'),
              ),
            ]),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice != null && mounted) setState(() => _publish = choice);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// Título (primeira linha, até 120 caracteres) e texto (a legenda
  /// inteira, quando ela tem mais do que a primeira linha).
  ({String title, String body}) _split() {
    final caption = _title.text.trim();
    final first = caption.split('\n').first.trim();
    final title = first.length > 120 ? '${first.substring(0, 117).trimRight()}…' : first;
    return (title: title, body: caption == title ? '' : caption);
  }

  /// A foto sai já reduzida (até 2000 px, JPEG 85%), abaixo do limite de
  /// 5 MB e 6000 px do servidor.
  Future<SellerImage?> _pick(ImageSource source) async {
    final file = await ImagePicker().pickImage(
        source: source, maxWidth: 2000, maxHeight: 2000, imageQuality: 85);
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    final png = bytes.length > 4 && bytes[0] == 0x89 && bytes[1] == 0x50;
    return SellerImage(bytes, png ? 'image/png' : 'image/jpeg');
  }

  /// Escolha de uma foto. Enquanto a galeria ou a câmera estiver aberta,
  /// nada é enviado ([_submit] confere [_picking]) e os botões de envio e de
  /// foto ficam desabilitados. Cancelar ou falhar libera tudo, sem foto
  /// nova.
  Future<void> _add(ImageSource source) async {
    if (_picking || _busy || _closed) return;
    _picking = true;
    setState(() => _error = null);
    try {
      final image = await (widget.picker ?? _pick)(source);
      if (image != null && mounted && _total < widget.maxImages) {
        _images.add(image);
      }
    } on PlatformException {
      if (mounted) {
        _error = source == ImageSource.camera
            ? 'Não foi possível abrir a câmera. Confira a permissão do app ou use a galeria.'
            : 'Não foi possível abrir a galeria.';
      }
    } on Object {
      if (mounted) _error = 'Não foi possível usar esta foto. Tente outra.';
    } finally {
      _picking = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _submit() async {
    // Trava síncrona: nenhum `await` antes desta linha. Com uma foto ainda
    // sendo escolhida, não envia (a publicação sairia sem ela).
    if (_busy || _closed || _picking) return;
    if (_split().title.length < 3) {
      setState(() => _error = 'Escreva pelo menos 3 caracteres.');
      return;
    }
    _busy = true;
    setState(() => _error = null);
    var created = false;
    try {
      final text = _split();
      final draft = widget.editing;
      if (draft != null) {
        await widget.service.update(widget.link.spaceId, draft.id,
            title: text.title, body: text.body,
            removeImages: [for (final id in draft.imageIds) if (!_kept.contains(id)) id],
            images: List.of(_images));
      } else {
        await widget.service.create(widget.link.spaceId,
            title: text.title, body: text.body, publish: _publish,
            images: List.of(_images));
      }
      created = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(draft != null
              ? 'Publicação atualizada.'
              : (_publish ? 'Publicada no feed da feira.' : 'Rascunho salvo.'))));
      _close();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = _apiMessage(e));
    } finally {
      // Depois de criada, a tela continua ocupada até fechar: um toque
      // durante a animação de saída não envia outra publicação.
      if (!created) {
        _busy = false;
        if (mounted) setState(() {});
      }
    }
  }

  /// Fecha esta tela uma única vez, e só se ela ainda for a rota atual
  /// (nunca a tela de baixo).
  void _close() {
    if (_closed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _closed = true;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final full = _total >= widget.maxImages;
    final ready = _split().title.length >= 3;
    final name = widget.link.exhibitorName;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Conferido agora (o último desenho pode ser anterior ao envio).
        if (_dirty) {
          _confirmLeave();
        } else {
          _closed = true;
          Navigator.of(context).pop(false);
        }
      },
      child: Scaffold(
      backgroundColor: ExpoGoColors.surface,
      appBar: AppBar(
        title: Text(_editing ? 'Editar publicação' : 'Criar publicação'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: ExpoGoSpacing.md),
            child: FilledButton(
              key: const Key('nova-enviar'),
              onPressed: _busy || _picking ? null : _submit,
              style: FilledButton.styleFrom(
                  backgroundColor: ready ? ExpoGoColors.primary : ExpoGoColors.borderStrong),
              child: _busy
                  ? const SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(_editing ? 'Salvar' : (_publish ? 'Publicar' : 'Salvar rascunho')),
            ),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(ExpoGoSpacing.lg),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: ExpoGoColors.navy,
                  child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: ExpoGoSpacing.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    // Publicar agora ou rascunho, como o "público" das redes.
                    if (!_editing)
                    InkWell(
                      key: const Key('nova-visibilidade'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: _busy ? null : _chooseAudience,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: ExpoGoColors.borderStrong),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(_publish ? Icons.public_rounded : Icons.edit_note_rounded,
                              size: 15, color: ExpoGoColors.textSecondary),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(_publish ? 'Feed da feira' : 'Rascunho',
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium),
                          ),
                          const Icon(Icons.arrow_drop_down_rounded, size: 18,
                              color: ExpoGoColors.textSecondary),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ]),
              const SizedBox(height: ExpoGoSpacing.md),
              TextField(
                key: const Key('nova-titulo'),
                controller: _title,
                autofocus: true,
                maxLength: 2000,
                minLines: 4,
                maxLines: 12,
                textCapitalization: TextCapitalization.sentences,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w400,
                    height: 1.4),
                decoration: const InputDecoration(
                  hintText: 'O que há de novo no seu estande?',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  counterText: '',
                ),
              ),
              // Sem foto: uma área grande para escolher, como no Facebook.
              if (_total == 0)
                _PhotoPrompt(
                  enabled: !(_busy || _picking),
                  onGallery: () => _add(ImageSource.gallery),
                  onCamera: () => _add(ImageSource.camera),
                ),
              if (_total > 0) ...[
                const SizedBox(height: ExpoGoSpacing.sm),
                Text('Fotos · $_total de ${widget.maxImages}',
                    key: const Key('nova-contagem'),
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: ExpoGoColors.textSecondary)),
                const SizedBox(height: ExpoGoSpacing.xs),
                GridView.count(
                  crossAxisCount: _total == 1 ? 1 : (_total == 2 || _total == 4 ? 2 : 3),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: _total == 1 ? 4 / 3 : 1,
                  children: [
                    for (final id in List.of(_kept))
                      Stack(fit: StackFit.expand, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                          child: widget.loadImage == null
                              ? const ColoredBox(color: ExpoGoColors.border,
                                  child: Icon(Icons.photo_outlined))
                              : FutureBuilder<Uint8List>(
                                  future: widget.loadImage!(id),
                                  builder: (_, snap) => snap.hasData
                                      ? Image.memory(snap.data!, fit: BoxFit.cover)
                                      : const ColoredBox(color: ExpoGoColors.border,
                                          child: Icon(Icons.photo_outlined))),
                        ),
                        Positioned(
                          right: 4,
                          top: 4,
                          child: IconButton.filledTonal(
                            tooltip: 'Remover foto',
                            visualDensity: VisualDensity.compact,
                            onPressed: _busy ? null : () => setState(() => _kept.remove(id)),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ),
                      ]),
                    for (var i = 0; i < _images.length; i++)
                      Stack(fit: StackFit.expand, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                          child: Image.memory(_images[i].bytes, fit: BoxFit.cover),
                        ),
                        Positioned(
                          right: 4,
                          top: 4,
                          child: IconButton.filledTonal(
                            tooltip: 'Remover foto',
                            visualDensity: VisualDensity.compact,
                            onPressed: _busy ? null : () => setState(() => _images.removeAt(i)),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ),
                      ]),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: ExpoGoSpacing.md),
                ExpoGoInlineMessage(text: _error!, tone: MessageTone.error),
              ],
            ]),
          ),
        ),
        // "Adicionar à publicação", fixo embaixo, como nas redes.
        SafeArea(
          top: false,
          child: Container(
            decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: ExpoGoColors.border))),
            padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.lg, ExpoGoSpacing.sm,
                ExpoGoSpacing.sm, ExpoGoSpacing.sm),
            child: Row(children: [
              Expanded(
                child: Text(
                  full ? 'Limite de ${widget.maxImages} fotos' : 'Adicionar à publicação',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              IconButton(
                key: const Key('nova-galeria'),
                tooltip: 'Fotos da galeria',
                onPressed: _busy || _picking || full ? null : () => _add(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_rounded, color: ExpoGoColors.success),
              ),
              IconButton(
                key: const Key('nova-camera'),
                tooltip: 'Tirar foto',
                onPressed: _busy || _picking || full ? null : () => _add(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_rounded, color: ExpoGoColors.primary),
              ),
            ]),
          ),
        ),
      ]),
      ),
    );
  }
}

/// Área grande "Adicionar fotos" da publicação sem foto: galeria ou
/// câmera, como no Facebook.
class _PhotoPrompt extends StatelessWidget {
  const _PhotoPrompt({required this.enabled, required this.onGallery, required this.onCamera});

  final bool enabled;
  final VoidCallback onGallery;
  final VoidCallback onCamera;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const Key('nova-area-fotos'),
      color: ExpoGoColors.primarySoft.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        side: const BorderSide(color: ExpoGoColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onGallery : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.xl, horizontal: ExpoGoSpacing.lg),
          child: Column(children: [
            const CircleAvatar(
              radius: 26,
              backgroundColor: ExpoGoColors.surface,
              child: Icon(Icons.add_photo_alternate_rounded, color: ExpoGoColors.success, size: 28),
            ),
            const SizedBox(height: ExpoGoSpacing.sm),
            Text('Adicionar fotos', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('Publicações com foto chamam mais atenção no feed.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: ExpoGoColors.textSecondary)),
            const SizedBox(height: ExpoGoSpacing.md),
            Wrap(spacing: ExpoGoSpacing.sm, runSpacing: ExpoGoSpacing.xs, alignment: WrapAlignment.center, children: [
              OutlinedButton.icon(
                key: const Key('nova-area-galeria'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: enabled ? onGallery : null,
                icon: const Icon(Icons.photo_library_rounded, color: ExpoGoColors.success),
                label: const Text('Galeria'),
              ),
              OutlinedButton.icon(
                key: const Key('nova-area-camera'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: enabled ? onCamera : null,
                icon: const Icon(Icons.photo_camera_rounded, color: ExpoGoColors.primary),
                label: const Text('Câmera'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
