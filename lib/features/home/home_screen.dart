import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../map/explore_map_screen.dart';
import '../place_selection/origin_selection_screen.dart';

/// Primeira Home do ExpoGo (Fase 4.6A).
///
/// Entrada do produto depois do boot: marca, contexto e a ação principal,
/// que leva ao fluxo funcional já existente (origem → destino → resumo →
/// rota recomendada → navegação por checkpoints).
///
/// ## O que esta tela deliberadamente NÃO tem
///
/// Só existe aqui o que o app realmente faz hoje: a rota e, desde o M3.1, o
/// mapa da feira. Sem busca global, favoritos, "Minha visita",
/// notificações ou perfil — nem como botão
/// desabilitado ou card decorativo, porque um controle com aparência de
/// funcionalidade pronta é uma promessa falsa. A seção "Como funciona"
/// descreve o fluxo real, e é isso que dá corpo à tela sem inventar
/// recurso.
///
/// Também não mostra distância em metros nem tempo estimado: `weight` é
/// custo geométrico relativo da planta (`CLAUDE.md` §7.1). E não afirma
/// saber onde o visitante está — a posição vem do checkpoint que ele
/// confirma (§14).
class HomeScreen extends StatelessWidget {
  final NavigationSessionController controller;

  const HomeScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        // Rolável de propósito: em telas pequenas ou com fonte ampliada o
        // conteúdo continua acessível, sem overflow.
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.xl,
            ExpoGoSpacing.screen,
            ExpoGoSpacing.xxl,
          ),
          children: [
            const ExpoGoWordmarkWithTagline(),
            const SizedBox(height: ExpoGoSpacing.xl),
            const _Greeting(),
            const SizedBox(height: ExpoGoSpacing.lg),
            _StartRouteCard(controller: controller),
            const SizedBox(height: ExpoGoSpacing.md),
            _ExploreMapCard(controller: controller),
            const SizedBox(height: ExpoGoSpacing.xl),
            const _HowItWorks(),
          ],
        ),
      ),
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Olá, visitante!', style: theme.textTheme.headlineSmall),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(
          'Encontre expositores, banheiros e pontos de apoio da feira — e '
          'siga até lá por etapas.',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }
}

/// Ação principal da Home: entra no fluxo real de navegação.
///
/// Só empurra a primeira tela do fluxo — nenhuma regra de seleção, rota ou
/// checkpoint é duplicada aqui.
class _StartRouteCard extends StatelessWidget {
  final NavigationSessionController controller;

  const _StartRouteCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ExpoGoCard(
      color: ExpoGoColors.navy,
      showBorder: false,
      padding: const EdgeInsets.all(ExpoGoSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.route_rounded,
                color: ExpoGoColors.primarySoft,
                size: 26,
              ),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Text(
                  'Navegar pela feira',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: ExpoGoSpacing.sm),
          Text(
            'Escolha onde você está e para onde deseja ir. O ExpoGo monta a '
            'rota recomendada e te guia por etapas.',
            style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: ExpoGoSpacing.lg),
          ElevatedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => OriginSelectionScreen(controller: controller),
              ),
            ),
            child: const Text('Começar uma rota'),
          ),
        ],
      ),
    );
  }
}

/// Entrada do mapa da feira (M3.1): só abre a planta — sem rota nem
/// posição do visitante.
class _ExploreMapCard extends StatelessWidget {
  final NavigationSessionController controller;

  const _ExploreMapCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ExpoGoCard(
      padding: const EdgeInsets.all(ExpoGoSpacing.lg),
      child: Row(
        children: [
          const Icon(Icons.map_outlined, color: ExpoGoColors.primary),
          const SizedBox(width: ExpoGoSpacing.md),
          Expanded(
            child: Text(
              'Veja a planta da feira com zoom.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: ExpoGoSpacing.sm),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ExploreMapScreen(
                  graph: controller.graph,
                  transform: controller.spatialTransform,
                ),
              ),
            ),
            child: const Text('Explorar a feira'),
          ),
        ],
      ),
    );
  }
}

/// Explica o fluxo que existe de fato — texto, não controle. Dá corpo à
/// Home sem simular funcionalidade.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  static const List<(IconData, String, String)> _steps = [
    (
      Icons.place_outlined,
      'Diga onde você está',
      'Escolha um ponto de referência reconhecível da feira.',
    ),
    (
      Icons.flag_outlined,
      'Escolha o destino',
      'Expositores, banheiros e outros pontos do catálogo.',
    ),
    (
      Icons.checklist_rounded,
      'Siga por etapas',
      'Uma instrução por vez; você confirma quando chega a cada ponto.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('COMO FUNCIONA', style: theme.textTheme.titleSmall),
        const SizedBox(height: ExpoGoSpacing.md),
        ExpoGoCard(
          padding: const EdgeInsets.symmetric(
            horizontal: ExpoGoSpacing.lg,
            vertical: ExpoGoSpacing.sm,
          ),
          child: Column(
            children: [
              for (var i = 0; i < _steps.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _Step(
                  icon: _steps[i].$1,
                  title: _steps[i].$2,
                  description: _steps[i].$3,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _Step({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: ExpoGoColors.primarySoft,
              borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
            ),
            child: Icon(icon, size: 20, color: ExpoGoColors.primary),
          ),
          const SizedBox(width: ExpoGoSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.labelMedium),
                const SizedBox(height: 2),
                Text(description, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
