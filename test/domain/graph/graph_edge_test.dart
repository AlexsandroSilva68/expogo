import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';

void main() {
  group('GraphEdge — campos obrigatórios e via nullable', () {
    test('via nula representa aresta que não pertence a via (portão)', () {
      // Na base da ABCasa, as 3 arestas PORTAO são exatamente as 3 sem via.
      // `null` aqui significa "não pertence a uma via", não "dado faltando".
      const edge = GraphEdge(
        nodeAId: 'C|CTR001',
        nodeBId: 'X|Rua 16|Avenida J',
        weight: 100,
        type: GraphEdgeType.gate,
        via: null,
        direction: GraphEdgeDirection.bidirectional,
      );

      expect(edge.via, isNull);
      expect(edge.type, GraphEdgeType.gate);
    });

    test('peso não positivo é rejeitado', () {
      expect(
        () => GraphEdge(
          nodeAId: 'a',
          nodeBId: 'b',
          weight: 0,
          type: GraphEdgeType.corridor,
          via: 'Rua 1',
          direction: GraphEdgeDirection.bidirectional,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('toString não sugere unidade física', () {
      const edge = GraphEdge(
        nodeAId: 'a',
        nodeBId: 'b',
        weight: 12.5,
        type: GraphEdgeType.corridor,
        via: 'Rua 1',
        direction: GraphEdgeDirection.bidirectional,
      );

      // O peso é custo relativo de planta (CLAUDE.md §7.1): exibi-lo com
      // "m" sugeriria metros.
      expect(edge.toString(), contains('peso 12.5'));
      expect(edge.toString(), isNot(contains('12.5m')));
    });
  });

  group('GraphEdge.isTraversableFrom — sentido explícito', () {
    GraphEdge edgeWith(GraphEdgeDirection direction) => GraphEdge(
          nodeAId: 'a',
          nodeBId: 'b',
          weight: 10,
          type: GraphEdgeType.corridor,
          via: 'Rua 1',
          direction: direction,
        );

    test('bidirecional é percorrível partindo de qualquer extremo', () {
      final edge = edgeWith(GraphEdgeDirection.bidirectional);
      expect(edge.isTraversableFrom('a'), isTrue);
      expect(edge.isTraversableFrom('b'), isTrue);
    });

    test('mão única A->B só é percorrível partindo de A', () {
      final edge = edgeWith(GraphEdgeDirection.aToB);
      expect(edge.isTraversableFrom('a'), isTrue);
      expect(edge.isTraversableFrom('b'), isFalse);
    });

    test('mão única B->A só é percorrível partindo de B', () {
      final edge = edgeWith(GraphEdgeDirection.bToA);
      expect(edge.isTraversableFrom('b'), isTrue);
      expect(edge.isTraversableFrom('a'), isFalse);
    });
  });

  group('GraphNodeType — tipos da base da ABCasa', () {
    test('cobre os 5 tipos da base sem perder os do grafo de exemplo', () {
      // A persistência só representa o tipo; quem decide o comportamento
      // de cada um é o roteador, na Fase 2 (CLAUDE.md §7.3).
      expect(GraphNodeType.values, contains(GraphNodeType.poiWc));
      expect(GraphNodeType.values, contains(GraphNodeType.accessControl));
      expect(GraphNodeType.values, contains(GraphNodeType.crossing));
      expect(GraphNodeType.values, contains(GraphNodeType.exhibitorAccess));
      expect(GraphNodeType.values, contains(GraphNodeType.pointOfInterest));
      expect(GraphNodeType.values, contains(GraphNodeType.door));
    });

    test('nomes do enum são estáveis: são a chave usada no SQLite', () {
      // `GraphNodeType.values.byName` lê a coluna `tipo`; renomear um valor
      // quebraria bancos já gravados.
      expect(GraphNodeType.poiWc.name, 'poiWc');
      expect(GraphNodeType.accessControl.name, 'accessControl');
      expect(GraphEdgeType.gate.name, 'gate');
      expect(GraphEdgeDirection.bidirectional.name, 'bidirectional');
    });
  });
}
