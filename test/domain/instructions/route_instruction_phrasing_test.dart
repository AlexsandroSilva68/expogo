import 'dart:io';

import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/instructions/spatial_evidence.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/domain/instructions/stand_side.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:flutter_test/flutter_test.dart';

/// Instruções por **ponto de decisão** (M3.2, pós-teste físico): cada
/// frase diz o que fazer, por qual via e até o próximo checkpoint, sem
/// narrar os cruzamentos de passagem. Direita/esquerda da curva e lado do
/// stand só quando a geometria sustenta.
///
/// Grade sintética em coordenada de **domínio** (+y para cima): ruas são
/// horizontais, avenidas verticais. Leste e depois norte é virar à
/// esquerda; norte e depois leste, à direita.
void main() {
  const generator = RouteInstructionGenerator();
  const renderer = RouteInstructionRenderer();

  GraphNode crossing(String rua, String avenida, double x, double y) =>
      GraphNode(
        id: 'X|$rua|$avenida',
        name: '$rua × $avenida',
        x: x,
        y: y,
        type: GraphNodeType.crossing,
        rua: rua,
        avenida: avenida,
      );

  GraphNode point(String id, double x, double y,
          {String? rua, String? avenida}) =>
      GraphNode(
        id: id,
        name: id,
        x: x,
        y: y,
        type: GraphNodeType.exhibitorAccess,
        rua: rua,
        avenida: avenida,
      );

  RoutePlanFound plan(List<GraphNode> path, List<String> vias) =>
      RoutePlanFound(
        path: path,
        edges: [
          for (var i = 0; i < vias.length; i++)
            GraphEdge(
              nodeAId: path[i].id,
              nodeBId: path[i + 1].id,
              weight: 1,
              type: GraphEdgeType.corridor,
              via: vias[i],
              direction: GraphEdgeDirection.bidirectional,
            ),
        ],
        totalWeight: vias.length.toDouble(),
        viaChanges: 0,
        destinationNodeId: path.last.id,
        dminWeight: 1,
        weightLimit: 1,
      );

  final allTexts = <String>[];
  List<String> render(RoutePlanFound p, {String? facade}) {
    final t = renderer.renderAll(
      generator.generate(p).instructions,
      destinationLabel: 'ALVO',
      destinationFacade: facade,
    );
    allTexts.addAll(t);
    return t;
  }

  // Leste pela Rua 1 (atravessando B e C), esquerda na Avenida D (norte),
  // destino na Avenida D depois da Rua 2.
  List<GraphNode> lestePorRua1ENorte({String? destinoAvenida = 'Avenida D'}) => [
        point('P|O', 50, 100, rua: 'Rua 1'),
        crossing('Rua 1', 'Avenida B', 100, 100),
        crossing('Rua 1', 'Avenida C', 200, 100),
        crossing('Rua 1', 'Avenida D', 300, 100),
        crossing('Rua 2', 'Avenida D', 300, 200),
        point('P|ALVO', 300, 250, avenida: destinoAvenida),
      ];
  const viasLesteNorte = ['Rua 1', 'Rua 1', 'Rua 1', 'Avenida D', 'Avenida D'];

  group('até o próximo ponto de decisão', () {
    test('saída por Rua: só a via e o próximo checkpoint', () {
      final t = render(plan(lestePorRua1ENorte(), viasLesteNorte));

      expect(t[0], 'Siga pela Rua 1 até a Avenida D.');
      // Cruzamentos de passagem não entram.
      expect(t[0], isNot(contains('Avenida B')));
      expect(t[0], isNot(contains('Avenida C')));
      expect(t[0], isNot(contains('em direção')));
    });

    test('saída por Avenida: só a via e o próximo checkpoint', () {
      final t = render(plan([
        point('P|O', 100, 50, avenida: 'Avenida B'),
        crossing('Rua 1', 'Avenida B', 100, 100),
        crossing('Rua 2', 'Avenida B', 100, 200),
        crossing('Rua 3', 'Avenida B', 100, 300),
        crossing('Rua 3', 'Avenida C', 200, 300),
        point('P|ALVO', 250, 300, rua: 'Rua 3'),
      ], ['Avenida B', 'Avenida B', 'Avenida B', 'Rua 3', 'Rua 3']));

      expect(t[0], 'Siga pela Avenida B até a Rua 3.');
      expect(t[0], isNot(contains('Rua 1')));
      expect(t[0], isNot(contains('Rua 2')));
    });

    test('curva à esquerda intermediária: vire, via e próximo checkpoint', () {
      final t = render(plan([
        point('P|O', 50, 100, rua: 'Rua 1'),
        crossing('Rua 1', 'Avenida B', 100, 100),
        crossing('Rua 2', 'Avenida B', 100, 200),
        crossing('Rua 3', 'Avenida B', 100, 300),
        crossing('Rua 4', 'Avenida B', 100, 400),
        crossing('Rua 4', 'Avenida C', 200, 400),
        point('P|ALVO', 250, 400, rua: 'Rua 4'),
      ], ['Rua 1', 'Avenida B', 'Avenida B', 'Avenida B', 'Rua 4', 'Rua 4']));

      expect(t[1], 'Vire à esquerda e siga pela Avenida B até a Rua 4.');
      expect(t[1], isNot(contains('Rua 2')));
      expect(t[1], isNot(contains('Rua 3')));
    });

    test('curva à direita final: vire, via e destino', () {
      final t = render(plan([
        point('P|O', 100, 50, avenida: 'Avenida B'),
        crossing('Rua 1', 'Avenida B', 100, 100),
        crossing('Rua 2', 'Avenida B', 100, 200),
        crossing('Rua 2', 'Avenida C', 200, 200),
        point('P|ALVO', 250, 200, rua: 'Rua 2'),
      ], ['Avenida B', 'Avenida B', 'Rua 2', 'Rua 2']));

      expect(t[1], startsWith('Vire à direita e siga pela Rua 2 até ALVO'));
    });

    test('sem curva confiável: forma neutra, sem direita/esquerda', () {
      // Origem em cima do cruzamento: vetor de chegada nulo.
      final degenerada = render(plan([
        point('P|O', 300, 100, rua: 'Rua 1'),
        crossing('Rua 1', 'Avenida D', 300, 100),
        crossing('Rua 2', 'Avenida D', 300, 200),
        point('P|ALVO', 300, 250, avenida: 'Avenida D'),
      ], ['Rua 1', 'Avenida D', 'Avenida D']));
      // Desvio de ~8,5°: abaixo de 15°, não é curva.
      final quaseReta = render(plan([
        point('P|O', 0, 100, rua: 'Rua 1'),
        crossing('Rua 1', 'Avenida B', 100, 100),
        crossing('Rua 1B', 'Avenida B', 200, 115),
        point('P|ALVO', 300, 130),
      ], ['Rua 1', 'Rua 1B', 'Rua 1B']));

      for (final t in [...degenerada, ...quaseReta]) {
        expect(t, isNot(contains('direita')), reason: t);
        expect(t, isNot(contains('esquerda')), reason: t);
      }
      expect(degenerada[1], startsWith('Continue pela Avenida D até ALVO'));
      expect(quaseReta[1], startsWith('Continue pela Rua 1B até ALVO'));
    });
  });

  group('lado do stand na frase final', () {
    test('com lado confiável: a frase diz o lado e não usa antes/depois', () {
      // Chega pela Avenida D subindo (norte); fachada Leste = stand a oeste
      // da via = à esquerda de quem sobe.
      final t = render(plan(lestePorRua1ENorte(), viasLesteNorte),
          facade: 'Leste (voltado para a Avenida D)');

      expect(t.last, 'Vire à esquerda e siga pela Avenida D até ALVO. '
          'O stand fica à sua esquerda.');
      expect(t.last, isNot(contains('Fica depois')));
    });

    test('fachada do lado oposto inverte o lado', () {
      final t = render(plan(lestePorRua1ENorte(), viasLesteNorte),
          facade: 'Oeste (voltado para a Avenida D)');
      expect(t.last, endsWith('O stand fica à sua direita.'));
    });

    test('sem lado confiável: sem "O stand fica", com a localização '
        'comprovada como apoio', () {
      for (final facade in [null, '', 'Nordeste', 'Norte (incompatível)']) {
        final t = render(plan(lestePorRua1ENorte(), viasLesteNorte),
            facade: facade);
        expect(t.last, isNot(contains('O stand fica')), reason: '$facade');
        expect(t.last, 'Vire à esquerda e siga pela Avenida D até ALVO. '
            'Fica depois da Rua 2.');
      }
    });

    test('standSideOnArrival: chegada perpendicular à via não dá lado', () {
      // Destino numa Rua (horizontal), mas chegando de baixo (norte): o
      // stand ficaria à frente ou atrás, não ao lado.
      final destino = point('P|D', 100, 100, rua: 'Rua 1');
      expect(
        standSideOnArrival(
          destination: destino,
          approachFrom: point('P|A', 100, 0),
          facade: 'Norte (voltado para a Rua 1)',
        ),
        isNull,
      );
      // Sem sentido de chegada, também não.
      expect(
        standSideOnArrival(
          destination: destino,
          approachFrom: destino,
          facade: 'Norte (voltado para a Rua 1)',
        ),
        isNull,
      );
    });

    test('standSideOnArrival: PA0668 e os quatro retidos nunca afirmam lado',
        () {
      // As regras locais vêm do manifesto do pacote (ADR-F53-001, Fase 2).
      final regras = PackageManifest.parse(
        File(kManifestPath).readAsStringSync(),
      ).pontosLadoNaoConfirmado.toSet();
      expect(regras, {
        'P|PA0668', 'P|PA0029', 'P|PA0309', 'P|PA0391', 'P|PA0790',
      });
      for (final id in regras) {
        final destino = point(id, 100, 100, rua: 'Rua 1');
        expect(
          standSideOnArrival(
            destination: destino,
            approachFrom: point('P|A', 0, 100),
            facade: 'Norte (voltado para a Rua 1)',
            unverifiedNodeIds: regras,
          ),
          isNull,
          reason: id,
        );
        // Sem a regra, o mesmo ponto afirmaria o lado: é a regra que o
        // impede, não a geometria.
        expect(
          standSideOnArrival(
            destination: destino,
            approachFrom: point('P|A', 0, 100),
            facade: 'Norte (voltado para a Rua 1)',
          ),
          isNotNull,
          reason: id,
        );
      }
    });
  });

  group('classifyAlongHeading (evidência mantida para a decisão pendente '
      'sobre "em direção a" na saída)', () {
    test('referência à frente, atrás, coincidente e lateral', () {
      final s = point('S', 100, 100);
      final n = point('N', 200, 100);
      expect(classifyAlongHeading(start: s, next: n, reference: point('F', 300, 100)),
          SpatialRelation.aheadOfDestination);
      expect(classifyAlongHeading(start: s, next: n, reference: point('T', 50, 100)),
          SpatialRelation.behindDestination);
      expect(classifyAlongHeading(start: s, next: n, reference: point('C', 100, 100)),
          SpatialRelation.coincident);
      expect(classifyAlongHeading(start: s, next: n, reference: point('L', 250, 200)),
          SpatialRelation.undetermined);
    });
  });

  test('nenhuma informação métrica, técnica ou de custo nas frases', () {
    expect(allTexts, isNotEmpty);
    final metric = RegExp(r'\d+([.,]\d+)?\s*(m|km|min|s)\b');
    for (final t in allTexts) {
      expect(metric.hasMatch(t), isFalse, reason: t);
      for (final proibido in [
        'metro', 'minuto', 'segundo', 'km', '°', 'grau', 'custo', 'peso',
        '|', 'ETA', '%', 'Você está aqui',
      ]) {
        expect(t, isNot(contains(proibido)), reason: '$proibido em "$t"');
      }
    }
  });
}
