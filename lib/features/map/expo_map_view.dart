import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/map/map_frame.dart';
import '../../domain/map/route_map_geometry.dart';
import 'map_controls.dart';

/// Camada de pontos desenhada sobre a planta.
class MapPointLayer {
  final List<MapPoint> points;
  final Color color;

  /// Raio **na tela**, em pixels lógicos: o ponto não cresce com o zoom.
  final double screenRadius;

  const MapPointLayer({
    required this.points,
    required this.color,
    this.screenRadius = 4,
  });
}

/// Marcadores da rota no estilo das telas de rota e navegação: pino de
/// origem e de destino, um ponto por checkpoint e, na navegação, o
/// marcador do **último checkpoint confirmado**.
///
/// [current] nunca é posição detectada: o ExpoGo não sabe onde o visitante
/// está (`CLAUDE.md` §11.1). É o ponto que ele mesmo confirmou, e só muda
/// quando ele toca em "Cheguei aqui" — por isso o marcador fica parado
/// entre uma confirmação e outra.
class RouteMarkers {
  /// Pontos físicos de decisão dos checkpoints intermediários, já
  /// projetados (`RouteCheckpoint.decisionPoint`).
  final List<MapPoint> checkpoints;

  /// Último checkpoint confirmado, quando há navegação em andamento.
  final MapPoint? current;

  /// Próximo ponto do percurso depois de [current]: dá a direção da seta
  /// do marcador. `null` desenha o marcador sem seta.
  final MapPoint? currentTowards;

  const RouteMarkers({
    this.checkpoints = const [],
    this.current,
    this.currentTowards,
  });
}

/// Botão redondo sobre o mapa (canto superior direito), como nas telas de
/// rota e navegação. Só existe com uma ação real ([onPressed]).
class MapRoundAction {
  final Key? key;
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const MapRoundAction({
    this.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
}

/// Comandos de enquadramento disparados por quem monta a tela (ex.: o botão
/// "centralizar no destino"). Ligado a um [ExpoMapView] por vez.
class ExpoMapController {
  _ExpoMapViewState? _state;

  /// Enquadra o foco do mapa (a rota, se houver; senão a planta).
  void fit() => _state?._fit();

  /// Centraliza [point] com zoom de [zoomOverFit] × o enquadramento da
  /// planta inteira.
  void focusOn(MapPoint point, {double zoomOverFit = 6}) =>
      _state?._focusOn(point, zoomOverFit);
}

/// Escala que faz a planta inteira caber em [viewport].
double fitPlanScale(Size viewport, MapFrame frame) =>
    math.min(viewport.width / frame.width, viewport.height / frame.height);

/// Transformação que enquadra a planta inteira em [viewport], centralizada.
Matrix4 fitPlanTransform(Size viewport, MapFrame frame) {
  final scale = fitPlanScale(viewport, frame);
  return _scaleTranslate(
    scale,
    (viewport.width - frame.width * scale) / 2,
    (viewport.height - frame.height * scale) / 2,
  );
}

/// Transformação que enquadra [bounds] em [viewport], centralizado, com
/// folga em volta e escala mantida em `[minScale, maxScale]`.
///
/// A folga tem um piso ([minMargin], em pixels da planta), então um
/// retângulo sem largura ou sem altura — rota reta, ou origem e destino no
/// mesmo ponto — nunca divide por zero: no pior caso a escala para no
/// máximo permitido.
Matrix4 fitBoundsTransform(
  Size viewport,
  MapBounds bounds, {
  required double minScale,
  required double maxScale,
  double marginFraction = 0.15,
  double minMargin = 80,
  double screenPadding = 0,
}) {
  final margin = math.max(
    math.max(bounds.width, bounds.height) * marginFraction,
    minMargin,
  );
  // Folga em pixels de tela, para marcadores de tamanho fixo não ficarem
  // cortados na borda. Nunca deixa a área útil sem tamanho.
  final usableWidth = math.max(viewport.width - 2 * screenPadding, 1.0);
  final usableHeight = math.max(viewport.height - 2 * screenPadding, 1.0);
  final scale = math
      .min(
        usableWidth / (bounds.width + 2 * margin),
        usableHeight / (bounds.height + 2 * margin),
      )
      .clamp(minScale, maxScale);
  final center = bounds.center;
  return _scaleTranslate(
    scale,
    viewport.width / 2 - center.x * scale,
    viewport.height / 2 - center.y * scale,
  );
}

/// Aplica zoom de [factor] em torno de [focal] (ponto da tela), mantendo a
/// escala em `[minScale, maxScale]`. O ponto da planta sob [focal] fica
/// parado.
Matrix4 zoomPlanTransform(
  Matrix4 current,
  double factor,
  Offset focal, {
  required double minScale,
  required double maxScale,
}) {
  final scale = current.entry(0, 0);
  final newScale = (scale * factor).clamp(minScale, maxScale);
  final sceneX = (focal.dx - current.entry(0, 3)) / scale;
  final sceneY = (focal.dy - current.entry(1, 3)) / scale;
  return _scaleTranslate(
    newScale,
    focal.dx - sceneX * newScale,
    focal.dy - sceneY * newScale,
  );
}

/// Escala uniforme em x, y **e z**, como o próprio `InteractiveViewer` faz:
/// ele mede a escala atual por `getMaxScaleOnAxis()`, que inclui z. Com z
/// em 1 e a planta enquadrada (escala < 1), ele leria escala 1 e a pinça
/// escaparia dos limites de zoom.
Matrix4 _scaleTranslate(double scale, double dx, double dy) =>
    Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, scale)
      ..setEntry(0, 3, dx)
      ..setEntry(1, 3, dy);

/// Mapa da feira: a planta no referencial [frame], com zoom e pan
/// (`InteractiveViewer`) e camadas desenhadas por cima.
///
/// Componente só de apresentação: não conhece grafo, rota, A* nem sessão —
/// recebe pontos já projetados. Quem monta a tela decide o que desenhar.
///
/// Sem [plan], ou se a imagem não carregar (planta não incluída no build),
/// mostra o traçado de [fallbackCorridors] e avisa que é diagnóstico — nunca
/// uma planta inventada.
class ExpoMapView extends StatefulWidget {
  final MapFrame frame;
  final ImageProvider? plan;
  final List<MapSegment> fallbackCorridors;
  final List<MapPointLayer> layers;

