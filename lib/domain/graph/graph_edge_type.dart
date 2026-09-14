/// Natureza física de uma aresta do grafo navegável.
///
/// Espelha os tipos da base espacial da ABCasa. É informação de domínio,
/// não detalhe de importação: a Fase 2 usa o tipo (junto da via) para
/// contar mudanças de via, e a Fase 3 para redigir as instruções.
enum GraphEdgeType {
  /// Trecho de corredor ao longo de uma via (rua ou avenida).
  corridor,

  /// Ligação de um ponto de aproximação de expositor até a via.
  access,

  /// Ligação de acesso a um banheiro.
  accessWc,

  /// Ligação de acesso a um ponto de interesse.
  accessPoi,

  /// Ligação de um controle de acesso (portão) até a malha.
  gate,
}

/// Sentido de percurso permitido em uma aresta.
///
/// Toda a base atual é bidirecional, mas o sentido é representado
/// explicitamente em vez de presumido — se a planta passar a ter um trecho
/// de mão única, o modelo já comporta o dado sem nova migração
/// (decisão D3).
enum GraphEdgeDirection {
  /// Percorrível nos dois sentidos (A↔B).
  bidirectional,

  /// Percorrível apenas de `nodeAId` para `nodeBId`.
  aToB,

  /// Percorrível apenas de `nodeBId` para `nodeAId`.
  bToA,
}
