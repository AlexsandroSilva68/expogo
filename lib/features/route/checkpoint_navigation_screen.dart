import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/checkpoint_session.dart';
import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../../domain/instructions/route_checkpoint.dart';
import '../../domain/instructions/route_instruction.dart';
import '../../domain/instructions/route_reference.dart';
import '../../domain/instructions/stand_side.dart';
import '../../domain/map/map_diagnostics.dart';
import '../../domain/map/map_frame.dart';
import '../../domain/map/route_map_geometry.dart';
import '../common/store_feedback.dart';
import '../expositores/expositor_details_screen.dart';
import '../map/expo_map_view.dart';
import '../map/map_assets.dart';
import '../shell/app_shell.dart';
import 'instruction_voice.dart';
import 'navigation_help.dart';
import 'navigation_options.dart';
import 'recommended_route_screen.dart' show routeCheckpointPoints;
import 'trip_exit.dart';

/// Navegação por etapas (tela 5) e chegada (tela 6), com progressão
/// confirmada pelo usuário.
///
/// Nada avança sozinho: não há timer, heurística, sensor ou pedômetro
/// decidindo que o visitante chegou a um checkpoint — a posição lógica é o
/// último checkpoint que ele confirmou (`CLAUDE.md` §14). A lógica da
/// sessão (`CheckpointSession`) não muda aqui; só a apresentação.
///
/// ## O que o mapa mostra
///
/// A rota, os checkpoints e um marcador azul **no último checkpoint
/// confirmado** — nunca uma posição detectada. O marcador fica parado até
/// o próximo "Cheguei aqui" (§11.1).
///
/// ## Progresso
///
/// Por etapa ("2 de 3", "1 etapa restante"), derivado **só** de
/// `confirmedSteps`/`totalSteps` — nunca metros, distância restante,
/// tempo estimado ou percentual de deslocamento (§7.1, §14).
///
/// ## Voz
///
/// O ícone de som liga a leitura em voz alta (TTS) da instrução atual e da
/// chegada — o mesmo texto da tela, nada a mais.
class CheckpointNavigationScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// O que fazer ao finalizar a navegação, depois de o controller limpar o
  /// estado da viagem. Por padrão volta à Home removendo as telas da
  /// viagem anterior da pilha; testes injetam um espião.
  final void Function(BuildContext context)? onFinished;

  /// Planta do mapa: a do pacote ([kPackagePlan]). Testes injetam outra, ou
  /// `null`.
  final ImageProvider? mapPlan;

  /// Voz das instruções. Por padrão o TTS do aparelho; testes injetam um
  /// espião.
  final InstructionVoice? voice;

  const CheckpointNavigationScreen({
    super.key,
    required this.controller,
    this.onFinished,
    this.mapPlan = kPackagePlan,
    this.voice,
  });

  @override
  State<CheckpointNavigationScreen> createState() =>
      _CheckpointNavigationScreenState();
}

