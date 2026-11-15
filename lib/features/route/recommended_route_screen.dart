import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../app/recommended_route.dart';
import '../../app/route_request_status.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/catalog/place.dart';
import '../../domain/graph/navigable_graph.dart';
import '../../domain/map/map_diagnostics.dart';
import '../../domain/map/map_frame.dart';
import '../../domain/map/route_map_geometry.dart';
import '../map/expo_map_view.dart';
import '../map/map_assets.dart';
import '../shell/app_shell.dart';
import 'checkpoint_navigation_screen.dart';
import 'trip_exit.dart';

/// "Rota recomendada" — última tela antes de começar a andar.
///
/// Desde a Fase 4.6A.1 ela tem duas responsabilidades de **apresentação**,
/// que antes estavam espalhadas em duas telas:
///
/// 1. confirmar visualmente a viagem escolhida (origem e destino);
/// 2. mostrar a rota calculada.
///
/// A `TripSummaryScreen` saiu do fluxo por isso: ela mostrava origem e
/// destino num passo separado e pedia "Continuar", e esta tela repetia as
/// mesmas duas linhas em seguida. Uma tela só, com a mesma informação e o
/// resultado junto, é menos toque e menos redundância.
///
/// A tela **não** calcula nada: pede o cálculo ao
/// `NavigationSessionController` e renderiza o estado. A semântica do
/// roteador é intocada — nada aqui recalcula `Dmin`, tolerância, mudanças
/// de via ou esquerda/direita.
///
/// Desde o M3.2 a rota aparece **desenhada na planta**: a linha é o
/// `RoutePlan` projetado (`RouteMapGeometry`), enquadrado ao abrir. O mapa
/// só desenha — não recalcula nem escolhe caminho.
///
/// Não há distância nem tempo: `weight` é custo geométrico relativo, nunca
/// metro (CLAUDE.md §7.1). Câmera e sensores continuam fora.
class RecommendedRouteScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Sempre `true` em produção: entrar na tela é o que dispara o cálculo
  /// real. `false` existe para testes de widget que precisam controlar o
  /// momento do disparo — mesmo papel de `AppBootScreen.autoInitialize`.
  final bool autoCalculate;

  /// O que fazer depois de encerrar a viagem no caso de custo zero, já com
  /// o estado limpo pelo controller. Por padrão volta à Home removendo as
  /// telas da viagem da pilha; testes injetam um espião.
  final void Function(BuildContext context)? onFinished;

  /// Planta do mapa: a do pacote ([kPackagePlan]), com o traçado dos
  /// corredores quando ela falta. Testes injetam outra, ou `null`.
  final ImageProvider? mapPlan;

  const RecommendedRouteScreen({
    super.key,
    required this.controller,
    this.autoCalculate = true,
    this.onFinished,
    this.mapPlan = kPackagePlan,
  });

  @override
  State<RecommendedRouteScreen> createState() => _RecommendedRouteScreenState();
}

