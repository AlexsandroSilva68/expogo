import 'package:flutter/material.dart';

import 'expogo_colors.dart';
import 'expogo_dimensions.dart';

/// Card padrão do ExpoGo: superfície clara, canto arredondado moderado,
/// borda leve e sombra sutil.
///
/// Concentra a forma dos cards num lugar só — sombra e raio não ficam
/// repetidos em cada tela.
class ExpoGoCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Fundo alternativo (ex.: navy no card de destaque da Home). `null`
  /// usa a superfície branca padrão.
  final Color? color;

  /// Some com a borda quando o card tem fundo escuro, onde ela só
  /// sujaria a silhueta.
  final bool showBorder;

  const ExpoGoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(ExpoGoSpacing.lg),
    this.color,
    this.showBorder = true,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? ExpoGoColors.surface,
        borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        border: showBorder
            ? Border.all(color: ExpoGoColors.border)
            : null,
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0B2545),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
