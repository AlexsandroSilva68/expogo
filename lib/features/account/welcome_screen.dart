import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../../data/account/buyer_account.dart';
import 'account_screen.dart';

/// Boas-vindas na primeira abertura (com servidor e sem conta): entrar,
/// criar conta ou continuar sem conta. A conta é opcional: o mapa, as
/// rotas e o Minha Feira funcionam sem ela, também offline. Respondida uma
/// vez, não volta (a conta continua no Perfil).
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.account});

  final BuyerAccount account;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  BuyerAccount get account => widget.account;

  /// A tela de conta (entrar ou criar) está aberta: outro toque não abre a
  /// segunda.
  bool _opening = false;

  /// O fechamento já começou: "Continuar sem conta", o Voltar do Android e
  /// o login concluído fecham a tela **uma única vez**, sem nunca fechar a
  /// rota de baixo. Marcado de forma síncrona, antes de qualquer `await`.
  bool _closing = false;

  Future<void> _account(AccountMode mode) async {
    if (_opening || _closing) return;
    _opening = true;
    try {
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              AccountScreen(account: account, initialMode: mode, closeOnSignIn: true)));
    } finally {
      _opening = false;
    }
    if (account.signedIn && mounted) await _done();
  }

  Future<void> _done() async {
    if (_closing) return;
    _closing = true;
    await account.markWelcomeSeen();
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      // Outra tela está por cima (ex.: a conta ainda fechando): fecha esta
      // rota pelo próprio objeto, sem tirar a de cima.
      Navigator.of(context).removeRoute(route);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soft = Colors.white.withValues(alpha: 0.82);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done();
      },
      child: Scaffold(
        backgroundColor: ExpoGoColors.navy,
        body: SafeArea(
          // Rolável: em telas baixas ou com fonte ampliada nada é cortado;
          // em telas normais, a marca fica no alto e as ações embaixo.
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Em telas baixas, o símbolo e a lista de benefícios saem
              // para que "Entrar", "Criar conta" e "Continuar sem conta"
              // apareçam sem rolar.
              final roomy = constraints.maxHeight >= 760;
              return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: ExpoGoSpacing.xl,
                vertical: ExpoGoSpacing.xl,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 2 * ExpoGoSpacing.xl,
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (roomy) ...[
                        const SizedBox(height: ExpoGoSpacing.lg),
                        const _BrandMark(),
                        const SizedBox(height: ExpoGoSpacing.lg),
                      ],
                      const ExpoGoWordmark(
                          fontSize: 44, onDark: true, showSymbol: false),
                      const SizedBox(height: ExpoGoSpacing.xs),
                      Text(AppConstants.tagline,
                          style: theme.textTheme.bodyMedium?.copyWith(color: soft)),
                      const SizedBox(height: ExpoGoSpacing.lg),
                      Text('Navegue pela feira com mais facilidade.',
                          style: theme.textTheme.headlineSmall
                              ?.copyWith(color: Colors.white, height: 1.25)),
                      if (roomy) ...[
                      const SizedBox(height: ExpoGoSpacing.lg),
                      const _Feature(
                        icon: Icons.near_me_rounded,
                        text: 'Rotas até expositores e pontos da feira, '
                            'acompanhadas pelo mapa ou pela câmera.',
                      ),
                      const _Feature(
                        icon: Icons.bookmarks_rounded,
                        text: 'Favoritos, visitas e gastos organizados em Minha feira.',
                      ),
                      const _Feature(
                        icon: Icons.campaign_rounded,
                        text: 'Com a conta, curta e comente as novidades dos expositores.',
                      ),
                      ],
                      const Spacer(),
                      const SizedBox(height: ExpoGoSpacing.lg),
                      FilledButton(
                        key: const Key('boas-vindas-entrar'),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: ExpoGoColors.navy,
                          minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
                        ),
                        onPressed: () => _account(AccountMode.signIn),
                        child: const Text('Entrar'),
                      ),
                      const SizedBox(height: ExpoGoSpacing.md),
                      OutlinedButton(
                        key: const Key('boas-vindas-criar'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.7)),
                          minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
                        ),
                        onPressed: () => _account(AccountMode.register),
                        child: const Text('Criar conta'),
                      ),
                      const SizedBox(height: ExpoGoSpacing.sm),
                      TextButton.icon(
                        key: const Key('boas-vindas-sem-conta'),
                        style: TextButton.styleFrom(foregroundColor: Colors.white),
                        onPressed: _done,
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                        label: const Text('Continuar sem conta'),
                      ),
                      const SizedBox(height: ExpoGoSpacing.xs),
                      Text(
                        'Mapa, rotas e Minha feira funcionam sem conta, inclusive sem '
                        'internet. Você pode entrar depois pelo ícone de perfil.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.72)),
                      ),
                    ],
                  ),
                ),
              ),
            );
            },
          ),
        ),
      ),
    );
  }
}

/// Símbolo da marca num quadrado arredondado: o mesmo ícone de navegação
/// da marca, sem asset gráfico.
class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ExcludeSemantics(
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: ExpoGoColors.primary,
            borderRadius: BorderRadius.circular(ExpoGoRadius.xl),
          ),
          child: const Icon(Icons.near_me_rounded, color: Colors.white, size: 30),
        ),
      ),
    );
  }
}

/// Linha de benefício: ícone discreto e texto curto.
class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ExpoGoSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(ExpoGoRadius.md),
            ),
            child: Icon(icon, color: ExpoGoColors.primarySoft, size: 20),
          ),
          const SizedBox(width: ExpoGoSpacing.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: ExpoGoSpacing.sm),
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.9)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