class _RecommendedRouteScreenState extends State<RecommendedRouteScreen> {
  @override
  void initState() {
    super.initState();
    if (!widget.autoCalculate) return;

    // Agendado para depois do frame, não chamado aqui direto:
    // `calculateRoute` faz `notifyListeners()` de forma **síncrona** antes
    // do primeiro `await`, e durante a transição a tela anterior
    // (`DestinationSelectionScreen`) ainda está montada observando o mesmo
    // controller. Notificar no meio da construção marcaria aquela árvore
    // para rebuild durante o build — o clássico "setState() or
    // markNeedsBuild() called during build". Adiar um frame resolve sem
    // remover a notificação, que o controller precisa fazer.
    //
    // Dispara uma única vez (callback registrado só no `initState`) e não
    // dispara nada se a tela sair antes do frame terminar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Sem `await`: o estado "calculando" já está na tela desde o
      // primeiro frame.
      widget.controller.calculateRoute();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rota recomendada')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            return switch (controller.routeStatus) {
              RouteRequestStatus.idle ||
              RouteRequestStatus.calculating => const _CalculatingView(),
              RouteRequestStatus.ready => _RouteView(
                route: controller.route!,
                graph: controller.graph,
                frame: controller.mapFrame,
                mapPlan: resolveMapPlan(widget.mapPlan, controller),
                // Custo zero: o visitante já está no destino e nunca terá
                // etapa para confirmar, então o encerramento explícito
                // precisa estar aqui — é a única tela que ele alcança.
                onFinish: () => finishTripAndReturnHome(
                  context,
                  controller,
                  onFinished: widget.onFinished,
                ),
                onStartNavigation: () {
                  // Fora do build (dentro de um handler de toque): o
                  // `notifyListeners()` de `startNavigation` é seguro aqui.
                  controller.startNavigation();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          CheckpointNavigationScreen(controller: controller),
                    ),
                  );
                },
              ),
              RouteRequestStatus.unavailable => _RouteMessageView(
                message: _unavailableMessage(controller.routeUnavailableReason),
                onBack: () => Navigator.of(context).maybePop(),
              ),
              RouteRequestStatus.error => _RouteMessageView(
                message: 'Não foi possível calcular a rota.',
                onBack: () => Navigator.of(context).maybePop(),
                onRetry: controller.calculateRoute,
              ),
            };
          },
        ),
      ),
    );
  }

  /// Texto amigável por motivo categórico — nunca o `reason` interno do
  /// roteador, nem id técnico.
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

class _CalculatingView extends StatelessWidget {
  const _CalculatingView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: ExpoGoSpacing.lg),
          Text('Calculando a rota recomendada…'),
        ],
      ),
    );
  }
}

class _RouteView extends StatefulWidget {
  final RecommendedRouteFound route;

  /// Base carregada e referencial do mapa (quadro do manifesto). Sem eles
  /// a tela mostra só o texto — o mapa nunca é desenhado com coordenadas
  /// incertas.
  final NavigableGraph? graph;
  final MapFrame? frame;
  final ImageProvider? mapPlan;

  /// Inicia a navegação por etapas (Fase 4.5) sobre **esta** rota já
  /// calculada — nada é recalculado ao começar a seguir.
  final VoidCallback onStartNavigation;

  /// Encerra a viagem sem passar pela navegação por etapas. Usado apenas
  /// no caso de custo zero (ver [RecommendedRouteScreen]).
  final VoidCallback onFinish;

  const _RouteView({
    required this.route,
    required this.graph,
    required this.frame,
    required this.mapPlan,
    required this.onStartNavigation,
    required this.onFinish,
  });

  @override
  State<_RouteView> createState() => _RouteViewState();
}

class _RouteViewState extends State<_RouteView> {
  final ExpoMapController _map = ExpoMapController();
  MapFrame? _frame;
  RouteMapGeometry? _geometry;
  RouteMarkers? _markers;
  List<MapSegment> _corridors = const [];
  bool _showCorridors = false;

  @override
  void initState() {
    super.initState();
    _project();
  }

