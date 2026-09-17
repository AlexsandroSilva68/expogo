import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';

/// Confirmação simples de origem e destino — limite da Fase 4.3.
///
/// "Continuar" **não calcula rota nenhuma**: só encaminha para um
/// placeholder claramente marcado como pertencente à Fase 4.4
/// (`MulticriteriaRouter`, `RoutePlan`, instruções e checkpoints entram
/// lá, não aqui).
class TripSummaryScreen extends StatelessWidget {
  final NavigationSessionController controller;

  const TripSummaryScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final origin = controller.origin;
        final destination = controller.destination;

        return Scaffold(
          appBar: AppBar(title: const Text('Confirmar')),
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Você está em: ${origin?.displayName ?? '—'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Destino: ${destination?.displayName ?? '—'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: controller.hasOriginAndDestination
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const _RoutePlaceholderScreen(),
                          ),
                        )
                      : null,
                  child: const Text('Continuar'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Placeholder explícito da Fase 4.4 — cálculo de rota real entra lá, não
/// aqui.
class _RoutePlaceholderScreen extends StatelessWidget {
  const _RoutePlaceholderScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rota')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'O cálculo da rota chega na próxima fase.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
