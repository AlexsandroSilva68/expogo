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
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.account});

  final BuyerAccount account;

  Future<void> _account(BuildContext context, AccountMode mode) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AccountScreen(account: account, initialMode: mode, closeOnSignIn: true)));
    if (account.signedIn && context.mounted) await _done(context);
  }

  Future<void> _done(BuildContext context) async {
    await account.markWelcomeSeen();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done(context);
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
                  onPressed: () => _account(context, AccountMode.signIn),
                  child: const Text('Entrar'),
                ),
                const SizedBox(height: ExpoGoSpacing.md),
                OutlinedButton(
                  key: const Key('boas-vindas-criar'),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white),
                      minimumSize: const Size.fromHeight(52)),
                  onPressed: () => _account(context, AccountMode.register),
                  child: const Text('Criar conta'),
                ),
                const SizedBox(height: ExpoGoSpacing.sm),
                TextButton(
                  key: const Key('boas-vindas-sem-conta'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () => _done(context),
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
