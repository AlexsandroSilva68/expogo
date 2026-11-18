import 'package:flutter/material.dart';

import '../place_selection/crossing_picker.dart';
import '../place_selection/searchable_picker.dart';
import '../common/search_shortcuts.dart';
import '../common/voice_search_button.dart';
import '../../data/voice/voice_input.dart';
import '../../domain/catalog/spoken_place_query.dart';
import '../../app/navigation_session_controller.dart';
import '../../app/recommended_route.dart';
import '../../app/route_request_status.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/catalog/expositor_approach_point.dart';
import '../../domain/catalog/place.dart';
import '../../domain/catalog/place_search.dart';
import '../../domain/map/map_diagnostics.dart';
import '../../domain/map/map_frame.dart';
import '../../domain/map/route_map_geometry.dart';
import '../route/checkpoint_navigation_screen.dart';
import '../route/recommended_route_screen.dart';
import 'expo_map_view.dart';
import 'map_assets.dart';

/// Nome da rota do planejamento no mapa — o pedido de rota que parte de
/// um destino já escolhido ("Criar rota até aqui") continua por aqui.
const String routePlanningRouteName = '/planejar-rota';

/// Abre o mapa em modo de planejamento, com o destino já escolhido no
/// [controller]. Tela cheia, na pilha raiz (como o mapa e a rota).
Future<void> openRoutePlanningMap(
  BuildContext context,
  NavigationSessionController controller,
) => Navigator.of(context, rootNavigator: true).push(
  routePlanningRoute(controller),
);

/// A rota do planejamento, para quem já tem o navegador em mãos.
Route<void> routePlanningRoute(NavigationSessionController controller) =>
    MaterialPageRoute(
      settings: const RouteSettings(name: routePlanningRouteName),
      builder: (_) => RoutePlanningMapScreen(controller: controller),
    );

/// Campo do planejamento em edição.
enum _Field { origin, destination }

/// Planejamento de rota sobre o mapa, no estilo dos apps de navegação:
/// uma caixa com **origem** ("Seu local") e **destino** sobre a planta.
///
/// Só apresentação e escolha — nada de roteamento aqui:
///
/// - origem e destino passam por `selectOrigin`/`selectDestination` do
///   [NavigationSessionController], com as mesmas regras de antes: um
///   expositor como origem pede o **lado** (CLAUDE.md §9), POI sem nó
///   roteável é recusado, nenhum lugar é inventado;
/// - com os dois escolhidos, a rota vem de `calculateRoute()` (o mesmo
///   roteador A*/multicritério) e é desenhada na planta, com as
///   instruções já redigidas e o "Iniciar navegação" de sempre.
///
/// "Seu local" é a posição **informada** pelo visitante: não há GPS,
/// câmera nem sensor, e nada é posicionado sozinho (CLAUDE.md §11.1).
class RoutePlanningMapScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Planta do mapa: a do pacote ([kPackagePlan]). Testes injetam outra, ou
  /// `null`.
  final ImageProvider? mapPlan;

  /// Lugares pesquisáveis (expositores, cruzamentos e POIs). Por padrão o
  /// catálogo real, como na busca da Home; testes injetam uma lista.
  final Future<List<Place>> Function()? loadPlaces;

  /// Lados (pontos próprios) de um expositor escolhido como origem. Por
  /// padrão `PlaceCatalog.approachPointsOfExpositor`.
  final Future<List<ExpositorApproachPoint>> Function(Place expositor)?
  loadSides;

  /// Microfone da busca. Por padrão o reconhecimento do aparelho; testes
  /// injetam outro.
  final VoiceInput? voiceInput;

  const RoutePlanningMapScreen({
    super.key,
    required this.controller,
    this.mapPlan = kPackagePlan,
    this.loadPlaces,
    this.loadSides,
    this.voiceInput,
  });

  @override
  State<RoutePlanningMapScreen> createState() => _RoutePlanningMapScreenState();
}