  @override
  void didUpdateWidget(_RouteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route ||
        oldWidget.graph != widget.graph ||
        oldWidget.frame != widget.frame) {
      _project();
    }
  }

  /// Projeta o plano **pronto** na planta. Uma vez por rota, não por build.
  void _project() {
    final graph = widget.graph;
    final frame = widget.frame;
    if (graph == null || frame == null) {
      _frame = null;
      _geometry = null;
      _markers = null;
      _corridors = const [];
      return;
    }
    _frame = frame;
    _geometry = RouteMapGeometry.fromPlan(widget.route.plan, frame);
    _markers = RouteMarkers(
      checkpoints: routeCheckpointPoints(widget.route, frame),
    );
    _corridors = MapDiagnostics.corridors(graph, frame);
  }

  Widget _mapView(MapFrame frame, RouteMapGeometry geometry) => ExpoMapView(
    key: const Key('route-map'),
    frame: frame,
    plan: widget.mapPlan,
    fallbackCorridors: _corridors,
    route: geometry,
    routeMarkers: _markers,
    focus: geometry.bounds,
    // Espaço para os pinos não ficarem cortados quando a origem ou o
    // destino estão na borda do enquadramento.
    focusPadding: 28,
    controller: _map,
    showCorridorsOverPlan: _showCorridors,
    roundActions: [
      MapRoundAction(
        key: const Key('route-map-layers'),
        icon: Icons.layers_rounded,
        tooltip: _showCorridors
            ? 'Ocultar o traçado dos corredores'
            : 'Mostrar o traçado dos corredores',
        onPressed: () => setState(() => _showCorridors = !_showCorridors),
      ),
      MapRoundAction(
        key: const Key('route-map-destination'),
        icon: Icons.location_on_outlined,
        tooltip: 'Centralizar no destino',
        onPressed: () => _map.focusOn(geometry.destination),
      ),
      MapRoundAction(
        key: const Key('route-map-fit'),
        icon: Icons.navigation_outlined,
        tooltip: 'Enquadrar a rota',
        onPressed: _map.fit,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    final geometry = _geometry;
    final hasMap = frame != null && geometry != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final details = _RouteDetails(
          route: widget.route,
          onStartNavigation: widget.onStartNavigation,
          onFinish: widget.onFinish,
        );

        // Tela baixa (aparelho pequeno ou fonte ampliada): topo, mapa em
        // altura fixa e instruções roláveis, com a ação principal sempre
        // fixa embaixo — nada estoura e o mapa nunca some.
        if (hasMap && constraints.maxHeight < 640) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    ExpoGoSpacing.md,
                    ExpoGoSpacing.xs,
                    ExpoGoSpacing.md,
                    ExpoGoSpacing.md,
                  ),
                  children: [
                    _TripHeader(route: widget.route),
                    const SizedBox(height: ExpoGoSpacing.sm),
                    SizedBox(height: 240, child: _mapView(frame, geometry)),
                    const SizedBox(height: ExpoGoSpacing.sm),
                    for (
                      var i = 0;
                      i < widget.route.instructionTexts.length;
                      i++
                    )
                      _InstructionRow(
                        number: i + 1,
                        text: widget.route.instructionTexts[i],
                      ),
                  ],
                ),
              ),
              _PrimaryAction(
                route: widget.route,
                onStartNavigation: widget.onStartNavigation,
                onFinish: widget.onFinish,
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ExpoGoSpacing.md,
                ExpoGoSpacing.xs,
                ExpoGoSpacing.md,
                ExpoGoSpacing.sm,
              ),
              child: _TripHeader(route: widget.route),
            ),
            if (hasMap) Expanded(child: _mapView(frame, geometry)),
            // O mapa é o destaque; o painel ocupa no máximo pouco mais de
            // um terço da tela e rola por dentro quando há muitas etapas.
            if (hasMap)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * 0.42,
                ),
                child: details,
              )
            else
              Expanded(child: details),
          ],
        );
      },
    );
  }
}

/// Pontos físicos de decisão dos checkpoints intermediários, projetados na
/// planta — os pontos brancos da linha.
List<MapPoint> routeCheckpointPoints(
  RecommendedRouteFound route,
  MapFrame frame,
) {
  final checkpoints = route.instructions.checkpoints;
  return [
    for (var i = 1; i < checkpoints.length - 1; i++)
      if (checkpoints[i].decisionPoint != null)
        frame.projectDomain(
          checkpoints[i].decisionPoint!.x,
          checkpoints[i].decisionPoint!.y,
        ),
  ];
}

/// Origem e destino lado a lado, cada um com o "×" para trocar.
class _TripHeader extends StatelessWidget {
  final RecommendedRouteFound route;

