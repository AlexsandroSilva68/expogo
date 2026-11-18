import 'package:flutter/material.dart';

import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/account/buyer_account.dart';
import '../common/navy_header.dart';
import 'account_screen.dart';

/// Recursos pessoais (Novidades e Minha feira) só com a conta: sem login,
/// mostra o cabeçalho da aba e um cartão "Entre para…", com os botões
/// **Entrar** e **Criar conta**; com login, mostra [builder].
///
/// Reage à conta: ao entrar, a aba aparece na hora; ao sair, volta o
/// cartão. O que a pessoa vê depende só de [BuyerAccount.signedIn] — os
/// dados vêm do servidor (com o token) ou do banco local **da conta**.
class LoginRequired extends StatelessWidget {
  final BuyerAccount account;
  final String title;
  final String? subtitle;
  final IconData icon;
  final String headline;
  final String message;
  final WidgetBuilder builder;

  const LoginRequired({
    super.key,
    required this.account,
    required this.title,
    required this.icon,
    required this.headline,
    required this.message,
    required this.builder,
    this.subtitle,
  });

  void _open(BuildContext context, AccountMode mode) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AccountScreen(
        account: account,
        initialMode: mode,
        closeOnSignIn: true,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) {
        if (account.signedIn) return builder(context);
        final theme = Theme.of(context);
        return Scaffold(
          backgroundColor: ExpoGoColors.background,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NavyHeader(title: title, subtitle: subtitle),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(ExpoGoSpacing.screen),
                  children: [
                    ExpoGoCard(
                      key: const Key('login-necessario'),
                      padding: const EdgeInsets.all(ExpoGoSpacing.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: CircleAvatar(
                              radius: 30,
                              backgroundColor: ExpoGoColors.primarySoft,
                              child: Icon(icon, size: 30, color: ExpoGoColors.primary),
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.lg),
                          Text(
                            headline,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.sm),
                          Text(
                            message,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                          if (account.available) ...[
                            const SizedBox(height: ExpoGoSpacing.xl),
                            FilledButton(
                              key: const Key('login-necessario-entrar'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                              ),
                              onPressed: () => _open(context, AccountMode.signIn),
                              child: const Text('Entrar'),
                            ),
                            const SizedBox(height: ExpoGoSpacing.sm),
                            OutlinedButton(
                              key: const Key('login-necessario-criar'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                              ),
                              onPressed: () => _open(context, AccountMode.register),
                              child: const Text('Criar conta'),
                            ),
                          ] else ...[
                            const SizedBox(height: ExpoGoSpacing.lg),
                            Text(
                              'A conta precisa de conexão com o servidor da feira.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
