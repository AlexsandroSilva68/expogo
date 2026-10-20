import '../../core/search/search_text.dart';
import 'place.dart';

/// Busca global de lugares (F5.2): expositores, pontos de interesse e
/// cruzamentos numa lista só, ordenada por relevância.
///
/// Reaproveita a normalização de `search_text.dart` (caixa e acento
/// ignorados). Procura só no **nome** e no **endereço legível**
/// ([Place.locationLabel]) — nunca em ids técnicos, que o visitante não vê.
///
/// Relevância, da mais forte para a mais fraca:
///
/// 1. o nome **começa** com o termo ("bon" → BONATTO PRESENTES);
/// 2. alguma **palavra** do nome começa com o termo ("rua 9" → Rua 9 ×
///    Avenida D; "flores" → EMPÓRIO DAS FLORES);
/// 3. o nome **contém** o termo em qualquer posição;
/// 4. só o **endereço** contém o termo.
///
/// Dentro de cada nível, ordem alfabética do nome (e o id desempata), para
/// a lista não mudar de ordem entre duas buscas iguais. Termo vazio
/// devolve lista vazia: sem termo, não há sugestão.
List<Place> searchPlaces(Iterable<Place> places, String query, {int? limit}) {
  final q = normalizeForSearch(query);
  if (q.isEmpty) return const [];
  final ranked = <(int, String, Place)>[];
  for (final place in places) {
    final rank = _rank(place, q);
    if (rank != null) {
      ranked.add((rank, normalizeForSearch(place.displayName), place));
    }
  }
  ranked.sort((a, b) {
    final byRank = a.$1.compareTo(b.$1);
    if (byRank != 0) return byRank;
    final byName = a.$2.compareTo(b.$2);
    if (byName != 0) return byName;
    return a.$3.id.compareTo(b.$3.id);
  });
  final result = [for (final r in ranked) r.$3];
  return limit == null || result.length <= limit
      ? result
      : result.sublist(0, limit);
}

int? _rank(Place place, String q) {
  final name = normalizeForSearch(place.displayName);
  if (name.startsWith(q)) return 0;
  if (_wordStarts(name, q)) return 1;
  if (name.contains(q)) return 2;
  final location = place.locationLabel;
  if (location != null && normalizeForSearch(location).contains(q)) return 3;
  return null;
}

/// Se algum ponto do nome logo depois de um separador (espaço, pontuação,
/// "×") começa com [q].
bool _wordStarts(String name, String q) {
  for (final match in RegExp(r'[^a-z0-9]+').allMatches(name)) {
    if (name.startsWith(q, match.end)) return true;
  }
  return false;
}