  /// Trechos destacados como **evitados** (bloqueio informado pelo
  /// visitante), desenhados em cor de erro por cima da planta e da rota.
  final List<MapSegment> blockedSegments;

  /// Trechos só **destacados** (ex.: a via que o visitante está
  /// escolhendo), em azul, por baixo de [blockedSegments].
  final List<MapSegment> highlightedSegments;

  /// Rota a desenhar por cima da planta, já projetada (M3.2). O mapa não
  /// conhece o plano de rota — só a geometria pronta.
  final RouteMapGeometry? route;

  /// Área a enquadrar ao abrir e no botão de enquadrar. `null` enquadra a
  /// planta inteira.
  final MapBounds? focus;

  /// Folga extra, em pixels de tela, ao enquadrar [focus] — espaço para os
  /// marcadores de tamanho fixo não ficarem cortados na borda.
  final double focusPadding;

  /// Controles extras, empilhados abaixo dos de zoom/enquadrar.
  final List<Widget> extraControls;

  /// Marcadores da rota no estilo de rota/navegação. `null` mantém o
  /// desenho simples (anel de origem e alvo de chegada).
  final RouteMarkers? routeMarkers;

  /// Botões redondos no canto superior direito. Quando há algum, eles
  /// substituem os controles de zoom/enquadrar (a pinça continua valendo).
  final List<MapRoundAction> roundActions;

  /// Desenha o traçado dos corredores **por cima** da planta (camada
  /// ligada pelo botão de camadas).
  final bool showCorridorsOverPlan;

  final ExpoMapController? controller;

  /// Distância dos controles de zoom até a borda de baixo: quem põe outro
  /// botão no canto inferior direito (ex.: "começar rota" do Início) sobe
  /// os controles para não cobri-lo.
  final double controlsBottom;

