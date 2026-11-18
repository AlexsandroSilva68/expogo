import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../app/recommended_route.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/search/search_text.dart';
import '../../domain/catalog/crossing.dart';
import '../../domain/catalog/place.dart';
import '../../domain/graph/navigable_graph.dart';
import '../../domain/map/map_frame.dart';
import '../../domain/map/route_map_geometry.dart';
import '../../domain/routing/blocked_passage.dart';
import '../map/expo_map_view.dart';
import '../map/map_assets.dart';
import '../place_selection/crossing_picker.dart';
import '../place_selection/searchable_picker.dart';
import '../common/search_shortcuts.dart';
import '../common/voice_search_button.dart';
import '../../data/voice/voice_input.dart';
import '../../domain/catalog/spoken_place_query.dart';

/// "Preciso de ajuda" durante a navegação: o momento em que o visitante
/// percebe que algo saiu do previsto.
///
/// - **Errei o caminho**: ele diz o que vê à sua frente (estande, rua e
///   avenida ou ponto de interesse) e a rota até o **mesmo destino** é
///   refeita a partir dali;
/// - **O caminho está bloqueado**: ele diz onde está, qual via está
///   fechada (inteira ou só um trecho) e, se quiser, o motivo; a rota é
///   refeita a partir de onde ele está, sem passar por ali.
///
/// O bloqueio vale **só para esta rota** (`CLAUDE.md` §7.3); o mapa da
/// feira não muda. Nada aqui usa GPS ou sensor: a posição é sempre uma
/// escolha do visitante (§17). Sem rota nova, a anterior continua valendo.
Future<void> showNavigationHelp(
  BuildContext context,
  NavigationSessionController controller,
) async {
  final passages = controller.blockedPassages;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ExpoGoSpacing.screen,
                0,
                ExpoGoSpacing.screen,
                ExpoGoSpacing.sm,
              ),
              child: Text('Como podemos ajudar?', style: theme.textTheme.titleLarge),
            ),
            _HelpOption(
              key: const Key('ajuda-errei'),
              icon: Icons.alt_route_rounded,
              title: 'Errei o caminho',
              subtitle: 'Diga onde você está agora e a rota é refeita.',
              onTap: () => Navigator.pop(context, 'errei'),
            ),
            _HelpOption(
              key: const Key('ajuda-bloqueio'),
              icon: Icons.block_rounded,
              title: 'O caminho está bloqueado',
              subtitle: 'Diga onde você está e qual rua ou avenida está fechada.',
              onTap: () => Navigator.pop(context, 'bloqueio'),
            ),
            if (passages.isNotEmpty)
              _HelpOption(
                key: const Key('ajuda-desfazer'),
                icon: Icons.undo_rounded,
                title: 'Voltar a usar as vias evitadas',
                subtitle: 'Evitando: ${passages.map((p) => p.label).join('; ')}.',
                onTap: () => Navigator.pop(context, 'desfazer'),
              ),
            const SizedBox(height: ExpoGoSpacing.sm),
          ],
        ),
      );
    },
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case 'errei':
      final place = await Navigator.of(context).push<Place>(MaterialPageRoute(
        builder: (_) => WhereAmIScreen(controller: controller),
      ));
      if (place != null && context.mounted) {
        await rerouteWithFeedback(
          context,
          controller.reroute(newOrigin: place),
          'Rota refeita a partir de ${place.displayName}.',
        );
      }
    case 'bloqueio':
      await _reportBlocked(context, controller);
    case 'desfazer':
      await rerouteWithFeedback(
        context,
        controller.reroute(unblock: controller.blockedEdges),
        'As vias evitadas voltaram a valer: rota refeita a partir do último '
        'ponto confirmado.',
      );
  }
}

Future<void> _reportBlocked(
  BuildContext context,
  NavigationSessionController controller,
) async {
  final here = await Navigator.of(context).push<Place>(MaterialPageRoute(
    builder: (_) => WhereAmIScreen(
      controller: controller,
      intro: 'Primeiro, diga onde você está. Depois, qual via está fechada.',
    ),
  ));
  if (here == null || !context.mounted) return;
  final passage = await Navigator.of(context).push<BlockedPassage>(
    MaterialPageRoute(builder: (_) => BlockedViaScreen(controller: controller)),
  );
  if (passage == null || !context.mounted) return;
  await rerouteWithFeedback(
    context,
    controller.reroute(newOrigin: here, passage: passage),
    'Evitando ${passage.label}. Rota refeita a partir de ${here.displayName}.',
    noRouteHint: passage.wholeVia
        ? ' Se você está nessa via, tente bloquear só um pedaço dela.'
        : null,
    onUndo: () => controller.reroute(unblock: passage.edgeIds),
  );
}

