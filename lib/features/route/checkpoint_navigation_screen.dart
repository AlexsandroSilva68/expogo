import 'package:flutter/material.dart';

import '../../app/checkpoint_session.dart';
import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/instructions/route_checkpoint.dart';
import '../../domain/instructions/route_instruction.dart';
import '../../domain/instructions/route_reference.dart';
import 'trip_exit.dart';

/// Navegação por etapas, com progressão confirmada pelo usuário (Fase 4.5,
/// refinada visualmente na 4.6A.1).
///
/// Nada avança sozinho: não há timer, heurística, sensor ou pedômetro
/// decidindo que o visitante chegou a um checkpoint — a posição lógica é o
/// último checkpoint que ele confirmou (`CLAUDE.md` §14). A lógica da
/// sessão (`CheckpointSession`) não mudou nesta fase; só a apresentação.
///
/// Progresso discreto, derivado **exclusivamente** de
/// `confirmedSteps`/`totalSteps` — nunca percentual de distância,
/// distância restante, tempo estimado ou posição contínua. `weight` é
/// custo geométrico relativo, não metro.
///
/// Fora desta fase: detecção automática de checkpoint, desvio, reroute,
/// mapa, câmera, HUD, voz e sensores.
class CheckpointNavigationScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// O que fazer ao finalizar a navegação, depois de o controller limpar o
  /// estado da viagem. Por padrão volta à Home removendo as telas da
  /// viagem anterior da pilha; testes injetam um espião.
  final void Function(BuildContext context)? onFinished;

  const CheckpointNavigationScreen({
    super.key,
    required this.controller,
    this.onFinished,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Seguindo a rota')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final session = controller.checkpointSession;
            if (session == null) {
              // Defensivo: só se chega aqui pela tela de rota, que inicia a
              // sessão antes de navegar.
              return _NoSessionView(
                onBack: () => Navigator.of(context).maybePop(),
              );
            }
            return _SessionView(
              session: session,
              onConfirm: controller.confirmCheckpoint,
              onBack: controller.goBackOneCheckpoint,
              onFinish: () => finishTripAndReturnHome(
                context,
                controller,
                onFinished: onFinished,
              ),
            );
          },
        ),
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
  final VoidCallback onFinish;

  const _SessionView({
    required this.session,
    required this.onConfirm,
    required this.onBack,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final destino = session.route.destination.displayName;
    // Lido uma única vez: o rótulo abaixo e o botão precisam falar do
    // **mesmo objeto**, porque a autorização de `confirmCheckpoint` é por
    // identidade de instância (`identical`). Nada aqui cria checkpoint.
    final pendente = session.pendingCheckpoint;

    return ListView(
      padding: const EdgeInsets.all(ExpoGoSpacing.screen),
      children: [
        Text('DESTINO', style: theme.textTheme.labelMedium),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(destino, style: theme.textTheme.titleLarge),
        const SizedBox(height: ExpoGoSpacing.xl),
        if (session.hasArrived)
          _ArrivalCard(destino: destino)
        else
          _CurrentStepCard(session: session),
        const SizedBox(height: ExpoGoSpacing.xl),
        if (session.hasArrived)
          ElevatedButton.icon(
            onPressed: onFinish,
            icon: const Icon(Icons.check_rounded, size: 20),
            label: const Text('Finalizar navegação'),
          )
        else ...[
          // Diz em voz alta qual é o lugar que o botão confirma. Sem isso,
          // "Cheguei aqui" não tem referente visível: o visitante sabe a
          // instrução, mas não o ponto exato em que ela termina.
          _ConfirmationTarget(
            label: _checkpointLabel(pendente!, session, destino),
          ),
          const SizedBox(height: ExpoGoSpacing.md),
          ElevatedButton.icon(
            // O checkpoint vem do estado renderizado: depois da primeira
            // confirmação, este mesmo botão (ainda não reconstruído) passa
            // a apontar para um checkpoint já confirmado, e o controller
            // ignora — sem avanço duplo e sem debounce por tempo.
            onPressed: () => onConfirm(pendente),
            icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
            label: const Text('Cheguei aqui'),
          ),
        ],
        // Continua disponível **também depois da chegada**: uma
        // confirmação acidental precisa ser corrigível antes de a viagem
        // ser encerrada.
        if (session.confirmedSteps > 0)
          TextButton(
            onPressed: onBack,
            child: const Text('Voltar uma etapa'),
          ),
      ],
    );
  }
}