class _CheckpointNavigationScreenState
    extends State<CheckpointNavigationScreen> {
  late final InstructionVoice _voice =
      widget.voice ??
      DeviceInstructionVoice(
        // "Velocidade da voz" do Perfil, lida a cada fala.
        speechRate: () => _store?.voiceSpeed.rate,
      );
  MinhaFeiraStore? _store;
  bool _voiceOn = false;
  bool _voicePreferenceRead = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A voz começa ligada se o visitante ativou "Orientação por voz" em
    // Mais; o botão de som continua alternando durante a navegação.
    _store = ExpoGoAppScope.storeOf(context);
    if (!_voicePreferenceRead) {
      _voicePreferenceRead = true;
      _voiceOn = ExpoGoAppScope.storeOf(context)?.voiceGuidance ?? false;
    }
  }

  String? _lastSpoken;

  @override
  void dispose() {
    final voice = _voice;
    if (voice is DeviceInstructionVoice && widget.voice == null) {
      // A voz é desta tela: cancela também falas ainda pendentes.
      voice.dispose();
    } else if (_voiceOn) {
      voice.stop();
    }
    super.dispose();
  }

  void _finish() => finishTripAndReturnHome(
    context,
    widget.controller,
    onFinished: widget.onFinished,
  );

  /// O que a voz lê no estado atual: a instrução da etapa, ou a chegada.
  static String _speechOf(CheckpointSession session) {
    if (!session.hasArrived) return session.currentInstructionText!;
    final destino = session.route.destination.displayName;
    final side = session.route.arrivalStandSide;
    return side == null
        ? 'Você chegou a $destino.'
        : 'Você chegou a $destino. O stand fica à sua '
              '${side == StandSide.left ? 'esquerda' : 'direita'}.';
  }

  /// Fala quando a voz está ligada e o texto mudou (nova etapa, chegada).
  void _speakIfNeeded(CheckpointSession session) {
    if (!_voiceOn) return;
    final text = _speechOf(session);
    if (text == _lastSpoken) return;
    _lastSpoken = text;
    _voice.speak(text);
  }

  /// Toque no texto da instrução: lê de novo em voz alta, mesmo com a voz
  /// automática desligada.
  void _repeat(CheckpointSession session) {
    final text = _speechOf(session);
    _lastSpoken = text;
    _voice.speak(text);
  }

  void _toggleVoice(CheckpointSession session) {
    setState(() => _voiceOn = !_voiceOn);
    if (_voiceOn) {
      _lastSpoken = null;
      _speakIfNeeded(session);
    } else {
      _voice.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final session = widget.controller.checkpointSession;
        if (session == null) {
          // Defensivo: só se chega aqui pela tela de rota, que inicia a
          // sessão antes de navegar.
          return Scaffold(
            appBar: AppBar(),
            body: _NoSessionView(
              onBack: () => Navigator.of(context).maybePop(),
            ),
          );
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _speakIfNeeded(session);
        });
        if (session.hasArrived) {
          return _ArrivalView(
            session: session,
            controller: widget.controller,
            onFinish: _finish,
            onNewRoute: () =>
                finishTripAndStartNewRoute(context, widget.controller),
            onBack: widget.controller.goBackOneCheckpoint,
          );
        }
        return _NavigationView(
          session: session,
          controller: widget.controller,
          mapPlan: resolveMapPlan(widget.mapPlan, widget.controller),
          voiceOn: _voiceOn,
          onToggleVoice: () => _toggleVoice(session),
          onRepeat: () => _repeat(session),
          onConfirm: widget.controller.confirmCheckpoint,
          onBack: widget.controller.goBackOneCheckpoint,
          onFinish: _finish,
        );
      },
    );
  }
}

/// Nome amigável do lugar que um checkpoint representa.
///
/// Um cruzamento é nomeado pelos **campos estruturados** do nó
/// (`rua`/`avenida`), nunca pelo rótulo — os rótulos cadastrais têm
/// divergências conhecidas em relação à geometria. O checkpoint de chegada
/// é o próprio destino, e usa o nome de apresentação que o visitante
/// escolheu. Fora desses dois casos, não há nome confiável a afirmar.
String checkpointLabel(RouteCheckpoint checkpoint, String destino) {
  if (checkpoint.kind == RouteCheckpointKind.arrival) return destino;
  final crossing = CrossingReference.of(checkpoint.node);
  if (crossing != null) return '${crossing.rua} / ${crossing.avenida}';
  return 'Ponto indicado na instrução';
}

/// Tela 5: instrução no topo, mapa no meio e o cartão de progresso com o
/// "Cheguei aqui" embaixo.
class _NavigationView extends StatefulWidget {
  final CheckpointSession session;
  final NavigationSessionController controller;
  final ImageProvider? mapPlan;
  final bool voiceOn;
  final VoidCallback onToggleVoice;
  final VoidCallback onRepeat;

  /// Recebe o checkpoint sendo confirmado, não um "avançar": é o que faz um
  /// segundo toque repetido ser inofensivo.
  final void Function(RouteCheckpoint checkpoint) onConfirm;
  final VoidCallback onBack;
  final VoidCallback onFinish;

  const _NavigationView({
    required this.session,
    required this.controller,
    required this.mapPlan,
    required this.voiceOn,
    required this.onToggleVoice,
    required this.onRepeat,
    required this.onConfirm,
    required this.onBack,
    required this.onFinish,
  });

  @override
  State<_NavigationView> createState() => _NavigationViewState();
}