class _RoutePlanningMapScreenState extends State<RoutePlanningMapScreen> {
  final ExpoMapController _map = ExpoMapController();
  final TextEditingController _query = TextEditingController();
  final FocusNode _queryFocus = FocusNode();

  MapFrame? _frame;
  List<MapSegment> _corridors = const [];

  /// `false` depois de "Cancelar": a caixa sai e o mapa volta ao normal.
  bool _planning = true;
  _Field? _editing;

  /// O texto do campo veio do microfone: a busca usa a associação da fala
  /// (`matchSpokenPlaces`). Volta a `false` quando o visitante digita.
  bool _spoken = false;

  Future<List<Place>>? _places;

  /// Uma escolha por vez (seleção assíncrona no controller).
  bool _busy = false;

  /// Aviso local, sem rota calculada (ex.: origem igual ao destino).
  String? _notice;

  RecommendedRouteFound? _projectedRoute;
  RouteMapGeometry? _geometry;
  RouteMarkers? _markers;

  /// Camada do traçado dos corredores por cima da planta.
  bool _showCorridors = false;

  NavigationSessionController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    final graph = _controller.graph;
    final frame = _controller.mapFrame;
    if (graph != null && frame != null) {
      _frame = frame;
      _corridors = MapDiagnostics.corridors(graph, frame);
    }
    // Entrou com origem e destino já prontos (ex.: voltando da navegação):
    // a rota existente é mantida; só calcula se ainda não há nenhuma.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _calculateIfReady();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  // ======================================================================
  // Escolhas
  // ======================================================================

  Future<List<Place>> _loadPlaces() async {
    final catalog = _controller.placeCatalog;
    if (catalog == null) throw StateError('catálogo indisponível');
    return [
      ...await catalog.listExpositores(),
      for (final lista in (await catalog.crossingsByRua()).values)
        for (final c in lista) c.asOriginPlace,
      ...await catalog.listPoiDestinations(),
    ];
  }

  void _edit(_Field field) {
    setState(() {
      _editing = field;
      _places ??= (widget.loadPlaces ?? _loadPlaces)();
      _query.clear();
      _spoken = false;
    });
    _queryFocus.requestFocus();
  }

  void _closeEditor() {
    _queryFocus.unfocus();
    setState(() {
      _editing = null;
      _query.clear();
      _spoken = false;
    });
  }

  Future<void> _pick(Place place) async {
    final field = _editing;
    if (field == null || _busy) return;
    _busy = true;
    try {
      if (field == _Field.origin) {
        final origin = await _asOrigin(place);
        if (origin == null || !mounted) return;
        _closeEditor();
        await _apply(() => _controller.selectOrigin(origin));
      } else {
        _closeEditor();
        await _apply(() => _controller.selectDestination(place));
      }
    } finally {
      _busy = false;
    }
  }

  /// "Rua e avenida": a escolha em duas etapas; o cruzamento segue como o
  /// lugar escolhido do campo em edição.
  Future<void> _byStreet() async {
    final catalog = _controller.placeCatalog;
    if (catalog == null || _editing == null) return;
    _queryFocus.unfocus();
    final crossing = await pickCrossing(context, load: catalog.crossingsByRua);
    if (crossing != null && mounted) await _pick(crossing.asOriginPlace);
  }

