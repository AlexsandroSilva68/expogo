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
        ? ' Se você está nessa via, tente bloquear só o trecho fechado.'
        : null,
  );
}

/// Recalcula e conta o resultado ao visitante numa mensagem curta. Sem rota
/// nova, nada muda e a mensagem diz isso.
Future<void> rerouteWithFeedback(
  BuildContext context,
  Future<RecommendedRouteResult?> pending,
  String success, {
  String? noRouteHint,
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
  messenger.showSnackBar(SnackBar(content: Text(text)));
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

  const WhereAmIScreen({
    super.key,
    required this.controller,
    this.title = 'Onde você está agora?',
    this.intro,
  });

  @override
  State<WhereAmIScreen> createState() => _WhereAmIScreenState();
}

class _WhereAmIScreenState extends State<WhereAmIScreen> {
  late final Future<List<Place>> _all = _loadAll();
  String _query = '';
  bool _busy = false;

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

  Widget _shortcut({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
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

  Widget _results(ThemeData theme) {
    return FutureBuilder<List<Place>>(
      future: _all,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final found = [
          for (final p in snap.data!)
            if (matchesAnySearch([p.displayName, p.subtitle, p.locationLabel], _query))
              p,
        ];
        if (found.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(ExpoGoSpacing.xl),
            child: Text(
              'Nada encontrado. Tente o nome do estande ou da rua.',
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
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Estande, rua, avenida ou ponto de interesse',
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: ExpoGoSpacing.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 18,
                        color: ExpoGoColors.primary,
                      ),
                      const SizedBox(width: ExpoGoSpacing.xs),
                      Expanded(
                        child: Text(
                          'Dica: procure o nome do estande que está à sua '
                          'frente ou a placa da rua ou avenida mais próxima.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: _query.trim().isNotEmpty
                  ? _results(theme)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                        ExpoGoSpacing.screen,
                        ExpoGoSpacing.lg,
                        ExpoGoSpacing.screen,
                        ExpoGoSpacing.lg,
                      ),
                      children: [
                        Text(
                          'Ou escolha por',
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: ExpoGoColors.primaryDark),
                        ),
                        _shortcut(
                          key: const Key('onde-estou-rua-avenida'),
                          icon: Icons.signpost_outlined,
                          title: 'Ruas e avenidas',
                          subtitle: 'A rua ou avenida e depois o cruzamento',
                          onTap: _byStreet,
                        ),
                        _shortcut(
                          key: const Key('onde-estou-expositores'),
                          icon: Icons.storefront_outlined,
                          title: 'Expositores',
                          subtitle: 'O estande que você vê e o lado em que está',
                          onTap: _byExpositor,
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

/// "Qual rua ou avenida está bloqueada?" — primeiro as vias que ainda
/// estão na rota, depois a lista completa (rua ou avenida). Devolve o
/// [BlockedPassage] confirmado em [BlockedPassageScreen].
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
    return Scaffold(
      appBar: AppBar(title: const Text('Qual via está bloqueada?')),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (routeVias.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ExpoGoSpacing.screen,
                  ExpoGoSpacing.md,
                  ExpoGoSpacing.screen,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Na sua rota',
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: ExpoGoColors.primaryDark)),
                    const SizedBox(height: ExpoGoSpacing.xs),
                    Wrap(
                      spacing: ExpoGoSpacing.sm,
                      runSpacing: ExpoGoSpacing.xs,
                      children: [
                        for (final v in routeVias)
                          ActionChip(
                            key: Key('via-rota-$v'),
                            avatar: const Icon(Icons.route_rounded, size: 18),
                            label: Text(v),
                            onPressed: () => _openRouteVia(v),
                          ),
                      ],
                    ),
                  ],
                ),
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

/// Confirmação do bloqueio: a via aparece em vermelho no mapa; o visitante
/// escolhe entre **a via inteira** (padrão, o mais seguro) e **só um
/// trecho** (entre dois cruzamentos), e pode dizer o motivo.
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

  String _otherVia(Crossing c) => c.rua == widget.via ? c.avenida : c.rua;

  Set<String> get _edges {
    final graph = widget.controller.graph;
    if (graph == null) return const {};
    if (!_stretch) return edgesOfVia(graph, widget.via);
    final from = _from, to = _to;
    if (from == null || to == null) return const {};
    return edgesOfViaStretch(graph, widget.via, from.nodeId, to.nodeId);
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

  Widget _crossingField(String label, Crossing? value, ValueChanged<Crossing?> onChanged) {
    return DropdownButtonFormField<Crossing>(
      key: Key('trecho-$label'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final c in widget.crossings)
          DropdownMenuItem(value: c, child: Text(_otherVia(c))),
      ],
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final graph = widget.controller.graph;
    final frame = widget.controller.mapFrame;
    final edges = _edges;
    final segments = graph == null || frame == null
        ? const <MapSegment>[]
        : edgeSegmentsOf(graph, frame, edges);
    final canStretch = widget.crossings.length >= 2;
    final stretchInvalid = _stretch && _from != null && _to != null && edges.isEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(widget.via)),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (frame != null)
              SizedBox(
                height: 220,
                child: ExpoMapView(
                  key: const Key('bloqueio-mapa'),
                  frame: frame,
                  plan: resolveMapPlan(widget.mapPlan, widget.controller),
                  blockedSegments: segments,
                  focus: segments.isEmpty
                      ? null
                      : MapBounds.around([for (final s in segments) ...[s.a, s.b]]),
                  focusPadding: 32,
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(ExpoGoSpacing.screen),
                children: [
                  Text('O que está fechado?', style: theme.textTheme.titleMedium),
                  const SizedBox(height: ExpoGoSpacing.sm),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(
                        value: false,
                        label: Text('Via inteira', key: Key('bloqueio-inteira')),
                      ),
                      ButtonSegment(
                        value: true,
                        enabled: canStretch,
                        label: const Text('Só um trecho', key: Key('bloqueio-trecho')),
                      ),
                    ],
                    selected: {_stretch},
                    onSelectionChanged: (s) => setState(() => _stretch = s.first),
                  ),
                  const SizedBox(height: ExpoGoSpacing.sm),
                  Text(
                    _stretch
                        ? 'Escolha os dois cruzamentos entre os quais a via está fechada.'
                        : 'A rota não usa nenhuma parte da ${widget.via}; atravessá-la '
                              'num cruzamento continua possível.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (_stretch) ...[
                    const SizedBox(height: ExpoGoSpacing.md),
                    _crossingField('Entre', _from, (c) => setState(() => _from = c)),
                    const SizedBox(height: ExpoGoSpacing.sm),
                    _crossingField('e', _to, (c) => setState(() => _to = c)),
                    if (stretchInvalid)
                      Padding(
                        padding: const EdgeInsets.only(top: ExpoGoSpacing.sm),
                        child: Text(
                          'Escolha dois cruzamentos diferentes desta via.',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: ExpoGoColors.error),
                        ),
                      ),
                  ],
                  const SizedBox(height: ExpoGoSpacing.lg),
                  Text('Motivo (opcional)', style: theme.textTheme.titleMedium),
                  const SizedBox(height: ExpoGoSpacing.sm),
                  Wrap(
                    spacing: ExpoGoSpacing.sm,
                    runSpacing: ExpoGoSpacing.xs,
                    children: [
                      for (final r in BlockReason.values)
                        ChoiceChip(
                          label: Text(r.label),
                          selected: _reason == r,
                          onSelected: (on) => setState(() => _reason = on ? r : null),
                        ),
                    ],
                  ),
                  const SizedBox(height: ExpoGoSpacing.sm),
                  Text(
                    'Vale só para a sua rota. O mapa da feira não muda.',
                    style: theme.textTheme.bodySmall,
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
                style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                icon: const Icon(Icons.alt_route_rounded),
                label: const Text('Evitar e refazer a rota'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