/// Nome amigável do lugar que o checkpoint pendente representa.
///
/// Um cruzamento é nomeado pelos **campos estruturados** do nó
/// (`rua`/`avenida`), nunca pelo rótulo — os rótulos cadastrais têm
/// divergências conhecidas em relação à geometria. O checkpoint de chegada
/// é o próprio destino, e usa o nome de apresentação que o visitante
/// escolheu. Fora desses dois casos, não há nome confiável a afirmar, e o
/// texto se limita a "ao ponto indicado acima" em vez de expor um id.
String _checkpointLabel(
  RouteCheckpoint checkpoint,
  CheckpointSession session,
  String destino,
) {
  if (checkpoint.kind == RouteCheckpointKind.arrival) return destino;
  final crossing = CrossingReference.of(checkpoint.node);
  if (crossing != null) return crossing.fullName;
  return 'ao ponto indicado acima';
}

/// Linha discreta que nomeia o alvo da confirmação.
class _ConfirmationTarget extends StatelessWidget {
  final String label;

  const _ConfirmationTarget({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.place_outlined,
          size: 18,
          color: ExpoGoColors.textSecondary,
        ),
        const SizedBox(width: ExpoGoSpacing.sm),
        Expanded(
          child: Text(
            'Confirme quando chegar: $label',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Instrução atual em destaque, com o progresso por etapas acima.
class _CurrentStepCard extends StatelessWidget {
  final CheckpointSession session;

  const _CurrentStepCard({required this.session});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ExpoGoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Etapa ${session.currentStepNumber} de ${session.totalSteps}',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: ExpoGoSpacing.md),
          _StepProgress(
            confirmedSteps: session.confirmedSteps,
            totalSteps: session.totalSteps,
          ),
          const SizedBox(height: ExpoGoSpacing.xl),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ManeuverIcon(instruction: session.currentInstruction!),
              const SizedBox(width: ExpoGoSpacing.lg),
              Expanded(
                child: Text(
                  session.currentInstructionText!,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ícone da manobra, derivado da **semântica estrutural** da instrução.
///
/// Usa `RouteInstruction.kind` — que a Fase 3 já classificou a partir da
/// geometria do plano (`classifyTurn`, produto vetorial em coordenada de
/// domínio). A UI **não** recalcula geometria e **não** deduz lado a
/// partir do texto: se um dia o texto mudar de redação, o ícone continua
/// certo.
///
/// ## Por que "seguir" não é uma seta
///
/// Na partida o ExpoGo não sabe para onde o corpo ou o aparelho do
/// visitante estão apontando — não há bússola confiável, não há sensor
/// integrado nesta fase e a orientação é sempre relativa à última
/// calibração (`CLAUDE.md` §12). Uma seta para cima em "siga pela Avenida
/// Q" afirmaria conhecer essa direção. Por isso partida e continuação
/// usam uma placa de sinalização: ela comunica *a instrução da rota*, sem
/// prometer orientação absoluta.
///
/// Esquerda e direita, ao contrário, são relativas ao próprio sentido de
/// deslocamento na rota — o que a instrução realmente afirma —, então a
/// seta de curva é honesta.
class ManeuverIcon extends StatelessWidget {
  final RouteInstruction instruction;

  const ManeuverIcon({super.key, required this.instruction});

  /// Glifo de cada tipo de ação. Exposto para teste: é a ligação entre a
  /// semântica do domínio e o que aparece na tela.
  static IconData iconOf(RouteInstructionKind kind) => switch (kind) {
    RouteInstructionKind.turnLeft => Icons.turn_left_rounded,
    RouteInstructionKind.turnRight => Icons.turn_right_rounded,
    RouteInstructionKind.departure ||
    RouteInstructionKind.continueAhead => Icons.signpost_rounded,
  };

  /// Descrição para leitores de tela, na mesma semântica do ícone.
  static String semanticsOf(RouteInstructionKind kind) => switch (kind) {
    RouteInstructionKind.turnLeft => 'Curva à esquerda',
    RouteInstructionKind.turnRight => 'Curva à direita',
    RouteInstructionKind.departure => 'Início da rota',
    RouteInstructionKind.continueAhead => 'Siga em frente',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: ExpoGoColors.primarySoft,
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      ),
      padding: const EdgeInsets.all(ExpoGoSpacing.sm),
      child: Icon(
        iconOf(instruction.kind),
        size: 32,
        color: ExpoGoColors.primary,
        semanticLabel: semanticsOf(instruction.kind),
      ),
    );
  }
}

/// Progresso por etapas: um marcador por checkpoint confirmável, mais o
/// ponto de partida.
///
/// Derivado **só** de `confirmedSteps`/`totalSteps`. Não representa metros,
/// percentual de distância física nem posição contínua — é a contagem
/// objetiva do que o usuário confirmou.
///
/// Acima de [_StepProgress.maxDots] etapas os marcadores viram uma barra, porque uma
/// fileira de 12 bolinhas não é mais legível de relance. Os dois modos
/// mostram exatamente a mesma fração.
class _StepProgress extends StatelessWidget {
  final int confirmedSteps;
  final int totalSteps;

  static const int maxDots = 8;

  const _StepProgress({required this.confirmedSteps, required this.totalSteps});

  @override
  Widget build(BuildContext context) {
    if (totalSteps <= 0) return const SizedBox.shrink();

    final semantics = 'Etapa ${confirmedSteps + 1} de $totalSteps';

    if (totalSteps > maxDots) {
      return Semantics(
        label: semantics,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
          child: LinearProgressIndicator(
            value: confirmedSteps / totalSteps,
            minHeight: 6,
            backgroundColor: ExpoGoColors.border,
          ),
        ),
      );
    }

    return Semantics(
      label: semantics,
      child: Row(
        children: [
          for (var step = 0; step <= totalSteps; step++) ...[
            if (step > 0)
              Expanded(
                child: Container(
                  height: 3,
                  color: step <= confirmedSteps
                      ? ExpoGoColors.primary
                      : ExpoGoColors.border,
                ),
              ),
            _Dot(done: step <= confirmedSteps),
          ],
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final bool done;

  const _Dot({required this.done});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? ExpoGoColors.primary : ExpoGoColors.surface,
        border: Border.all(
          color: done ? ExpoGoColors.primary : ExpoGoColors.border,
          width: 2,
        ),
      ),
    );
  }
}

/// Chegada ao destino — estado terminal da sessão, antes do encerramento
/// explícito.
class _ArrivalCard extends StatelessWidget {
  final String destino;

  const _ArrivalCard({required this.destino});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ExpoGoCard(
      child: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              color: ExpoGoColors.primarySoft,
              shape: BoxShape.circle,
            ),
            padding: const EdgeInsets.all(ExpoGoSpacing.md),
            child: const Icon(
              Icons.check_rounded,
              size: 36,
              color: ExpoGoColors.success,
            ),
          ),
          const SizedBox(height: ExpoGoSpacing.lg),
          Text('Você chegou!', style: theme.textTheme.headlineSmall),
          const SizedBox(height: ExpoGoSpacing.sm),
          Text(
            destino,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: ExpoGoSpacing.xs),
          Text('Rota concluída', style: theme.textTheme.bodySmall),
        ],
      ),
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
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'A navegação não está ativa.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            TextButton(onPressed: onBack, child: const Text('Voltar')),
          ],
        ),
      ),
    );
  }
}
