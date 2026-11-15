import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/api/api_client.dart';
import '../../data/assistant/assistant_service.dart';
import '../../data/voice/voice_input.dart';
import '../../domain/catalog/place.dart';
import '../common/expogo_messages.dart';
import '../common/place_visuals.dart';
import '../expositores/expositor_details_screen.dart';
import '../shell/app_shell.dart';

/// Abre o "Pergunte ao ExpoGo" por cima das abas.
void openAskScreen(BuildContext context, NavigationSessionController controller) {
  Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(builder: (_) => AskScreen(controller: controller)),
  );
}

/// "Pergunte ao ExpoGo": perguntas em linguagem natural sobre a feira,
/// respondidas pelo assistente (Gemini, no servidor) **só com a base
/// publicada** da edição. Cada lugar da resposta vira um cartão com "Como
/// chegar", que entra no fluxo de rota de sempre — o assistente nunca
/// calcula rota nem diz onde o visitante está.
///
/// Precisa de internet; sem ela, avisa, e o resto do app segue offline.
class AskScreen extends StatefulWidget {
  const AskScreen({
    super.key,
    required this.controller,
    this.service,
    this.voiceInput,
    this.editionId,
  });

  final NavigationSessionController controller;

  /// Testes injetam um serviço; por padrão, o do servidor do app.
  final AssistantService? service;
  final VoiceInput? voiceInput;

  /// Edição perguntada; por padrão, a em uso. Testes injetam a sua.
  final String? editionId;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

/// Uma pergunta e o que veio dela.
class _Turn {
  _Turn(this.question);

  final String question;
  AssistantAnswer? answer;
  String? error;
  bool get loading => answer == null && error == null;
}

class _AskScreenState extends State<AskScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final List<_Turn> _turns = [];
  bool _busy = false;
  bool _listening = false;

  late final AssistantService? _service = widget.service ??
      (widget.controller.apiClient == null
          ? null
          : AssistantService(widget.controller.apiClient!));

  VoiceInput get _voice => widget.voiceInput ?? DeviceVoiceInput.instance;

  String? get _edition => widget.editionId ?? widget.controller.activeEditionId;

  static const _suggestions = [
    'Onde tem expositores de flores?',
    'Quais expositores vendem utilidades domésticas?',
    'Onde fica a praça de alimentação?',
  ];

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    if (_listening) _voice.stop();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _errorMessage(Object e) {
    if (e is ApiException) {
      if (e.unavailable && e.status == null) {
        return 'O Pergunte precisa de internet. Mapa, busca e rotas continuam '
            'funcionando sem ela.';
      }
      return e.message;
    }
    return 'Resposta inválida do servidor. Tente de novo.';
  }

  Future<void> _ask([String? preset]) async {
    final service = _service;
    final edition = _edition;
    final question = (preset ?? _text.text).trim();
    if (_busy || service == null || edition == null || question.isEmpty) return;
    final q = question.length > AssistantService.maxQuestion
        ? question.substring(0, AssistantService.maxQuestion)
        : question;
    final turn = _Turn(q);
    setState(() {
      _busy = true;
      _turns.add(turn);
      _text.clear();
    });
    _scrollToEnd();
    try {
      turn.answer = await service.ask(edition, q);
    } on Object catch (e) {
      turn.error = _errorMessage(e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Microfone: a fala preenche a pergunta; ao terminar, ela é enviada.
  Future<void> _mic() async {
    if (_listening) {
      await _voice.stop();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _listening = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    var finalText = '';
    await _voice.start(
      onText: (text, isFinal) {
        if (!mounted) return;
        _text.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
        if (isFinal) finalText = text;
      },
      onDone: () {
        if (!mounted) return;
        setState(() => _listening = false);
        if (finalText.trim().isNotEmpty) _ask(finalText);
      },
      onError: (message) {
        if (messenger != null && messenger.mounted) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        }
      },
    );
  }

  /// "Como chegar": o lugar do catálogo local entra no fluxo de rota.
  Future<void> _goTo(AssistantPlace target) async {
    final messenger = ScaffoldMessenger.of(context);
    final shell = AppShellScope.maybeOf(context);
    final catalog = widget.controller.placeCatalog;
    Place? place;
    for (final id in target.catalogIds) {
      place = await catalog?.placeById(id);
      if (place != null) break;
    }
    if (place == null || shell == null) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Este lugar não está no mapa da edição em uso.')));
      return;
    }
    await shell.startRouteTo(place);
  }

  void _details(AssistantPlace target) {
    if (target.kind != 'expositor') return;
    openExpositorDetails(context, widget.controller, target.code);
  }

  @override
  Widget build(BuildContext context) {
    final available = _service != null && _edition != null;
    return Scaffold(
      backgroundColor: ExpoGoColors.surface,
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.auto_awesome_rounded, size: 22),
            SizedBox(width: ExpoGoSpacing.sm),
            Text('Pergunte ao ExpoGo'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: !available
            ? const ExpoGoEmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'Pergunte indisponível',
                message: 'Este aplicativo não está ligado a um servidor. O mapa, a '
                    'busca e as rotas funcionam normalmente.',
              )
            : Column(
                children: [
                  Expanded(
                    child: _turns.isEmpty ? _welcome(context) : _conversation(),
                  ),
                  _inputBar(),
                ],
              ),
      ),
    );
  }

