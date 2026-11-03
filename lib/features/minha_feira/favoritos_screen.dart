import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../common/favorite_button.dart';
import '../common/navy_header.dart';
import '../common/pill_tabs.dart';
import '../common/place_visuals.dart';
import '../expositores/expositor_details_screen.dart';
import '../shell/app_shell.dart';
import 'minha_feira_status.dart';

enum _FavFilter { todos, expositores, pois }

/// "Meus favoritos" — o que interessou ao visitante (expositores e pontos
/// de interesse reais). Favoritar não é planejar visita: isso fica em
/// "Minhas visitas".
class FavoritosScreen extends StatefulWidget {
  final NavigationSessionController controller;

  const FavoritosScreen({super.key, required this.controller});

  @override
  State<FavoritosScreen> createState() => _FavoritosScreenState();
}

class _FavoritosScreenState extends State<FavoritosScreen> {
  _FavFilter _filter = _FavFilter.todos;

  @override
  Widget build(BuildContext context) {
    final store = ExpoGoAppScope.storeOf(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NavyHeader(title: 'Meus favoritos'),
          if (store == null)
            const Expanded(child: StoreUnavailableNotice())
          else
            Expanded(
              child: ListenableBuilder(
                listenable: store,
                builder: (context, _) {
                  if (MinhaFeiraStatus.blocksSubscreen(store)) {
                    return MinhaFeiraStatusView(store: store);
                  }
                  final items = store.favorites
                      .where(
                        (f) => switch (_filter) {
                          _FavFilter.todos => true,
                          _FavFilter.expositores =>
                            f.kind == SavedPlaceKind.expositor,
                          _FavFilter.pois => f.kind == SavedPlaceKind.poi,
                        },
                      )
                      .toList();
                  return ListView(
                    padding: const EdgeInsets.all(ExpoGoSpacing.screen),
                    children: [
                      PillTabs<_FavFilter>(
                        options: const [
                          (_FavFilter.todos, 'Todos'),
                          (_FavFilter.expositores, 'Expositores'),
                          (_FavFilter.pois, 'Pontos de interesse'),
                        ],
                        selected: _filter,
                        onSelected: (f) => setState(() => _filter = f),
                      ),
                      const SizedBox(height: ExpoGoSpacing.lg),
                      if (items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: ExpoGoSpacing.xl),
                          child: Text(
                            'Nenhum favorito ainda. Toque na estrela de um '
                            'expositor ou ponto de interesse para guardá-lo '
                            'aqui.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                        )
                      else
                        for (final f in items) ...[
                          SavedPlaceCard(
                            place: f,
                            onTap: f.kind == SavedPlaceKind.expositor
                                ? () => openExpositorDetails(
                                    context,
                                    widget.controller,
                                    f.id,
                                  )
                                : null,
                            trailing: FavoriteButton(place: f),
                          ),
                          const SizedBox(height: ExpoGoSpacing.sm),
                        ],
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Cartão de um lugar guardado: selo, nome e "código • categoria".
class SavedPlaceCard extends StatelessWidget {
  final SavedPlace place;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget? trailing;

  /// Fundo e borda opcionais (ex.: cartão de expositor já visitado). Sem
  /// eles, o cartão de sempre: branco e sem borda.
  final Color? color;
  final Color? borderColor;

  const SavedPlaceCard({
    super.key,
    required this.place,
    this.onTap,
    this.leading,
    this.trailing,
    this.color,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final asPlace = Place(
      id: '${place.kind.name}:${place.id}',
      type: place.kind == SavedPlaceKind.expositor
          ? PlaceType.expositor
          : PlaceType.poi,
      displayName: place.name,
      technicalId: place.id,
    );
    // Categoria, nunca o código interno do expositor.
    final detail = place.kind == SavedPlaceKind.expositor
        ? place.category
        : (place.category ?? 'Ponto de interesse');
    return Material(
      color: color ?? ExpoGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        side: borderColor == null
            ? BorderSide.none
            : BorderSide(color: borderColor!),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.md,
            ExpoGoSpacing.md,
            ExpoGoSpacing.xs,
            ExpoGoSpacing.md,
          ),
          child: Row(
            children: [
              ?leading,
              PlaceBadge(place: asPlace, size: 44),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (detail != null && detail.trim().isNotEmpty)
                      Text(detail, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
