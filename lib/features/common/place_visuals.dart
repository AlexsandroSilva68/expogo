import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/catalog/place.dart';

/// Código cadastral curto de um lugar: `EXP094` (expositor), `PA0001`
/// (ponto de partida de um stand), `POI002`/`WC001` (pontos de interesse).
/// Cruzamento não tem código próprio — `null`.
///
/// **Só para busca**, nunca para exibição: é identificador interno, e as
/// telas mostram nome, categoria e referências reais da feira (F5.2).
String? placeCode(Place place) => switch (place.type) {
  PlaceType.expositor || PlaceType.poi || PlaceType.wc => place.technicalId,
  PlaceType.referencePoint =>
    place.technicalId.startsWith('P|')
        ? place.technicalId.substring(2)
        : place.technicalId,
  PlaceType.crossing => null,
};

/// Iniciais de um nome para o selo do lugar: as duas primeiras palavras
/// ("BONO HOME" → "BH"); uma palavra só vira suas duas primeiras letras;
/// e uma palavra que já é sigla curta ("5L") é mantida.
String placeInitials(String name) {
  final words = name
      .split(RegExp(r'[\s/&.\-]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '?';
  final first = words.first;
  if (first.length <= 2) return first.toUpperCase();
  if (words.length == 1) return first.substring(0, 2).toUpperCase();
  return (first[0] + words[1][0]).toUpperCase();
}

/// Selo do lugar na lista. A base não tem logotipo de expositor, então o
/// selo mostra as iniciais do nome — nunca uma marca inventada. Cruzamentos
/// e pontos de interesse usam ícone.
class PlaceBadge extends StatelessWidget {
  final Place place;
  final double size;

  const PlaceBadge({super.key, required this.place, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final IconData? icon = switch (place.type) {
      PlaceType.crossing => Icons.signpost_outlined,
      PlaceType.wc => Icons.wc_outlined,
      PlaceType.poi => Icons.place_outlined,
      _ => null,
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: icon == null
            ? ExpoGoColors.background
            : ExpoGoColors.primarySoft,
        borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
        border: Border.all(color: ExpoGoColors.border),
      ),
      child: icon != null
          ? Icon(icon, color: ExpoGoColors.primary, size: size * 0.5)
          : Text(
              placeInitials(place.displayName),
              style: TextStyle(
                color: ExpoGoColors.navy,
                fontWeight: FontWeight.w800,
                fontSize: size * 0.32,
                letterSpacing: -0.3,
              ),
            ),
    );
  }
}