  /// "Expositores": a lista dos estandes; como origem, o lado é perguntado
  /// em seguida (em [_pick]).
  Future<void> _byExpositor() async {
    final catalog = _controller.placeCatalog;
    if (catalog == null || _editing == null) return;
    _queryFocus.unfocus();
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (pickerContext) => Scaffold(
          appBar: AppBar(
            title: Text(_editing == _Field.origin
                ? 'Qual estande você vê?'
                : 'Para qual estande você vai?'),
          ),
          body: SafeArea(
            child: SearchablePicker<Place>(
              load: catalog.listExpositores,
              searchHint: 'Nome do estande',
              emptyText: 'Nenhum estande encontrado.',
              titleOf: (p) => p.displayName,
              subtitleOf: (p) => p.subtitle,
              iconOf: (_) => Icons.storefront_outlined,
              onSelect: (p) async => Navigator.of(pickerContext).pop(p),
            ),
          ),
        ),
      ),
    );
    if (place != null && mounted) await _pick(place);
  }

  /// Texto vindo do microfone: entra no campo e a busca passa a associar a
  /// fala à base.
  void _onSpoken(String text, bool isFinal) {
    if (_editing == null) return;
    _query.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _spoken = true);
  }

  /// Um expositor não é um ponto: como origem, pede o lado (CLAUDE.md §9).
  Future<Place?> _asOrigin(Place place) async {
    if (place.type != PlaceType.expositor) return place;
    return _askSide(place);
  }

  /// Aplica uma escolha e, com origem e destino válidos, calcula a rota.
  Future<void> _apply(Future<void> Function() select) async {
    setState(() => _notice = null);
    try {
      await select();
    } on PlaceNotRoutableException {
      _showMessage('Este local ainda não está disponível para navegação.');
      return;
    } catch (_) {
      _showMessage('Não foi possível usar este local. Tente novamente.');
      return;
    }
    if (mounted) _calculateIfReady();
  }

  void _calculateIfReady() {
    final origin = _controller.origin;
    final destination = _controller.destination;
    if (origin == null || destination == null) return;
    if (origin.id == destination.id) {
      setState(
        () => _notice =
            'A origem e o destino são o mesmo local. Escolha outro ponto.',
      );
      return;
    }
    if (_controller.routeStatus == RouteRequestStatus.idle) {
      _controller.calculateRoute();
    }
  }

  /// Inverte origem e destino. O destino que vira origem precisa ser um
  /// ponto: se for expositor, o lado é perguntado antes de mexer em nada.
  Future<void> _swap() async {
    final origin = _controller.origin;
    final destination = _controller.destination;
    if (origin == null || destination == null || _busy) return;
    _busy = true;
    try {
      final newOrigin = await _asOrigin(destination);
      if (newOrigin == null || !mounted) return;
      await _apply(() async {
        await _controller.selectDestination(origin);
        await _controller.selectOrigin(newOrigin);
      });
    } finally {
      _busy = false;
    }
  }

  /// "Cancelar": encerra o planejamento e deixa o mapa no estado normal.
  void _cancelPlanning() {
    _queryFocus.unfocus();
    _controller.finishNavigation();
    setState(() {
      _planning = false;
      _editing = null;
      _notice = null;
    });
  }

  Future<Place?> _askSide(Place expositor) {
    final load =
        widget.loadSides ??
        (Place e) async {
          final catalog = _controller.placeCatalog;
          if (catalog == null) return const <ExpositorApproachPoint>[];
          return catalog.approachPointsOfExpositor(e.technicalId);
        };
    return showModalBottomSheet<Place>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => _SideSheet(
        expositor: expositor,
        points: load(expositor),
      ),
    );
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _startNavigation() {
    _controller.startNavigation();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CheckpointNavigationScreen(controller: _controller),
      ),
    );
  }

  // ======================================================================
  // Mapa
  // ======================================================================

  /// Projeta a rota pronta uma vez por rota e reenquadra o mapa nela.
  void _projectRoute(RecommendedRouteFound? route) {
    if (identical(route, _projectedRoute)) return;
    _projectedRoute = route;
    final frame = _frame;
    if (route == null || frame == null) {
      _geometry = null;
      _markers = null;
      return;
    }
    _geometry = RouteMapGeometry.fromPlan(route.plan, frame);
    _markers = RouteMarkers(checkpoints: routeCheckpointPoints(route, frame));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _map.fit();
    });
  }

  Widget _mapArea() {
    final frame = _frame;
    if (frame == null) {
      return const _Centered(
        'O mapa fica disponível depois que a base da feira termina de '
        'carregar.',
      );
    }
    final geometry = _planning ? _geometry : null;
    final map = ExpoMapView(
      key: const Key('planejar-mapa'),
      frame: frame,
      plan: resolveMapPlan(widget.mapPlan, _controller),
      fallbackCorridors: _corridors,
      route: geometry,
      routeMarkers: geometry == null ? null : _markers,
      focus: geometry?.bounds,
      focusPadding: 28,
      controller: _map,
      showCorridorsOverPlan: _showCorridors,
      // Botões redondos no canto **superior** direito da área do mapa (o
      // padrão da rota recomendada e da navegação): visíveis antes e depois
      // da rota, sem o painel de baixo cobri-los. Pinça e arraste seguem.
      roundActions: [
        MapRoundAction(
          key: const Key('planejar-mapa-camadas'),
          icon: Icons.layers_rounded,
          tooltip: _showCorridors
              ? 'Ocultar o traçado dos corredores'
              : 'Mostrar o traçado dos corredores',
          onPressed: () => setState(() => _showCorridors = !_showCorridors),
        ),
        if (geometry != null)
          MapRoundAction(
            key: const Key('planejar-mapa-destino'),
            icon: Icons.location_on_outlined,
            tooltip: 'Centralizar no destino',
            onPressed: () => _map.focusOn(geometry.destination),
          ),
        MapRoundAction(
          key: const Key('planejar-mapa-enquadrar'),
          icon: Icons.fit_screen_rounded,
          tooltip: geometry == null ? 'Enquadrar a planta' : 'Enquadrar a rota',
          onPressed: _map.fit,
        ),
      ],
    );
    if (_editing == null) return map;
    // Com a busca aberta, um **toque** no mapa fecha a busca. Arraste e
    // pinça vencem a disputa de gestos (o toque é cancelado), então mover
    // o mapa não fecha nada.
    return GestureDetector(
      key: const Key('planejar-mapa-toque'),
      onTap: _closeEditor,
      child: map,
    );
  }

  // ======================================================================
  // Construção
  // ======================================================================

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Com a busca aberta, o voltar só fecha a busca.
      canPop: _editing == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_editing != null) _closeEditor();
          return;
        }
        // Saiu do planejamento sem iniciar a navegação: a seleção não fica
        // pendurada no controller (outro fluxo pularia etapas com ela).
        if (_planning && _controller.checkpointSession == null) {
          _controller.finishNavigation();
        }
      },
      child: Scaffold(
        // O teclado não espreme o mapa; a lista de resultados é que recua.
        resizeToAvoidBottomInset: false,
        appBar: _planning ? null : AppBar(title: const Text('Mapa da feira')),
        body: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final route = _controller.routeStatus == RouteRequestStatus.ready
                ? _controller.route
                : null;
            _projectRoute(route);
            if (!_planning) return _mapArea();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SafeArea(bottom: false, child: _box()),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      children: [
                        Positioned.fill(child: _mapArea()),
                        if (_editing != null)
                          Positioned(
                            left: ExpoGoSpacing.sm,
                            right: ExpoGoSpacing.sm,
                            top: ExpoGoSpacing.sm,
                            child: _results(context, constraints.maxHeight),
                          )
                        else
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: _bottomPanel(context),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _box() {
    final origin = _controller.origin;
    final destination = _controller.destination;
    final canSwap = origin != null && destination != null && !_busy;
    return Material(
      key: const Key('planejar-caixa'),
      color: ExpoGoColors.surface,
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.xs),
        child: Row(
          children: [
            const BackButton(),
            const _EndpointMarkers(),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _fieldRow(
                    field: _Field.origin,
                    key: const Key('planejar-origem'),
                    place: origin,
                    placeholder: 'Seu local',
                  ),
                  const SizedBox(height: ExpoGoSpacing.xs),
                  _fieldRow(
                    field: _Field.destination,
                    key: const Key('planejar-destino'),
                    place: destination,
                    placeholder: 'Escolha o destino',
                  ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const Key('planejar-cancelar'),
                  tooltip: 'Cancelar rota',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _cancelPlanning,
                ),
                IconButton(
                  key: const Key('planejar-inverter'),
                  tooltip: 'Inverter origem e destino',
                  icon: const Icon(Icons.swap_vert_rounded),
                  onPressed: canSwap ? _swap : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldRow({
    required _Field field,
    required Key key,
    required Place? place,
    required String placeholder,
  }) {
    final theme = Theme.of(context);
    final editing = _editing == field;
    // Estilo da busca da Home: cinza-claro, arredondado e sem contorno. O
    // foco aparece como fundo branco com sombra leve, mais o cursor — sem o
    // contorno azul do tema.
    final decoration = BoxDecoration(
      color: editing ? ExpoGoColors.surface : ExpoGoColors.background,
      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      boxShadow: editing
          ? const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 6,
                offset: Offset(0, 1),
              ),
            ]
          : null,
    );
    const height = 42.0;
    const padding = EdgeInsets.symmetric(horizontal: ExpoGoSpacing.md);
    final label = field == _Field.origin ? 'Origem' : 'Destino';
    final text = place == null ? placeholder : _endpointText(place);
    if (editing) {
      return Semantics(
        label: 'Editando $label',
        child: Container(
          key: key,
          height: height,
          decoration: decoration,
          padding: padding,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Expanded(child: TextField(
            key: Key('${(key as ValueKey<String>).value}-campo'),
            controller: _query,
            focusNode: _queryFocus,
            autofocus: true,
            textInputAction: TextInputAction.search,
            style: const TextStyle(
              color: ExpoGoColors.textPrimary,
              fontSize: 15,
            ),
            // Todas as bordas explícitas, como na Home: `collapsed` só zera
            // `border`, e o tema preencheria `focusedBorder` (azul).
            decoration: InputDecoration(
              isCollapsed: true,
              hintText: field == _Field.origin
                  ? 'Onde você está? Busque um local'
                  : 'Para onde você vai? Busque um local',
              hintStyle: theme.textTheme.bodyMedium?.copyWith(
                color: ExpoGoColors.textSecondary,
              ),
              filled: false,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
            ),
            onChanged: (_) => setState(() => _spoken = false),
          )),
              VoiceSearchButton(
                key: Key('${key.value}-voz'),
                voiceInput: widget.voiceInput,
                onStart: _queryFocus.unfocus,
                onText: _onSpoken,
              ),
            ],
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      label: '$label: $text',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          onTap: () => _edit(field),
          child: Ink(
            height: height,
            decoration: decoration,
            padding: padding,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: place == null
                    ? theme.textTheme.bodyMedium?.copyWith(
                        color: ExpoGoColors.textSecondary,
                      )
                    : theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Nome amigável, com o lado/referência quando o lugar tem (ex.: "ZEEK ·
  /// Avenida Q"). Nunca um id técnico.
  static String _endpointText(Place place) {
    final detail = place.type == PlaceType.referencePoint
        ? place.subtitle
        : null;
    return detail == null
        ? place.displayName
        : '${place.displayName} · $detail';
  }

  /// Cartão de resultados sobre o mapa, só quando há texto digitado. A
  /// altura acompanha os resultados e nunca passa do espaço acima do
  /// teclado — o mapa continua visível no resto.
  Widget _results(BuildContext context, double areaHeight) {
    if (_query.text.trim().isEmpty) {
      // Campo aberto e vazio: a dica do que digitar e os dois atalhos, com
      // título para não parecerem resultado de busca.
      if (_editing == null) return const SizedBox.shrink();
      return Material(
        key: const Key('planejar-atalhos'),
        color: ExpoGoColors.surface,
        elevation: 6,
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        clipBehavior: Clip.antiAlias,
        child: SearchShortcuts(
          hint: _editing == _Field.origin
              ? 'Digite ou fale o nome do estande à sua frente, uma rua ou um '
                    'ponto de interesse.'
              : 'Digite ou fale o nome do estande, da rua ou do ponto de '
                    'interesse para onde você vai.',
          onStreets: _byStreet,
          onExpositores: _byExpositor,
          expositorSubtitle: _editing == _Field.origin
              ? 'O estande que você vê e o lado em que está'
              : 'A lista de estandes da feira',
        ),
      );
    }
    // A área do mapa vai até o fim da tela (o teclado não a encolhe), então
    // o teclado cobre a parte de baixo dela.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = (areaHeight - keyboard - 2 * ExpoGoSpacing.sm).clamp(
      56.0,
      areaHeight,
    );
    return Material(
      key: const Key('planejar-resultados'),
      color: ExpoGoColors.surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: FutureBuilder<List<Place>>(
          future: _places,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator(minHeight: 2);
            }
            if (snapshot.hasError) {
              return const _CardText(
                'Não foi possível carregar os locais da feira.',
              );
            }
            final results = _spoken
                ? matchSpokenPlaces(snapshot.data!, _query.text, limit: 60)
                : searchPlaces(snapshot.data!, _query.text, limit: 60);
            if (results.isEmpty) {
              return const _CardText('Nenhum local encontrado.');
            }
            return ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: results.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final place = results[index];
                return ListTile(
                  key: Key('planejar-resultado-${place.id}'),
                  dense: true,
                  leading: Icon(_iconOf(place.type)),
                  title: Text(
                    place.displayName,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: place.locationLabel == null
                      ? null
                      : Text(place.locationLabel!),
                  onTap: () => _pick(place),
                );
              },
            );
          },
        ),
      ),
    );
  }

  static IconData _iconOf(PlaceType type) => switch (type) {
    PlaceType.expositor => Icons.storefront_outlined,
    PlaceType.crossing => Icons.signpost_outlined,
    PlaceType.referencePoint => Icons.place_outlined,
    PlaceType.wc => Icons.wc_rounded,
    PlaceType.poi => Icons.room_service_outlined,
  };

  Widget _bottomPanel(BuildContext context) {
    final controller = _controller;
    final Widget content;
    if (controller.destination == null) {
      content = const _PanelText('Escolha o destino da rota.');
    } else if (controller.origin == null) {
      content = const _PanelText(
        'Toque em “Seu local” e informe onde você está na feira.',
      );
    } else if (_notice != null) {
      content = _PanelText(_notice!);
    } else {
      content = switch (controller.routeStatus) {
        RouteRequestStatus.idle ||
        RouteRequestStatus.calculating => const Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: ExpoGoSpacing.md),
            Text('Calculando a rota…'),
          ],
        ),
        RouteRequestStatus.ready => _RouteSummary(
          route: controller.route!,
          onStartNavigation: _startNavigation,
          onFinish: _cancelPlanning,
        ),
        RouteRequestStatus.unavailable => _PanelText(
          _unavailableMessage(controller.routeUnavailableReason),
        ),
        RouteRequestStatus.error => Row(
          children: [
            const Expanded(child: Text('Não foi possível calcular a rota.')),
            TextButton(
              onPressed: controller.calculateRoute,
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      };
    }
    return Material(
      key: const Key('planejar-painel'),
      color: ExpoGoColors.surface,
      elevation: 8,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(ExpoGoRadius.lg),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.42,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.screen,
              ExpoGoSpacing.md,
              ExpoGoSpacing.screen,
              ExpoGoSpacing.md,
            ),
            child: content,
          ),
        ),
      ),
    );
  }

  /// Mesmos textos da rota recomendada — motivo categórico, nunca o
  /// `reason` interno do roteador nem id técnico.
  static String _unavailableMessage(RecommendedRouteUnavailableReason? reason) {
    return switch (reason) {
      RecommendedRouteUnavailableReason.destinationNotRoutable =>
        'Este local ainda não está disponível para navegação.',
      RecommendedRouteUnavailableReason.noRouteFound =>
        'Não encontramos um caminho entre esses dois pontos.',
      RecommendedRouteUnavailableReason.originNotInGraph =>
        'Não foi possível usar esse ponto de partida.',
      null => 'Não foi possível calcular a rota.',
    };
  }
}

