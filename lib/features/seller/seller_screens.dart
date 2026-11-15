import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/account/buyer_account.dart';
import '../../data/api/api_client.dart';
import '../../data/feed/seller_service.dart';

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
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final page = await widget.service.list(widget.link.spaceId);
      if (mounted) setState(() => _page = page);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = _apiMessage(e));
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
      await _load();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_apiMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _new() async {
    final created = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => NewPublicationScreen(
        service: widget.service,
        link: widget.link,
        maxImages: _page?.maxImages ?? 6,
      ),
    ));
    if (created == true) await _load();
  }

  Future<void> _confirmDelete(SellerPost post) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir publicação?'),
        content: Text('"${post.title}" sai do feed e da sua lista. Não dá para desfazer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok == true) {
      await _run(() => widget.service.delete(widget.link.spaceId, post.id), 'Publicação excluída.');
    }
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
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              TextButton(onPressed: _load, child: const Text('Tentar de novo')),
            ],
            if (page == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(ExpoGoSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (page != null && page.items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(ExpoGoSpacing.lg),
                child: Text('Nenhuma publicação ainda. Toque em "Nova publicação" para '
                    'mostrar uma novidade aos compradores da feira.'),
              ),
            if (page != null)
              for (final post in page.items)
                Card(
                  key: Key('vendedor-${post.id}'),
                  margin: const EdgeInsets.only(bottom: ExpoGoSpacing.md),
                  child: Padding(
                    padding: const EdgeInsets.all(ExpoGoSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(post.title,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                          ),
                          _StatusChip(post: post),
                        ]),
                        if (post.body.isNotEmpty) ...[
                          const SizedBox(height: ExpoGoSpacing.xs),
                          Text(post.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                        ],
                        const SizedBox(height: ExpoGoSpacing.sm),
                        Text(
                          '${post.images} foto(s) · ${post.likes} curtida(s) · '
                          '${post.comments} comentário(s)',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (post.moderated)
                          const Padding(
                            padding: EdgeInsets.only(top: ExpoGoSpacing.xs),
                            child: Text('Retirada pela organização do evento.',
                                style: TextStyle(color: ExpoGoColors.textSecondary)),
                          ),
                        if (post.canManage)
                          Wrap(spacing: ExpoGoSpacing.sm, children: [
                            if (!post.published && !post.moderated)
                              TextButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.service.publish(widget.link.spaceId, post.id),
                                        'Publicada no feed.'),
                                icon: const Icon(Icons.publish_rounded),
                                label: const Text('Publicar'),
                              ),
                            if (post.published)
                              TextButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.service.withdraw(widget.link.spaceId, post.id),
                                        'Retirada do feed.'),
                                icon: const Icon(Icons.visibility_off_outlined),
                                label: const Text('Retirar do feed'),
                              ),
                            TextButton.icon(
                              onPressed: _busy ? null : () => _confirmDelete(post),
                              icon: const Icon(Icons.delete_outline_rounded),
                              label: const Text('Excluir'),
                            ),
                          ]),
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
    final (label, color) = switch (post.status) {
      'publicada' => ('Publicada', Colors.green.shade700),
      'retirada' => ('Retirada', ExpoGoColors.textSecondary),
      _ => ('Rascunho', ExpoGoColors.primary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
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
  bool _busy = false;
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

  Future<void> _add(ImageSource source) async {
    try {
      final image = await (widget.picker ?? _pick)(source);
      if (image != null && mounted) setState(() => _images.add(image));
    } on PlatformException {
      if (mounted) {
        setState(() => _error = source == ImageSource.camera
            ? 'Não foi possível abrir a câmera. Confira a permissão do app ou use a galeria.'
            : 'Não foi possível abrir a galeria.');
      }
    }
  }

  Future<void> _submit() async {
    if (_title.text.trim().length < 3) {
      setState(() => _error = 'O título precisa ter pelo menos 3 caracteres.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.create(widget.link.spaceId,
          title: _title.text, body: _body.text, publish: _publish, images: _images);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_publish ? 'Publicada no feed da feira.' : 'Rascunho salvo.')));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = _apiMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = _images.length >= widget.maxImages;
    return Scaffold(
      appBar: AppBar(title: const Text('Nova publicação')),
      body: ListView(
        padding: const EdgeInsets.all(ExpoGoSpacing.screen),
        children: [
          Text('Publicando como ${widget.link.exhibitorName}',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: ExpoGoSpacing.md),
          TextField(
            key: const Key('nova-titulo'),
            controller: _title,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Título'),
          ),
          TextField(
            key: const Key('nova-texto'),
            controller: _body,
            maxLength: 2000,
            minLines: 3,
            maxLines: 8,
            decoration: const InputDecoration(labelText: 'Descrição (opcional)'),
          ),
          const SizedBox(height: ExpoGoSpacing.sm),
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
                onPressed: _busy || full ? null : () => _add(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galeria'),
              ),
            ),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy || full ? null : () => _add(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Câmera'),
              ),
            ),
          ]),
          const SizedBox(height: ExpoGoSpacing.md),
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
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: ExpoGoSpacing.md),
          FilledButton(
            key: const Key('nova-enviar'),
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_publish ? 'Publicar' : 'Salvar rascunho'),
          ),
        ],
      ),
    );
  }
}
