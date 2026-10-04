import 'dart:math' as math;

import '../graph/graph_edge.dart';
import '../graph/graph_node.dart';
import '../routing/route_physical_path.dart';
import '../routing/route_plan.dart';
import 'route_checkpoint.dart';
import 'route_instruction.dart';
import 'route_reference.dart';
import 'spatial_evidence.dart';
import 'turn_direction.dart';

/// Instruções e checkpoints derivados de uma rota.
class RouteInstructions {
  final List<RouteInstruction> instructions;
  final List<RouteCheckpoint> checkpoints;

  const RouteInstructions({
    required this.instructions,
    required this.checkpoints,
  });

  bool get isEmpty => instructions.isEmpty;
}

/// Converte um `RoutePlanFound` em uma sequência determinística de
/// instruções estruturadas.
///
/// ## Segmentação: por via, não por geometria
///
/// A rota é quebrada em **trechos de via**. Um novo trecho começa quando a
/// via nomeada muda; a geometria decide apenas **qual ação** anunciar
/// naquele ponto (virar à esquerda, à direita, ou continuar).
///
/// Essa separação resolve duas armadilhas de uma vez:
///
/// - **mudança de via não é necessariamente curva.** Passar da "Rua 9" para
///   a "Avenida E" seguindo praticamente reto gera
///   [RouteInstructionKind.continueAhead], não "vire". A instrução existe
///   porque o nome da via mudou; o verbo vem da geometria.
/// - **curva dentro da mesma via não é instrução.** A digitalização da
///   planta introduz pequenas variações de ângulo no meio de um corredor.
///   Como só os limites de trecho produzem instrução, essas variações não
///   viram curvas falsas.
///
/// ## `via == null` é conector transparente
///
/// Mantém a semântica consolidada na Fase 2 (`ViaProgress`): uma aresta sem
/// via nomeada não abre trecho, não conta mudança e não apaga a via
/// corrente. `Avenida J → null → Avenida J` é um único trecho; a primeira
/// via nomeada depois de um conector não gera curva falsa.
///
/// ## Multigrafo
///
/// Trabalha sobre `plan.edges` — os **objetos de aresta exatos** que o
/// roteador percorreu. Em nenhum momento procura "uma aresta entre A e B":
/// isso seria ambíguo, porque a base tem pares de nós ligados por várias
/// arestas com vias e pesos diferentes, e pegar a primeira encontrada
/// poderia nomear a via errada na instrução.
///
/// ## Chegada
///
/// O último trecho carrega `endsAtDestination = true` em vez de existir uma
/// instrução separada de chegada. Para uma rota com `N` mudanças reais de
/// via, isso dá exatamente `N + 1` instruções — nunca `N + 2` por uma
/// chegada redundante.
class RouteInstructionGenerator {
  const RouteInstructionGenerator();

  /// Deriva instruções e checkpoints de [plan].
  ///
  /// Rota trivial (origem igual ao destino, sem arestas) devolve nenhuma
  /// instrução e apenas o checkpoint de chegada: não há nada a percorrer.
  RouteInstructions generate(RoutePlanFound plan) {
    if (plan.edges.isEmpty) {
      return RouteInstructions(
        instructions: const [],
        checkpoints: [
          RouteCheckpoint(
            index: 0,
            kind: RouteCheckpointKind.arrival,
            node: plan.path.last,
            nextVia: null,
            instructionIndex: null,
          ),
        ],
      );
    }

    final segments = _splitIntoViaSegments(plan);
    final physical = RoutePhysicalPath.fromPlan(plan);
    final instructions = <RouteInstruction>[];
    final checkpoints = <RouteCheckpoint>[];

    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final isLast = i == segments.length - 1;
      final decisionNode = plan.path[segment.startNodeIndex];

      final RouteInstructionKind kind;
      final TurnDirection? direction;

      if (i == 0) {
        kind = RouteInstructionKind.departure;
        direction = null;
      } else {
        // Sentido no ponto **físico** da decisão, pelo percurso real das
        // arestas exatas do plano (`RoutePhysicalPath`); sem traçado, é a
        // fórmula de três pontos com os nós adjacentes de sempre.
        direction = physical.turnAt(segment.startNodeIndex);
        kind = switch (direction) {
          TurnDirection.left => RouteInstructionKind.turnLeft,
          TurnDirection.right => RouteInstructionKind.turnRight,
          TurnDirection.straight => RouteInstructionKind.continueAhead,
        };
      }

      instructions.add(RouteInstruction(
        index: i,
        kind: kind,
        direction: direction,
        via: segment.via,
        decisionNode: decisionNode,
        segmentEdges: List.unmodifiable(segment.edges),
        endsAtDestination: isLast,
        destinationNode: isLast ? plan.path.last : null,
        guidance: _guidanceOf(plan, segment),
      ));

      checkpoints.add(RouteCheckpoint(
        index: checkpoints.length,
        kind: i == 0
            ? RouteCheckpointKind.origin
            : RouteCheckpointKind.viaChange,
        node: decisionNode,
        nextVia: segment.via,
        instructionIndex: i,
        decisionPoint: physical.decisionPoint(segment.startNodeIndex),
      ));
    }

