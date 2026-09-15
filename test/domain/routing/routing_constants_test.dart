import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/routing/routing_constants.dart';

/// Comportamento numérico do limite de admissibilidade.
///
/// O objetivo é garantir que a folga de ponto flutuante seja realmente
/// inócua — que ela absorva erro de arredondamento e **não** amplie a
/// tolerância de 2%.
void main() {
  group('RoutingConstants.withinLimit', () {
    test('o limite de Dmin = 100 é exatamente 102 em ponto flutuante', () {
      // Documenta que o caso de fronteira passa por aritmética genuína, e
      // não por causa do epsilon: 100 * 1.02 arredonda exatamente para 102.
      expect(100 * RoutingConstants.viaToleranceFactor, 102.0);
    });

    test('peso exatamente igual ao limite é aceito', () {
      expect(RoutingConstants.withinLimit(102, 102), isTrue);
    });

    test('peso abaixo do limite é aceito', () {
      expect(RoutingConstants.withinLimit(101.9, 102), isTrue);
    });

    test('peso imediatamente acima do limite é rejeitado', () {
      expect(RoutingConstants.withinLimit(102.01, 102), isFalse);
      expect(RoutingConstants.withinLimit(102.001, 102), isFalse);
    });

    test('a folga é minúscula: não amplia materialmente os 2%', () {
      // Com limite 102, a folga é ~1.02e-7 — cerca de 0,0000001%, não 2%.
      const limite = 102.0;
      final folga = limite * RoutingConstants.toleranceRelativeEpsilon;

      expect(folga, lessThan(1e-6));
      // Um peso 0,001 acima já é rejeitado: a folga não chega perto disso.
      expect(RoutingConstants.withinLimit(limite + 0.001, limite), isFalse);
      // E um peso 1% acima — que seria "quase dentro" se a folga fosse
      // grande — é claramente rejeitado.
      expect(RoutingConstants.withinLimit(limite * 1.01, limite), isFalse);
    });

    test('a folga absorve erro de arredondamento de soma acumulada', () {
      // Somar 0.1 dez vezes não dá exatamente 1.0 em ponto flutuante.
      var soma = 0.0;
      for (var i = 0; i < 10; i++) {
        soma += 0.1;
      }
      expect(soma, isNot(1.0), reason: 'erro de arredondamento existe');
      expect(
        RoutingConstants.withinLimit(soma, 1.0),
        isTrue,
        reason: 'um caminho cujo peso somado deu 0.9999999999999999 não '
            'pode ser rejeitado contra um limite de 1.0',
      );
    });

    test('a tolerância padrão é 2%', () {
      expect(RoutingConstants.viaToleranceFactor, 1.02);
    });
  });
}
