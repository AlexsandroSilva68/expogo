import 'package:flutter/services.dart';

/// Fonte de leituras brutas de rumo (heading, em graus `[0°, 360°)`), lidas
/// do sensor `TYPE_GAME_ROTATION_VECTOR` do Android via Platform Channel
/// nativo — ver `android/app/src/main/kotlin/com/expogo/expogo/MainActivity.kt`.
///
/// O pacote `sensors_plus` não expõe esse sensor (só acelerômetro,
/// giroscópio, magnetômetro, acelerômetro sem gravidade e barômetro), daí o
/// canal nativo — ver docs/log_desenvolvimento.md, Módulo 4.
///
/// Este é o "fluxo bruto" injetado na camada de domínio
/// (`OrientationCalibration`) — esta classe não faz calibração nem
/// interpretação, só encaminha as leituras.
class NativeOrientationSource {
  static const EventChannel _channel = EventChannel(
    'expogo/orientation_sensor',
  );

  /// Stream de rumo bruto em graus. Emite um erro (`PlatformException`) se
  /// o sensor não estiver disponível no aparelho.
  Stream<double> get headingDegrees =>
      _channel.receiveBroadcastStream().map((event) => event as double);
}