  const ExpoMapView({
    super.key,
    required this.frame,
    this.plan,
    this.fallbackCorridors = const [],
    this.layers = const [],
    this.blockedSegments = const [],
    this.highlightedSegments = const [],
    this.route,
    this.focus,
    this.focusPadding = 0,
    this.extraControls = const [],
    this.routeMarkers,
    this.roundActions = const [],
    this.showCorridorsOverPlan = false,
    this.controller,
    this.controlsBottom = ExpoGoSpacing.md,
  });

  /// Quanto além do enquadramento inteiro o usuário pode aproximar.
  static const double maxZoomOverFit = 16;

  @override
  State<ExpoMapView> createState() => _ExpoMapViewState();
}

class _ExpoMapViewState extends State<ExpoMapView> {
  final TransformationController _transformation = TransformationController();
  Size? _viewport;
  bool _planFailed = false;
  ImageStream? _planStream;
  late final ImageStreamListener _planListener = ImageStreamListener(
    // O stream entrega a cada listener um clone próprio da imagem, que quem
    // recebe precisa descartar. Este listener só vigia falhas; o desenho é
    // do `Image`, que tem o seu próprio handle.
    (info, _) => info.dispose(),
    onError: (_, _) {
      if (mounted) setState(() => _planFailed = true);
    },
  );

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchPlan();
  }

  @override
  void didUpdateWidget(ExpoMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._state == this) {
        oldWidget.controller?._state = null;
      }
      widget.controller?._state = this;
    }
    if (oldWidget.plan != widget.plan) {
      _planFailed = false;
      _watchPlan();
    }
  }

  /// Observa o carregamento da planta só para saber se ela falhou — o
  /// desenho em si fica com o `Image`.
  void _watchPlan() {
    _planStream?.removeListener(_planListener);
    _planStream = widget.plan?.resolve(createLocalImageConfiguration(context));
    _planStream?.addListener(_planListener);
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    _planStream?.removeListener(_planListener);
    _transformation.dispose();
    super.dispose();
  }

  bool get _showingPlan => widget.plan != null && !_planFailed;

  double _minScale(Size viewport) => fitPlanScale(viewport, widget.frame);

  double _maxScale(Size viewport) =>
      _minScale(viewport) * ExpoMapView.maxZoomOverFit;

  void _fit() {
    final viewport = _viewport;
    if (viewport == null) return;
    final focus = widget.focus;
    _transformation.value = focus == null
        ? fitPlanTransform(viewport, widget.frame)
        : fitBoundsTransform(
            viewport,
            focus,
            minScale: _minScale(viewport),
            maxScale: _maxScale(viewport),
            screenPadding: widget.focusPadding,
          );
  }

  void _focusOn(MapPoint point, double zoomOverFit) {
    final viewport = _viewport;
    if (viewport == null) return;
    final scale = (_minScale(viewport) * zoomOverFit).clamp(
      _minScale(viewport),
      _maxScale(viewport),
    );
    _transformation.value = _scaleTranslate(
      scale,
      viewport.width / 2 - point.x * scale,
      viewport.height / 2 - point.y * scale,
    );
  }

  /// Se o gesto terminou com a planta totalmente fora da tela, volta a
  /// enquadrá-la — o mapa nunca fica "perdido".
  void _keepPlanVisible(ScaleEndDetails _) {
    final viewport = _viewport;
    if (viewport == null) return;
    final m = _transformation.value;
    final scale = m.entry(0, 0);
    final planOnScreen = Rect.fromLTWH(
      m.entry(0, 3),
      m.entry(1, 3),
      widget.frame.width * scale,
      widget.frame.height * scale,
    );
    if (!planOnScreen.overlaps(Offset.zero & viewport)) _fit();
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.frame;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.biggest;
        // Sem área (layout apertado): nada a enquadrar nem desenhar — e a
        // escala mínima seria zero.
        if (viewport.width <= 0 || viewport.height <= 0) {
          return const SizedBox.shrink();
        }
        if (viewport != _viewport) {
          _viewport = viewport;
          // Enquadra depois do frame: mudar o controller durante o layout
          // reconstruiria o InteractiveViewer no meio do build.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fit();
          });
        }

        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: ExpoGoColors.background,
                child: InteractiveViewer(
                  transformationController: _transformation,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  minScale: _minScale(viewport),
                  maxScale: _maxScale(viewport),
                  onInteractionEnd: _keepPlanVisible,
                  child: SizedBox(
                    width: frame.width,
                    height: frame.height,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: CorridorsPainter(
                              segments: widget.fallbackCorridors,
                              transformation: _transformation,
                            ),
                          ),
                        ),
                        if (widget.plan != null)
                          Positioned.fill(
                            child: Image(
                              image: widget.plan!,
                              width: frame.width,
                              height: frame.height,
                              fit: BoxFit.fill,
                              filterQuality: FilterQuality.medium,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        if (widget.showCorridorsOverPlan && widget.plan != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: CorridorsPainter(
                                segments: widget.fallbackCorridors,
                                transformation: _transformation,
                              ),
                            ),
                          ),
                        for (final layer in widget.layers)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: MapPointsPainter(
                                layer: layer,
                                transformation: _transformation,
                              ),
                            ),
                          ),
                        if (widget.route != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: RouteOverlayPainter(
                                route: widget.route!,
                                transformation: _transformation,
                                markers: widget.routeMarkers,
                              ),
                            ),
                          ),
                        if (widget.highlightedSegments.isNotEmpty)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: BlockedSegmentsPainter(
                                segments: widget.highlightedSegments,
                                transformation: _transformation,
                                color: ExpoGoColors.primary,
                              ),
                            ),
                          ),
                        if (widget.blockedSegments.isNotEmpty)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: BlockedSegmentsPainter(
                                segments: widget.blockedSegments,
                                transformation: _transformation,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (widget.roundActions.isNotEmpty)
              Positioned(
                right: ExpoGoSpacing.md,
                top: ExpoGoSpacing.md,
                child: Column(
                  children: [
                    for (final action in widget.roundActions) ...[
                      _RoundMapButton(action: action),
                      const SizedBox(height: ExpoGoSpacing.md),
                    ],
                  ],
                ),
              )
            else
              Positioned(
                right: ExpoGoSpacing.md,
                bottom: widget.controlsBottom,
                child: MapControls(
                  onFit: _fit,
                  fitTooltip: widget.focus == null
                      ? 'Enquadrar a planta'
                      : 'Enquadrar a rota',
                  extra: widget.extraControls,
                ),
              ),
            if (!_showingPlan)
              const Positioned(
                left: ExpoGoSpacing.md,
                right: 72,
                bottom: ExpoGoSpacing.md,
                child: _PlanMissingNotice(),
              ),
          ],
        );
      },
    );
  }
}

