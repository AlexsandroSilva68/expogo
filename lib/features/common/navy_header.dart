import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// Cabeçalho das telas de abas (Minha feira, Expositores, Novidades e as
/// telas internas do Minha feira): título grande escuro sobre fundo claro,
/// subtítulo opcional e "voltar" quando há tela anterior — o mesmo visual
/// limpo do Início (mapa com peças brancas flutuando).
///
/// O nome continua [NavyHeader] por compatibilidade; o fundo deixou de ser
/// azul-marinho.
class NavyHeader extends StatelessWidget {
  final String title;
  final String? subtitle;

  /// Conteúdo extra no fim do cabeçalho (ex.: campo de busca).
  final Widget? bottom;

  /// À direita do título.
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
    // Fundo claro: ícones escuros na barra de status.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: ExpoGoColors.surface,
          border: Border(bottom: BorderSide(color: ExpoGoColors.border)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              canPop ? ExpoGoSpacing.xs : ExpoGoSpacing.screen,
              canPop ? ExpoGoSpacing.xs : ExpoGoSpacing.lg,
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
                          color: ExpoGoColors.textPrimary,
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontSize: canPop ? 22 : 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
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
                      top: 2,
                    ),
                    child: Text(subtitle!, style: theme.textTheme.bodyMedium),
                  ),
                if (bottom != null) ...[
                  const SizedBox(height: ExpoGoSpacing.md),
                  Padding(
                    padding: EdgeInsets.only(left: canPop ? ExpoGoSpacing.md : 0),
                    child: bottom!,
                  ),
                ],
              ],
            ),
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
