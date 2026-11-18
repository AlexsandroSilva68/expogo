import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import 'trip_exit.dart';

/// Opções gerais da navegação (os "⋯"): **Alterar destino** e **Encerrar
/// navegação**.
///
/// O que ajuda quando a rota dá errado (errei o caminho, caminho
/// bloqueado) fica no botão "Preciso de ajuda", à vista no painel — ver
/// `navigation_help.dart`.
Future<void> showNavigationOptions(
  BuildContext context,
  NavigationSessionController controller, {
  required VoidCallback onFinish,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const Key('nav-destino'),
            leading: const Icon(Icons.edit_location_alt_outlined),
            title: const Text('Alterar destino'),
            subtitle: const Text('Encerra esta rota e escolhe outro destino.'),
            onTap: () => Navigator.pop(context, 'destino'),
          ),
          ListTile(
            key: const Key('nav-encerrar'),
            leading: const Icon(Icons.close_rounded),
            title: const Text('Encerrar navegação'),
            onTap: () => Navigator.pop(context, 'encerrar'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case 'destino':
      finishTripAndStartNewRoute(context, controller);
    case 'encerrar':
      onFinish();
  }
}
