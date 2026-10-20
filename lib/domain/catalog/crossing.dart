import 'place.dart';

/// Um cruzamento de rua com avenida, como origem reconhecível.
///
/// A malha da ABCasa já traz os 164 cruzamentos como nós próprios
/// (`nos.csv`, tipo `CRUZAMENTO`), com as colunas `rua` e `avenida`
/// **estruturadas**. Esta projeção usa esses dois campos direto — não faz
/// parsing do `rotulo`, não cria nó e não inventa coordenada.
///
/// Só existem os pares que a planta desenha: 164 dos 16 × 18 = 288
/// teoricamente combináveis. `Rua 11 × Avenida Q` existe; `Rua 11 ×
/// Avenida A` não. A seleção apresenta, para cada rua, apenas as avenidas
/// que formam cruzamento real com ela — a combinação inexistente não chega
/// a ser oferecida, e se for pedida diretamente resolve para `null` em vez
/// de um nó fabricado.
///
/// Desde a F5.1B.1 a base tem 166 nós `CRUZAMENTO`: os 164 acima e 2 nós de
/// circulação da passagem NIX/CLEAN, só com `rua`, que não viram [Crossing].
class Crossing {
  /// Nó do grafo, ex.: `X|Rua 11|Avenida Q`.
  final String nodeId;

  final String rua;
  final String avenida;

  const Crossing({
    required this.nodeId,
    required this.rua,
    required this.avenida,
  });

  /// Nome amigável do cruzamento, ex.: `Rua 11 × Avenida Q`.
  String get displayName => '$rua × $avenida';

  /// Este cruzamento como origem escolhida.
  ///
  /// [Place.technicalId] é o [nodeId] real — o mesmo contrato dos pontos de
  /// referência, em que o id técnico do `Place` **já é** o id do nó.
  Place get asOriginPlace => Place(
    id: 'cruzamento:$nodeId',
    type: PlaceType.crossing,
    displayName: displayName,
    technicalId: nodeId,
    locationLabel: 'Cruzamento da $rua com a $avenida',
  );

  @override
  String toString() => 'Crossing($nodeId)';
}
