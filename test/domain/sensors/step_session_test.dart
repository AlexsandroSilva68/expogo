import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/sensors/step_session.dart';

void main() {
  group('StepSession', () {
    test('antes de iniciar a sessão, hasBaseline é false e passos são 0', () {
      final session = StepSession();

      expect(session.hasBaseline, isFalse);
      expect(session.sessionSteps(1000), 0);
      expect(session.estimatedDistanceMeters(1000), 0);
    });

    test('iniciar a sessão com a contagem bruta atual dá 0 passos na sessão', () {
      final session = StepSession()..startSession(5000);

      expect(session.hasBaseline, isTrue);
      expect(session.sessionSteps(5000), 0);
      expect(session.estimatedDistanceMeters(5000), 0);
    });

    test('incremento correto após a baseline', () {
      final session = StepSession(metersPerStep: 0.7)..startSession(5000);

      expect(session.sessionSteps(5050), 50);
      expect(session.estimatedDistanceMeters(5050), closeTo(35.0, 1e-9));
    });

    test('usa metersPerStep padrão (~0.7m) quando não especificado', () {
      final session = StepSession()..startSession(0);

      expect(session.estimatedDistanceMeters(100), closeTo(70.0, 1e-9));
    });

    test(
      'reset do contador do sistema (valor bruto cai abaixo da baseline) não produz distância negativa',
      () {
        final session = StepSession()..startSession(5000);

        // Contador do sistema reiniciou (ex.: reboot do aparelho).
        expect(session.sessionSteps(300), 0);
        expect(session.estimatedDistanceMeters(300), 0);

        // A partir daqui, a nova baseline (300) passa a valer.
        expect(session.sessionSteps(320), 20);
      },
    );
  });
}