    checkpoints.add(RouteCheckpoint(
      index: checkpoints.length,
      kind: RouteCheckpointKind.arrival,
      node: plan.path.last,
      nextVia: null,
      instructionIndex: null,
    ));

    return RouteInstructions(
      instructions: List.unmodifiable(instructions),
      checkpoints: List.unmodifiable(checkpoints),
    );
  }

  /// Referências reconhecíveis do trecho, lidas **da ordem do caminho**.
  ///
  /// O trecho vai de `path[startNodeIndex]` a
  /// `path[startNodeIndex + edges.length]`. Os nós no meio são os que o
  /// visitante atravessa; os que forem cruzamentos com as duas vias
  /// cadastradas viram referência.
  ///
  /// O sentido sai de graça dessa ordem: o primeiro cruzamento da lista só
  /// pode estar à frente de quem parte do início do trecho. Nenhuma
  /// coordenada é comparada, nenhum rótulo é lido e nenhum vizinho fora do
  /// caminho é consultado — um cruzamento atrás do visitante ou fora da
  /// rota nunca entra aqui.
  RouteSegmentGuidance _guidanceOf(RoutePlanFound plan, _ViaSegment segment) {
    final start = segment.startNodeIndex;
    final end = start + segment.edges.length;

    final passed = <CrossingReference>[];
    for (var i = start + 1; i < end; i++) {
      final crossing = CrossingReference.of(plan.path[i]);
      if (crossing != null) passed.add(crossing);
    }

    final endNode = plan.path[end];

    // Recua **dentro do trecho** até achar um nó espacialmente separado do
    // fim. O predecessor imediato pode ocupar a mesma coordenada (há 17
    // destinos assim na base), e nesse caso ele não define sentido algum.
    GraphNode? approachFrom;
    for (var i = end - 1; i >= start; i--) {
      final candidate = plan.path[i];
      final relation = classifySpatialRelation(
        destination: endNode,
        reference: candidate,
        approachFrom: null,
      );
      if (relation != SpatialRelation.coincident) {
        approachFrom = candidate;
        break;
      }
    }

    return RouteSegmentGuidance(
      passedCrossings: List.unmodifiable(passed),
      endNode: endNode,
      endCrossing: CrossingReference.of(endNode),
      nodeBeforeEnd: end > 0 ? plan.path[end - 1] : null,
      approachFrom: approachFrom,
      arrivalPoint: _arrivalPoint(plan, start, end),
      firstStep: plan.path[start + 1],
    );
  }

  /// Ponto **físico** de onde se chega a `path[end]`: recua pelas arestas
  /// exatas do trecho, no sentido percorrido — pontos de traçado e nós —
  /// até o primeiro espacialmente separado do fim (mesma tolerância de
  /// [approachFrom]). Sem traçado, é a posição de [approachFrom]; com
  /// traçado, é o último ponto do traçado, e o sentido de chegada passa a
  /// ser o do último segmento real, não a reta entre os nós.
  EdgeGeometryPoint? _arrivalPoint(RoutePlanFound plan, int start, int end) {
    final endNode = plan.path[end];
    for (var i = end - 1; i >= start; i--) {
      final from = plan.path[i];
      final points = [
        EdgeGeometryPoint(from.x, from.y),
        ...plan.edges[i].geometryFrom(from.id),
      ];
      for (final p in points.reversed) {
        final dx = p.x - endNode.x, dy = p.y - endNode.y;
        if (math.sqrt(dx * dx + dy * dy) > kCoincidentPositionTolerance) {
          return p;
        }
      }
    }
    return null;
  }

  /// Agrupa as arestas do plano em trechos de via.
  ///
  /// Espelha exatamente a semântica de contagem da Fase 2, de modo que o
  /// número de trechos é sempre `plan.viaChanges + 1`.
  List<_ViaSegment> _splitIntoViaSegments(RoutePlanFound plan) {
    final segments = <_ViaSegment>[];
    _ViaSegment? current;

    for (var i = 0; i < plan.edges.length; i++) {
      final edge = plan.edges[i];
      final via = edge.via;

      if (current == null) {
        current = _ViaSegment(via: via, startNodeIndex: i);
        current.edges.add(edge);
        continue;
      }

      if (via == null) {
        // Conector: pertence ao trecho atual e não o encerra.
        current.edges.add(edge);
        continue;
      }

      if (current.via == null) {
        // O trecho começou por conector e só agora ganha nome. Não é
        // mudança de via — é a primeira via nomeada.
        current.via = via;
        current.edges.add(edge);
        continue;
      }

      if (current.via == via) {
        current.edges.add(edge);
        continue;
      }

      segments.add(current);
      current = _ViaSegment(via: via, startNodeIndex: i);
      current.edges.add(edge);
    }

    if (current != null) segments.add(current);
    return segments;
  }
}

class _ViaSegment {
  String? via;

  /// Índice, em `plan.path`, do nó onde este trecho começa.
  final int startNodeIndex;

  final List<GraphEdge> edges = [];

  _ViaSegment({required this.via, required this.startNodeIndex});
}