  const _TripHeader({required this.route});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _EndpointCard(
                key: const Key('trip-origin'),
                label: 'Origem',
                place: route.origin,
                marker: const _OriginDot(),
                changeTooltip: 'Trocar a origem',
                onChange: () => _changeOrigin(context),
              ),
            ),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: _EndpointCard(
                key: const Key('trip-destination'),
                label: 'Destino',
                place: route.destination,
                marker: const Icon(
                  Icons.location_on_rounded,
                  size: 22,
                  color: RouteOverlayPainter.destinationColor,
                ),
                changeTooltip: 'Trocar o destino',
                onChange: () => _backTo(context, destinationSelectionRouteName),
              ),
            ),
          ],
        ),
        if (!route.arrivesWithoutMoving) ...[
          const SizedBox(height: ExpoGoSpacing.sm),
          _RouteFacts(route: route),
        ],
      ],
    );
  }

  /// Volta à escolha da origem: fecha esta tela e, no app em abas, recua o
  /// fluxo até "De onde você vai começar?".
  static void _changeOrigin(BuildContext context) =>
      _backTo(context, originSelectionRouteName);

  /// Volta à escolha nomeada dentro do fluxo da aba Início; fora do app em
  /// abas, só fecha esta tela.
  static void _backTo(BuildContext context, String routeName) {
    final shell = AppShellScope.maybeOf(context);
    if (shell == null) {
      Navigator.of(context).maybePop();
      return;
    }
    shell.backToSelection(routeName);
  }
}

class _OriginDot extends StatelessWidget {
  const _OriginDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: RouteOverlayPainter.originColor,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2)],
      ),
    );
  }
}

class _EndpointCard extends StatelessWidget {
  final String label;
  final Place place;
  final Widget marker;
  final String changeTooltip;
  final VoidCallback onChange;

