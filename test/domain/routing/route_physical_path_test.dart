import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/stand_side.dart';
import 'package:expogo/domain/instructions/turn_direction.dart';
import 'package:expogo/domain/routing/route_physical_path.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:flutter_test/flutter_test.dart';

/// Percurso físico (M3.2.3B): mapa, ponto de decisão e sentido da curva
/// saem da mesma linha. Coordenada de DOMÍNIO (+y para cima). Cenário-tipo:
/// o cruzamento lógico O ficou 54 acima da faixa do corredor (y −54), que a
/// Avenida O atravessa.
void main() {
  GraphNode node(String id, double x, double y) =>
      GraphNode(id: id, name: id, x: x, y: y, type: GraphNodeType.crossing);

  GraphEdge edge(GraphNode a, GraphNode b,
          [List<EdgeGeometryPoint> g = const []]) =>
      GraphEdge(
        id: '${a.id}-${b.id}',
        nodeAId: a.id,
        nodeBId: b.id,
        weight: 1,
        type: GraphEdgeType.corridor,
        via: 'v',
        direction: GraphEdgeDirection.bidirectional,
        geometry: g,
      );

  RoutePlanFound plan(List<GraphNode> path, List<GraphEdge> edges) =>
      RoutePlanFound(
        path: path,
        edges: edges,
        totalWeight: 1,
        viaChanges: 0,
        destinationNodeId: path.last.id,
        dminWeight: 1,
        weightLimit: 1.02,
      );

  List<(double, double)> pts(RoutePhysicalPath p) =>
      [for (final q in p.points) (q.x, q.y)];

  TurnDirection mirror(TurnDirection d) => switch (d) {
        TurnDirection.left => TurnDirection.right,
        TurnDirection.right => TurnDirection.left,
        TurnDirection.straight => TurnDirection.straight,
      };

  final o = node('O', 0, 0);
  final n = node('N', -141, -43);
  final s = node('S', 0, -200);
  final q = node('Q', 0, 200);
  // N → O pela faixa: desce 11, segue para leste, sobe 54 até O.
  final faixa = edge(n, o,
      const [EdgeGeometryPoint(-141, -54), EdgeGeometryPoint(0, -54)]);

  group('retorno sobre a perna de traçado', () {
    test('vindo do sul pela avenida: não sobe até o nó; vira à esquerda na '
        'faixa, e o checkpoint O fica nesse ponto', () {
      final p = RoutePhysicalPath.fromPlan(plan([s, o, n], [edge(s, o), faixa]));
      expect(pts(p), [(0, -200), (0, -54), (-141, -54), (-141, -43)]);
      expect(p.nodeVertex, [0, 1, 3]);
      expect(p.decisionPoint(1), const EdgeGeometryPoint(0, -54));
      expect(p.turnAt(1), TurnDirection.left);
    });

    test('sentido inverso: mesmo percurso invertido, curva espelhada', () {
      final p = RoutePhysicalPath.fromPlan(plan([n, o, s], [faixa, edge(o, s)]));
      expect(pts(p), [(-141, -43), (-141, -54), (0, -54), (0, -200)]);
      expect(p.decisionPoint(1), const EdgeGeometryPoint(0, -54));
      expect(p.turnAt(1), TurnDirection.right);
    });

    test('retorno de mesmo tamanho dos dois lados (faixa → O → faixa): '
        'funde e segue direto', () {
      final pa = node('PA', -70.5, -54);
      final acesso = edge(pa, o, const [EdgeGeometryPoint(0, -54)]);
      final p = RoutePhysicalPath.fromPlan(plan([n, o, pa], [faixa, acesso]));
      expect(pts(p), [(-141, -43), (-141, -54), (-70.5, -54)]);
      expect(p.nodeVertex, [0, 2, 2]);
    });
  });

  group('perna de traçado na mesma linha do nó (sem retorno)', () {
    test('faixa → sobe a Avenida O e segue para o norte: a curva é na '
        'faixa (esquerda), o checkpoint também', () {
      final p = RoutePhysicalPath.fromPlan(plan([n, o, q], [faixa, edge(o, q)]));
      expect(pts(p), [(-141, -43), (-141, -54), (0, -54), (0, 0), (0, 200)],
          reason: 'nada é removido: tudo isso é andado');
      expect(p.nodeVertex[1], 3, reason: 'o nó continua onde está');
      expect(p.decisionPoint(1), const EdgeGeometryPoint(0, -54));
      expect(p.turnAt(1), TurnDirection.left);
    });

    test('inverso: desce a Avenida O passando por O e vira à direita na '
        'faixa', () {
      final p = RoutePhysicalPath.fromPlan(plan([q, o, n], [edge(q, o), faixa]));
      expect(p.decisionPoint(1), const EdgeGeometryPoint(0, -54));
      expect(p.turnAt(1), TurnDirection.right);
    });
  });

  group('simetria com traçado dos dois lados da decisão', () {
    // Chega por uma perna que vira para o norte e sai por outra que, mais
    // adiante, vira para leste: o nó está no meio de um trecho reto.
    for (final (antes, depois) in [(10.0, 10.0), (5.0, 10.0), (10.0, 5.0)]) {
      test('pernas $antes / $depois', () {
        final a = node('A', 20, -antes), c = node('C', 20, depois);
        final b = node('B', 0, 0);
        final ab = edge(a, b, [EdgeGeometryPoint(0, -antes)]);
        final bc = edge(b, c, [EdgeGeometryPoint(0, depois)]);
        final ida = RoutePhysicalPath.fromPlan(plan([a, b, c], [ab, bc]));
        final volta = RoutePhysicalPath.fromPlan(plan([c, b, a], [bc, ab]));
        expect(ida.decisionPoint(1), volta.decisionPoint(1));
        expect(volta.turnAt(1), mirror(ida.turnAt(1)));
        if (antes == depois) {
          // Duas curvas equidistantes: nenhuma é "a" decisão do nó.
          expect(ida.decisionPoint(1), const EdgeGeometryPoint(0, 0));
          expect(ida.turnAt(1), TurnDirection.straight);
        }
      });
    }

    test('em toda configuração do cenário O, ida e volta se espelham', () {
      final casos = [
        ([s, o, n], [edge(s, o), faixa]),
        ([n, o, q], [faixa, edge(o, q)]),
        ([q, o, n], [edge(q, o), faixa]),
        ([n, o, s], [faixa, edge(o, s)]),
      ];
      for (final (path, edges) in casos) {
        final ida = RoutePhysicalPath.fromPlan(plan(path, edges));
        final volta = RoutePhysicalPath.fromPlan(
            plan(path.reversed.toList(), edges.reversed.toList()));
        expect(volta.turnAt(1), mirror(ida.turnAt(1)), reason: path.map((x) => x.id).join());
        expect(volta.decisionPoint(1), ida.decisionPoint(1));
      }
    });
  });

  group('sem traçado: exatamente o de sempre', () {
    final triplas = [
      (node('a', 0, 0), node('b', 10, 0), node('c', 10, 10)),
      (node('a', 0, 0), node('b', 10, 0), node('c', 10, -10)),
      (node('a', 0, 0), node('b', 10, 0), node('c', 20, 1)),
      (node('a', 0, 0), node('b', 10, 0), node('c', 5, 0)), // retorno
      (node('a', 0, 0), node('b', 0, 0), node('c', 10, 10)), // degenerado
      (node('a', 3, 7), node('b', -2, 4), node('c', -9, 12)),
    ];
    for (final (a, b, c) in triplas) {
      test('${a.x},${a.y} → ${b.x},${b.y} → ${c.x},${c.y}', () {
        final p = RoutePhysicalPath.fromPlan(plan([a, b, c], [edge(a, b), edge(b, c)]));
        expect(pts(p), [(a.x, a.y), (b.x, b.y), (c.x, c.y)],
            reason: 'retorno só entre nós não é tocado');
        expect(p.nodeVertex, [0, 1, 2]);
        expect(p.turnAt(1), classifyTurn(previous: a, decision: b, next: c));
      });
    }
  });

  test('pontos de traçado nunca são nós', () {
    final p = RoutePhysicalPath.fromPlan(plan([n, o, q], [faixa, edge(o, q)]));
    for (var v = 0; v < p.points.length; v++) {
      expect(p.nodeVertex.contains(v), p.edgeIndexOfVertex(v) == null, reason: '$v');
    }
  });

  group('standSideOnArrival com o ponto físico de chegada', () {
    GraphNode pa(double x, double y) => GraphNode(
        id: 'P|X', name: 'P|X', x: x, y: y,
        type: GraphNodeType.exhibitorAccess, rua: 'Rua 7');

    test('o último segmento físico decide, não a reta do nó anterior', () {
      final destino = pa(70.5, -54);
      expect(
        standSideOnArrival(
          destination: destino,
          approachFrom: node('N', 0, 0),
          arrivalPoint: const EdgeGeometryPoint(0, -54),
          facade: 'Sul (voltado para a Rua 7)',
        ),
        StandSide.left,
      );
      expect(
        standSideOnArrival(
          destination: destino,
          approachFrom: node('N', 60, 0),
          facade: 'Sul (voltado para a Rua 7)',
        ),
        isNull,
      );
    });

    test('sem arrivalPoint, continua usando approachFrom', () {
      expect(
        standSideOnArrival(
          destination: pa(100, 0),
          approachFrom: node('A', 0, 0),
          facade: 'Norte (voltado para a Rua 7)',
        ),
        StandSide.right,
      );
    });
  });
}