class _NavigationViewState extends State<_NavigationView> {
  final ExpoMapController _map = ExpoMapController();
  bool _showCorridors = false;
  MapFrame? _frame;
  RouteMapGeometry? _geometry;
  List<MapPoint> _checkpoints = const [];
  List<MapSegment> _corridors = const [];
  Object? _projectedRoute;

  /// Projeta a rota uma vez por rota (não por etapa nem por build).
  void _project() {
    final route = widget.session.route;
    if (identical(_projectedRoute, route)) return;
    _projectedRoute = route;
    final graph = widget.controller.graph;
    final frame = widget.controller.mapFrame;
    if (graph == null || frame == null) {
      _frame = null;
      _geometry = null;
      return;
    }
    _frame = frame;
    _geometry = RouteMapGeometry.fromPlan(route.plan, frame);
    _checkpoints = routeCheckpointPoints(route, frame);
    _corridors = MapDiagnostics.corridors(graph, frame);
  }

  /// Marcador no último checkpoint confirmado, com a seta apontando para o
  /// ponto seguinte da linha.
  RouteMarkers _markers(MapFrame frame, RouteMapGeometry geometry) {
    final at = widget.session.logicalPosition.decisionPoint;
    final current = at == null
        ? geometry.origin
        : frame.projectDomain(at.x, at.y);
    final i = geometry.polyline.indexOf(current);
    final towards = i >= 0 && i + 1 < geometry.polyline.length
        ? geometry.polyline[i + 1]
        : null;
    return RouteMarkers(
      checkpoints: _checkpoints,
      current: current,
      currentTowards: towards,
    );
  }

  Future<void> _confirmExit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Encerrar a navegação?'),
        content: const Text('A rota atual será finalizada.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Encerrar'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) widget.onFinish();
  }

  @override
  Widget build(BuildContext context) {
    _project();
    final session = widget.session;
    final destino = session.route.destination.displayName;
    // Lido uma única vez: o rótulo e o botão precisam falar do **mesmo
    // objeto**, porque a autorização de `confirmCheckpoint` é por
    // identidade de instância (`identical`). Nada aqui cria checkpoint.
    final pendente = session.pendingCheckpoint!;
    final frame = _frame;
    final geometry = _geometry;

    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _InstructionHeader(
            instruction: session.currentInstruction!,
            text: session.currentInstructionText!,
            nextCheckpoint: checkpointLabel(pendente, destino),
            voiceOn: widget.voiceOn,
            onToggleVoice: widget.onToggleVoice,
            onRepeat: widget.onRepeat,
          ),
          Expanded(
            child: frame != null && geometry != null
                ? ExpoMapView(
                    key: const Key('navigation-map'),
                    frame: frame,
                    plan: widget.mapPlan,
                    fallbackCorridors: _corridors,
                    route: geometry,
                    routeMarkers: _markers(frame, geometry),
                    focus: geometry.bounds,
                    focusPadding: 32,
                    controller: _map,
                    showCorridorsOverPlan: _showCorridors,
                    // Vias que o visitante pediu para evitar, em vermelho.
                    blockedSegments: edgeSegmentsOf(
                      widget.controller.graph!,
                      frame,
                      widget.controller.blockedEdges,
                    ),
                    roundActions: [
                      MapRoundAction(
                        key: const Key('navigation-map-layers'),
                        icon: Icons.layers_rounded,
                        tooltip: _showCorridors
                            ? 'Ocultar o traçado dos corredores'
                            : 'Mostrar o traçado dos corredores',
                        onPressed: () =>
                            setState(() => _showCorridors = !_showCorridors),
                      ),
                      MapRoundAction(
                        key: const Key('navigation-map-current'),
                        icon: Icons.navigation_outlined,
                        tooltip: 'Centralizar no último ponto confirmado',
                        onPressed: () =>
                            _map.focusOn(_markers(frame, geometry).current!),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          _ProgressCard(
            session: session,
            onClose: _confirmExit,
            onMore: () => showNavigationOptions(context, widget.controller,
                onFinish: widget.onFinish),
            onHelp: () => showNavigationHelp(context, widget.controller),
            avoiding: [
              for (final p in widget.controller.blockedPassages) p.labelWithReason,
            ],
            onConfirm: () {
              // Retorno tátil da confirmação (acessibilidade); a sessão só
              // avança pelo checkpoint pendente, como sempre.
              // Desligável no Perfil ("Vibrar ao confirmar").
              if (ExpoGoAppScope.storeOf(context)?.vibrateOnConfirm ?? true) {
                HapticFeedback.mediumImpact();
              }
              widget.onConfirm(pendente);
            },
            onBack: widget.onBack,
          ),
        ],
      ),
    );
  }
}

