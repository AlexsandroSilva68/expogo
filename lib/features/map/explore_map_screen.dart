import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/graph/navigable_graph.dart';
import '../../domain/map/map_diagnostics.dart';
import '../../domain/map/map_frame.dart';
import '../../domain/spatial/spatial_coordinate_transform.dart';
import 'expo_map_view.dart';

/// Caminho da planta no bundle. O arquivo é **local e opcional** (fora do
/// git, ver `assets/map/README.md`); sem ele o mapa mostra só o traçado da
/// base.
const String abcasaPlanAsset = 'assets/map/planta_abcasa_2026.png';

/// Cor da camada de diagnóstico — deliberadamente fora da paleta da marca,
/// para não ser confundida com rota ou posição.
const Color _validationColor = Color(0xFFE0115F);

/// "Explorar a feira" (M3.1): a planta da ABCasa com zoom e pan.
///
/// Sem rota, instrução, checkpoint ou posição do visitante — o ExpoGo não
/// sabe onde ele está (`CLAUDE.md` §11.1). A única camada é a de
/// **validação**: os cruzamentos estruturais da base, para conferir no
/// aparelho que a base cai sobre a planta.
class ExploreMapScreen extends StatefulWidget {
  /// Grafo e transformação da base carregada. `null` antes do boot
  /// terminar — a tela então só explica que o mapa ainda não está pronto.
  final NavigableGraph? graph;
  final SpatialCoordinateTransform? transform;

  /// Planta a desenhar. Injetável para testes; o app usa [abcasaPlanAsset].
  final ImageProvider? plan;

  const ExploreMapScreen({
    super.key,
    required this.graph,
    required this.transform,
    this.plan = const AssetImage(abcasaPlanAsset),
  });

  @override
  State<ExploreMapScreen> createState() => _ExploreMapScreenState();
}

class _ExploreMapScreenState extends State<ExploreMapScreen> {
  MapFrame? _frame;
  List<MapPoint> _crossings = const [];
  List<MapSegment> _corridors = const [];
  bool _showValidation = false;

  @override
  void initState() {
    super.initState();
    final graph = widget.graph;
    final transform = widget.transform;
    if (graph != null && transform != null) {
      final frame = MapFrame.abcasa(transform);
      _frame = frame;
      _crossings = MapDiagnostics.crossings(graph, frame);
      _corridors = MapDiagnostics.corridors(graph, frame);
    }
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;

    return Scaffold(
      appBar: AppBar(title: const Text('Mapa da feira')),
      body: frame == null
          ? const _MapUnavailable()
          : Stack(
              children: [
                Positioned.fill(
                  child: ExpoMapView(
                    frame: frame,
                    plan: widget.plan,
                    fallbackCorridors: _corridors,
                    layers: [
                      if (_showValidation)
                        MapPointLayer(
                          points: _crossings,
                          color: _validationColor,
                        ),
                    ],
                    extraControls: [
                      IconButton(
                        key: const Key('map-validation-toggle'),
                        tooltip: 'Pontos de validação',
                        isSelected: _showValidation,
                        icon: const Icon(Icons.scatter_plot_outlined),
                        selectedIcon: const Icon(
                          Icons.scatter_plot,
                          color: _validationColor,
                        ),
                        onPressed: () => setState(
                          () => _showValidation = !_showValidation,
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: ExpoGoSpacing.md,
                  top: ExpoGoSpacing.md,
                  child: _VenueChip(),
                ),
                if (_showValidation)
                  Positioned(
                    left: ExpoGoSpacing.md,
                    right: ExpoGoSpacing.md,
                    top: 56,
                    child: _ValidationLegend(count: _crossings.length),
                  ),
              ],
            ),
    );
  }
}

class _VenueChip extends StatelessWidget {
  const _VenueChip();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ExpoGoColors.navy,
      borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ExpoGoSpacing.md,
          vertical: ExpoGoSpacing.xs,
        ),
        child: Text(
          'ABCasa',
          style: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(color: Colors.white),
        ),
      ),
    );
  }
}

/// Explica o que são os pontos, para não parecerem posição ou rota.
class _ValidationLegend extends StatelessWidget {
  final int count;

  const _ValidationLegend({required this.count});

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('map-validation-legend'),
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.md),
        child: Row(
          children: [
            const Icon(Icons.scatter_plot, color: _validationColor, size: 20),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: Text(
                'Pontos de validação (diagnóstico): os $count cruzamentos '
                'da base, para conferir o alinhamento com a planta.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapUnavailable extends StatelessWidget {
  const _MapUnavailable();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Text(
          'O mapa fica disponível depois que a base da feira termina de '
          'carregar.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}
