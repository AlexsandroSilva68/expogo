import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';

/// Fonte de contagem bruta de passos do pedômetro do sistema.
///
/// A contagem é acumulada pelo sistema (tipicamente desde o boot do
/// aparelho) — nunca começa em zero quando o ExpoGo abre. Esta classe só
/// cuida da permissão e do acesso ao sensor; a conversão em "passos desta
/// sessão" e distância é responsabilidade da camada de domínio
/// (`StepSession`).
class PedometerSource {
  /// Solicita a permissão `ACTIVITY_RECOGNITION` (necessária a partir do
  /// Android 10 para o sensor de passos). Retorna `true` se concedida.
  Future<bool> requestPermission() async {
    final status = await Permission.activityRecognition.request();
    return status.isGranted;
  }

  /// Stream de contagem bruta e acumulada de passos. Emite um erro se o
  /// sensor de passos não estiver disponível no aparelho — chame
  /// [requestPermission] antes de assinar.
  Stream<int> get rawStepCountStream =>
      Pedometer.stepCountStream.map((event) => event.steps);
}
