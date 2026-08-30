/// Calibração explícita de orientação relativa (RF11).
///
/// Lógica pura de domínio, sem dependência de sensor, plugin ou stream —
/// recebe leituras de rumo bruto (graus) já resolvidas pela camada de
/// dados (ver `lib/data/sensors/native_orientation_source.dart`) e calcula
/// o ângulo relativo à última calibração. Nunca calibra sozinha: só quando
/// [calibrate] é chamado explicitamente.
///
/// A orientação é sempre relativa a essa calibração — nunca ao norte
/// geográfico ou magnético (RN13, CLAUDE.md seção 12).
class OrientationCalibration {
  double? _referenceDegrees;

  /// Se já houve uma calibração nesta instância.
  bool get isCalibrated => _referenceDegrees != null;

  /// Grava [currentRawDegrees] como a referência zero (RF11). Deve ser
  /// chamada apenas em resposta a uma ação explícita do usuário.
  void calibrate(double currentRawDegrees) {
    _referenceDegrees = _normalizeToCompass(currentRawDegrees);
  }

  /// Ângulo relativo à última calibração, normalizado para `(-180°, 180°]`
  /// (positivo = giro em um sentido, negativo = giro no sentido oposto,
  /// conforme a convenção de [currentRawDegrees]). `null` se ainda não
  /// houve calibração.
  double? relativeAngleDegrees(double currentRawDegrees) {
    final reference = _referenceDegrees;
    if (reference == null) return null;
    return _normalizeSigned(
      _normalizeToCompass(currentRawDegrees) - reference,
    );
  }

  double _normalizeToCompass(double degrees) {
    final normalized = degrees % 360;
    return normalized < 0 ? normalized + 360 : normalized;
  }

  double _normalizeSigned(double degrees) {
    var normalized = degrees % 360;
    if (normalized <= -180) normalized += 360;
    if (normalized > 180) normalized -= 360;
    return normalized;
  }
}
