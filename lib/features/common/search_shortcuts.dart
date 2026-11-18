import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// O que aparece com a busca de lugar aberta e **ainda vazia**: uma dica do
/// que digitar (ou falar) e, com o título "Ou escolha por", os dois atalhos
/// — **Ruas e avenidas** e **Expositores**.
///
/// O título existe para os atalhos não parecerem um resultado de busca.
/// Mesmo bloco no planejamento da rota e no "Onde você está agora?" da
/// ajuda durante a navegação.
class SearchShortcuts extends StatelessWidget {
  final String hint;
  final VoidCallback onStreets;
  final VoidCallback onExpositores;
  final String expositorSubtitle;

  /// Espaço lateral: 0 dentro de um cartão com padding próprio.
  final double horizontalPadding;

  const SearchShortcuts({
    super.key,
    required this.hint,
    required this.onStreets,
    required this.onExpositores,
    this.expositorSubtitle = 'O estande que você vê e o lado em que está',
    this.horizontalPadding = ExpoGoSpacing.lg,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pad = EdgeInsets.symmetric(horizontal: horizontalPadding);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: pad.copyWith(top: ExpoGoSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.lightbulb_outline_rounded,
                size: 18,
                color: ExpoGoColors.primary,
              ),
              const SizedBox(width: ExpoGoSpacing.sm),
              Expanded(
                child: Text(
                  hint,
                  key: const Key('atalhos-dica'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: pad.copyWith(top: ExpoGoSpacing.md, bottom: ExpoGoSpacing.xs),
          child: Text(
            'Ou escolha por',
            style: theme.textTheme.labelMedium?.copyWith(
              color: ExpoGoColors.primaryDark,
            ),
          ),
        ),
        _Shortcut(
          key: const Key('atalho-ruas'),
          padding: pad,
          icon: Icons.signpost_outlined,
          title: 'Ruas e avenidas',
          subtitle: 'A rua ou avenida e depois o cruzamento',
          onTap: onStreets,
        ),
        const Divider(height: 1),
        _Shortcut(
          key: const Key('atalho-expositores'),
          padding: pad,
          icon: Icons.storefront_outlined,
          title: 'Expositores',
          subtitle: expositorSubtitle,
          onTap: onExpositores,
        ),
      ],
    );
  }
}

class _Shortcut extends StatelessWidget {
  final EdgeInsets padding;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _Shortcut({
    super.key,
    required this.padding,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: padding,
      leading: CircleAvatar(
        backgroundColor: ExpoGoColors.primarySoft,
        foregroundColor: ExpoGoColors.primary,
        child: Icon(icon),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}
