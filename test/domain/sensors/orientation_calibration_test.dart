import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/sensors/orientation_calibration.dart';

void main() {
  group('OrientationCalibration', () {
    test('antes de calibrar, isCalibrated é false e ângulo relativo é null', () {
      final calibration = OrientationCalibration();

      expect(calibration.isCalibrated, isFalse);
      expect(calibration.relativeAngleDegrees(123), isNull);
    });

    test('calibrar e ler a mesma leitura dá 0°', () {
      final calibration = OrientationCalibration()..calibrate(120);

      expect(calibration.isCalibrated, isTrue);
      expect(calibration.relativeAngleDegrees(120), closeTo(0, 1e-9));
    });

    test('diferença simples entre calibração e leitura', () {
      final calibration = OrientationCalibration()..calibrate(100);

      expect(calibration.relativeAngleDegrees(130), closeTo(30, 1e-9));
      expect(calibration.relativeAngleDegrees(70), closeTo(-30, 1e-9));
    });

    test(
      'normalização do cruzamento 0°/360°: calibração em 350°, leitura em 10° dá +20°',
      () {
        final calibration = OrientationCalibration()..calibrate(350);

        expect(calibration.relativeAngleDegrees(10), closeTo(20, 1e-9));
      },
    );

    test(
      'normalização do cruzamento 0°/360° no sentido oposto: calibração em 10°, leitura em 350° dá -20°',
      () {
        final calibration = OrientationCalibration()..calibrate(10);

        expect(calibration.relativeAngleDegrees(350), closeTo(-20, 1e-9));
      },
    );

    test('recalibrar substitui a referência anterior', () {
      final calibration = OrientationCalibration()..calibrate(0);

      expect(calibration.relativeAngleDegrees(90), closeTo(90, 1e-9));

      calibration.calibrate(90);

      expect(calibration.relativeAngleDegrees(90), closeTo(0, 1e-9));
    });
  });
}
