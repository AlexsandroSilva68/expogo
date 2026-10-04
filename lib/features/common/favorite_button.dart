import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../shell/app_shell.dart';
import 'store_feedback.dart';

/// Estrela de favorito de um lugar real (expositor ou ponto de interesse).
///
/// Só aparece quando o armazenamento local do visitante está disponível —
/// sem ele não há onde guardar, e um botão que não guarda seria falso.
class FavoriteButton extends StatelessWidget {
  final SavedPlace place;

  const FavoriteButton({super.key, required this.place});

  /// Para um [Place] do catálogo. Cruzamentos e pontos de partida não são
  /// favoritáveis (devolve um widget vazio).
  static Widget forPlace(Place place) {
    final kind = switch (place.type) {
      PlaceType.expositor => SavedPlaceKind.expositor,
      PlaceType.poi || PlaceType.wc => SavedPlaceKind.poi,
      _ => null,
    };
    if (kind == null) return const SizedBox.shrink();
    return FavoriteButton(
      place: SavedPlace(
        kind: kind,
        id: place.technicalId,
        name: place.displayName,
        category: place.subtitle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = ExpoGoAppScope.storeOf(context);
    if (store == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (!store.isLoaded) return const SizedBox.shrink();
        final on = store.isFavorite(place.kind, place.id);
        return IconButton(
          tooltip: on
              ? 'Remover ${place.name} dos favoritos'
              : 'Adicionar ${place.name} aos favoritos',
          icon: Icon(
            on ? Icons.star_rounded : Icons.star_outline_rounded,
            color: on ? const Color(0xFFF5B301) : ExpoGoColors.textSecondary,
          ),
          onPressed: () =>
              saveWithFeedback(context, () => store.toggleFavorite(place)),
        );
      },
    );
  }
}