/// Ponto de partida (círculo) ligado ao destino (pino), à esquerda dos
/// campos — como nos apps de navegação.
class _EndpointMarkers extends StatelessWidget {
  const _EndpointMarkers();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: RouteOverlayPainter.originColor, width: 3),
          ),
        ),
        for (var i = 0; i < 3; i++)
          Container(
            width: 3,
            height: 3,
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: const BoxDecoration(
              color: ExpoGoColors.textSecondary,
              shape: BoxShape.circle,
            ),
          ),
        const Icon(
          Icons.location_on_rounded,
          size: 18,
          color: RouteOverlayPainter.destinationColor,
        ),
      ],
    );
  }
}

/// Rota pronta: etapas (as instruções já redigidas) e a ação principal.
class _RouteSummary extends StatelessWidget {
  final RecommendedRouteFound route;
  final VoidCallback onStartNavigation;
  final VoidCallback onFinish;

  const _RouteSummary({
    required this.route,
    required this.onStartNavigation,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (route.arrivesWithoutMoving) {
      // Custo zero: não se inventa deslocamento nem etapa.
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PanelText('Você já está no destino.'),
          const SizedBox(height: ExpoGoSpacing.md),
          OutlinedButton(
            key: const Key('planejar-encerrar'),
            onPressed: onFinish,
            child: const Text('Encerrar'),
          ),
        ],
      );
    }
    final steps = route.instructionTexts;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Progresso por etapa, nunca distância ou tempo (CLAUDE.md §7.1/§14).
        Text(
          steps.length == 1 ? '1 etapa' : '${steps.length} etapas',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.xs),
        Flexible(
          child: ListView.builder(
            key: const Key('planejar-etapas'),
            shrinkWrap: true,
            itemCount: steps.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${i + 1}.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(steps[i], style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.sm),
        ElevatedButton.icon(
          key: const Key('planejar-iniciar'),
          onPressed: onStartNavigation,
          icon: const Icon(Icons.navigation_rounded),
          label: const Text('Iniciar navegação'),
        ),
      ],
    );
  }
}

