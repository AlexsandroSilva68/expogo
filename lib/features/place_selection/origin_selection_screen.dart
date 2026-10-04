import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import 'crossing_origin_screen.dart';
import 'expositor_origin_screen.dart';
import 'poi_origin_screen.dart';

/// Como o visitante prefere dizer onde está.
///
/// Três formas, porque são três coisas diferentes que uma pessoa
/// reconhece numa feira: o estande em que está, o cruzamento em que está,
/// ou um ponto de interesse. A Fase 4.3 oferecia só uma lista plana das
/// 885 referências, e isso misturava as três perguntas numa busca textual.
enum OriginKind { expositor, pointOfInterest, street }

/// "Onde você está?" — primeiro passo da seleção de origem.
///
/// ## Por que esta tela mudou (Fase 4.6A.1)
///
/// No teste no aparelho, buscar `ZEEK` na lista única de referências
/// trazia também pontos vizinhos, porque o `rotulo_app` da 3UD PLASTIC
/// menciona ZEEK ("Avenida P — entre a Rua 12 e a Rua 11 — ao lado de
/// ZEEK"). O visitante via "Avenida P" como se fosse um lado da ZEEK, que
/// não é. O conserto não foi filtrar melhor o texto: foi separar a
/// pergunta "qual lugar eu reconheço?" da pergunta "qual ponto navegável
/// representa minha posição?".
///
/// Aqui só se escolhe a **forma**. Cada caminho resolve o ponto real por
/// relação estrutural, nunca por texto de rótulo.
///
/// Nada infere posição por GPS, sensor ou pedômetro: a origem continua
/// sendo sempre escolha explícita do usuário (CLAUDE.md §9/§13).
class OriginSelectionScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Abre a etapa correspondente à forma escolhida. Por padrão empurra a
  /// tela real; testes de widget injetam um espião para verificar o
  /// encaminhamento sem montar as telas seguintes.
  final void Function(BuildContext context, OriginKind kind)? onKindSelected;

  const OriginSelectionScreen({
    super.key,
    required this.controller,
    this.onKindSelected,
  });

  void _select(BuildContext context, OriginKind kind) {
    final handler = onKindSelected ?? _pushDefault;
    handler(context, kind);
  }

  void _pushDefault(BuildContext context, OriginKind kind) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => switch (kind) {
          OriginKind.expositor => ExpositorOriginScreen(controller: controller),
          OriginKind.pointOfInterest => PoiOriginScreen(controller: controller),
          OriginKind.street => CrossingOriginScreen(controller: controller),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            0,
            ExpoGoSpacing.screen,
            ExpoGoSpacing.screen,
          ),
          children: [
            Text(
              'De onde você vai\ncomeçar?',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: ExpoGoColors.textPrimary,
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.sm),
            Text(
              'Escolha seu ponto de partida.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: ExpoGoColors.textSecondary,
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.xl),
            _KindOption(
              icon: Icons.storefront_rounded,
              title: 'Expositor',
              description: 'Começar em um estande',
              onTap: () => _select(context, OriginKind.expositor),
            ),
            const SizedBox(height: ExpoGoSpacing.md),
            _KindOption(
              icon: Icons.add_road_rounded,
              title: 'Rua ou Avenida',
              description: 'Começar em uma via',
              onTap: () => _select(context, OriginKind.street),
            ),
            const SizedBox(height: ExpoGoSpacing.md),
            _KindOption(
              icon: Icons.local_activity_rounded,
              title: 'Ponto de interesse',
              description: 'Ex.: entradas, praças, serviços',
              onTap: () => _select(context, OriginKind.pointOfInterest),
            ),
          ],
        ),
      ),
    );
  }
}

class _KindOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _KindOption({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: ExpoGoColors.surface,
      borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: ExpoGoTouch.minHeight),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
            border: Border.all(color: ExpoGoColors.border),
          ),
          padding: const EdgeInsets.all(ExpoGoSpacing.lg),
          child: Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: ExpoGoColors.primary,
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                padding: const EdgeInsets.all(ExpoGoSpacing.md),
                child: Icon(icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: ExpoGoSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: ExpoGoSpacing.xs),
                    Text(description, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
