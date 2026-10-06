/// Tipo de um nó do grafo navegável.
///
/// Os valores cobrem tanto o grafo de exemplo original quanto os tipos da
/// base espacial da ABCasa. A persistência apenas representa o tipo
/// corretamente; **quem decide o comportamento de cada tipo é o roteador**
/// (a regra de POI/POI_WC/CONTROLE como destino e não passagem, CLAUDE.md
/// §7.3, entra na Fase 2).
enum GraphNodeType {
  /// Cruzamento entre vias (`CRUZAMENTO` na base da ABCasa).
  crossing,

  /// Porta. Usado pelo grafo de exemplo; a base da ABCasa usa [accessControl].
  door,

  /// Ponto de interesse (`POI` na base da ABCasa).
  pointOfInterest,

  /// Ponto de aproximação de um expositor (`APROXIMACAO` na base da ABCasa).
  exhibitorAccess,

  /// Banheiro (`POI_WC` na base da ABCasa).
  poiWc,

  /// Controle de acesso / portão (`CONTROLE` na base da ABCasa).
  accessControl,
}

/// Como um banheiro se situa na malha, conforme o cadastro da base
/// (coluna `modelo_wc` de `nos.csv`).
///
/// Só faz sentido em nós [GraphNodeType.poiWc] — na base atual, os 32 nós
/// `POI_WC` têm o campo preenchido e nenhum outro tipo tem.
///
/// > **Classificação cadastral, não conclusão espacial.** `terminal` diz
/// > que o cadastro considera este banheiro um módulo de fim de via; **não**
/// > basta para afirmar ao visitante "siga até o fim". Essa afirmação exige
/// > confirmação topológica no grafo — ver `isViaTerminalDestination`.
enum WcLayout {
  /// Módulo no fim de uma via.
  terminal,

  /// Módulo interno a um quarteirão.
  interior;

  /// Texto exato usado na coluna `modelo_wc`.
  String get csvValue => switch (this) {
        WcLayout.terminal => 'TERMINAL',
        WcLayout.interior => 'INTERIOR',
      };

  /// Converte o texto do cadastro. Vazio/ausente vira `null`; um valor
  /// desconhecido é erro, nunca um padrão silencioso.
  static WcLayout? fromCsv(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    for (final layout in WcLayout.values) {
      if (layout.csvValue == value.trim()) return layout;
    }
    throw ArgumentError('modelo_wc desconhecido: "$value"');
  }
}

/// Um ponto navegável do ambiente (nunca uma coordenada livre).
///
/// `x` e `y` são um plano local em metros — não latitude/longitude.
class GraphNode {
  final String id;
  final String name;
  final double x;
  final double y;
  final GraphNodeType type;

  /// Classificação cadastral do banheiro, quando o nó é um `POI_WC`.
  ///
  /// Opcional de propósito: o dado já estava persistido em
  /// `nodes.modelo_wc` desde a etapa de persistência, mas não chegava ao
  /// domínio. Propagá-lo como parâmetro opcional não exigiu mudança de
  /// schema, migração nem alteração dos CSVs, e não afetou nenhum dos
  /// pontos que já construíam `GraphNode`.
  final WcLayout? wcLayout;

  /// Rua cadastrada do nó (`nos.csv/rua`), quando existe.
  ///
  /// Preenchida em todos os 166 nós CRUZAMENTO e em parte dos pontos de
  /// aproximação; vazia em nós que não pertencem a uma rua nomeada.
  ///
  /// Chega ao domínio pelo mesmo caminho do [wcLayout] e pelo mesmo motivo
  /// (decisão D2): o dado já estava persistido em `nodes.rua` desde o
  /// schema v2, só não era propagado. Como parâmetro opcional, não exigiu
  /// mudança de schema, migração nem alteração dos CSVs.
  ///
  /// **É campo estruturado, não texto de rótulo.** A orientação por
  /// referências (`RouteSegmentGuidance`) usa [rua]/[avenida] justamente
  /// porque `rotulo`/`rotulo_app` não são confiáveis como verdade
  /// espacial — a auditoria encontrou rótulos que contradizem a geometria.
  final String? rua;

  /// Avenida cadastrada do nó (`nos.csv/avenida`), quando existe. Ver
  /// [rua].
  final String? avenida;

  const GraphNode({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    required this.type,
    this.wcLayout,
    this.rua,
    this.avenida,
  });

  @override
  String toString() => 'GraphNode($id, $name)';

  @override
  bool operator ==(Object other) => other is GraphNode && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
