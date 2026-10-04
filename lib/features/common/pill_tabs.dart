import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// Abas em pílula (a selecionada preenchida), como nas telas da
/// referência: "Todos | Expositores | Pontos de interesse".
class PillTabs<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  const PillTabs({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (value, label) in options)
            Padding(
              padding: const EdgeInsets.only(right: ExpoGoSpacing.xs),
              child: Semantics(
                button: true,
                selected: value == selected,
                child: Material(
                  color: value == selected
                      ? ExpoGoColors.primary
                      : ExpoGoColors.surface,
                  borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
                    onTap: () => onSelected(value),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: ExpoGoSpacing.md,
                        vertical: ExpoGoSpacing.sm,
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: value == selected
                              ? Colors.white
                              : ExpoGoColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
