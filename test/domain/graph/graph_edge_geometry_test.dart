import 'package:expogo/domain/graph/edge_length.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:flutter_test/flutter_test.dart';

/// `GraphEdge` com id oficial e traçado físico opcional (M3.2.3A).
void main() {
  const a = GraphNode(id: 'A', name: 'A', x: 0, y: 0, type: GraphNodeType.crossing);
  const b = GraphNode(id: 'B', name: 'B', x: 100, y: 50, type: GraphNodeType.crossing);

  GraphEdge edge({String? id, List<EdgeGeometryPoint> geometry = const []}) =>
      GraphEdge(
        id: id,
        nodeAId: 'A',
        nodeBId: 'B',
        weight: 150,
        type: GraphEdgeType.corridor,
        via: 'Rua 1',
        direction: GraphEdgeDirection.bidirectional,
        geometry: geometry,
      );

  const p1 = EdgeGeometryPoint(0, 30);
  const p2 = EdgeGeometryPoint(60, 30);
  const p3 = EdgeGeometryPoint(60, 50);

  test('A. sem traçado: vazio nos dois sentidos', () {
    final e = edge(id: 'E1');
    expect(e.geometry, isEmpty);
    expect(e.geometryFrom('A'), isEmpty);
    expect(e.geometryFrom('B'), isEmpty);
  });

  test('B. um ponto: o mesmo nos dois sentidos', () {
    final e = edge(id: 'E1', geometry: const [p1]);
    expect(e.geometryFrom('A'), [p1]);
    expect(e.geometryFrom('B'), [p1]);
  });

  test('C. vários pontos: A→B como armazenado, B→A invertido', () {
    final e = edge(id: 'E1', geometry: const [p1, p2, p3]);
    expect(e.geometryFrom('A'), [p1, p2, p3]);
    expect(e.geometryFrom('B'), [p3, p2, p1]);
    expect(() => e.geometryFrom('Z'), throwsArgumentError);
  });

  test('D. imutável: o traçado percorrido não pode ser editado', () {
    final e = edge(id: 'E1', geometry: List.unmodifiable(const [p1, p2]));
    expect(() => e.geometry.add(p3), throwsUnsupportedError);
    expect(() => e.geometryFrom('B').add(p3), throwsUnsupportedError);
    // A inversão não altera o original.
    e.geometryFrom('B');
    expect(e.geometry, [p1, p2]);
  });

  test('E. id preservado e visível na representação', () {
    final e = edge(id: 'E0160');
    expect(e.id, 'E0160');
    expect(e.toString(), contains('E0160'));
    expect(edge().id, isNull, reason: 'grafo sintético pode não ter id');
  });

  test('F. arestas paralelas: mesmo par de nós, ids e traçados distintos',
      () {
    final reta = edge(id: 'E1');
    final curva = edge(id: 'E2', geometry: const [p1, p2]);
    expect(reta.nodeAId, curva.nodeAId);
    expect(reta.nodeBId, curva.nodeBId);
    expect(reta.id, isNot(curva.id));
    expect(reta.geometryFrom('A'), isEmpty);
    expect(curva.geometryFrom('A'), [p1, p2]);
  });

  test('G. L1 sem traçado = L1 entre as pontas', () {
    expect(edgeL1Length(edge(), a, b), 150);
  });

  test('H. L1 com traçado = soma dos segmentos, nunca menor que a reta', () {
    // A(0,0)→(0,30)→(60,30)→(60,50)→B(100,50): 30 + 60 + 20 + 40.
    final e = edge(geometry: const [p1, p2, p3]);
    expect(edgeL1Length(e, a, b), 150);
    // Um desvio real fica mais longo que a reta.
    final desvio = edge(geometry: const [EdgeGeometryPoint(0, 80), EdgeGeometryPoint(100, 80)]);
    expect(edgeL1Length(desvio, a, b), 80 + 100 + 30);
    expect(edgeL1Length(desvio, a, b), greaterThanOrEqualTo(edgeL1Length(edge(), a, b)));
    // Pontas trocadas são recusadas.
    expect(() => edgeL1Length(edge(), b, a), throwsArgumentError);
  });
}
