import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// Controles sobrepostos ao mapa: enquadrar a planta (ou a rota), mais os
/// controles extras da tela que usa o mapa.
///
/// Sem botões de aproximar e afastar: o zoom é com os dedos (pinça), como
/// nos apps de mapa — pedido do autor (2026-11-15).
class MapControls extends StatelessWidget {
  final VoidCallback onFit;

  /// O que o botão de enquadrar enquadra — a planta ou a rota.
  final String fitTooltip;
  final List<Widget> extra;

  const MapControls({
    super.key,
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
