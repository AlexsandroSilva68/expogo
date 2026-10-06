import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/base_espacial/base_espacial_types.dart';

/// Validação estrutural da **base espacial real** da ABCasa (Fase 1).
///
/// Lê os CSVs de `assets/base_espacial/` direto do disco (em vez do
/// `rootBundle`), porque é isso que permite rodar a validação com
/// `flutter test` no desktop, sem dispositivo. O conteúdo é exatamente o
/// mesmo que vai no APK.
///
/// Se qualquer critério falhar, o teste imprime o relatório completo com
/// obtido × esperado — a divergência deve ser corrigida na origem, nunca
/// no app.
void main() {
  late BaseEspacialLoadResult result;

  setUpAll(() {
    final nodesCsv = File('assets/base_espacial/nos.csv').readAsStringSync();
    final edgesCsv = File('assets/base_espacial/arestas.csv').readAsStringSync();
    result = const BaseEspacialLoader().loadFromContents(
      nodesCsv: nodesCsv,
      edgesCsv: edgesCsv,
      // O traçado físico real (M3.2.3B) também precisa validar contra a base.
      edgeGeometryCsv: File('assets/base_espacial/arestas_geometria.csv')
          .readAsStringSync(),
    );
  });

  group('Base espacial real — parsing', () {
    test('nenhuma linha malformada em nos.csv nem em arestas.csv', () {
      expect(
        result.report.parseErrors,
        isEmpty,
        reason: 'erros de parsing encontrados:\n'
            '${result.report.parseErrors.join("\n")}',
      );
    });

    test('campos com vírgula entre aspas são lidos sem desalinhar colunas', () {
      // I|POI002 tem a coluna `avenida` = "Avenida H, Avenida I, Rua 15, Rua 14".
      // Um split ingênuo por vírgula quebraria esta linha em silêncio.
      final poi = result.nodes.firstWhere((n) => n.id == 'I|POI002');

      expect(poi.tipo, BaseEspacialNodeType.poi);
      expect(poi.rotulo, 'Praça de Alimentação');
      // Base regenerada: as vias passaram a ser separadas por tipo — as
      // Ruas saíram da coluna `avenida` para a coluna `rua`. Mudança
      // cadastral/semântica aprovada, sem efeito geométrico.
      expect(poi.avenida, 'Avenida H, Avenida I');
      expect(poi.rua, 'Rua 15, Rua 14');
      expect(poi.zona, 'FEIRA');
    });
  });

  group('Base espacial real — contagens por tipo (critério de aceite)', () {
    test('nós por tipo e total', () {
      for (final check in result.report.nodeTypeCounts) {
        expect(check.obtained, check.expected, reason: check.formatted);
      }
      expect(
        result.report.nodeTotal.obtained,
        result.report.nodeTotal.expected,
        reason: result.report.nodeTotal.formatted,
      );
    });

    test('arestas por tipo e total', () {
      for (final check in result.report.edgeTypeCounts) {
        expect(check.obtained, check.expected, reason: check.formatted);
      }
      expect(
        result.report.edgeTotal.obtained,
        result.report.edgeTotal.expected,
        reason: result.report.edgeTotal.formatted,
      );
    });
  });

  group('Base espacial real — integridade estrutural', () {
    test('nenhuma aresta aponta para nó inexistente', () {
      expect(
        result.report.danglingEndpoints,
        isEmpty,
        reason: result.report.danglingEndpoints.join('\n'),
      );
    });

    test('nenhum nó APROXIMACAO está órfão', () {
      expect(
        result.report.orphanApproximationNodeIds,
        isEmpty,
        reason: 'nós APROXIMACAO sem aresta: '
            '${result.report.orphanApproximationNodeIds.join(", ")}',
      );
    });
  });

  group('Base espacial real — conectividade', () {
    test('BFS parte de exatamente 3 nós CONTROLE', () {
      expect(
        result.report.bfsSources.obtained,
        result.report.bfsSources.expected,
        reason: result.report.bfsSources.formatted,
      );
    });

    test('BFS a partir dos nós CONTROLE alcança os 1.100 nós', () {
      expect(
        result.report.bfsReachable.obtained,
        result.report.bfsReachable.expected,
        reason: result.report.bfsReachable.formatted,
      );
    });
  });

  group('Base espacial real — campo zona', () {
    test('zona é carregada e preservada, sem regra de negócio aplicada', () {
      // Fase 1 só carrega; as regras de zona pública são da Fase 4.
      final controle = result.nodes.firstWhere((n) => n.id == 'C|CTR001');
      expect(controle.zona, 'PORTAO');

      final wcTerminal = result.nodes.firstWhere((n) => n.id == 'W|WC001');
      expect(wcTerminal.zona, 'FEIRA');
      expect(wcTerminal.modeloWc, 'TERMINAL');

      // Distribuição real de `zona` na base (conferida com um parser
      // independente): só FEIRA e PORTAO, sem nenhum valor vazio.
      final zonas = <String?, int>{};
      for (final node in result.nodes) {
        zonas[node.zona] = (zonas[node.zona] ?? 0) + 1;
      }
      expect(zonas, {'FEIRA': 1097, 'PORTAO': 3});

      // `modelo_wc` é campo à parte de `zona` — TERMINAL e INTERIOR vivem
      // aqui, não em zona. Confundir os dois foi exatamente o efeito de
      // separar o CSV por vírgula sem tratar aspas.
      final modelos = <String?, int>{};
      for (final node in result.nodes) {
        modelos[node.modeloWc] = (modelos[node.modeloWc] ?? 0) + 1;
      }
      // Base regenerada: WC023, WC024 e WC027 foram reclassificados de
      // TERMINAL para INTERIOR após revisão espacial/topológica.
      expect(modelos, {null: 1068, 'TERMINAL': 21, 'INTERIOR': 11});
    });
  });

  group('Base espacial real — validação completa', () {
    test('todos os critérios estruturais da Fase 1 estão verdes', () {
      expect(result.isValid, isTrue, reason: '\n${result.report.format()}');
    });
  });
}