/// Recalcula e conta o resultado ao visitante numa mensagem curta. Sem rota
/// nova, nada muda e a mensagem diz isso.
Future<void> rerouteWithFeedback(
  BuildContext context,
  Future<RecommendedRouteResult?> pending,
  String success, {
  String? noRouteHint,
  VoidCallback? onUndo,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await pending;
  final text = switch (result) {
    RecommendedRouteFound() => success,
    RecommendedRouteUnavailable(:final reason) => switch (reason) {
      RecommendedRouteUnavailableReason.noRouteFound =>
        'Não há caminho com essa restrição. A rota anterior continua valendo.'
        '${noRouteHint ?? ''}',
      RecommendedRouteUnavailableReason.originNotInGraph =>
        'Esse ponto não está no mapa navegável. A rota anterior continua valendo.',
      RecommendedRouteUnavailableReason.destinationNotRoutable =>
        'O destino não tem acesso navegável. A rota anterior continua valendo.',
    },
    null => 'Não foi possível recalcular agora. A rota anterior continua valendo.',
  };
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      // Com "Desfazer", o Flutter manteria o aviso fixo na tela; ele some
      // sozinho em alguns segundos, como os outros.
      persist: false,
      duration: const Duration(seconds: 6),
      action: result is RecommendedRouteFound && onUndo != null
          ? SnackBarAction(label: 'Desfazer', onPressed: onUndo)
          : null,
    ));
}

/// Segmentos de mapa das arestas [edgeIds], com o traçado físico de cada
/// uma (pontos de forma incluídos).
List<MapSegment> edgeSegmentsOf(
  NavigableGraph graph,
  MapFrame frame,
  Set<String> edgeIds,
) {
  if (edgeIds.isEmpty) return const [];
  final segments = <MapSegment>[];
  for (final e in graph.edges) {
    if (e.id == null || !edgeIds.contains(e.id)) continue;
    final a = graph.nodeById(e.nodeAId)!;
    final b = graph.nodeById(e.nodeBId)!;
    final points = [
      frame.project(a),
      for (final g in e.geometry) frame.projectDomain(g.x, g.y),
      frame.project(b),
    ];
    for (var i = 0; i + 1 < points.length; i++) {
      segments.add(MapSegment(points[i], points[i + 1]));
    }
  }
  return segments;
}

