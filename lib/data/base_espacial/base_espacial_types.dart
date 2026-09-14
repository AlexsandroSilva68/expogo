/// Tipos de nó da base espacial da ABCasa, exatamente como aparecem na
/// coluna `tipo` de `assets/base_espacial/nos.csv`.
///
/// Este enum é da camada de dados — descreve o vocabulário do arquivo de
/// origem, não o modelo de domínio do grafo. Um valor desconhecido no CSV
/// nunca é ignorado: vira erro de parsing com arquivo, linha e motivo.
enum BaseEspacialNodeType {
  aproximacao('APROXIMACAO'),
  cruzamento('CRUZAMENTO'),
  poiWc('POI_WC'),
  poi('POI'),
  controle('CONTROLE');

  const BaseEspacialNodeType(this.csvValue);

  /// Texto exato usado na coluna `tipo` do CSV.
  final String csvValue;

  /// Converte o texto do CSV no enum, ou `null` se não for um tipo
  /// conhecido — quem chama decide como reportar o erro.
  static BaseEspacialNodeType? fromCsv(String value) {
    for (final type in BaseEspacialNodeType.values) {
      if (type.csvValue == value) return type;
    }
    return null;
  }

  /// Tipos que, no roteamento, são destino e nunca passagem
  /// (`CLAUDE.md` §7.3). Registrado aqui para uso na Fase 2 — a Fase 1
  /// apenas carrega e valida, sem aplicar a regra.
  bool get isDestinationOnly =>
      this == BaseEspacialNodeType.poi ||
      this == BaseEspacialNodeType.poiWc ||
      this == BaseEspacialNodeType.controle;
}

/// Tipos de aresta da base espacial, como aparecem na coluna `tipo` de
/// `assets/base_espacial/arestas.csv`.
enum BaseEspacialEdgeType {
  acesso('ACESSO'),
  corredor('CORREDOR'),
  acessoWc('ACESSO_WC'),
  acessoPoi('ACESSO_POI'),
  portao('PORTAO');

  const BaseEspacialEdgeType(this.csvValue);

  /// Texto exato usado na coluna `tipo` do CSV.
  final String csvValue;

  static BaseEspacialEdgeType? fromCsv(String value) {
    for (final type in BaseEspacialEdgeType.values) {
      if (type.csvValue == value) return type;
    }
    return null;
  }
}
