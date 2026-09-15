/// Progresso de vias ao longo de um caminho: qual foi a última via
/// **nomeada** percorrida e quantas mudanças de via já aconteceram.
///
/// Esta é a regra que o critério oficial da Fase 2 minimiza em primeiro
/// lugar, e ela precisa lidar com arestas sem via (`via == null`) — na base
/// atual, as arestas de portão.
///
/// ## Semântica de `via == null`
///
/// Uma aresta sem via é um **conector sem via nomeada**, não uma via nova:
///
/// - a **primeira** via nomeada encontrada não conta como mudança (não há
///   via anterior da qual mudar);
/// - atravessar `via == null` **não incrementa** a contagem;
/// - atravessar `via == null` **não apaga** a última via nomeada relevante.
///
/// Consequências, que são exatamente os casos testados:
///
/// ```
/// Rua A → null → Rua B   =>  1 mudança
/// Rua A → null → Rua A   =>  0 mudanças
/// null  → Rua A          =>  0 mudanças (Rua A é a primeira nomeada)
/// ```
///
/// O valor é imutável: [advance] devolve um novo [ViaProgress], o que
/// permite usá-lo como parte do estado de busca sem risco de mutação
/// compartilhada entre rótulos.
class ViaProgress {
  /// Última via nomeada percorrida, ou `null` enquanto nenhuma via nomeada
  /// tiver sido percorrida ainda. Atravessar uma aresta sem via **não**
  /// volta este campo para `null`.
  final String? lastNamedVia;

  /// Quantidade de mudanças de via acumuladas.
  final int changes;

  const ViaProgress({this.lastNamedVia, this.changes = 0});

  /// Estado inicial: nenhuma via nomeada percorrida, nenhuma mudança.
  static const ViaProgress initial = ViaProgress();

  /// Avança percorrendo uma aresta cuja via é [edgeVia] (`null` quando a
  /// aresta não pertence a via nomeada).
  ViaProgress advance(String? edgeVia) {
    // Conector sem via nomeada: não conta mudança e preserva a última via.
    if (edgeVia == null) return this;

    // Primeira via nomeada do caminho: não há via anterior da qual mudar.
    if (lastNamedVia == null) {
      return ViaProgress(lastNamedVia: edgeVia, changes: changes);
    }

    // Continuação na mesma via.
    if (lastNamedVia == edgeVia) return this;

    // Mudança de via de verdade.
    return ViaProgress(lastNamedVia: edgeVia, changes: changes + 1);
  }

  @override
  bool operator ==(Object other) =>
      other is ViaProgress &&
      other.lastNamedVia == lastNamedVia &&
      other.changes == changes;

  @override
  int get hashCode => Object.hash(lastNamedVia, changes);

  @override
  String toString() => 'ViaProgress(última via: $lastNamedVia, mudanças: $changes)';
}

/// Sequência de vias nomeadas percorridas, na ordem, sem repetir vias
/// consecutivas e ignorando conectores sem via.
///
/// Serve para relatório e para conferir a contagem: quando a sequência não
/// é vazia, `mudanças == sequência.length - 1`.
List<String> namedViaSequence(Iterable<String?> edgeVias) {
  final sequence = <String>[];
  for (final via in edgeVias) {
    if (via == null) continue;
    if (sequence.isEmpty || sequence.last != via) sequence.add(via);
  }
  return sequence;
}