class _HelpOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _HelpOption({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.screen),
      leading: CircleAvatar(
        backgroundColor: ExpoGoColors.primarySoft,
        foregroundColor: ExpoGoColors.primary,
        child: Icon(icon),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

/// "Onde você está agora?" — usada nas duas ajudas (errei o caminho e
/// caminho bloqueado).
///
/// A busca vem primeiro e aceita **qualquer ponto**: estande, rua e
/// avenida (cruzamento) ou ponto de interesse. Uma dica lembra o que é
/// rápido de enxergar (o estande à frente, a placa da rua). Sem texto
/// digitado, aparecem dois atalhos: **Ruas e avenidas** e **Expositores**.
///
/// Nada de sugestões "perto do checkpoint": o visitante que errou pode
/// estar longe dele, e a sugestão induziria a resposta errada.
///
/// Devolve o [Place] escolhido (um ponto navegável) por `Navigator.pop`.
class WhereAmIScreen extends StatefulWidget {
  final NavigationSessionController controller;
  final String title;
  final String? intro;

  /// Microfone. Por padrão o reconhecimento do aparelho; testes injetam
  /// outro.
  final VoiceInput? voiceInput;

  const WhereAmIScreen({
    super.key,
    required this.controller,
    this.title = 'Onde você está agora?',
    this.intro,
    this.voiceInput,
  });

  @override
  State<WhereAmIScreen> createState() => _WhereAmIScreenState();
}

class _WhereAmIScreenState extends State<WhereAmIScreen> {
  late final Future<List<Place>> _all = _loadAll();
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _busy = false;

  /// O texto veio do microfone: a busca associa a fala à base
  /// (`matchSpokenPlaces`). Volta a `false` quando o visitante digita.
  bool _spoken = false;

  String get _query => _text.text;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onSpoken(String text, bool isFinal) {
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _spoken = true);
  }

  NavigationSessionController get _c => widget.controller;

  /// Tudo o que pode ser "onde estou": estandes, cruzamentos e pontos de
  /// interesse com ponto navegável.
  Future<List<Place>> _loadAll() async {
    final catalog = _c.placeCatalog;
    if (catalog == null) return const [];
    final byRua = await catalog.crossingsByRua();
    return [
      ...await catalog.listExpositores(),
      for (final list in byRua.values)
        for (final c in list) c.asOriginPlace,
      ...await catalog.listRoutableOriginPois(),
    ];
  }

  Future<void> _byStreet() async {
    final catalog = _c.placeCatalog;
    if (catalog == null) return;
    final crossing = await pickCrossing(
      context,
      load: catalog.crossingsByRua,
      title: 'Em qual rua ou avenida você está?',
    );
    if (crossing != null && mounted) {
      Navigator.pop(context, crossing.asOriginPlace);
    }
  }

  Future<void> _byExpositor() async {
    final catalog = _c.placeCatalog;
    if (catalog == null) return;
    final place = await Navigator.of(context).push<Place>(MaterialPageRoute(
      builder: (pickerContext) => Scaffold(
        appBar: AppBar(title: const Text('Qual estande você vê?')),
        body: SafeArea(
          child: SearchablePicker<Place>(
            load: catalog.listExpositores,
            searchHint: 'Nome do estande',
            emptyText: 'Nenhum estande encontrado.',
            titleOf: (p) => p.displayName,
            subtitleOf: (p) => p.subtitle,
            iconOf: (_) => Icons.storefront_outlined,
            onSelect: (p) async {
              final chosen = await _sideOf(pickerContext, p);
              if (chosen != null && pickerContext.mounted) {
                Navigator.pop(pickerContext, chosen);
              }
            },
          ),
        ),
      ),
    ));
    if (place != null && mounted) Navigator.pop(context, place);
  }

  /// Um estande tem até 7 lados: com um só, ele já é a resposta; com
  /// vários, o visitante diz em qual via está (§9).
  Future<Place?> _sideOf(BuildContext from, Place expositor) async {
    final catalog = _c.placeCatalog;
    if (catalog == null) return null;
    final points = await catalog.approachPointsOfExpositor(expositor.technicalId);
    if (!from.mounted) return null;
    if (points.isEmpty) {
      ScaffoldMessenger.of(from).showSnackBar(const SnackBar(
        content: Text('Este estande não tem pontos de referência cadastrados.'),
      ));
      return null;
    }
    if (points.length == 1) return points.first.asOriginPlace(expositor.displayName);
    return Navigator.of(from).push<Place>(MaterialPageRoute(
      builder: (sideContext) => Scaffold(
        appBar: AppBar(title: const Text('Por qual lado você está?')),
        body: SafeArea(
          child: SearchablePicker(
            load: () async => points,
            emptyText: 'Nenhum lado cadastrado.',
            header: Text(
              '${expositor.displayName}: escolha a via em que você está.',
              style: Theme.of(sideContext).textTheme.bodySmall,
            ),
            titleOf: (p) => p.label,
            iconOf: (_) => Icons.place_outlined,
            onSelect: (p) async => Navigator.of(sideContext)
                .pop(p.asOriginPlace(expositor.displayName)),
          ),
        ),
      ),
    ));
  }

  Future<void> _select(Place p) async {
    if (_busy) return;
    if (p.type != PlaceType.expositor) {
      Navigator.pop(context, p);
      return;
    }
    setState(() => _busy = true);
    try {
      final chosen = await _sideOf(context, p);
      if (chosen != null && mounted) Navigator.pop(context, chosen);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static IconData _iconOf(Place p) => switch (p.type) {
    PlaceType.expositor => Icons.storefront_outlined,
    PlaceType.crossing => Icons.signpost_outlined,
    PlaceType.wc => Icons.wc_rounded,
    _ => Icons.place_outlined,
  };

  Widget _results(ThemeData theme) {
    return FutureBuilder<List<Place>>(
      future: _all,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final found = _spoken
            ? matchSpokenPlaces(snap.data!, _query, limit: 40)
            : [
                for (final p in snap.data!)
                  if (matchesAnySearch(
                      [p.displayName, p.subtitle, p.locationLabel], _query))
                    p,
              ];
        if (found.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(ExpoGoSpacing.xl),
            child: Text(
              _spoken
                  ? 'Não encontramos "$_query". Fale de novo ou digite o '
                        'nome do estande ou da rua.'
                  : 'Nada encontrado. Tente o nome do estande ou da rua.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.only(
            top: ExpoGoSpacing.sm,
            bottom: ExpoGoSpacing.xl,
          ),
          itemCount: found.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final p = found[i];
            final sub = p.subtitle ?? p.locationLabel;
            return ListTile(
              leading: Icon(_iconOf(p)),
              title: Text(p.displayName),
              subtitle: sub == null ? null : Text(sub),
              trailing: const Icon(Icons.chevron_right, size: 20),
              onTap: _busy ? null : () => _select(p),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ExpoGoSpacing.screen,
                ExpoGoSpacing.lg,
                ExpoGoSpacing.screen,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.intro != null) ...[
                    Text(widget.intro!, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: ExpoGoSpacing.md),
                  ],
                  TextField(
                    key: const Key('onde-estou-busca'),
                    controller: _text,
                    focusNode: _focus,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Estande, rua, avenida ou ponto',
                      suffixIcon: VoiceSearchButton(
                        key: const Key('onde-estou-voz'),
                        voiceInput: widget.voiceInput,
                        onStart: _focus.unfocus,
                        onText: _onSpoken,
                      ),
                    ),
                    onChanged: (_) => setState(() => _spoken = false),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _query.trim().isNotEmpty
                  ? _results(theme)
                  : ListView(
                      children: [
                        SearchShortcuts(
                          horizontalPadding: ExpoGoSpacing.screen,
                          hint: 'Digite ou fale o nome do estande que está à '
                              'sua frente, ou a placa da rua ou avenida mais '
                              'próxima.',
                          onStreets: _byStreet,
                          onExpositores: _byExpositor,
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Qual via está fechada?" — primeiro, em cartões, as vias que ainda
/// estão na rota (o caso mais comum); embaixo, "Outra rua ou avenida" com a
/// lista completa. Devolve o [BlockedPassage] confirmado em
/// [BlockedPassageScreen].
class BlockedViaScreen extends StatefulWidget {
  final NavigationSessionController controller;

  const BlockedViaScreen({super.key, required this.controller});

  @override
  State<BlockedViaScreen> createState() => _BlockedViaScreenState();
}

class _BlockedViaScreenState extends State<BlockedViaScreen> {
  late final Future<Map<String, List<Crossing>>> _byRua =
      widget.controller.placeCatalog?.crossingsByRua() ?? Future.value(const {});

  /// Vias das etapas que faltam, na ordem da rota.
  List<String> get _routeVias {
    final session = widget.controller.checkpointSession;
    if (session == null) return const [];
    final vias = <String>[];
    for (var i = session.confirmedSteps; i < session.instructions.length; i++) {
      final v = session.instructions[i].via;
      if (v != null && !vias.contains(v)) vias.add(v);
    }
    return vias;
  }

  Future<void> _open(String via, List<Crossing> crossings) async {
    final passage = await Navigator.of(context).push<BlockedPassage>(
      MaterialPageRoute(
        builder: (_) => BlockedPassageScreen(
          controller: widget.controller,
          via: via,
          crossings: crossings,
        ),
      ),
    );
    if (passage != null && mounted) Navigator.pop(context, passage);
  }

  Future<void> _openRouteVia(String via) async {
    final byRua = await _byRua;
    final kind = via.startsWith('Avenida') ? ViaKind.avenida : ViaKind.rua;
    final crossings = crossingsByVia(byRua, kind)[via] ?? const <Crossing>[];
    if (mounted) await _open(via, crossings);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final routeVias = _routeVias;
    final label = theme.textTheme.labelMedium?.copyWith(
      color: ExpoGoColors.primaryDark,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Qual via está fechada?')),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (routeVias.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ExpoGoSpacing.screen,
                  ExpoGoSpacing.lg,
                  ExpoGoSpacing.screen,
                  ExpoGoSpacing.sm,
                ),
                child: Text('Na sua rota', style: label),
              ),
              for (final v in routeVias)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    ExpoGoSpacing.screen,
                    0,
                    ExpoGoSpacing.screen,
                    ExpoGoSpacing.sm,
                  ),
                  child: _ChoiceCard(
                    key: Key('via-rota-$v'),
                    icon: Icons.route_rounded,
                    title: v,
                    subtitle: 'Sua rota ainda passa por aqui',
                    onTap: () => _openRouteVia(v),
                  ),
                ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ExpoGoSpacing.screen,
                ExpoGoSpacing.md,
                ExpoGoSpacing.screen,
                0,
              ),
              child: Text('Outra rua ou avenida', style: label),
            ),
            Expanded(
              child: CrossingViaList(
                load: () => _byRua,
                onVia: (_, _, via, crossings) => _open(via, crossings),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cartão de escolha grande, tocável, no visual do app: ícone num círculo
/// azul-claro, título, subtítulo e, quando [selected], contorno azul.
class _ChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool selected;
  final bool compact;

  const _ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.selected = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? ExpoGoColors.primarySoft : ExpoGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        side: BorderSide(
          color: selected ? ExpoGoColors.primary : ExpoGoColors.border,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ExpoGoSpacing.md),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: ExpoGoColors.primary),
                    const SizedBox(height: ExpoGoSpacing.sm),
                    Text(title, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                )
              : Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: ExpoGoColors.primarySoft,
                      foregroundColor: ExpoGoColors.primary,
                      child: Icon(icon),
                    ),
                    const SizedBox(width: ExpoGoSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleSmall),
                          Text(subtitle, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded,
                        color: ExpoGoColors.textSecondary),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Confirmação do bloqueio, no padrão das telas simplificadas:
///
/// - **mapa grande**, com a via em azul e o que será evitado em vermelho;
/// - dois cartões: **"A via toda"** (padrão, mais seguro) e **"Só um
///   pedaço"**;
/// - em "Só um pedaço", os cruzamentos da via viram botões: o primeiro
///   toque marca onde o trecho começa e o segundo onde termina — o
///   vermelho aparece no mapa na hora;
/// - o motivo fica recolhido em "Adicionar motivo (opcional)";
/// - o botão diz o que falta enquanto não dá para confirmar.
class BlockedPassageScreen extends StatefulWidget {
  final NavigationSessionController controller;
  final String via;

  /// Cruzamentos da via, na ordem natural.
  final List<Crossing> crossings;

  /// Planta do mapa ([kPackagePlan] por padrão; testes injetam `null`).
  final ImageProvider? mapPlan;

  const BlockedPassageScreen({
    super.key,
    required this.controller,
    required this.via,
    required this.crossings,
    this.mapPlan = kPackagePlan,
  });

  @override
  State<BlockedPassageScreen> createState() => _BlockedPassageScreenState();
}

class _BlockedPassageScreenState extends State<BlockedPassageScreen> {
  bool _stretch = false;
  Crossing? _from;
  Crossing? _to;
  BlockReason? _reason;
  bool _showReasons = false;

  String _otherVia(Crossing c) => c.rua == widget.via ? c.avenida : c.rua;

  Set<String> get _edges {
    final graph = widget.controller.graph;
    if (graph == null) return const {};
    if (!_stretch) return edgesOfVia(graph, widget.via);
    final from = _from, to = _to;
    if (from == null || to == null) return const {};
    return edgesOfViaStretch(graph, widget.via, from.nodeId, to.nodeId);
  }

  /// Primeiro toque: início; segundo: fim; tocar de novo recomeça.
  void _tapCrossing(Crossing c) {
    setState(() {
      if (_from == null || (_from != null && _to != null)) {
        _from = c;
        _to = null;
      } else if (c == _from) {
        _from = null;
      } else {
        _to = c;
      }
    });
  }

  void _confirm(Set<String> edges) {
    Navigator.pop(
      context,
      BlockedPassage(
        via: widget.via,
        edgeIds: edges,
        fromCrossingNodeId: _stretch ? _from!.nodeId : null,
        toCrossingNodeId: _stretch ? _to!.nodeId : null,
        fromLabel: _stretch ? _otherVia(_from!) : null,
        toLabel: _stretch ? _otherVia(_to!) : null,
        reason: _reason,
      ),
    );
  }

  String _buttonLabel(Set<String> edges) {
    if (!_stretch || edges.isNotEmpty) return 'Evitar e refazer a rota';
    if (_from == null) return 'Toque onde o trecho fechado começa';
    if (_to == null) return 'Agora toque onde ele termina';
    return 'Escolha outro cruzamento';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final graph = widget.controller.graph;
    final frame = widget.controller.mapFrame;
    final edges = _edges;
    final wholeVia = graph == null ? const <String>{} : edgesOfVia(graph, widget.via);
    final red = graph == null || frame == null
        ? const <MapSegment>[]
        : edgeSegmentsOf(graph, frame, edges);
    final blue = graph == null || frame == null
        ? const <MapSegment>[]
        : edgeSegmentsOf(graph, frame, wholeVia);
    final canStretch = widget.crossings.length >= 2;

    return Scaffold(
      appBar: AppBar(title: Text('${widget.via} fechada')),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (frame != null)
                SizedBox(
                  height: constraints.maxHeight * 0.38,
                  child: ExpoMapView(
                    key: const Key('bloqueio-mapa'),
                    frame: frame,
                    plan: resolveMapPlan(widget.mapPlan, widget.controller),
                    highlightedSegments: blue,
                    blockedSegments: red,
                    focus: blue.isEmpty
                        ? null
                        : MapBounds.around([for (final s in blue) ...[s.a, s.b]]),
                    focusPadding: 24,
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    ExpoGoSpacing.screen,
                    ExpoGoSpacing.lg,
                    ExpoGoSpacing.screen,
                    ExpoGoSpacing.md,
                  ),
                  children: [
                    Text(
                      'O que está fechado na ${widget.via}?',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: ExpoGoSpacing.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _ChoiceCard(
                            key: const Key('bloqueio-inteira'),
                            compact: true,
                            selected: !_stretch,
                            icon: Icons.block_rounded,
                            title: 'A via toda',
                            subtitle: 'Mais seguro',
                            onTap: () => setState(() => _stretch = false),
                          ),
                        ),
                        const SizedBox(width: ExpoGoSpacing.md),
                        Expanded(
                          child: Opacity(
                            opacity: canStretch ? 1 : 0.5,
                            child: _ChoiceCard(
                              key: const Key('bloqueio-trecho'),
                              compact: true,
                              selected: _stretch,
                              icon: Icons.linear_scale_rounded,
                              title: 'Só um pedaço',
                              subtitle: 'Entre dois cruzamentos',
                              onTap: canStretch
                                  ? () => setState(() => _stretch = true)
                                  : () {},
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: ExpoGoSpacing.md),
                    if (!_stretch)
                      Text(
                        'A rota não vai usar nenhuma parte da ${widget.via}. '
                        'Atravessá-la num cruzamento continua possível.',
                        style: theme.textTheme.bodySmall,
                      )
                    else ...[
                      Text(
                        'Toque no cruzamento onde o trecho fechado começa e '
                        'depois onde ele termina.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: ExpoGoSpacing.sm),
                      Wrap(
                        spacing: ExpoGoSpacing.sm,
                        runSpacing: ExpoGoSpacing.xs,
                        children: [
                          for (final c in widget.crossings)
                            ChoiceChip(
                              key: Key('trecho-${c.nodeId}'),
                              label: Text(_otherVia(c)),
                              avatar: c == _from
                                  ? const Text('1')
                                  : c == _to
                                  ? const Text('2')
                                  : null,
                              selected: c == _from || c == _to,
                              showCheckmark: false,
                              onSelected: (_) => _tapCrossing(c),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: ExpoGoSpacing.md),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const Key('bloqueio-motivo'),
                        onPressed: () =>
                            setState(() => _showReasons = !_showReasons),
                        icon: Icon(_showReasons
                            ? Icons.expand_less_rounded
                            : Icons.add_rounded),
                        label: Text(_reason == null
                            ? 'Adicionar motivo (opcional)'
                            : 'Motivo: ${_reason!.label}'),
                      ),
                    ),
                    if (_showReasons)
                      Wrap(
                        spacing: ExpoGoSpacing.sm,
                        runSpacing: ExpoGoSpacing.xs,
                        children: [
                          for (final r in BlockReason.values)
                            ChoiceChip(
                              label: Text(r.label),
                              selected: _reason == r,
                              onSelected: (on) =>
                                  setState(() => _reason = on ? r : null),
                            ),
                        ],
                      ),
                    const SizedBox(height: ExpoGoSpacing.sm),
                    Text(
                      'Vale só para a sua rota. O mapa da feira não muda.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ExpoGoColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ExpoGoSpacing.screen,
                  0,
                  ExpoGoSpacing.screen,
                  ExpoGoSpacing.md,
                ),
                child: ElevatedButton.icon(
                  key: const Key('bloqueio-confirmar'),
                  onPressed: edges.isEmpty ? null : () => _confirm(edges),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  icon: const Icon(Icons.alt_route_rounded),
                  label: Text(_buttonLabel(edges)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
