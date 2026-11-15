import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// Estado vazio padrão: ícone num círculo suave, título curto, explicação
/// e, opcionalmente, uma ação. Usado em listas sem itens (favoritos,
/// visitas, novidades, publicações) para que todas falem do mesmo jeito.
class ExpoGoEmptyState extends StatelessWidget {
  const ExpoGoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;

  /// Botão opcional (ex.: "Ver expositores").
  final Widget? action;

  /// Menos respiro, para estados vazios dentro de uma seção.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: ExpoGoSpacing.xl,
        vertical: compact ? ExpoGoSpacing.lg : ExpoGoSpacing.xxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 56 : 72,
            height: compact ? 56 : 72,
            decoration: const BoxDecoration(
              color: ExpoGoColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: compact ? 28 : 34,
              color: ExpoGoColors.primary,
            ),
          ),
          const SizedBox(height: ExpoGoSpacing.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          if (message != null) ...[
            const SizedBox(height: ExpoGoSpacing.xs),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: ExpoGoSpacing.lg),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Tom de uma [ExpoGoInlineMessage].
enum MessageTone { info, success, warning, error }

/// Aviso em linha: faixa suave com ícone e texto. A cor nunca é a única
/// portadora da informação — o ícone e o texto dizem o mesmo. Erros são
/// anunciados ao leitor de tela assim que aparecem.
class ExpoGoInlineMessage extends StatelessWidget {
  const ExpoGoInlineMessage({
    super.key,
    required this.text,
    this.tone = MessageTone.info,
  });

  final String text;
  final MessageTone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (tone) {
      MessageTone.info => (
        ExpoGoColors.primarySoft,
        ExpoGoColors.primaryDark,
        Icons.info_outline_rounded,
      ),
      MessageTone.success => (
        ExpoGoColors.successSoft,
        ExpoGoColors.success,
        Icons.check_circle_outline_rounded,
      ),
      MessageTone.warning => (
        ExpoGoColors.warningSoft,
        ExpoGoColors.warning,
        Icons.warning_amber_rounded,
      ),
      MessageTone.error => (
        ExpoGoColors.errorSoft,
        ExpoGoColors.error,
        Icons.error_outline_rounded,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(ExpoGoSpacing.md),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: fg, size: 20),
            const SizedBox(width: ExpoGoSpacing.sm),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: ExpoGoColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Título de seção dentro de uma tela (ex.: "Conta", "Aplicativo").
class ExpoGoSectionTitle extends StatelessWidget {
  const ExpoGoSectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: ExpoGoSpacing.lg,
        bottom: ExpoGoSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                text.toUpperCase(),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontSize: 12.5,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
