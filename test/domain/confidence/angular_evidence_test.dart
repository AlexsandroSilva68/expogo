import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/confidence/angular_evidence.dart';
import 'package:expogo/domain/sensors/heading_convention.dart';

void main() {
  group('classifyAngularEvidence', () {
    test('ângulo pequeno é classificado como reto', () {
      expect(classifyAngularEvidence(5), AngularEvidence.straight);
      expect(classifyAngularEvidence(-5), AngularEvidence.straight);
    });

    test('ângulo positivo acima do limiar é curva à esquerda', () {
      expect(classifyAngularEvidence(60), AngularEvidence.turnLeft);
    });

    test('ângulo negativo abaixo do limiar é curva à direita', () {
      expect(classifyAngularEvidence(-60), AngularEvidence.turnRight);
    });

    test('respeita o limiar customizado', () {
      expect(
        classifyAngularEvidence(20, thresholdDegrees: 15),
        AngularEvidence.turnLeft,
      );
      expect(
        classifyAngularEvidence(10, thresholdDegrees: 15),
        AngularEvidence.straight,
      );
    });
  });

  group('classifyAngularEvidence consumindo compassAngleToMathAngle', () {
    // Valores reais observados na validação manual do Módulo 4 (ver
    // docs/log_desenvolvimento.md): girar o aparelho para a direita deu
    // +92° no sensor; para a esquerda, -97°. Este teste garante que a
    // heurística de confiança classifica corretamente esses valores reais
    // depois de convertidos — sem duplicar a lógica de conversão aqui,
    // só consumindo o resultado de compassAngleToMathAngle.
    test('giro real para a direita (+92° no sensor) vira turnRight', () {
      final mathAngle = compassAngleToMathAngle(92);
      expect(classifyAngularEvidence(mathAngle), AngularEvidence.turnRight);
    });

    test('giro real para a esquerda (-97° no sensor) vira turnLeft', () {
      final mathAngle = compassAngleToMathAngle(-97);
      expect(classifyAngularEvidence(mathAngle), AngularEvidence.turnLeft);
    });
  });
}
