import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../route/recommended_route_screen.dart';
import '../shell/app_shell.dart';
import 'destination_selection_screen.dart';
import 'origin_selection_screen.dart';

/// Próximo passo do fluxo de rota depois de escolher o **destino**: se a
/// origem ainda não foi dita, "De onde você vai começar?"; senão, a rota
/// recomendada.
///
/// O fluxo da Home é "destino primeiro" (o visitante que já sabe para onde
/// vai). A escolha de origem continua a mesma de antes — expositor e lado,
/// rua ou avenida, ponto de interesse —, só muda a ordem das perguntas.
Future<void> continueAfterDestination(
  BuildContext context,
  NavigationSessionController controller,
) {
  if (controller.origin == null) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: originSelectionRouteName),
        builder: (_) => OriginSelectionScreen(controller: controller),
      ),
    );
  }
  return _pushRoute(context, controller);
}

/// Próximo passo depois de escolher a **origem**: o destino, se ainda não
/// há; senão, a rota recomendada.
Future<void> continueAfterOrigin(
  BuildContext context,
  NavigationSessionController controller,
) {
  if (controller.destination == null) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: destinationSelectionRouteName),
        builder: (_) => DestinationSelectionScreen(controller: controller),
      ),
    );
  }
  return _pushRoute(context, controller);
}

/// Rota, navegação e chegada são tela cheia (sem a barra inferior).
Future<void> _pushRoute(
  BuildContext context,
  NavigationSessionController controller,
) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      builder: (_) => RecommendedRouteScreen(controller: controller),
    ),
  );
}
