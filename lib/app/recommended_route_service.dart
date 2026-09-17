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
  /// [origin] precisa ser um `Place` de [PlaceType.referencePoint] — a
  /// origem é sempre uma escolha explícita do usuário sobre um ponto
  /// reconhecível do catálogo (CLAUDE.md §9); nunca GPS, sensor ou
  /// pedômetro. Outro tipo é erro de programação, não estado de UI.
  Future<RecommendedRouteResult> plan({
    required NavigableGraph graph,
    required PlaceCatalog catalog,
    required Place origin,
    required Place destination,
  }) async {
    if (origin.type != PlaceType.referencePoint) {
      throw ArgumentError.value(
        origin,
        'origin',
        'origem precisa ser um Place do tipo referencePoint',
      );
    }

    // O `technicalId` de uma referência de ponto **já é** o id do nó
    // (`referencias_ponto.id_no`, Fase 4.2). Nada de pedir id técnico ao
    // usuário nem de guardar `GraphNode` dentro do modelo de apresentação.
    final originNodeId = origin.technicalId;
    if (graph.nodeById(originNodeId) == null) {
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
        final texts = renderer.renderAll(
          instructions.instructions,
          graph: graph,
          destinationLabel: destination.displayName,
        );
        return RecommendedRouteFound(
          origin: origin,
          destination: destination,
          plan: result,
          instructions: instructions,
          instructionTexts: texts,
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
  /// - **referência de ponto**: o próprio nó.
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
      case PlaceType.referencePoint:
        return {destination.technicalId};
    }
  }
}
