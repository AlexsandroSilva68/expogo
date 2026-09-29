/// Normalização de texto para busca do visitante.
///
/// Camada reutilizável: a mesma regra vale para origem, destino e qualquer
/// lista futura. Existe porque a busca das Fases 4.2/4.3 comparava
/// `toLowerCase().contains(...)` cru, e por isso "agua" não encontrava
/// "ÁGUA" — nem o contrário. Num catálogo em português isso é falha
/// funcional, não detalhe estético: parte dos nomes cadastrados tem acento
/// ("Praça de Alimentação") e parte não ("AGUA E CAFÉ ABCasa Fair"), então
/// nenhuma das duas grafias pode ser exigida do usuário.
///
/// **Não altera nome canônico nenhum.** O texto normalizado só é usado na
/// comparação; a apresentação continua exibindo exatamente o que o catálogo
/// cadastrou.
library;

/// Diacríticos que aparecem no catálogo da ABCasa e em digitação comum de
/// português, mapeados para a letra base.
///
/// Mapa explícito em vez de normalização Unicode (NFD) porque a biblioteca
/// padrão do Dart não expõe decomposição canônica — e um mapa fechado é
/// auditável: dá para ver exatamente o que é dobrado, sem surpresa em
/// símbolo não-latino.
const Map<String, String> _foldedDiacritics = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c',
  'ñ': 'n',
  'ý': 'y', 'ÿ': 'y',
};

/// Forma comparável de [value]: minúsculas, sem acento e sem espaço
/// sobrando nas pontas.
///
/// A dobra acontece **depois** de `toLowerCase()`, então `'Á'` e `'á'`
/// chegam ao mapa na mesma forma e não é preciso duplicar as maiúsculas.
String normalizeForSearch(String value) {
  final lower = value.toLowerCase().trim();
  final buffer = StringBuffer();
  for (final char in lower.split('')) {
    buffer.write(_foldedDiacritics[char] ?? char);
  }
  return buffer.toString();
}

/// Se [query] casa com [haystack] ignorando caixa e acento.
///
/// Consulta vazia casa com tudo — é o estado "sem filtro" da lista, não
/// uma busca que não encontrou nada.
bool matchesSearch(String? haystack, String query) {
  final normalizedQuery = normalizeForSearch(query);
  if (normalizedQuery.isEmpty) return true;
  if (haystack == null) return false;
  return normalizeForSearch(haystack).contains(normalizedQuery);
}

/// Se [query] casa com **qualquer um** dos campos de [haystacks] — o caso
/// comum de "nome ou subtítulo". `null` na lista é simplesmente ignorado.
bool matchesAnySearch(Iterable<String?> haystacks, String query) {
  if (normalizeForSearch(query).isEmpty) return true;
  return haystacks.any((field) => matchesSearch(field, query));
}
