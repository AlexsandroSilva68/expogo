import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../map/explore_map_screen.dart';
import '../map/map_assets.dart';
import '../place_selection/destination_selection_screen.dart';
import '../shell/app_shell.dart';

/// Início — "Eu sei onde quero ir."
///
/// Só o que começa uma navegação:
///
/// - **"Para onde você quer ir?"**: busca o destino; depois o ExpoGo
///   pergunta de onde o visitante vai começar.
/// - **Atalhos** (Expositores, Ruas e avenidas, Pontos de interesse): a
///   mesma busca, já na aba do atalho.
/// - **"Explore a planta da feira"**: abre o mapa real da feira.
///
/// Favoritos, visitas e gastos ficam em "Minha feira" — não aqui. Nada de
/// distância, tempo ou "perto de você": a posição vem do checkpoint que o
/// visitante confirma (`CLAUDE.md` §11.1, §14).
class HomeScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Planta usada no cartão do mapa. Injetável para testes.
  final ImageProvider? mapPlan;

  const HomeScreen({
    super.key,
    required this.controller,
    this.mapPlan = const AssetImage(abcasaPlanAsset),
  });

  void _startRoute(
    BuildContext context,
    DestinationTab tab, {
    bool focusSearch = false,
  }) {
    final shell = AppShellScope.maybeOf(context);
    if (shell != null) {
      shell.startRoute(destinationTab: tab, focusSearch: focusSearch);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: destinationSelectionRouteName),
        builder: (_) => DestinationSelectionScreen(
          controller: controller,
          initialTab: tab,
          autofocusSearch: focusSearch,
        ),
      ),
    );
  }

  void _openMap(BuildContext context) {
    final shell = AppShellScope.maybeOf(context);
    if (shell != null) {
      shell.openMap();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExploreMapScreen(
          graph: controller.graph,
          transform: controller.spatialTransform,
          plan: mapPlan,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _Header(
            onSearch: () => _startRoute(
              context,
              DestinationTab.expositores,
              focusSearch: true,
            ),
          ),
          Container(
            // Folha clara sobre o fim do cabeçalho azul-marinho.
            transform: Matrix4.translationValues(0, -ExpoGoSpacing.xl, 0),
            decoration: const BoxDecoration(
              color: ExpoGoColors.background,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(ExpoGoRadius.xl),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.screen,
              ExpoGoSpacing.xl,
              ExpoGoSpacing.screen,
              ExpoGoSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _Shortcut(
                          key: const Key('home-shortcut-expositores'),
                          icon: Icons.storefront_rounded,
                          label: 'Expositores',
                          onTap: () =>
                              _startRoute(context, DestinationTab.expositores),
                        ),
                      ),
                      const SizedBox(width: ExpoGoSpacing.md),
                      Expanded(
                        child: _Shortcut(
                          key: const Key('home-shortcut-ruas'),
                          icon: Icons.add_road_rounded,
                          label: 'Ruas e\navenidas',
                          onTap: () =>
                              _startRoute(context, DestinationTab.ruas),
                        ),
                      ),
                      const SizedBox(width: ExpoGoSpacing.md),
                      Expanded(
                        child: _Shortcut(
                          key: const Key('home-shortcut-pois'),
                          icon: Icons.star_rounded,
                          label: 'Pontos de\ninteresse',
                          onTap: () =>
                              _startRoute(context, DestinationTab.pois),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: ExpoGoSpacing.lg),
                _MapCard(plan: mapPlan, onTap: () => _openMap(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Faixa azul-marinho com a marca, a mensagem e a busca.
class _Header extends StatelessWidget {
  final VoidCallback onSearch;

  const _Header({required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      color: ExpoGoColors.navy,
      padding: EdgeInsets.fromLTRB(
        ExpoGoSpacing.screen,
        top + ExpoGoSpacing.xl,
        ExpoGoSpacing.screen,
        ExpoGoSpacing.xl * 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExpoGoWordmark(fontSize: 40, onDark: true, showSymbol: false),
          const SizedBox(height: ExpoGoSpacing.sm),
          Text(
            'Navegue pela feira\ncom mais facilidade',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: Colors.white, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: ExpoGoSpacing.xl),
          Semantics(
            button: true,
            label: 'Para onde você quer ir? Buscar destino',
            excludeSemantics: true,
            child: Material(
              color: ExpoGoColors.surface,
              borderRadius: BorderRadius.circular(ExpoGoRadius.md),
              child: InkWell(
                key: const Key('home-search'),
                borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                onTap: onSearch,
                child: const Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: ExpoGoSpacing.lg,
                    vertical: ExpoGoSpacing.lg,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search, color: ExpoGoColors.textSecondary),
                      SizedBox(width: ExpoGoSpacing.md),
                      Expanded(
                        child: Text(
                          'Para onde você quer ir?',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ExpoGoColors.textSecondary,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Atalho quadrado: ícone azul e rótulo.
class _Shortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _Shortcut({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ExpoGoColors.surface,
      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      elevation: 1,
      shadowColor: Colors.black26,
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: ExpoGoSpacing.lg,
            horizontal: ExpoGoSpacing.xs,
          ),
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: ExpoGoColors.primarySoft,
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                child: Icon(icon, color: ExpoGoColors.primary, size: 28),
              ),
              const SizedBox(height: ExpoGoSpacing.sm),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.3,
                  color: ExpoGoColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Explore a planta da feira" — a planta real, que abre o mapa.
class _MapCard extends StatelessWidget {
  final ImageProvider? plan;
  final VoidCallback onTap;

  const _MapCard({required this.plan, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Explore a planta da feira. Abre o mapa.',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        child: Material(
          color: ExpoGoColors.navy,
          child: InkWell(
            key: const Key('home-map-card'),
            onTap: onTap,
            child: SizedBox(
              height: 220,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (plan != null)
                    Image(
                      image: plan!,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -0.1),
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x110B2545), Color(0xE60B2545)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: ExpoGoSpacing.lg,
                    right: ExpoGoSpacing.lg,
                    bottom: ExpoGoSpacing.lg,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Explore a planta da feira',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: ExpoGoSpacing.xs),
                              Text(
                                'Encontre expositores, pontos de interesse '
                                'e crie sua rota.',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: ExpoGoSpacing.md),
                        Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.chevron_right_rounded,
                            color: ExpoGoColors.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
