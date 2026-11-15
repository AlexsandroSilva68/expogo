import 'package:flutter/material.dart';


import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../common/navy_header.dart';
import '../place_selection/searchable_picker.dart';
import '../shell/app_shell.dart';
import 'favoritos_screen.dart';
import 'gastos_screen.dart';
import 'relatorios_screen.dart';
import 'visitas_screen.dart';
import 'minha_feira_status.dart';

/// Minha feira — "Quero organizar minha experiência na feira."
///
/// Central pessoal do visitante: favoritos ("isso me interessa"), visitas
/// planejadas ("eu pretendo visitar") e gastos. Tudo guardado no aparelho,
/// separado da base espacial — nada aqui influencia rota ou navegação.
class MinhaFeiraScreen extends StatelessWidget {
  final NavigationSessionController controller;

  const MinhaFeiraScreen({super.key, required this.controller});

  void _open(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final store = ExpoGoAppScope.storeOf(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NavyHeader(
            title: 'Minha feira',
            subtitle: 'Organize sua visita à feira',
          ),
          Expanded(
            child: store == null
                ? const StoreUnavailableNotice()
                : ListenableBuilder(
                    listenable: store,
                    builder: (context, _) => ListView(
                      padding: const EdgeInsets.all(ExpoGoSpacing.screen),
                      children: [
                        if (MinhaFeiraStatus.blocksContent(store)) ...[
                          MinhaFeiraStatusView(store: store),
                        ] else ...[
                          _EntryCard(
                            key: const Key('minha-feira-favoritos'),
                            icon: Icons.star_rounded,
                            iconColor: ExpoGoColors.favorite,
                            title: 'Favoritos',
                            description:
                                'Seus expositores e pontos de interesse '
                                'salvos.',
                            onTap: () => _open(
                              context,
                              FavoritosScreen(controller: controller),
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.md),
                          _EntryCard(
                            key: const Key('minha-feira-visitas'),
                            icon: Icons.event_note_rounded,
                            iconColor: ExpoGoColors.primary,
                            title: 'Minhas visitas',
                            description:
                                'Planeje os expositores que pretende visitar '
                                'e marque os já visitados.',
                            onTap: () => _open(
                              context,
                              VisitasScreen(controller: controller),
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.md),
                          _EntryCard(
                            key: const Key('minha-feira-gastos'),
                            icon: Icons.account_balance_wallet_rounded,
                            iconColor: ExpoGoColors.success,
                            title: 'Meus gastos',
                            description:
                                'Defina um orçamento e registre seus gastos.',
                            onTap: () => _open(
                              context,
                              GastosScreen(controller: controller),
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.md),
                          _EntryCard(
                            key: const Key('minha-feira-relatorios'),
                            icon: Icons.insights_rounded,
                            iconColor: ExpoGoColors.insight,
                            title: 'Relatórios',
                            description:
                                'Analise sua participação na feira e exporte '
                                'seus dados.',
                            onTap: () => _open(
                              context,
                              RelatoriosScreen(controller: controller),
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.xl),
                          Text(
                            'Resumo da sua visita',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.md),
                          ExpoGoCard(
                            padding: const EdgeInsets.symmetric(
                              vertical: ExpoGoSpacing.lg,
                            ),
                            child: IntrinsicHeight(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _Counter(
                                      icon: Icons.star_rounded,
                                      color: ExpoGoColors.favorite,
                                      value: store.favorites.length,
                                      label: 'Favoritos',
                                    ),
                                  ),
                                  const VerticalDivider(width: 1),
                                  Expanded(
                                    child: _Counter(
                                      icon: Icons.event_note_rounded,
                                      color: ExpoGoColors.primary,
                                      value: store.planned.length,
                                      label: 'Planejados',
                                    ),
                                  ),
                                  const VerticalDivider(width: 1),
                                  Expanded(
                                    child: _Counter(
                                      icon: Icons.check_circle_rounded,
                                      color: ExpoGoColors.success,
                                      value: store.visited.length,
                                      label: 'Visitados',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _EntryCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: ExpoGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        side: const BorderSide(color: ExpoGoColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ExpoGoSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                child: Icon(icon, color: iconColor, size: 28),
              ),
              const SizedBox(width: ExpoGoSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(description, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: ExpoGoColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  final IconData icon;
  final Color color;
  final int value;
  final String label;

  const _Counter({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$value $label',
      excludeSemantics: true,
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: ExpoGoSpacing.xs),
          Text(
            '$value',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Escolhe um expositor **real** do catálogo (busca por nome ou código).
/// Devolve `null` se o visitante voltar sem escolher.
Future<Place?> pickExpositor(
  BuildContext context,
  NavigationSessionController controller,
) {
  return Navigator.of(context).push<Place>(
    MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Escolha o expositor')),
        body: SafeArea(
          child: SearchablePicker<Place>(
            load: () => controller.placeCatalog!.listExpositores(),
            searchHint: 'Buscar expositor...',
            emptyText: 'Nenhum expositor encontrado.',
            titleOf: (p) => p.displayName,
            // Categoria; o código interno só serve à busca, não aparece.
            subtitleOf: (p) => p.subtitle,
            extraSearchFieldsOf: (p) => [p.technicalId],
            iconOf: (_) => Icons.storefront_outlined,
            onSelect: (p) async => Navigator.of(context).pop(p),
          ),
        ),
      ),
    ),
  );
}

/// Um expositor do catálogo como lugar guardado.
SavedPlace savedExpositor(Place place) => SavedPlace(
  kind: SavedPlaceKind.expositor,
  id: place.technicalId,
  name: place.displayName,
  category: place.subtitle,
);