/// Botão branco e redondo, com sombra, como os da referência visual.
class _RoundMapButton extends StatelessWidget {
  final MapRoundAction action;

  const _RoundMapButton({required this.action});

  @override
  Widget build(BuildContext context) {
    return Material(
      key: action.key,
      color: ExpoGoColors.surface,
      shape: const CircleBorder(),
      elevation: 3,
      child: IconButton(
        tooltip: action.tooltip,
        icon: Icon(action.icon, color: ExpoGoColors.navy),
        onPressed: action.onPressed,
      ),
    );
  }
}

/// Aviso de que a planta não está no build e o que aparece é só o traçado
/// da base.
class _PlanMissingNotice extends StatelessWidget {
  const _PlanMissingNotice();

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('map-plan-missing'),
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.md),
        child: Text(
          'Planta não incluída neste build — mostrando só o traçado dos '
          'corredores da base (diagnóstico).',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

/// Desenha pontos com raio constante na tela, qualquer que seja o zoom.
class MapPointsPainter extends CustomPainter {
  final MapPointLayer layer;
  final TransformationController transformation;

  MapPointsPainter({required this.layer, required this.transformation})
    : super(repaint: transformation);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = transformation.value.entry(0, 0);
    final radius = layer.screenRadius / scale;
    final fill = Paint()..color = layer.color;
    final outline = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale;
    for (final p in layer.points) {
      final center = Offset(p.x, p.y);
      canvas.drawCircle(center, radius, fill);
      canvas.drawCircle(center, radius, outline);
    }
  }

  @override
  bool shouldRepaint(MapPointsPainter oldDelegate) =>
      oldDelegate.layer != layer ||
      oldDelegate.transformation != transformation;
}

