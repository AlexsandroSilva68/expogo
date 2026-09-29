import 'place.dart';

/// Um ponto de aproximação **próprio** de um expositor — um lado do
/// estande, pelo qual o visitante pode dizer "estou aqui".
///
/// ## Por que este tipo existe
///
/// A Fase 4.3 oferecia a origem como uma lista única das 885 referências,
/// filtrada por texto. Isso misturava duas perguntas diferentes: "qual
/// lugar eu reconheço?" e "qual ponto navegável representa minha posição?".
/// O efeito concreto, observado no aparelho: buscar `ZEEK` trazia também
/// pontos da 3UD PLASTIC, porque o `rotulo_app` deles menciona ZEEK como
/// vizinho ("Avenida P — entre a Rua 12 e a Rua 11 — ao lado de ZEEK").
///
/// O pertencimento aqui é **estrutural**: vem de
/// `catalogo_referencias.id_expositor`, a mesma coluna que o CSV cadastra.
/// Nunca de `contains` no rótulo, nunca de parsing de texto, nunca do nome
/// de um expositor vizinho.
///
/// ## Identidade x apresentação
///
/// [nodeId] é a identidade e nunca se perde: dois pontos distintos do mesmo
/// expositor na mesma via continuam sendo duas entradas. Na base atual isso
/// não é hipotético — há 8 pares (expositor, via) com dois pontos próprios
/// (ex.: EXP201/`Rua 8`, EXP163/`Avenida R`). Colapsá-los por nome de via
/// esconderia um lado real do estande.
///
/// [label] resolve isso na apresentação: o nome da via quando ele basta,
/// e o rótulo completo do cadastro quando a via se repete dentro do mesmo
/// expositor. Quem decide é [PlaceCatalog.approachPointsOfExpositor], que
/// enxerga o conjunto inteiro dos pontos daquele expositor.
class ExpositorApproachPoint {
  /// Nó do grafo (`referencias_ponto.id_no`, ex.: `P|PA0883`). Identidade
  /// estrutural — nunca exibida.
  final String nodeId;

  /// Via cadastrada do ponto (`referencias_ponto.via`, ex.: `Avenida Q`).
  /// Campo estruturado, não extraído do rótulo.
  final String? via;

  /// Rótulo amigável completo do cadastro (`rotulo_app`), usado como
  /// contexto de desempate quando [via] não distingue dois pontos.
  final String fullLabel;

  /// Texto curto de apresentação deste lado: [via] quando é suficiente,
  /// [fullLabel] quando não é.
  final String label;

  /// Se [label] precisou recorrer ao contexto longo por haver outro ponto
  /// próprio do mesmo expositor na mesma via.
  final bool needsContext;

  const ExpositorApproachPoint({
    required this.nodeId,
    required this.via,
    required this.fullLabel,
    required this.label,
    required this.needsContext,
  });

  /// Este ponto como origem escolhida, já na forma que a apresentação
  /// espera: o expositor é o nome principal e o lado é o detalhe.
  ///
  /// ```
  /// ORIGEM
  /// ZEEK          <- displayName (nome do expositor)
  /// Avenida Q     <- subtitle (este lado)
  /// ```
  ///
  /// [Place.technicalId] continua sendo [nodeId]: é o nó que o roteador
  /// recebe, e a identidade não é substituída por texto em momento nenhum.
  /// O [Place.id] mantém o esquema `referencia:<idNo>` já usado pelo
  /// catálogo, porque é a mesma referência de ponto — só projetada para
  /// leitura de origem.
  Place asOriginPlace(String expositorName) => Place(
    id: 'referencia:$nodeId',
    type: PlaceType.referencePoint,
    displayName: expositorName,
    subtitle: label,
    technicalId: nodeId,
  );

  @override
  String toString() => 'ExpositorApproachPoint($nodeId, "$label")';
}
