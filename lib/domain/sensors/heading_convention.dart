/// Converte um ângulo relativo do sensor de orientação (Módulo 4,
/// `OrientationCalibration`) para a convenção matemática usada pelo
/// grafo/roteamento (Módulo 3, `NavigationInstructionDeriver`).
///
/// As duas convenções são intencionalmente diferentes — cada uma é a mais
/// natural no seu próprio domínio — mas têm sinal oposto:
///
/// - **Sensor** (`OrientationCalibration.relativeAngleDegrees`): convenção
///   de bússola. Positivo = sentido horário = girar o aparelho para a
///   **direita**. Confirmado experimentalmente no aparelho físico (ver
///   docs/log_desenvolvimento.md, Módulo 4): girar para a direita deu
///   +92°; girar para a esquerda deu -97°.
/// - **Grafo** (`NavigationInstructionDeriver`): plano cartesiano local
///   com `+x` direita/`+y` cima. Positivo = sentido anti-horário =
///   `NavigationInstructionType.turnLeft`.
///
/// **Nunca compare o ângulo bruto do sensor com um ângulo/instrução do
/// grafo sem passar antes por esta função** — é exatamente para isso que
/// ela existe (uso previsto pela heurística de confiança do Módulo 5).
double compassAngleToMathAngle(double compassRelativeDegrees) {
  final negated = -compassRelativeDegrees;
  return _normalizeSigned(negated);
}

/// Normaliza um ângulo em graus para o intervalo (-180°, 180°], mesma
/// convenção usada em `OrientationCalibration` e
/// `NavigationInstructionDeriver`.
double _normalizeSigned(double degrees) {
  var normalized = degrees % 360;
  if (normalized <= -180) normalized += 360;
  if (normalized > 180) normalized -= 360;
  return normalized;
}
