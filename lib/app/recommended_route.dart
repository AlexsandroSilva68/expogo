import '../domain/catalog/place.dart';
import '../domain/instructions/route_instruction_generator.dart';
import '../domain/instructions/stand_side.dart';
import '../domain/routing/route_plan.dart';

/// Por que uma rota recomendada não pôde ser produzida.
///
/// Motivo **categórico**, nunca uma mensagem interna: a UI traduz cada
/// valor para um texto amigável próprio, sem repassar `reason` de
/// `RoutePlanNotFound`, id técnico ou stack trace ao visitante.
enum RecommendedRouteUnavailableReason {
  /// O nó da origem escolhida não existe no grafo carregado. Nenhuma rota
  /// é inventada nesse caso.
  originNotInGraph,

  /// O destino é cadastral mas não tem nó roteável — POI/banheiro
  /// catalog-only. Nenhum nó é fabricado para contornar (Fase 4.2).
  destinationNotRoutable,

  /// Origem e destino existem no grafo, mas o roteador não encontrou rota
  /// admissível entre eles.
  noRouteFound,
}

/// Resultado da orquestração da Fase 4.4: da dupla origem/destino
/// (`Place`, Fase 4.3) até a rota recomendada com instruções (Fases 2 e 3).
sealed class RecommendedRouteResult {
  const RecommendedRouteResult();
}

/// Rota recomendada encontrada, já com as instruções redigidas.
class RecommendedRouteFound extends RecommendedRouteResult {
  /// Origem escolhida pelo usuário — `Place` de apresentação, é dele que
  /// sai o nome amigável exibido.
  final Place origin;

  /// Destino escolhido pelo usuário. Para expositor, é a entidade
  /// cadastral: o ponto de aproximação efetivamente usado está em
  /// `plan.destinationNodeId`, escolhido pelo roteador, nunca aqui.
  final Place destination;

  /// Plano devolvido pelo `MulticriteriaRouter`, **com as arestas exatas**
  /// que ele percorreu. Preservado como veio: é o que permite às
  /// instruções nomearem a via certa num multigrafo.
  final RoutePlanFound plan;

  /// Instruções e checkpoints estruturados (Fase 3). Os checkpoints já
  /// vêm prontos, mas o avanço interativo por checkpoint é da Fase 4.5.
  final RouteInstructions instructions;

  /// Texto de cada instrução, na ordem, produzido pelo
  /// `RouteInstructionRenderer` com o nome amigável do destino.
  final List<String> instructionTexts;

  /// De que lado de quem chega o stand do destino fica — o mesmo que a
  /// frase final afirma ("O stand fica à sua …"). `null` quando a frase
  /// não afirma lado nenhum (sem comprovação, destino que não é stand,
  /// custo zero).
  final StandSide? arrivalStandSide;

  const RecommendedRouteFound({
    required this.origin,
    required this.destination,
    required this.plan,
    required this.instructions,
    required this.instructionTexts,
    this.arrivalStandSide,
  });

  /// Origem e destino resolveram para o mesmo nó: a rota é válida e tem
  /// custo zero, sem nenhum trecho a percorrer. Não se inventa
  /// deslocamento — a UI diz que o visitante já está no destino.
  bool get arrivesWithoutMoving => plan.edges.isEmpty;
}

/// Nenhuma rota recomendada — com o motivo categórico correspondente.
class RecommendedRouteUnavailable extends RecommendedRouteResult {
  final RecommendedRouteUnavailableReason reason;

  const RecommendedRouteUnavailable(this.reason);

  @override
  String toString() => 'RecommendedRouteUnavailable($reason)';
}
