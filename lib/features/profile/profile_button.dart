import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../more/more_screen.dart';
import '../shell/app_shell.dart';

/// Ícone de perfil no canto superior direito da aba Início: abre o Perfil
/// (conta, configurações do app e informações). Com a conta, mostra a
/// inicial do nome.
///
/// Fora do app em abas (testes de tela isolada), não aparece.
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key, this.controller, this.onDark = true});

  /// Opcional: sem ele, vem do app em abas.
  final NavigationSessionController? controller;

  /// Sobre fundo escuro (cabeçalho azul-marinho) ou claro (barra de busca
  /// branca do Início).
  final bool onDark;

  static void open(BuildContext context, NavigationSessionController controller) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => ProfileScreen(controller: controller)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller ?? AppShellScope.maybeOf(context)?.widget.controller;
    if (c == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: c.account,
      builder: (context, _) {
        final name = c.account.signedIn ? (c.account.name ?? c.account.email ?? '') : '';
        final initial = name.trim().isEmpty ? null : name.trim()[0].toUpperCase();
        return Semantics(
          button: true,
          label: c.account.signedIn ? 'Perfil de $name' : 'Perfil e configurações',
          excludeSemantics: true,
          child: IconButton(
            key: const Key('perfil'),
            tooltip: 'Perfil',
            onPressed: () => open(context, c),
            icon: initial == null
                ? Icon(Icons.account_circle_outlined,
                    color: onDark ? Colors.white : ExpoGoColors.textSecondary, size: 30)
                : CircleAvatar(
                    radius: 15,
                    backgroundColor: onDark ? Colors.white : ExpoGoColors.navy,
                    child: Text(initial,
                        style: TextStyle(
                            color: onDark ? ExpoGoColors.navy : Colors.white,
                            fontWeight: FontWeight.w800)),
                  ),
          ),
        );
      },
    );
  }
}
