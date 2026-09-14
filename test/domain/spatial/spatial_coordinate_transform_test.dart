import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';

/// Testes da conversão de eixo Y (`CLAUDE.md` §7.4, decisão 5).
///
/// O ponto central é a **reversibilidade**: converter CSV → domínio → CSV
/// tem que devolver exatamente o valor original. Sem isso, a renderização
/// da rota sobre a planta apareceria deslocada, e o erro seria silencioso.
void main() {
  group('SpatialCoordinateTransform — comportamento básico', () {
    const transform = SpatialCoordinateTransform(maxImageY: 2160);

    test('inverte o sentido do eixo: topo da imagem vira o maior y do domínio', () {
      // y=0 é o topo em coordenada de imagem; no domínio vira o valor máximo.
      expect(transform.toDomainY(0), 2160);
      // O maior y de imagem (parte de baixo da planta) vira 0 no domínio.
      expect(transform.toDomainY(2160), 0);
    });

    test('é uma involução: aplicar duas vezes devolve o original', () {
      expect(transform.toImageY(transform.toDomainY(171)), 171);
      expect(transform.toDomainY(transform.toImageY(171)), 171);
    });

    test('preserva diferenças relativas entre pontos', () {
      // Uma reflexão não altera distâncias — só o sentido do eixo.
      final distanciaImagem = (930.0 - 482.0).abs();
      final distanciaDominio =
          (transform.toDomainY(930) - transform.toDomainY(482)).abs();
      expect(distanciaDominio, distanciaImagem);
    });

    test('derivar de uma base vazia lança erro em vez de assumir um padrão', () {
      expect(
        () => SpatialCoordinateTransform.fromImageYValues(const <double>[]),
        throwsArgumentError,
      );
    });

    test('deriva maxImageY do maior valor presente na base', () {
      final derived =
          SpatialCoordinateTransform.fromImageYValues(const [171, 2160, 930.5]);
      expect(derived.maxImageY, 2160);
    });
  });

  group('Reversibilidade do eixo Y na base real', () {
    late BaseEspacialLoadResult result;

    setUpAll(() {
      final nodesCsv = File('assets/base_espacial/nos.csv').readAsStringSync();
      final edgesCsv =
          File('assets/base_espacial/arestas.csv').readAsStringSync();
      result = const BaseEspacialLoader().loadFromContents(
        nodesCsv: nodesCsv,
        edgesCsv: edgesCsv,
      );
    });

    test('CSV → domínio → CSV devolve o valor original para TODOS os nós', () {
      // A amostra pedida no critério de aceite é o conjunto inteiro: com
      // 1.099 nós não há razão para amostrar.
      final divergentes = <String>[];

      for (final node in result.nodes) {
        final domainY = result.transform.toDomainY(node.imageY);
        final backToImageY = result.transform.toImageY(domainY);

        if (backToImageY != node.imageY) {
          divergentes.add(
            '${node.id}: original=${node.imageY}, '
            'domínio=$domainY, volta=$backToImageY',
          );
        }
      }

      expect(
        divergentes,
        isEmpty,
        reason: 'nós cuja conversão de ida e volta não devolveu o original:\n'
            '${divergentes.take(20).join("\n")}',
      );
    });

    test('a coordenada de imagem original permanece preservada nas linhas', () {
      // O domínio usa +y para cima, mas o valor de imagem continua
      // acessível para desenhar a rota sobre a planta.
      final poi = result.nodes.firstWhere((n) => n.id == 'I|POI002');
      expect(poi.imageY, 482.0, reason: 'valor cru do CSV, sem conversão');
      expect(
        result.domainYOf(poi),
        result.transform.maxImageY - 482.0,
        reason: 'conversão aplicada só quando pedida explicitamente',
      );
    });

    test('x nunca é alterado pela transformação', () {
      final poi = result.nodes.firstWhere((n) => n.id == 'I|POI002');
      expect(poi.x, 1248.5);
    });

    test('maxImageY é derivado da base real, não fixado em código', () {
      final maiorYDaBase = result.nodes
          .map((n) => n.imageY)
          .reduce((a, b) => a > b ? a : b);
      expect(result.transform.maxImageY, maiorYDaBase);
      // O nó mais ao fundo da planta tem y=0 no domínio.
      expect(result.transform.toDomainY(maiorYDaBase), 0);
    });
  });
}
