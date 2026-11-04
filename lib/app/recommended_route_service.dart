import '../data/repositories/place_catalog.dart';
import '../domain/catalog/place.dart';
import '../domain/graph/navigable_graph.dart';
import '../domain/instructions/route_instruction_generator.dart';
import '../domain/instructions/route_instruction_renderer.dart';
import '../domain/routing/multicriteria_router.dart';
import '../domain/routing/route_plan.dart';
import 'recommended_route.dart';

/// Costura, na camada de aplicação, o que as fases anteriores já entregam
/// separadamente:
///
/// ```
/// Place (origem)  ->  nó do grafo
/// Place (destino) ->  TODOS os nós candidatos
///                 ->  MulticriteriaRouter  ->  RoutePlanFound
///                 ->  RouteInstructionGenerator + Renderer
/// ```
///
/// **Não decide rota.** Não calcula `Dmin`, não aplica a tolerância de 2%,
/// não conta mudança de via, não escolhe ponto de aproximação, não deriva
/// esquerda/direita. Tudo isso continua onde já estava, nas Fases 2 e 3 —
/// aqui só se resolve *quais* nós entram na busca e se repassa o resultado.
///
/// Sem estado: recebe grafo e catálogo por parâmetro, para que o controller
/// não precise recriá-lo e os testes possam exercitá-lo sem `ChangeNotifier`.
class RecommendedRouteService {
  final MulticriteriaRouter router;
  final RouteInstructionGenerator generator;
  final RouteInstructionRenderer renderer;

  const RecommendedRouteService({
    this.router = const MulticriteriaRouter(),
    this.generator = const RouteInstructionGenerator(),
    this.renderer = const RouteInstructionRenderer(),
  });

  /// Produz a rota recomendada de [origin] até [destination].
  ///
  /// [origin] é sempre uma escolha explícita do usuário sobre um lugar
  /// reconhecível (CLAUDE.md §9) — nunca GPS, sensor ou pedômetro. Desde a
  /// Fase 4.6A.1 pode ser um lado de expositor, um cruzamento ou um POI
  /// roteável; um **expositor** não é origem válida, porque não é um ponto,
  /// e um `Place` desse tipo é erro de programação, não estado de UI.
  ///
  /// A resolução do nó de origem é delegada a
  /// `PlaceCatalog.originNodeIdOf` — a mesma usada pela seleção, para que
  /// as duas não possam divergir.
  ///
  /// [unverifiedStandSideNodeIds]: regras locais do pacote espacial (pontos
  /// cujo lado do stand não é afirmado). Só a frase final e o lado de
  /// chegada as usam; a rota não muda.
  Future<RecommendedRouteResult> plan({
    required NavigableGraph graph,
    required PlaceCatalog catalog,
    required Place origin,
    required Place destination,
    Set<String> unverifiedStandSideNodeIds = const {},
  }) async {
    if (origin.type == PlaceType.expositor) {
      throw ArgumentError.value(
        origin,
        'origin',
        'origem precisa ser um ponto (referência, cruzamento ou POI '
            'roteável), não um expositor',
      );
    }

    // Para referência de ponto e cruzamento, o `technicalId` **já é** o id
    // do nó; para POI, o catálogo resolve. Nada de pedir id técnico ao
    // usuário nem de guardar `GraphNode` dentro do modelo de apresentação.
    final originNodeId = await catalog.originNodeIdOf(origin);
    if (originNodeId == null || graph.nodeById(originNodeId) == null) {
      return const RecommendedRouteUnavailable(
        RecommendedRouteUnavailableReason.originNotInGraph,
      );
    }

    final destinationNodeIds = await _destinationNodeIdsOf(catalog, destination);
    if (destinationNodeIds.isEmpty) {
      return const RecommendedRouteUnavailable(
        RecommendedRouteUnavailableReason.destinationNotRoutable,
      );
    }

    // Todos os candidatos de uma vez: o `Dmin` e a escolha do ponto são
    // globais, dentro do roteador. Nunca uma rota por candidato, nunca a
    // tolerância de 2% aplicada por candidato separadamente.
    final result = router.findRoute(
      graph,
      originId: originNodeId,
      destinationIds: destinationNodeIds,
    );

    switch (result) {
      case RoutePlanNotFound():
        return const RecommendedRouteUnavailable(
          RecommendedRouteUnavailableReason.noRouteFound,
        );
      case RoutePlanFound():
        // `result` segue intacto — as arestas exatas escolhidas pelo
        // roteador são o que o gerador consome. Em nenhum momento a rota é
        // reconstruída procurando "alguma aresta entre A e B".
        final instructions = generator.generate(result);
        // `lado` cadastrado do ponto que o roteador escolheu, lido depois
        // da rota e sem influenciá-la: só a frase final o usa, para dizer
        // de que lado o stand fica quando isso é comprovável.
        final facade = await catalog.approachFacadeOf(result.destinationNodeId);
        final texts = renderer.renderAll(
          instructions.instructions,
          graph: graph,
          destinationLabel: destination.displayName,
          destinationFacade: facade,
          unverifiedStandSideNodeIds: unverifiedStandSideNodeIds,
        );
        return RecommendedRouteFound(
          origin: origin,
          destination: destination,
          plan: result,
          instructions: instructions,
          instructionTexts: texts,
          arrivalStandSide: instructions.instructions.isEmpty
              ? null
              : renderer.arrivalStandSide(
                  instructions.instructions.last,
                  graph: graph,
                  destinationFacade: facade,
                  unverifiedStandSideNodeIds: unverifiedStandSideNodeIds,
                ),
        );
    }
  }

  /// Nós candidatos de um destino, pelos contratos já consolidados.
  ///
  /// - **expositor**: *todos* os pontos de aproximação
  ///   (`approachNodeIdsOfExpositor`). Um expositor não equivale a um nó,
  ///   e nenhuma pré-seleção acontece aqui — quem escolhe é o roteador.
  /// - **POI/banheiro**: o nó roteável, se existir
  ///   (`routableNodeIdOfPoi`). Catalog-only devolve conjunto vazio: sem nó
  ///   fabricado e sem rota falsa.
  /// - **referência de ponto** e **cruzamento**: o próprio nó.
  Future<Set<String>> _destinationNodeIdsOf(
    PlaceCatalog catalog,
    Place destination,
  ) async {
    switch (destination.type) {
      case PlaceType.expositor:
        return catalog.approachNodeIdsOfExpositor(destination.technicalId);
      case PlaceType.poi:
      case PlaceType.wc:
        final nodeId = await catalog.routableNodeIdOfPoi(
          destination.technicalId,
        );
        return nodeId == null ? const {} : {nodeId};
      // Cruzamento não é oferecido como destino na UI desta fase, mas o
      // contrato é o mesmo de uma referência: o `technicalId` é o nó.
      case PlaceType.referencePoint:
      case PlaceType.crossing:
        return {destination.technicalId};
    }
  }
}