  const _EndpointCard({
    super.key,
    required this.label,
    required this.place,
    required this.marker,
    required this.changeTooltip,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Categoria, lado ou localização cadastrada — nunca o código interno.
    final detail = place.subtitle;
    return ExpoGoCard(
      padding: const EdgeInsets.fromLTRB(
        ExpoGoSpacing.md,
        ExpoGoSpacing.sm,
        ExpoGoSpacing.xs,
        ExpoGoSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ExpoGoColors.textSecondary,
                  ),
                ),
              ),
              SizedBox(
                width: 28,
                height: 28,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 16,
                  tooltip: changeTooltip,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: ExpoGoColors.textSecondary,
                  ),
                  onPressed: onChange,
                ),
              ),
            ],
          ),
          Row(
            children: [
              marker,
              const SizedBox(width: ExpoGoSpacing.xs),
              Expanded(
                child: Text(
                  place.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

/// Parte de baixo: as instruções numeradas e a ação principal.
class _RouteDetails extends StatelessWidget {
  final RecommendedRouteFound route;
  final VoidCallback onStartNavigation;
  final VoidCallback onFinish;

  const _RouteDetails({
    required this.route,
    required this.onStartNavigation,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: ExpoGoColors.surface,
      elevation: 8,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(ExpoGoRadius.lg),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                ExpoGoSpacing.screen,
                ExpoGoSpacing.lg,
                ExpoGoSpacing.screen,
                ExpoGoSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: route.arrivesWithoutMoving
                    // Origem e destino no mesmo ponto: rota válida de custo
                    // zero. Não se inventa deslocamento, instrução nem
                    // checkpoint — e não se oferece "Iniciar navegação",
                    // que não teria nenhuma etapa.
                    ? [
                        Row(
                          children: [
                            const Icon(
                              Icons.check_circle_outline_rounded,
                              color: ExpoGoColors.primary,
                            ),
                            const SizedBox(width: ExpoGoSpacing.md),
                            Expanded(
                              child: Text(
                                'Você já está no destino.',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                      ]
                    : [
                        Semantics(
                          header: true,
                          child: Text(
                            'Etapas da rota',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: ExpoGoSpacing.xs),
                        for (var i = 0; i < route.instructionTexts.length; i++)
                          _InstructionRow(
                            number: i + 1,
                            text: route.instructionTexts[i],
                          ),
                      ],
              ),
            ),
          ),
          _PrimaryAction(
            route: route,
            onStartNavigation: onStartNavigation,
            onFinish: onFinish,
          ),
        ],
      ),
    );
  }
}

/// A ação principal: "Iniciar navegação" — ou, no custo zero, "Finalizar
/// navegação" (sem ela esse caso ficava sem saída: a chegada só existe na
/// navegação por etapas, que ele nunca abre).
class _PrimaryAction extends StatelessWidget {
  final RecommendedRouteFound route;
  final VoidCallback onStartNavigation;
  final VoidCallback onFinish;

  const _PrimaryAction({
    required this.route,
    required this.onStartNavigation,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ExpoGoColors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ExpoGoSpacing.screen,
          ExpoGoSpacing.xs,
          ExpoGoSpacing.screen,
          ExpoGoSpacing.md,
        ),
        child: route.arrivesWithoutMoving
            ? ElevatedButton.icon(
                onPressed: onFinish,
                icon: const Icon(Icons.check_rounded, size: 20),
                label: const Text('Finalizar navegação'),
              )
            : ElevatedButton.icon(
                onPressed: onStartNavigation,
                icon: const Icon(Icons.play_arrow_rounded, size: 24),
                label: const Text('Iniciar navegação'),
              ),
      ),
    );
  }
}

/// Os dois cartões de resumo, só com o que a rota realmente diz: quantas
/// vias, quantas mudanças de via, quantas instruções e quantos checkpoints
/// a confirmar. Nada de distância nem tempo (`CLAUDE.md` §7.1, §11.1).
class _RouteFacts extends StatelessWidget {
  final RecommendedRouteFound route;

  const _RouteFacts({required this.route});

  @override
  Widget build(BuildContext context) {
    final steps = route.instructionTexts.length;
    final changes = route.plan.viaChanges;
    final vias = changes + 1;

    return Row(
      children: [
        Expanded(
          child: _Fact(
            icon: Icons.directions_walk_rounded,
            title: vias == 1 ? '1 via' : '$vias vias',
            subtitle: switch (changes) {
              0 => 'sem mudança de via',
              1 => '1 mudança de via',
              _ => '$changes mudanças de via',
            },
          ),
        ),
        const SizedBox(width: ExpoGoSpacing.sm),
        Expanded(
          child: _Fact(
            icon: Icons.alt_route_rounded,
            title: steps == 1 ? '1 instrução' : '$steps instruções',
            subtitle: steps == 1 ? '1 checkpoint' : '$steps checkpoints',
          ),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _Fact({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpoGoCard(
      padding: const EdgeInsets.symmetric(
        horizontal: ExpoGoSpacing.md,
        vertical: ExpoGoSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(icon, color: ExpoGoColors.primary, size: 26),
          const SizedBox(width: ExpoGoSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.labelLarge),
                Text(subtitle, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InstructionRow extends StatelessWidget {
  final int number;
  final String text;

  const _InstructionRow({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: ExpoGoColors.primary,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: theme.textTheme.labelMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: ExpoGoSpacing.md),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: ExpoGoColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteMessageView extends StatelessWidget {
  final String message;
  final VoidCallback onBack;
  final VoidCallback? onRetry;

  const _RouteMessageView({
    required this.message,
    required this.onBack,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.info_outline,
              size: 48,
              color: ExpoGoColors.textSecondary,
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: ExpoGoSpacing.lg),
            if (onRetry != null)
              ElevatedButton(
                onPressed: onRetry,
                child: const Text('Tentar novamente'),
              ),
            TextButton(
              onPressed: onBack,
              child: const Text('Ajustar origem ou destino'),
            ),
          ],
        ),
      ),
    );
  }
}
