import 'package:flutter/material.dart';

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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done();
      },
      child: Scaffold(
        backgroundColor: ExpoGoColors.navy,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(ExpoGoSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                const ExpoGoWordmark(fontSize: 44, onDark: true, showSymbol: false),
                const SizedBox(height: ExpoGoSpacing.md),
                Text('Navegue pela feira com mais facilidade.',
                    style: theme.textTheme.titleMedium?.copyWith(color: Colors.white)),
                const SizedBox(height: ExpoGoSpacing.sm),
                Text(
                  'Com a conta, você curte e comenta as novidades dos expositores. '
                  'Expositores entram com a conta do convite e publicam pelo app.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: Colors.white.withValues(alpha: 0.85)),
                ),
                const Spacer(flex: 2),
                FilledButton(
                  key: const Key('boas-vindas-entrar'),
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.white, foregroundColor: ExpoGoColors.navy,
                      minimumSize: const Size.fromHeight(52)),
                  onPressed: () => _account(AccountMode.signIn),
                  child: const Text('Entrar'),
                ),
                const SizedBox(height: ExpoGoSpacing.md),
                OutlinedButton(
                  key: const Key('boas-vindas-criar'),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white),
                      minimumSize: const Size.fromHeight(52)),
                  onPressed: () => _account(AccountMode.register),
                  child: const Text('Criar conta'),
                ),
                const SizedBox(height: ExpoGoSpacing.sm),
                TextButton(
                  key: const Key('boas-vindas-sem-conta'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: _done,
                  child: const Text('Continuar sem conta'),
                ),
                const SizedBox(height: ExpoGoSpacing.xs),
                Text(
                  'Mapa, rotas e Minha Feira funcionam sem conta, inclusive sem internet. '
                  'Você pode entrar depois pelo ícone de perfil.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: Colors.white.withValues(alpha: 0.75)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
