import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/data/base_espacial/base_espacial_rows.dart';
import 'package:expogo/data/base_espacial/base_espacial_types.dart';
import 'package:expogo/data/base_espacial/base_espacial_validation.dart';

/// Testes do validador estrutural.
///
/// A base real passa em todos os critérios — o risco aqui é justamente o
/// oposto: um validador que aprove qualquer coisa também passaria. Estes
/// testes usam bases sintéticas deliberadamente quebradas para confirmar
/// que cada critério realmente reprova.
void main() {
  const validator = BaseEspacialValidator();

  BaseEspacialNodeRow node(
    String id,
    BaseEspacialNodeType tipo, {
    double x = 0,
    double y = 0,
  }) =>
      BaseEspacialNodeRow(
        id: id,
        tipo: tipo,
        rotulo: id,
        x: x,
        imageY: y,
        rua: null,
        avenida: null,
        idExpositor: null,
        lado: null,
        modeloWc: null,
        zona: 'FEIRA',
      );

  BaseEspacialEdgeRow edge(String id, String a, String b) => BaseEspacialEdgeRow(
        id: id,
        origemId: a,
        destinoId: b,
        peso: 10,
        tipo: BaseEspacialEdgeType.corredor,
        via: 'Rua 1',
        sentido: 'bidirecional',
      );

  group('Contagens sempre reportam obtido × esperado', () {
    test('mesmo quando corretas, o relatório mostra os dois números', () {
      final report = validator.validate(
        nodes: [node('C1', BaseEspacialNodeType.controle)],
        edges: const [],
        parseErrors: const [],
      );

      final controle = report.nodeTypeCounts
          .firstWhere((c) => c.label == 'CONTROLE');
      expect(controle.obtained, 1);
      expect(controle.expected, 3);
      expect(controle.formatted, contains('CONTROLE: 1 / 3'));

      // Uma contagem correta também carrega os dois números.
      const ok = BaseEspacialCountCheck(
        label: 'APROXIMACAO',
        obtained: 885,
        expected: 885,
      );
      expect(ok.isOk, isTrue);
      expect(ok.formatted, contains('APROXIMACAO: 885 / 885'));
    });
  });

  group('Critério: arestas apontando para nó inexistente', () {
    test('detecta destino que não existe na tabela de nós', () {
      final report = validator.validate(
        nodes: [node('A', BaseEspacialNodeType.cruzamento)],
        edges: [edge('E1', 'A', 'FANTASMA')],
        parseErrors: const [],
      );

      expect(report.danglingEndpoints, hasLength(1));
      expect(
        report.danglingEndpoints.single.reason,
        contains('destino "FANTASMA"'),
      );
      expect(report.isValid, isFalse);
    });

    test('detecta origem e destino inexistentes na mesma aresta', () {
      final report = validator.validate(
        nodes: const [],
        edges: [edge('E1', 'X', 'Y')],
        parseErrors: const [],
      );

      expect(report.danglingEndpoints.single.reason, contains('origem "X"'));
      expect(report.danglingEndpoints.single.reason, contains('destino "Y"'));
    });
  });

  group('Critério: nenhum APROXIMACAO órfão', () {
    test('detecta nó APROXIMACAO sem nenhuma aresta incidente', () {
      final report = validator.validate(
        nodes: [
          node('A', BaseEspacialNodeType.cruzamento),
          node('PA1', BaseEspacialNodeType.aproximacao),
          node('PA2', BaseEspacialNodeType.aproximacao),
        ],
        edges: [edge('E1', 'A', 'PA1')],
        parseErrors: const [],
      );

      expect(report.orphanApproximationNodeIds, ['PA2']);
      expect(report.isValid, isFalse);
    });

    test('um CRUZAMENTO sem aresta não conta como APROXIMACAO órfão', () {
      final report = validator.validate(
        nodes: [node('X1', BaseEspacialNodeType.cruzamento)],
        edges: const [],
        parseErrors: const [],
      );

      expect(report.orphanApproximationNodeIds, isEmpty);
    });
  });

  group('Critério: BFS a partir dos nós CONTROLE', () {
    test('nó desligado da malha não é alcançado', () {
      final report = validator.validate(
        nodes: [
          node('C1', BaseEspacialNodeType.controle),
          node('A', BaseEspacialNodeType.cruzamento),
          node('ILHA', BaseEspacialNodeType.cruzamento),
        ],
        edges: [edge('E1', 'C1', 'A')],
        parseErrors: const [],
      );

      expect(report.bfsReachable.obtained, 2, reason: 'C1 e A; ILHA fica fora');
      expect(report.bfsReachable.expected, 1100);
      expect(report.isValid, isFalse);
    });

    test('a BFS atravessa arestas nos dois sentidos', () {
      // As arestas são bidirecionais: alcançar A a partir de C1 tem que
      // funcionar mesmo quando a aresta foi cadastrada como A -> C1.
      final report = validator.validate(
        nodes: [
          node('C1', BaseEspacialNodeType.controle),
          node('A', BaseEspacialNodeType.cruzamento),
        ],
        edges: [edge('E1', 'A', 'C1')],
        parseErrors: const [],
      );

      expect(report.bfsReachable.obtained, 2);
    });

    test('a BFS de conectividade não aplica a regra de POI como destino', () {
      // A regra "POI/POI_WC/CONTROLE são destino, não passagem" é de
      // roteamento (Fase 2). Aqui o que se mede é conectividade física:
      // um nó atrás de um POI ainda precisa aparecer como alcançável.
      final report = validator.validate(
        nodes: [
          node('C1', BaseEspacialNodeType.controle),
          node('POI1', BaseEspacialNodeType.poi),
          node('ATRAS', BaseEspacialNodeType.cruzamento),
        ],
        edges: [edge('E1', 'C1', 'POI1'), edge('E2', 'POI1', 'ATRAS')],
        parseErrors: const [],
      );

      expect(report.bfsReachable.obtained, 3);
    });
  });

  group('Relatório', () {
    test('formata contagens e conclusão de forma legível', () {
      final report = validator.validate(
        nodes: [node('C1', BaseEspacialNodeType.controle)],
        edges: const [],
        parseErrors: const [],
      );

      final texto = report.format();
      expect(texto, contains('Nós por tipo (obtido / esperado)'));
      expect(texto, contains('Arestas por tipo (obtido / esperado)'));
      expect(texto, contains('BFS'));
      expect(texto, contains('base INVÁLIDA'));
    });
  });
}
