import 'dart:math' as math;

import '../../core/search/search_text.dart';
import 'place.dart';
import 'place_search.dart';

/// Busca **falada**: associa o que o visitante disse ao microfone aos
/// lugares da base (expositores, cruzamentos e pontos de interesse).
///
/// O reconhecimento de fala devolve frases como "estou na rua cinco com
/// avenida éle" ou "dani decoração" (singular). A busca digitada não acha
/// nada com isso. Aqui, sem inventar lugar nenhum:
///
/// 1. a frase vira um termo de busca ([spokenToQuery]): números por
///    extenso depois de "rua" ("rua cinco" → "rua 5"), nomes de letra
///    depois de "avenida" ("avenida éle" → "avenida l") e expressões de
///    abertura ("estou perto do", "em frente ao") são removidas;
/// 2. "rua N … avenida X" que forma um cruzamento da base vem **primeiro**;
/// 3. depois, a busca normal ([searchPlaces]);
/// 4. sem resultado, uma busca **aproximada** por palavras (tolera erros
///    pequenos do reconhecimento, como singular e plural ou uma letra
///    trocada), com um limite de semelhança alto para não sugerir qualquer
///    coisa.
///
/// O resultado é só uma lista de sugestões: o visitante sempre escolhe.
List<Place> matchSpokenPlaces(
  Iterable<Place> places,
  String spoken, {
  int limit = 20,
}) {
  final all = places.toList();
  final query = spokenToQuery(spoken);
  if (query.isEmpty) return const [];

  final result = <Place>[];
  final crossing = _crossingTarget(query);
  if (crossing != null) {
    for (final p in all) {
      if (p.type == PlaceType.crossing && normalizeForSearch(p.displayName) == crossing) {
        result.add(p);
      }
    }
  }
  for (final p in searchPlaces(all, query)) {
    if (!result.contains(p)) result.add(p);
  }
  if (result.isEmpty) {
    // A frase sem limpeza ainda pode bater (ex.: um nome que começa com
    // "O" ou "A").
    result.addAll(searchPlaces(all, spoken));
  }
  if (result.isEmpty) result.addAll(_fuzzy(all, query));
  return result.length <= limit ? result : result.sublist(0, limit);
}

/// A frase falada como termo de busca (sem acento, minúsculas).
String spokenToQuery(String spoken) {
  var words = normalizeForSearch(spoken)
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toList();

  // Expressões de abertura, só no começo da frase.
  var changed = true;
  while (changed && words.isNotEmpty) {
    changed = false;
    for (final opener in _openers) {
      if (words.length > opener.length &&
          _startsWithWords(words, opener)) {
        words = words.sublist(opener.length);
        changed = true;
        break;
      }
    }
  }

  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final prev = out.isEmpty ? null : out.last;
    if (w == 'av') {
      out.add('avenida');
    } else if (prev == 'rua' && _numbers.containsKey(w)) {
      out.add(_numbers[w]!);
    } else if (prev == 'avenida' && _letters.containsKey(w)) {
      out.add(_letters[w]!);
    } else {
      out.add(w);
    }
  }
  return out.join(' ');
}

/// "rua N" e "avenida X" na mesma frase → nome normalizado do cruzamento
/// ("rua 5 avenida l"), ou `null`.
String? _crossingTarget(String query) {
  final rua = RegExp(r'\brua (\d{1,2})\b').firstMatch(query);
  final avenida = RegExp(r'\bavenida ([a-z])\b').firstMatch(query);
  if (rua == null || avenida == null) return null;
  return normalizeForSearch('Rua ${rua.group(1)} × Avenida ${avenida.group(1)!.toUpperCase()}');
}

List<Place> _fuzzy(List<Place> places, String query) {
  final qTokens = query.split(' ').where((t) => t.length >= 3).toList();
  if (qTokens.isEmpty) return const [];
  final scored = <(double, String, Place)>[];
  for (final p in places) {
    final name = normalizeForSearch(p.displayName);
    final nTokens =
        name.split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
    if (nTokens.isEmpty) continue;
    var sum = 0.0;
    var best = 0.0;
    for (final q in qTokens) {
      var tokenBest = 0.0;
      for (final n in nTokens) {
        final s = n.startsWith(q) ? 1.0 : _similarity(q, n);
        if (s > tokenBest) tokenBest = s;
      }
      sum += tokenBest;
      if (tokenBest > best) best = tokenBest;
    }
    final score = sum / qTokens.length;
    if (score >= 0.75 && best >= 0.8) scored.add((score, name, p));
  }
  scored.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
  });
  return [for (final s in scored.take(8)) s.$3];
}

/// 1 − distância de edição / tamanho da maior palavra.
double _similarity(String a, String b) {
  if (a == b) return 1;
  final longest = math.max(a.length, b.length);
  if (longest == 0) return 1;
  return 1 - _levenshtein(a, b) / longest;
}

int _levenshtein(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    prev = cur;
  }
  return prev[b.length];
}

bool _startsWithWords(List<String> words, List<String> prefix) {
  for (var i = 0; i < prefix.length; i++) {
    if (words[i] != prefix[i]) return false;
  }
  return true;
}

/// Começos de frase que não fazem parte do nome do lugar. Os mais longos
/// primeiro.
const List<List<String>> _openers = [
  ['eu', 'estou'], ['eu', 'to'], ['estou'], ['to'], ['tou'],
  ['quero', 'ir', 'para'], ['quero', 'ir', 'pra'], ['quero', 'ir'],
  ['ir', 'para'], ['ir', 'pra'], ['para'], ['pra'], ['perto'],
  ['em', 'frente'], ['na', 'frente'], ['ao', 'lado'], ['do', 'lado'],
  ['no'], ['na'], ['do'], ['da'], ['de'], ['ao'],
  ['o'], ['a'], ['os'], ['as'],
  ['estande'], ['stand'], ['expositor'], ['loja'],
];

const Map<String, String> _numbers = {
  'um': '1', 'uma': '1', 'dois': '2', 'duas': '2', 'tres': '3',
  'quatro': '4', 'cinco': '5', 'seis': '6', 'sete': '7', 'oito': '8',
  'nove': '9', 'dez': '10', 'onze': '11', 'doze': '12', 'treze': '13',
  'quatorze': '14', 'catorze': '14', 'quinze': '15', 'dezesseis': '16',
};

/// Nome falado de cada letra (sem acento, como sai de
/// [normalizeForSearch]).
const Map<String, String> _letters = {
  'a': 'a', 'be': 'b', 'ce': 'c', 'se': 'c', 'de': 'd',
  'e': 'e', 'efe': 'f', 'ge': 'g', 'je': 'g', 'aga': 'h', 'aka': 'h',
  'i': 'i', 'jota': 'j', 'ka': 'k', 'ca': 'k', 'ele': 'l', 'eme': 'm',
  'ene': 'n', 'o': 'o', 'pe': 'p', 'que': 'q', 'ke': 'q', 'erre': 'r',
  're': 'r',
};
