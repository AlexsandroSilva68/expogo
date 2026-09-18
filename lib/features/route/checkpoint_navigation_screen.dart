import 'package:flutter/material.dart';

import '../../app/checkpoint_session.dart';
import '../../app/navigation_session_controller.dart';
import '../../domain/instructions/route_checkpoint.dart';

/// Navegação por etapas, com progressão confirmada pelo usuário (Fase 4.5).
///
/// Apresenta a instrução atual e um botão de confirmação. Nada avança
/// sozinho: não há timer, heurística, sensor ou pedômetro decidindo que o
/// visitante chegou a um checkpoint — a posição lógica é o último
/// checkpoint que ele confirmou (`CLAUDE.md` §14).
///
/// Progresso discreto ("Etapa X de Y"), nunca percentual, distância
/// restante ou tempo estimado — `weight` é custo geométrico relativo, não
/// metro.
///
/// Fora desta fase: detecção automática de checkpoint, desvio, reroute,
/// mapa, câmera, HUD, voz e sensores.
class CheckpointNavigationScreen extends StatelessWidget {
  final NavigationSessionController controller;

  const CheckpointNavigationScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Seguindo a rota')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final session = controller.checkpointSession;
          if (session == null) {
            // Defensivo: só se chega aqui pela tela de rota, que inicia a
            // sessão antes de navegar.
            return _NoSessionView(onBack: () => Navigator.of(context).maybePop());
          }
          return _SessionView(
            session: session,
            onConfirm: controller.confirmCheckpoint,
            onBack: controller.goBackOneCheckpoint,
          );
        },
      ),
    );
  }
}

class _SessionView extends StatelessWidget {
  final CheckpointSession session;

  /// Recebe o checkpoint sendo confirmado, não um "avançar": é o que faz um
  /// segundo toque repetido ser inofensivo.
  final void Function(RouteCheckpoint checkpoint) onConfirm;
  final VoidCallback onBack;

  const _SessionView({
    required this.session,
    required this.onConfirm,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final destino = session.route.destination.displayName;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('Destino: $destino', style: theme.textTheme.bodyMedium),
        const Divider(height: 32),
        if (session.hasArrived) ...[
          Icon(
            Icons.flag_outlined,
            size: 48,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text('Você chegou a $destino.', style: theme.textTheme.titleMedium),
        ] else ...[
          Text(
            'Etapa ${session.currentStepNumber} de ${session.totalSteps}',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          Text(
            session.currentInstructionText!,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            // O checkpoint vem do estado renderizado: depois da primeira
            // confirmação, este mesmo botão (ainda não reconstruído) passa
            // a apontar para um checkpoint já confirmado, e o controller
            // ignora — sem avanço duplo e sem debounce por tempo.
            onPressed: () => onConfirm(session.pendingCheckpoint!),
            child: const Text('Cheguei aqui'),
          ),
        ],
        if (session.confirmedSteps > 0)
          TextButton(
            onPressed: onBack,
            child: const Text('Voltar uma etapa'),
          ),
      ],
    );
  }
}

class _NoSessionView extends StatelessWidget {
  final VoidCallback onBack;

  const _NoSessionView({required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'A navegação não está ativa.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            TextButton(onPressed: onBack, child: const Text('Voltar')),
          ],
        ),
      ),
    );
  }
}
