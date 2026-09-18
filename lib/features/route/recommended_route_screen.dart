import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../app/recommended_route.dart';
import '../../app/route_request_status.dart';
import 'checkpoint_navigation_screen.dart';

/// "Rota recomendada" — fim do fluxo da Fase 4.4.
///
/// Apresenta origem e destino pelos nomes amigáveis do `Place` e a
/// sequência de instruções produzida pelo pipeline das Fases 2 e 3. A tela
/// **não** calcula nada: pede o cálculo ao `NavigationSessionController` e
/// renderiza o estado.
///
/// Deliberadamente fora desta fase: "Cheguei aqui", avanço por checkpoint,
/// progresso interativo, mapa, câmera e sensores (Fase 4.5+). Também não
/// há distância nem tempo — `weight` é custo geométrico relativo, nunca
/// metro (CLAUDE.md §7.1).
class RecommendedRouteScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Sempre `true` em produção: entrar na tela é o que dispara o cálculo
  /// real. `false` existe para testes de widget que precisam controlar o
  /// momento do disparo — mesmo papel de `AppBootScreen.autoInitialize`.
  final bool autoCalculate;

  const RecommendedRouteScreen({
    super.key,
    required this.controller,
    this.autoCalculate = true,
  });

  @override
  State<RecommendedRouteScreen> createState() => _RecommendedRouteScreenState();
}

class _RecommendedRouteScreenState extends State<RecommendedRouteScreen> {
  @override
  void initState() {
    super.initState();
    if (!widget.autoCalculate) return;

    // Agendado para depois do frame, não chamado aqui direto:
    // `calculateRoute` faz `notifyListeners()` de forma **síncrona** antes
    // do primeiro `await`, e durante a transição a tela anterior
    // (`TripSummaryScreen`) ainda está montada observando o mesmo
    // controller. Notificar no meio da construção marcaria aquela árvore
    // para rebuild durante o build — o clássico "setState() or
    // markNeedsBuild() called during build". Adiar um frame resolve sem
    // remover a notificação, que o controller precisa fazer.
    //
    // Dispara uma única vez (callback registrado só no `initState`) e não
    // dispara nada se a tela sair antes do frame terminar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Sem `await`: o estado "calculando" já está na tela desde o
      // primeiro frame.
      widget.controller.calculateRoute();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rota recomendada')),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          return switch (controller.routeStatus) {
            RouteRequestStatus.idle ||
            RouteRequestStatus.calculating => const _CalculatingView(),
            RouteRequestStatus.ready => _RouteView(
              route: controller.route!,
              onStartNavigation: () {
                // Fora do build (dentro de um handler de toque): o
                // `notifyListeners()` de `startNavigation` é seguro aqui.
                controller.startNavigation();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        CheckpointNavigationScreen(controller: controller),
                  ),
                );
              },
            ),
            RouteRequestStatus.unavailable => _RouteMessageView(
              message: _unavailableMessage(controller.routeUnavailableReason),
              onBack: () => Navigator.of(context).maybePop(),
            ),
            RouteRequestStatus.error => _RouteMessageView(
              message: 'Não foi possível calcular a rota.',
              onBack: () => Navigator.of(context).maybePop(),
              onRetry: controller.calculateRoute,
            ),
          };
        },
      ),
    );
  }

  /// Texto amigável por motivo categórico — nunca o `reason` interno do
  /// roteador, nem id técnico.
  static String _unavailableMessage(RecommendedRouteUnavailableReason? reason) {
    return switch (reason) {
      RecommendedRouteUnavailableReason.destinationNotRoutable =>
        'Este local ainda não está disponível para navegação.',
      RecommendedRouteUnavailableReason.noRouteFound =>
        'Não encontramos um caminho entre esses dois pontos.',
      RecommendedRouteUnavailableReason.originNotInGraph =>
        'Não foi possível usar esse ponto de partida.',
      null => 'Não foi possível calcular a rota.',
    };
  }
}

class _CalculatingView extends StatelessWidget {
  const _CalculatingView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Calculando a rota recomendada…'),
        ],
      ),
    );
  }
}

class _RouteView extends StatelessWidget {
  final RecommendedRouteFound route;

  /// Inicia a navegação por etapas (Fase 4.5) sobre **esta** rota já
  /// calculada — nada é recalculado ao começar a seguir.
  final VoidCallback onStartNavigation;

  const _RouteView({required this.route, required this.onStartNavigation});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Nomes de apresentação do `Place` — nunca `GraphNode.id`,
        // `EXP001`, `P|PA0001` e afins.
        Text(
          'Você está em: ${route.origin.displayName}',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 4),
        Text(
          'Destino: ${route.destination.displayName}',
          style: theme.textTheme.titleMedium,
        ),
        const Divider(height: 32),
        if (route.arrivesWithoutMoving)
          // Origem e destino no mesmo ponto: rota válida de custo zero.
          // Não se inventa deslocamento nem instrução.
          const Text('Você já está no destino.')
        else ...[
          Text('Rota recomendada', style: theme.textTheme.titleSmall),
          const SizedBox(height: 12),
          for (var i = 0; i < route.instructionTexts.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i + 1}. '),
                  Expanded(child: Text(route.instructionTexts[i])),
                ],
              ),
            ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: onStartNavigation,
            child: const Text('Iniciar navegação'),
          ),
        ],
      ],
    );
  }
}

class _RouteMessageView extends StatelessWidget {
  final String message;
  final VoidCallback onBack;
  final VoidCallback? onRetry;

  const _RouteMessageView({
    required this.message,
    required this.onBack,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline, size: 48),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (onRetry != null)
              ElevatedButton(
                onPressed: onRetry,
                child: const Text('Tentar novamente'),
              ),
            TextButton(
              onPressed: onBack,
              child: const Text('Ajustar origem ou destino'),
            ),
          ],
        ),
      ),
    );
  }
}
