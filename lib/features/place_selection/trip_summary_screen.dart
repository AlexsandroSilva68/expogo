import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../route/recommended_route_screen.dart';

/// Confirmação de origem e destino antes de calcular a rota.
///
/// "Continuar" encaminha para `RecommendedRouteScreen`, que dispara o
/// cálculo real (Fase 4.4). A confirmação em si continua não calculando
/// nada — e o avanço interativo por checkpoint segue fora do escopo
/// (Fase 4.5).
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
                            builder: (_) => RecommendedRouteScreen(
                              controller: controller,
                            ),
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
