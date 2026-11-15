import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/account/buyer_account.dart';
import '../../data/api/api_client.dart';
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
Future<void> openSellerPublications(
    BuildContext context, NavigationSessionController controller) async {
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
                            child: Text(post.title,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: ExpoGoSpacing.sm),
                          Padding(
                            padding: const EdgeInsets.only(right: ExpoGoSpacing.sm),
                            child: _StatusChip(post: post),
                          ),
                        ]),
                        if (post.body.isNotEmpty) ...[
                          const SizedBox(height: ExpoGoSpacing.xs),
                          Text(post.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                        ],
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
class NewPublicationScreen extends StatefulWidget {
  const NewPublicationScreen({
    super.key,
    required this.service,
    required this.link,
    this.maxImages = 6,
    this.picker,
  });

  final SellerService service;
  final ExhibitorLink link;
  final int maxImages;

  /// Para testes.
  final Future<SellerImage?> Function(ImageSource source)? picker;

  @override
  State<NewPublicationScreen> createState() => _NewPublicationScreenState();
}

class _NewPublicationScreenState extends State<NewPublicationScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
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

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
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
      if (image != null && mounted && _images.length < widget.maxImages) {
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
    if (_title.text.trim().length < 3) {
      setState(() => _error = 'O título precisa ter pelo menos 3 caracteres.');
      return;
    }
    _busy = true;
    setState(() => _error = null);
    var created = false;
    try {
      await widget.service.create(widget.link.spaceId,
          title: _title.text, body: _body.text, publish: _publish,
          images: List.of(_images));
      created = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_publish ? 'Publicada no feed da feira.' : 'Rascunho salvo.')));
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
    final full = _images.length >= widget.maxImages;
    return Scaffold(
      appBar: AppBar(title: const Text('Nova publicação')),
      // Formulário curto: tudo montado de uma vez (o teclado e a rolagem
      // não descartam campos nem botões fora da tela).
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(ExpoGoSpacing.screen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          Row(children: [
            const Icon(Icons.storefront_rounded, size: 18, color: ExpoGoColors.primary),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: Text('Publicando como ${widget.link.exhibitorName}',
                  style: Theme.of(context).textTheme.labelMedium),
            ),
          ]),
          const SizedBox(height: ExpoGoSpacing.lg),
          TextField(
            key: const Key('nova-titulo'),
            controller: _title,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
                labelText: 'Título', helperText: 'Pelo menos 3 caracteres.'),
          ),
          const SizedBox(height: ExpoGoSpacing.sm),
          TextField(
            key: const Key('nova-texto'),
            controller: _body,
            maxLength: 2000,
            minLines: 3,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Descrição (opcional)', alignLabelWithHint: true),
          ),
          const SizedBox(height: ExpoGoSpacing.md),
          Text('Fotos (${_images.length}/${widget.maxImages})',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: ExpoGoSpacing.sm),
          Wrap(
            spacing: ExpoGoSpacing.sm,
            runSpacing: ExpoGoSpacing.sm,
            children: [
              for (var i = 0; i < _images.length; i++)
                Stack(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                    child: Image.memory(_images[i].bytes, width: 96, height: 96, fit: BoxFit.cover),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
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
          const SizedBox(height: ExpoGoSpacing.sm),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('nova-galeria'),
                onPressed: _busy || _picking || full ? null : () => _add(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galeria'),
              ),
            ),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy || _picking || full ? null : () => _add(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Câmera'),
              ),
            ),
          ]),
          const SizedBox(height: ExpoGoSpacing.lg),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Publicar agora'),
            subtitle: Text(_publish
                ? 'Aparece no feed da feira assim que for enviada.'
                : 'Fica como rascunho; você publica depois.'),
            value: _publish,
            onChanged: _busy ? null : (v) => setState(() => _publish = v),
          ),
          if (_error != null) ...[
            const SizedBox(height: ExpoGoSpacing.sm),
            ExpoGoInlineMessage(text: _error!, tone: MessageTone.error),
          ],
          const SizedBox(height: ExpoGoSpacing.lg),
          FilledButton(
            key: const Key('nova-enviar'),
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight)),
            onPressed: _busy || _picking ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_publish ? 'Publicar' : 'Salvar rascunho'),
          ),
        ],
        ),
      ),
    );
  }
}
