import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// Cabeçalho azul-marinho das telas de abas (Minha feira, Expositores,
/// Mais): título, subtítulo opcional e "voltar" quando há tela anterior.
class NavyHeader extends StatelessWidget {
  final String title;
  final String? subtitle;

  /// Conteúdo extra no fim do cabeçalho (ex.: campo de busca).
  final Widget? bottom;

  /// À direita do título (ex.: o ícone de perfil das abas).
  final Widget? trailing;

  const NavyHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.bottom,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canPop = Navigator.of(context).canPop();
    return Container(
      color: ExpoGoColors.navy,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            canPop ? ExpoGoSpacing.xs : ExpoGoSpacing.screen,
            canPop ? ExpoGoSpacing.xs : ExpoGoSpacing.xl,
            ExpoGoSpacing.screen,
            ExpoGoSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (canPop)
                    IconButton(
                      tooltip: 'Voltar',
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              if (subtitle != null)
                Padding(
                  padding: EdgeInsets.only(
                    left: canPop ? ExpoGoSpacing.md : 0,
                    top: ExpoGoSpacing.xs,
                  ),
                  child: Text(
                    subtitle!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              if (bottom != null) ...[
                const SizedBox(height: ExpoGoSpacing.lg),
                Padding(
                  padding: EdgeInsets.only(left: canPop ? ExpoGoSpacing.md : 0),
                  child: bottom!,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Aviso quando o armazenamento local não está disponível — nada é
/// simulado: sem armazenamento, não há o que mostrar nem onde guardar.
class StoreUnavailableNotice extends StatelessWidget {
  const StoreUnavailableNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(ExpoGoSpacing.xl),
        child: Text(
          'Seus dados pessoais ainda não estão disponíveis neste aparelho.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
