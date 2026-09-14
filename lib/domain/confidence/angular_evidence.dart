import 'confidence_constants.dart';

/// Classificação da variação angular observada num trecho da navegação.
enum AngularEvidence { straight, turnLeft, turnRight }

/// Classifica um ângulo (graus, já na convenção matemática do grafo —
/// positivo = anti-horário = esquerda, mesma convenção do
/// `NavigationInstructionDeriver`, Módulo 3) como reto ou curva.
///
/// **Nunca chame isto com um ângulo bruto do sensor de orientação** — ele
/// vem em convenção de bússola (Módulo 4). Sempre passe por
/// `compassAngleToMathAngle` antes (a diferença entre o ângulo atual e o
/// ângulo no início do trecho, ambos já convertidos).
///
/// Função própria deste módulo, com seu próprio limiar nomeado
/// (`ConfidenceConstants.turnAngleThresholdDegrees`) — não reaproveita a
/// constante de limiar do `NavigationInstructionDeriver` diretamente,
/// ainda que o mesmo valor numérico faça sentido nos dois lugares.
AngularEvidence classifyAngularEvidence(
  double legAngleDegrees, {
  double thresholdDegrees = ConfidenceConstants.turnAngleThresholdDegrees,
}) {
  if (legAngleDegrees.abs() < thresholdDegrees) {
    return AngularEvidence.straight;
  }
  return legAngleDegrees > 0 ? AngularEvidence.turnLeft : AngularEvidence.turnRight;
}