/// Escolha do lado do expositor usado como origem — os pontos **próprios**
/// dele (`approachPointsOfExpositor`), como em "Por qual lado você está?".
class _SideSheet extends StatelessWidget {
  final Place expositor;
  final Future<List<ExpositorApproachPoint>> points;

  const _SideSheet({required this.expositor, required this.points});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Por qual lado você está?',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(expositor.displayName, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
            Flexible(
              child: FutureBuilder<List<ExpositorApproachPoint>>(
                future: points,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(ExpoGoSpacing.xl),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final list = snapshot.data ?? const [];
                  if (snapshot.hasError || list.isEmpty) {
                    return const _Centered(
                      'Este expositor ainda não tem pontos de referência '
                      'cadastrados.',
                    );
                  }
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      for (final point in list)
                        ListTile(
                          key: Key('planejar-lado-${point.nodeId}'),
                          leading: const Icon(Icons.place_outlined),
                          title: Text(point.label),
                          onTap: () => Navigator.of(context).pop(
                            point.asOriginPlace(expositor.displayName),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PanelText extends StatelessWidget {
  final String text;

  const _PanelText(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodyMedium);
}

class _CardText extends StatelessWidget {
  final String text;

  const _CardText(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(ExpoGoSpacing.lg),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: ExpoGoColors.textSecondary,
        ),
      ),
    );
  }
}

class _Centered extends StatelessWidget {
  final String text;

  const _Centered(this.text);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: ExpoGoColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