/// Rota sobre a planta (M3.2): linha na cor principal com contorno branco,
/// marcador de origem e marcador de chegada. Espessuras e tamanhos são
/// constantes na tela, qualquer que seja o zoom.
///
/// ## Chegada: um alvo centrado no acesso
///
/// O fim da rota é o ponto de acesso ao destino, no corredor. O marcador é
/// um alvo compacto **centrado exatamente** nele — sem corpo subindo sobre
/// o quarteirão, como o pino antigo, e sem nada desenhado dentro do stand,
/// cuja posição a base não tem. A linha azul termina no centro do alvo.
class RouteOverlayPainter extends CustomPainter {
  final RouteMapGeometry route;
  final TransformationController transformation;

  /// Estilo de rota/navegação (pinos, checkpoints, último confirmado).
  /// `null` mantém o anel de origem e o alvo de chegada.
  final RouteMarkers? markers;

  RouteOverlayPainter({
    required this.route,
    required this.transformation,
    this.markers,
  }) : super(repaint: transformation);

  /// Verde da origem e vermelho do pino de destino.
  static const Color originColor = Color(0xFF1FA35B);
  static const Color destinationColor = Color(0xFFE53935);

  /// Cor da linha e do centro dos marcadores.
  static const Color lineColor = ExpoGoColors.primary;

  /// Cor dos anéis dos marcadores.
  static const Color markerColor = ExpoGoColors.navy;

  /// Raio externo do alvo de chegada, em pixels de tela.
  static const double arrivalRadius = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final px = 1 / transformation.value.entry(0, 0);
    final points = route.polyline;

