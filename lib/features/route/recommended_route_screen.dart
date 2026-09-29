import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../app/recommended_route.dart';
import '../../app/route_request_status.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/catalog/place.dart';
import 'checkpoint_navigation_screen.dart';
import 'trip_exit.dart';

/// "Rota recomendada" — última tela antes de começar a andar.
///
/// Desde a Fase 4.6A.1 ela tem duas responsabilidades de **apresentação**,
/// que antes estavam espalhadas em duas telas:
///
/// 1. confirmar visualmente a viagem escolhida (origem e destino);
/// 2. mostrar a rota calculada.
///
/// A `TripSummaryScreen` saiu do fluxo por isso: ela mostrava origem e
/// destino num passo separado e pedia "Continuar", e esta tela repetia as
/// mesmas duas linhas em seguida. Uma tela só, com a mesma informação e o
/// resultado junto, é menos toque e menos redundância.
///
/// A tela **não** calcula nada: pede o cálculo ao
/// `NavigationSessionController` e renderiza o estado. A semântica do
/// roteador é intocada — nada aqui recalcula `Dmin`, tolerância, mudanças
/// de via ou esquerda/direita.
///
/// Não há distância nem tempo: `weight` é custo geométrico relativo, nunca
/// metro (CLAUDE.md §7.1). Mapa, câmera e sensores continuam fora (Fase
/// 4.7+).
class RecommendedRouteScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Sempre `true` em produção: entrar na tela é o que dispara o cálculo
  /// real. `false` existe para testes de widget que precisam controlar o
  /// momento do disparo — mesmo papel de `AppBootScreen.autoInitialize`.
  final bool autoCalculate;

  /// O que fazer depois de encerrar a viagem no caso de custo zero, já com
  /// o estado limpo pelo controller. Por padrão volta à Home removendo as
  /// telas da viagem da pilha; testes injetam um espião.
  final void Function(BuildContext context)? onFinished;

  const RecommendedRouteScreen({
    super.key,
    required this.controller,
    this.autoCalculate = true,
    this.onFinished,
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
    // (`DestinationSelectionScreen`) ainda está montada observando o mesmo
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
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            return switch (controller.routeStatus) {
              RouteRequestStatus.idle ||
              RouteRequestStatus.calculating => const _CalculatingView(),
              RouteRequestStatus.ready => _RouteView(
                route: controller.route!,
                // Custo zero: o visitante já está no destino e nunca terá
                // etapa para confirmar, então o encerramento explícito
                // precisa estar aqui — é a única tela que ele alcança.
                onFinish: () => finishTripAndReturnHome(
                  context,
                  controller,
                  onFinished: widget.onFinished,
                ),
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
          SizedBox(height: ExpoGoSpacing.lg),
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

  /// Encerra a viagem sem passar pela navegação por etapas. Usado apenas
  /// no caso de custo zero (ver [RecommendedRouteScreen]).
  final VoidCallback onFinish;

  const _RouteView({
    required this.route,
    required this.onStartNavigation,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(ExpoGoSpacing.screen),
      children: [
        ExpoGoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _TripEndpoint(
                label: 'ORIGEM',
                icon: Icons.my_location_rounded,
                place: route.origin,
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: ExpoGoSpacing.md),
                child: Divider(height: 1),
              ),
              _TripEndpoint(
                label: 'DESTINO',
                icon: Icons.flag_rounded,
                place: route.destination,
              ),
            ],
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.xl),
        if (route.arrivesWithoutMoving) ...[
          // Origem e destino no mesmo ponto: rota válida de custo zero.
          // Não se inventa deslocamento, instrução nem checkpoint — e não
          // se oferece "Iniciar navegação", que não teria nenhuma etapa.
          ExpoGoCard(
            color: ExpoGoColors.primarySoft,
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_outline_rounded,
                  color: ExpoGoColors.primary,
                ),
                const SizedBox(width: ExpoGoSpacing.md),
                Expanded(
                  child: Text(
                    'Você já está no destino.',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: ExpoGoSpacing.xl),
          // Sem esta ação o custo zero ficava sem saída: a tela de
          // chegada — e com ela o "Finalizar navegação" — só existe na
          // navegação por etapas, que este caso nunca abre. A viagem
          // ficava presa com origem, destino e rota ainda escolhidos.
          ElevatedButton.icon(
            onPressed: onFinish,
            icon: const Icon(Icons.check_rounded, size: 20),
            label: const Text('Finalizar navegação'),
          ),
        ] else ...[
          Text('SUA ROTA', style: theme.textTheme.labelMedium),
          const SizedBox(height: ExpoGoSpacing.md),
          ExpoGoCard(
            padding: const EdgeInsets.symmetric(
              horizontal: ExpoGoSpacing.lg,
              vertical: ExpoGoSpacing.sm,
            ),
            child: Column(
              children: [
                for (var i = 0; i < route.instructionTexts.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _InstructionRow(
                    number: i + 1,
                    text: route.instructionTexts[i],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: ExpoGoSpacing.xl),
          ElevatedButton.icon(
            onPressed: onStartNavigation,
            icon: const Icon(Icons.navigation_rounded, size: 20),
            label: const Text('Iniciar navegação'),
          ),
        ],
        const SizedBox(height: ExpoGoSpacing.sm),
        // Voltar uma tela devolve a escolha do destino, e de lá a da
        // origem — a pilha que o usuário já percorreu. Nenhum atalho novo
        // de navegação foi criado para isso: um botão que pulasse direto
        // para a origem teria de desmontar telas intermediárias e
        // reordenar a pilha, complexidade sem retorno nesta fase.
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Mudar o destino'),
        ),
      ],
    );
  }
}

/// Uma ponta da viagem: rótulo, nome amigável e o detalhe do lugar.
///
/// O detalhe vem de `Place.subtitle`, que cada caminho de seleção já
/// preenche com o texto certo:
///
/// ```
/// ORIGEM          DESTINO
/// ZEEK            CIDADE PROIBIDA
/// Avenida Q       Utilidades
/// ```
///
/// Para origem por expositor, o nome é o do expositor e o detalhe é só o
/// lado escolhido — nunca o rótulo longo do cadastro ("Avenida Q — entre a
/// Rua 12 e a Rua 11 — ao lado de 3UD PLASTIC"), que repetia contexto
/// irrelevante para quem já sabe onde está. O rótulo longo só aparece
/// quando é o único jeito de diferenciar dois pontos do mesmo expositor na
/// mesma via.
///
/// `technicalId` nunca é exibido.
class _TripEndpoint extends StatelessWidget {
  final String label;
  final IconData icon;
  final Place place;

  const _TripEndpoint({
    required this.label,
    required this.icon,
    required this.place,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = place.subtitle;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: ExpoGoColors.primary),
        const SizedBox(width: ExpoGoSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelMedium),
              const SizedBox(height: ExpoGoSpacing.xs),
              Text(place.displayName, style: theme.textTheme.titleMedium),
              if (detail != null) ...[
                const SizedBox(height: 2),
                Text(detail, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _InstructionRow extends StatelessWidget {
  final int number;
  final String text;

  const _InstructionRow({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: ExpoGoColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: theme.textTheme.labelMedium?.copyWith(
                color: ExpoGoColors.primaryDark,
              ),
            ),
          ),
          const SizedBox(width: ExpoGoSpacing.md),
          Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
        ],
      ),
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
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.info_outline,
              size: 48,
              color: ExpoGoColors.textSecondary,
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: ExpoGoSpacing.lg),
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