  Widget _welcome(BuildContext context) {
    final theme = Theme.of(context);
    final account = widget.controller.account;
    final first = account.signedIn
        ? (account.name ?? '').trim().split(' ').first
        : '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          ExpoGoSpacing.screen, ExpoGoSpacing.xxl, ExpoGoSpacing.screen, ExpoGoSpacing.lg),
      children: [
        Text(
          first.isEmpty ? 'Olá!' : 'Olá, $first',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: ExpoGoColors.primary,
            fontSize: 28,
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text('Como posso ajudar na feira?',
            textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        const SizedBox(height: ExpoGoSpacing.sm),
        Text(
          'Respondo só com os expositores e pontos da feira. Precisa de internet.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: ExpoGoSpacing.xl),
        for (final s in _suggestions)
          Padding(
            padding: const EdgeInsets.only(bottom: ExpoGoSpacing.sm),
            child: Material(
              color: ExpoGoColors.background,
              borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
              child: InkWell(
                borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
                onTap: () => _ask(s),
                child: Padding(
                  padding: const EdgeInsets.all(ExpoGoSpacing.lg),
                  child: Row(
                    children: [
                      const Icon(Icons.chat_bubble_outline_rounded,
                          size: 18, color: ExpoGoColors.primary),
                      const SizedBox(width: ExpoGoSpacing.md),
                      Expanded(child: Text(s, style: theme.textTheme.bodyLarge)),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _conversation() {
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(ExpoGoSpacing.lg),
      children: [for (final t in _turns) ..._turn(t)],
    );
  }

  List<Widget> _turn(_Turn t) {
    final theme = Theme.of(context);
    return [
      // A pergunta, à direita.
      Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(left: 48, bottom: ExpoGoSpacing.md),
          padding: const EdgeInsets.symmetric(
              horizontal: ExpoGoSpacing.lg, vertical: ExpoGoSpacing.md),
          decoration: BoxDecoration(
            color: ExpoGoColors.primarySoft,
            borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
          ),
          child: Text(t.question, style: theme.textTheme.bodyLarge),
        ),
      ),
      if (t.loading)
        const Padding(
          padding: EdgeInsets.only(bottom: ExpoGoSpacing.lg),
          child: Row(children: [
            SizedBox(
                width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: ExpoGoSpacing.md),
            Text('Procurando na base da feira…'),
          ]),
        )
      else if (t.error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: ExpoGoSpacing.lg),
          child: ExpoGoInlineMessage(text: t.error!, tone: MessageTone.warning),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.only(bottom: ExpoGoSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.auto_awesome_rounded,
                    size: 18, color: ExpoGoColors.primary),
              ),
              const SizedBox(width: ExpoGoSpacing.sm),
              Expanded(
                child: Text(t.answer!.text,
                    style: theme.textTheme.bodyLarge),
              ),
            ],
          ),
        ),
        for (final p in t.answer!.places) _PlaceCard(
          place: p,
          onRoute: () => _goTo(p),
          onDetails: p.kind == 'expositor' ? () => _details(p) : null,
        ),
        const SizedBox(height: ExpoGoSpacing.lg),
      ],
    ];
  }

  Widget _inputBar() {
    final canSend = !_busy && _text.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(
          ExpoGoSpacing.lg, ExpoGoSpacing.sm, ExpoGoSpacing.sm, ExpoGoSpacing.sm),
      decoration: const BoxDecoration(
        color: ExpoGoColors.surface,
        border: Border(top: BorderSide(color: ExpoGoColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('pergunte-campo'),
              controller: _text,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              maxLength: AssistantService.maxQuestion,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => _ask(),
              decoration: InputDecoration(
                hintText: _listening ? 'Ouvindo… faça sua pergunta' : 'Fazer uma pergunta',
                counterText: '',
                filled: true,
                fillColor: ExpoGoColors.background,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: ExpoGoSpacing.lg, vertical: ExpoGoSpacing.md),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: ExpoGoColors.primary),
                ),
              ),
            ),
          ),
          IconButton(
            key: const Key('pergunte-voz'),
            tooltip: _listening ? 'Parar de ouvir' : 'Perguntar por voz',
            onPressed: _busy ? null : _mic,
            icon: Icon(
              _listening ? Icons.mic_rounded : Icons.mic_none_rounded,
              color: _listening ? ExpoGoColors.error : ExpoGoColors.primary,
            ),
          ),
          IconButton(
            key: const Key('pergunte-enviar'),
            tooltip: 'Enviar pergunta',
            onPressed: canSend ? () => _ask() : null,
            icon: Icon(Icons.send_rounded,
                color: canSend ? ExpoGoColors.primary : ExpoGoColors.borderStrong),
          ),
        ],
      ),
    );
  }
}

/// Lugar da resposta: nome, categoria ou tipo, e "Como chegar".
class _PlaceCard extends StatelessWidget {
  const _PlaceCard({required this.place, required this.onRoute, this.onDetails});

  final AssistantPlace place;
  final VoidCallback onRoute;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = Place(
      id: '${place.kind}:${place.code}',
      type: place.kind == 'expositor' ? PlaceType.expositor : PlaceType.poi,
      displayName: place.name,
      technicalId: place.code,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: ExpoGoSpacing.sm),
      child: Material(
        color: ExpoGoColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          side: const BorderSide(color: ExpoGoColors.border),
        ),
        child: InkWell(
          key: Key('pergunte-lugar-${place.code}'),
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          onTap: onDetails,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                ExpoGoSpacing.md, ExpoGoSpacing.sm, ExpoGoSpacing.sm, ExpoGoSpacing.sm),
            child: Row(
              children: [
                PlaceBadge(place: badge, size: 40),
                const SizedBox(width: ExpoGoSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(place.name,
                          style: theme.textTheme.labelLarge?.copyWith(
                              color: ExpoGoColors.textPrimary,
                              fontWeight: FontWeight.w700)),
                      if (place.detail != null)
                        Text(place.detail!, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                FilledButton.icon(
                  key: Key('pergunte-rota-${place.code}'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.md),
                  ),
                  onPressed: onRoute,
                  icon: const Icon(Icons.directions_rounded, size: 18),
                  label: const Text('Como chegar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
