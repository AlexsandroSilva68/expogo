import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/sensors/heading_convention.dart';

void main() {
  group('compassAngleToMathAngle', () {
    test('0 permanece 0', () {
      expect(compassAngleToMathAngle(0), closeTo(0, 1e-9));
    });

    test(
      'ângulo positivo do sensor (giro à direita) vira negativo na convenção '
      'do grafo (turnRight)',
      () {
        expect(compassAngleToMathAngle(90), closeTo(-90, 1e-9));
      },
    );

    test(
      'ângulo negativo do sensor (giro à esquerda) vira positivo na '
      'convenção do grafo (turnLeft)',
      () {
        expect(compassAngleToMathAngle(-90), closeTo(90, 1e-9));
      },
    );

    test(
      'valores observados na validação manual no aparelho físico '
      '(Módulo 4): +92° (direita) e -97° (esquerda) invertem de sinal',
      () {
        expect(compassAngleToMathAngle(92), closeTo(-92, 1e-9));
        expect(compassAngleToMathAngle(-97), closeTo(97, 1e-9));
      },
    );

    test('permanece normalizado em (-180°, 180°] no caso extremo de 180°', () {
      expect(compassAngleToMathAngle(180), closeTo(180, 1e-9));
    });
  });
}
