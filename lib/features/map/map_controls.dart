import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// Controles sobrepostos ao mapa: aproximar, afastar e enquadrar a planta
/// inteira, mais os controles extras da tela que usa o mapa.
class MapControls extends StatelessWidget {
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onFit;

  /// O que o botão de enquadrar enquadra — a planta ou a rota.
  final String fitTooltip;
  final List<Widget> extra;

  const MapControls({
    super.key,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onFit,
    this.fitTooltip = 'Enquadrar a planta',
    this.extra = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ExpoGoColors.surface,
      elevation: 3,
      shadowColor: const Color(0x330B2545),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        side: const BorderSide(color: ExpoGoColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const Key('map-zoom-in'),
              tooltip: 'Aproximar',
              icon: const Icon(Icons.add_rounded, color: ExpoGoColors.textPrimary),
              onPressed: onZoomIn,
            ),
            IconButton(
              key: const Key('map-zoom-out'),
              tooltip: 'Afastar',
              icon: const Icon(Icons.remove_rounded, color: ExpoGoColors.textPrimary),
              onPressed: onZoomOut,
            ),
            IconButton(
              key: const Key('map-fit'),
              tooltip: fitTooltip,
              icon: const Icon(Icons.fit_screen_outlined, color: ExpoGoColors.primary),
              onPressed: onFit,
            ),
            if (extra.isNotEmpty) const Divider(height: ExpoGoSpacing.sm),
            ...extra,
          ],
        ),
      ),
    );
  }
}