    if (points.length > 1) {
      final path = Path()..moveTo(points.first.x, points.first.y);
      for (final p in points.skip(1)) {
        path.lineTo(p.x, p.y);
      }
      Paint stroke(Color color, double width) => Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * px
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, stroke(Colors.white, 8));
      canvas.drawPath(path, stroke(lineColor, 5));
    }

    final m = markers;
    if (m == null) {
      _paintOrigin(canvas, Offset(route.origin.x, route.origin.y), px);
      _paintArrival(
        canvas,
        Offset(route.destination.x, route.destination.y),
        px,
      );
      return;
    }
    for (final c in m.checkpoints) {
      _paintCheckpoint(canvas, Offset(c.x, c.y), px);
    }
    if (m.current == null) {
      _paintOriginDot(canvas, Offset(route.origin.x, route.origin.y), px);
    }
    _paintPin(
      canvas,
      Offset(route.destination.x, route.destination.y),
      px,
      destinationColor,
    );
    final current = m.current;
    if (current != null) {
      _paintCurrent(canvas, Offset(current.x, current.y), m.currentTowards, px);
    }
  }

  /// Origem: círculo verde com anel branco, centrado no ponto.
  void _paintOriginDot(Canvas canvas, Offset at, double px) {
    canvas.drawCircle(at, 11 * px, Paint()..color = Colors.white);
    canvas.drawCircle(at, 8 * px, Paint()..color = originColor);
    canvas.drawCircle(at, 3.5 * px, Paint()..color = Colors.white);
  }

  /// Pino em gota com a ponta exatamente no ponto.
  void _paintPin(Canvas canvas, Offset tip, double px, Color color) {
    final r = 10 * px;
    final head = tip.translate(0, -26 * px);
    final body = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(head.dx - r * 0.86, head.dy + r * 0.5)
      ..arcToPoint(
        Offset(head.dx + r * 0.86, head.dy + r * 0.5),
        radius: Radius.circular(r),
        largeArc: true,
      )
      ..close();
    canvas.drawPath(
      body.shift(Offset(0, 1.5 * px)),
      Paint()..color = Colors.black.withValues(alpha: 0.18),
    );
    canvas.drawPath(body, Paint()..color = color);
    canvas.drawCircle(head, 4 * px, Paint()..color = Colors.white);
  }

  /// Checkpoint: ponto branco com anel azul.
  void _paintCheckpoint(Canvas canvas, Offset at, double px) {
    canvas.drawCircle(at, 6.5 * px, Paint()..color = lineColor);
    canvas.drawCircle(at, 4 * px, Paint()..color = Colors.white);
  }

  /// Último checkpoint confirmado: halo, disco azul e seta branca na
  /// direção do próximo trecho.
  void _paintCurrent(Canvas canvas, Offset at, MapPoint? towards, double px) {
    canvas.drawCircle(
      at,
      28 * px,
      Paint()..color = lineColor.withValues(alpha: 0.18),
    );
    canvas.drawCircle(at, 17 * px, Paint()..color = Colors.white);
    canvas.drawCircle(at, 14.5 * px, Paint()..color = lineColor);
    if (towards == null) {
      canvas.drawCircle(at, 4 * px, Paint()..color = Colors.white);
      return;
    }
    final angle = math.atan2(towards.y - at.dy, towards.x - at.dx);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(angle + math.pi / 2);
    final arrow = Path()
      ..moveTo(0, -8 * px)
      ..lineTo(6.5 * px, 7 * px)
      ..lineTo(0, 3.5 * px)
      ..lineTo(-6.5 * px, 7 * px)
      ..close();
    canvas.drawPath(arrow, Paint()..color = Colors.white);
    canvas.restore();
  }

  /// Anel pequeno: branco por fora, navy, e o centro na cor da linha.
  void _paintOrigin(Canvas canvas, Offset at, double px) {
    canvas.drawCircle(at, 10 * px, Paint()..color = Colors.white);
    canvas.drawCircle(at, 8 * px, Paint()..color = markerColor);
    canvas.drawCircle(at, 4.5 * px, Paint()..color = Colors.white);
    canvas.drawCircle(at, 3 * px, Paint()..color = lineColor);
  }

  /// Alvo maior, centrado no acesso: navy, anel branco e miolo navy.
  void _paintArrival(Canvas canvas, Offset at, double px) {
    canvas.drawCircle(
      at,
      (arrivalRadius + 2) * px,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(at, arrivalRadius * px, Paint()..color = markerColor);
    canvas.drawCircle(at, 7.5 * px, Paint()..color = Colors.white);
    canvas.drawCircle(at, 4 * px, Paint()..color = markerColor);
  }

  @override
  bool shouldRepaint(RouteOverlayPainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.markers != markers ||
      oldDelegate.transformation != transformation;
}

/// Trechos evitados (bloqueio informado pelo visitante): linha grossa na
/// cor de erro do tema, com espessura constante na tela.
class BlockedSegmentsPainter extends CustomPainter {
  final List<MapSegment> segments;
  final TransformationController transformation;
  final Color color;

  BlockedSegmentsPainter({
    required this.segments,
    required this.transformation,
    this.color = ExpoGoColors.error,
  }) : super(repaint: transformation);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = transformation.value.entry(0, 0);
    final halo = Paint()
      ..color = ExpoGoColors.surface
      ..strokeWidth = 9 / scale
      ..strokeCap = StrokeCap.round;
    final line = Paint()
      ..color = color
      ..strokeWidth = 5 / scale
      ..strokeCap = StrokeCap.round;
    for (final paint in [halo, line]) {
      for (final s in segments) {
        canvas.drawLine(Offset(s.a.x, s.a.y), Offset(s.b.x, s.b.y), paint);
      }
    }
  }

  @override
  bool shouldRepaint(BlockedSegmentsPainter oldDelegate) =>
      oldDelegate.segments != segments ||
      oldDelegate.color != color ||
      oldDelegate.transformation != transformation;
}

/// Traçado dos corredores, com espessura constante na tela.
class CorridorsPainter extends CustomPainter {
  final List<MapSegment> segments;
  final TransformationController transformation;

  CorridorsPainter({required this.segments, required this.transformation})
    : super(repaint: transformation);

  @override
  void paint(Canvas canvas, Size size) {
    if (segments.isEmpty) return;
    final paint = Paint()
      ..color = ExpoGoColors.textSecondary
      ..strokeWidth = 1.5 / transformation.value.entry(0, 0)
      ..strokeCap = StrokeCap.round;
    for (final s in segments) {
      canvas.drawLine(Offset(s.a.x, s.a.y), Offset(s.b.x, s.b.y), paint);
    }
  }

  @override
  bool shouldRepaint(CorridorsPainter oldDelegate) =>
      oldDelegate.segments != segments ||
      oldDelegate.transformation != transformation;
}
