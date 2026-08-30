import 'sensor_constants.dart';

/// Sessão de passos: converte a contagem bruta e acumulada do pedômetro do
/// sistema em passos "desta sessão" e em distância estimada.
///
/// Lógica pura de domínio, sem dependência de plugin ou stream — recebe
/// contagens brutas já lidas pela camada de dados (ver
/// `lib/data/sensors/pedometer_source.dart`). A contagem bruta do sistema é
/// tipicamente acumulada desde um evento do Android (não começa em zero
/// quando o ExpoGo abre) — por isso a sessão nunca zera o sensor, apenas
/// registra uma baseline e calcula a diferença.
class StepSession {
  StepSession({this.metersPerStep = SensorConstants.metersPerStep});

  final double metersPerStep;

  int? _baselineSteps;

  /// Se a sessão já tem uma baseline registrada.
  bool get hasBaseline => _baselineSteps != null;

  /// Registra [rawStepCount] (contagem bruta atual do sistema) como a
  /// baseline desta sessão. Deve ser chamada ao calibrar/iniciar a
  /// navegação — nunca tenta "zerar" o sensor do sistema.
  void startSession(int rawStepCount) {
    _baselineSteps = rawStepCount;
  }

  /// Passos percorridos desde a baseline. Se [rawStepCount] cair abaixo da
  /// baseline (reinício/reset inesperado do contador do sistema), trata
  /// como uma nova baseline em vez de propagar um valor negativo.
  int sessionSteps(int rawStepCount) {
    final baseline = _baselineSteps;
    if (baseline == null) return 0;
    if (rawStepCount < baseline) {
      _baselineSteps = rawStepCount;
      return 0;
    }
    return rawStepCount - baseline;
  }

  /// Distância aproximada (m) percorrida desde a baseline. Estimativa,
  /// nunca posição exata (RN15) — nenhuma precisão maior deve ser inferida
  /// deste valor.
  double estimatedDistanceMeters(int rawStepCount) =>
      sessionSteps(rawStepCount) * metersPerStep;
}
