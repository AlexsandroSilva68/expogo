/// Tipo semântico de um [Place] — permite distinguir lugares sem
/// comparação de texto espalhada pelo código.
///
/// Distinto de `GraphNodeType`: um [Place] pode não ter nó roteável nenhum
/// (POI catalog-only), e um banheiro é identificado aqui a partir do campo
/// cadastral `modelo_wc` de `pois.csv` — a fonte canônica já estabelecida
/// —, nunca do tipo do nó nem de texto de rótulo.
enum PlaceType {
  /// Entidade cadastral do catálogo de expositores (`expositores.csv`).
  /// Nunca um `GraphNode`: pode ter vários pontos de aproximação (ver
  /// `PlaceCatalog.approachNodeIdsOfExpositor`).
  expositor,

  /// Ponto de aproximação com rótulo amigável (`referencias_ponto.csv`),
  /// reconhecível pelo visitante como origem.
  referencePoint,

  /// Ponto de interesse cadastral (`pois.csv`) sem classificação de
  /// banheiro.
  poi,

  /// Banheiro — um POI cujo `modelo_wc` está preenchido. Classificação
  /// cadastral, nunca derivada de `nome_curto`/`rotulo`/geometria.
  wc,

  /// Cruzamento de rua com avenida (`CRUZAMENTO` em `nos.csv`),
  /// reconhecível pelo visitante como origem ("estou na Rua 11 com a
  /// Avenida Q").
  ///
  /// Diferente de [referencePoint] por procedência, não por conveniência:
  /// um cruzamento vem do grafo, com `rua`/`avenida` estruturados, e não
  /// existe em `referencias_ponto.csv`. Tratá-lo como referência de ponto
  /// faria `PlaceCatalog.placeById` prometer uma linha de catálogo que não
  /// existe.
  ///
  /// Nunca é destino nesta fase — só origem (Fase 4.6A.1).
  crossing,
}

/// Projeção de apresentação de um lugar do catálogo — expositor, ponto de
/// interesse, banheiro ou ponto de referência de origem.
///
/// **Não é um modelo de persistência.** Não duplica os campos de
/// `ExpositorCatalogRow`/`PoiCatalogRow`/`ReferenciaPontoRow`; extrai só o
/// necessário para apresentação e resolução espacial futura (Fase
/// 4.3/4.4). Quem monta um [Place] é `PlaceCatalog`.
class Place {
  /// Identidade estável de apresentação, no formato `"<tipo>:<idTecnico>"`
  /// (ex.: `"expositor:EXP001"`, `"wc:WC001"`, `"referencia:P|PA0001"`).
  ///
  /// Nunca o nome exibível: nomes podem repetir (seis pares de banheiros
  /// gêmeos compartilham `nomeCurto`) e não servem como chave.
  final String id;

  final PlaceType type;

  /// Nome amigável para exibição. Nunca um id técnico
  /// (`EXP001`/`P|PA0001`/`WC001`) quando existe fonte cadastral amigável.
  final String displayName;

  /// Informação secundária de apresentação (categoria, zona, expositor
  /// associado…), quando disponível na fonte cadastral. `null` quando não
  /// há nada relevante a mostrar.
  final String? subtitle;

  /// Endereço legível dentro da feira, vindo **só** de campos cadastrais
  /// (F5.2): a referência próxima do expositor (`referencia_proxima`), a
  /// rua e a avenida do POI, ou a rua e a avenida do cruzamento. Nunca
  /// inferido da posição geométrica do stand nem de um id técnico. `null`
  /// quando o cadastro não traz nada.
  final String? locationLabel;

  /// Id cadastral de origem (`idExpositor`/`idPoi`/`idNo`, conforme
  /// [type]) — usado pelos resolvers de `PlaceCatalog` para chegar a
  /// nó(s) roteáveis. Nunca exibido ao usuário.
  final String technicalId;

  const Place({
    required this.id,
    required this.type,
    required this.displayName,
    required this.technicalId,
    this.subtitle,
    this.locationLabel,
  });

  @override
  String toString() => 'Place($id, $displayName)';

  @override
  bool operator ==(Object other) => other is Place && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
