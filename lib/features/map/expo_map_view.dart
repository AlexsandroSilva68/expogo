import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/map/map_frame.dart';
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

  /// Controles extras, empilhados abaixo dos de zoom/enquadrar.
  final List<Widget> extraControls;

  const ExpoMapView({
    super.key,
    required this.frame,
    this.plan,
    this.fallbackCorridors = const [],
    this.layers = const [],
    this.extraControls = const [],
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchPlan();
  }

  @override
  void didUpdateWidget(ExpoMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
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
    _transformation.value = fitPlanTransform(viewport, widget.frame);
  }

  void _zoom(double factor) {
    final viewport = _viewport;
    if (viewport == null) return;
    _transformation.value = zoomPlanTransform(
      _transformation.value,
      factor,
      viewport.center(Offset.zero),
      minScale: _minScale(viewport),
      maxScale: _maxScale(viewport),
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
                        for (final layer in widget.layers)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: MapPointsPainter(
                                layer: layer,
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
            Positioned(
              right: ExpoGoSpacing.md,
              bottom: ExpoGoSpacing.md,
              child: MapControls(
                onZoomIn: () => _zoom(1.6),
                onZoomOut: () => _zoom(1 / 1.6),
                onFit: _fit,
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