/// Cabeçalho escuro: voltar, som, ícone da manobra, instrução e o próximo
/// checkpoint.
class _InstructionHeader extends StatelessWidget {
  final RouteInstruction instruction;
  final String text;
  final String nextCheckpoint;
  final bool voiceOn;
  final VoidCallback onToggleVoice;
  final VoidCallback onRepeat;

  const _InstructionHeader({
    required this.instruction,
    required this.text,
    required this.nextCheckpoint,
    required this.voiceOn,
    required this.onToggleVoice,
    required this.onRepeat,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: ExpoGoColors.navy,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.sm,
            ExpoGoSpacing.xs,
            ExpoGoSpacing.md,
            ExpoGoSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Voltar',
                    icon: const Icon(
                      Icons.chevron_left_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  Material(
                    color: Colors.white.withValues(alpha: 0.12),
                    shape: const CircleBorder(),
                    child: IconButton(
                      key: const Key('navigation-voice'),
                      tooltip: voiceOn
                          ? 'Desligar a leitura em voz alta'
                          : 'Ler as instruções em voz alta',
                      icon: Icon(
                        voiceOn
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        color: Colors.white,
                      ),
                      onPressed: onToggleVoice,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: ExpoGoSpacing.sm),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ExpoGoSpacing.sm,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ManeuverIcon(instruction: instruction, onDark: true),
                    const SizedBox(width: ExpoGoSpacing.lg),
                    Expanded(
                      // Tocar na instrução repete a leitura em voz alta.
                      child: Semantics(
                        button: true,
                        hint: 'Toque para ouvir de novo',
                        child: InkWell(
                          key: const Key('navigation-repeat'),
                          borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
                          onTap: onRepeat,
                          child: Text(
                            text,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: ExpoGoSpacing.lg),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.15)),
              const SizedBox(height: ExpoGoSpacing.md),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ExpoGoSpacing.sm,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.location_on_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                    const SizedBox(width: ExpoGoSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Próximo checkpoint',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                          Text(
                            nextCheckpoint,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cartão de baixo: "2 de 3", etapas restantes, barra por etapa e o
/// "Cheguei aqui".
class _ProgressCard extends StatelessWidget {
  final CheckpointSession session;
  final VoidCallback onClose;
  final VoidCallback onMore;
  final VoidCallback onHelp;
  final VoidCallback onConfirm;
  final VoidCallback onBack;

  /// Bloqueios em vigor nesta rota, já legíveis ("Rua 5 (obra…)").
  final List<String> avoiding;

  const _ProgressCard({
    required this.session,
    required this.onClose,
    required this.onMore,
    required this.onHelp,
    required this.onConfirm,
    required this.onBack,
    this.avoiding = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final restantes = session.totalSteps - session.confirmedSteps;
    return Material(
      color: ExpoGoColors.surface,
      elevation: 8,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(ExpoGoRadius.lg),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.sm,
            ExpoGoSpacing.sm,
            ExpoGoSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    // Progresso por etapa, nunca por distância (§14).
                    child: Text(
                      'Etapa ${session.currentStepNumber} de ${session.totalSteps}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: ExpoGoColors.primaryDark,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('navigation-more'),
                    tooltip: 'Mais opções: alterar destino ou encerrar',
                    icon: const Icon(Icons.more_horiz_rounded,
                        color: ExpoGoColors.textSecondary),
                    onPressed: onMore,
                  ),
                  IconButton(
                    key: const Key('navigation-close'),
                    tooltip: 'Encerrar a navegação',
                    icon: const Icon(
                      Icons.close_rounded,
                      color: ExpoGoColors.textSecondary,
                    ),
                    onPressed: onClose,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: ExpoGoSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      restantes == 1
                          ? '1 etapa restante'
                          : '$restantes etapas restantes',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: ExpoGoSpacing.sm),
                    Semantics(
                      label:
                          'Etapa ${session.currentStepNumber} de '
                          '${session.totalSteps}',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
                        child: LinearProgressIndicator(
                          value: session.confirmedSteps / session.totalSteps,
                          minHeight: 8,
                          backgroundColor: ExpoGoColors.border,
                        ),
                      ),
                    ),
                    const SizedBox(height: ExpoGoSpacing.lg),
                    ElevatedButton.icon(
                      // O checkpoint vem do estado renderizado: depois da
                      // primeira confirmação, este mesmo botão (ainda não
                      // reconstruído) passa a apontar para um checkpoint já
                      // confirmado, e o controller ignora — sem avanço duplo.
                      onPressed: onConfirm,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
                      icon: const Icon(Icons.check_circle_rounded, size: 22),
                      label: const Text('Cheguei aqui'),
                    ),
                    const SizedBox(height: ExpoGoSpacing.sm),
                    Row(
                      children: [
                        // Corrige uma confirmação acidental.
                        if (session.confirmedSteps > 0) ...[
                          Expanded(
                            child: TextButton(
                              onPressed: onBack,
                              child: const Text('Voltar uma etapa'),
                            ),
                          ),
                          const SizedBox(width: ExpoGoSpacing.sm),
                        ],
                        // Ajuda à vista, não escondida nos "⋯": é o momento
                        // em que o visitante precisa dela.
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('navigation-help'),
                            onPressed: onHelp,
                            icon: const Icon(Icons.help_outline_rounded, size: 20),
                            label: const Text('Preciso de ajuda'),
                          ),
                        ),
                      ],
                    ),
                    if (avoiding.isNotEmpty) ...[
                      const SizedBox(height: ExpoGoSpacing.sm),
                      Row(
                        children: [
                          const Icon(Icons.block_rounded,
                              size: 16, color: ExpoGoColors.error),
                          const SizedBox(width: ExpoGoSpacing.xs),
                          Expanded(
                            child: Text(
                              'Evitando: ${avoiding.join('; ')}',
                              style: theme.textTheme.bodySmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tela 6: chegada ao destino.
class _ArrivalView extends StatelessWidget {
  final CheckpointSession session;
  final NavigationSessionController controller;
  final VoidCallback onFinish;
  final VoidCallback onNewRoute;
  final VoidCallback onBack;

  const _ArrivalView({
    required this.session,
    required this.controller,
    required this.onFinish,
    required this.onNewRoute,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final destination = session.route.destination;
    final side = session.route.arrivalStandSide;
    final catalog = controller.placeCatalog;
    final canShowDetails =
        destination.type == PlaceType.expositor && catalog != null;

    return Scaffold(
      backgroundColor: ExpoGoColors.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.xxl * 1.5,
            ExpoGoSpacing.screen,
            ExpoGoSpacing.screen,
          ),
          children: [
            Center(
              child: Container(
                width: 116,
                height: 116,
                decoration: BoxDecoration(
                  color: ExpoGoColors.success.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: const BoxDecoration(
                    color: ExpoGoColors.success,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 52,
                  ),
                ),
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.xl),
            Text(
              'Você chegou a',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.xs),
            Text(
              destination.displayName,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (side != null) ...[
              const SizedBox(height: ExpoGoSpacing.xl),
              Text(
                'O stand fica à sua '
                '${side == StandSide.left ? 'esquerda' : 'direita'}.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            ],
            const SizedBox(height: ExpoGoSpacing.xl),
            ElevatedButton(
              onPressed: onFinish,
              child: const Text('Finalizar rota'),
            ),
            const SizedBox(height: ExpoGoSpacing.md),
            OutlinedButton.icon(
              onPressed: onNewRoute,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Nova rota'),
            ),
            if (destination.type == PlaceType.expositor)
              _ArrivalSaveActions(
                place: SavedPlace(
                  kind: SavedPlaceKind.expositor,
                  id: destination.technicalId,
                  name: destination.displayName,
                  category: destination.subtitle,
                ),
              ),
            if (canShowDetails) ...[
              const SizedBox(height: ExpoGoSpacing.sm),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ExpositorDetailsScreen(
                      load: () =>
                          catalog.expositorDetails(destination.technicalId),
                    ),
                  ),
                ),
                child: const Text('Ver detalhes do expositor'),
              ),
            ],
            // Uma confirmação acidental continua corrigível antes de a
            // viagem ser encerrada (no custo zero não há o que desfazer).
            if (session.confirmedSteps > 0)
              TextButton(
                onPressed: onBack,
                style: TextButton.styleFrom(
                  foregroundColor: ExpoGoColors.textSecondary,
                ),
                child: const Text('Voltar uma etapa'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Na chegada a um expositor: favoritar e adicionar às visitas — só com o
/// armazenamento local do visitante disponível.
class _ArrivalSaveActions extends StatelessWidget {
  final SavedPlace place;

  const _ArrivalSaveActions({required this.place});

  @override
  Widget build(BuildContext context) {
    final store = ExpoGoAppScope.storeOf(context);
    if (store == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (!store.isLoaded) return const SizedBox.shrink();
        final fav = store.isFavorite(place.kind, place.id);
        final planned = store.isInVisits(place.id);
        return Padding(
          padding: const EdgeInsets.only(top: ExpoGoSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => saveWithFeedback(
                    context,
                    () => store.toggleFavorite(place),
                  ),
                  icon: Icon(
                    fav ? Icons.star_rounded : Icons.star_outline_rounded,
                  ),
                  label: Text(fav ? 'Nos favoritos' : 'Favoritar'),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: planned
                      ? null
                      : () => saveWithFeedback(
                          context,
                          () => store.addVisit(place),
                        ),
                  icon: Icon(
                    planned
                        ? Icons.event_available_rounded
                        : Icons.event_note_rounded,
                  ),
                  label: Text(planned ? 'Nas visitas' : 'Às minhas visitas'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Ícone da manobra, derivado da **semântica estrutural** da instrução
/// (`RouteInstruction.kind`) — a UI não recalcula geometria nem deduz lado
/// a partir do texto.
///
/// Partida e continuação usam placa de sinalização, não seta para cima: o
/// ExpoGo não sabe para onde o visitante está olhando (`CLAUDE.md` §12).
/// Esquerda e direita são relativas ao próprio sentido da rota, então a
/// seta de curva é honesta.
class ManeuverIcon extends StatelessWidget {
  final RouteInstruction instruction;

  /// Versão para o cabeçalho escuro da navegação.
  final bool onDark;

  const ManeuverIcon({
    super.key,
    required this.instruction,
    this.onDark = false,
  });

  /// Glifo de cada tipo de ação. Exposto para teste: é a ligação entre a
  /// semântica do domínio e o que aparece na tela.
  static IconData iconOf(RouteInstructionKind kind) => switch (kind) {
    RouteInstructionKind.turnLeft => Icons.turn_left_rounded,
    RouteInstructionKind.turnRight => Icons.turn_right_rounded,
    RouteInstructionKind.departure ||
    RouteInstructionKind.continueAhead => Icons.signpost_rounded,
  };

  /// Descrição para leitores de tela, na mesma semântica do ícone.
  static String semanticsOf(RouteInstructionKind kind) => switch (kind) {
    RouteInstructionKind.turnLeft => 'Curva à esquerda',
    RouteInstructionKind.turnRight => 'Curva à direita',
    RouteInstructionKind.departure => 'Início da rota',
    RouteInstructionKind.continueAhead => 'Siga em frente',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: onDark
            ? Colors.white.withValues(alpha: 0.12)
            : ExpoGoColors.primarySoft,
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      ),
      padding: const EdgeInsets.all(ExpoGoSpacing.sm),
      child: Icon(
        iconOf(instruction.kind),
        size: onDark ? 40 : 32,
        color: onDark ? Colors.white : ExpoGoColors.primary,
        semanticLabel: semanticsOf(instruction.kind),
      ),
    );
  }
}

class _NoSessionView extends StatelessWidget {
  final VoidCallback onBack;

  const _NoSessionView({required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'A navegação não está ativa.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            TextButton(onPressed: onBack, child: const Text('Voltar')),
          ],
        ),
      ),
    );
  }
}
