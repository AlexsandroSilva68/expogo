import '../navigation/navigation_instruction_type.dart';
import 'angular_evidence.dart';
import 'confidence_constants.dart';
import 'confidence_level.dart';

/// Resultado de uma avaliação de confiança para o trecho atual.
class ConfidenceEvaluation {
  final ConfidenceLevel level;
  final double legDistanceMeters;
  final double expectedDistanceMeters;
  final AngularEvidence observedAngularEvidence;

  const ConfidenceEvaluation({
    required this.level,
    required this.legDistanceMeters,
    required this.expectedDistanceMeters,
    required this.observedAngularEvidence,
  });

  /// RF41 — a distância percorrida já está perto da esperada para este
  /// trecho, mas ainda não foi confirmada com confiança alta. Usado pelo
  /// HUD para mostrar a instrução antecipada ("prepare-se para...").
  bool get isApproachingExpectedDistance =>
      level != ConfidenceLevel.high &&
      legDistanceMeters >=
          expectedDistanceMeters *
              ConfidenceConstants.upcomingInstructionDistanceFraction;

  @override
  String toString() =>
      'ConfidenceEvaluation($level, percorrido=${legDistanceMeters}m, '
      'esperado=${expectedDistanceMeters}m, curva=$observedAngularEvidence)';
}

bool _isAngularEvidenceCompatible(
  AngularEvidence observed,
  NavigationInstructionType expected,
) {
  return switch (expected) {
    NavigationInstructionType.turnLeft => observed == AngularEvidence.turnLeft,
    NavigationInstructionType.turnRight => observed == AngularEvidence.turnRight,
    NavigationInstructionType.straight ||
    NavigationInstructionType.start ||
    NavigationInstructionType.arrived =>
      observed == AngularEvidence.straight,
  };
}

/// Heurística por regras (RN14 — nunca filtro probabilístico) que decide
/// o nível de confiança do trecho atual, combinando a distância percorrida
/// desde o último checkpoint confirmado com a curva observada no mesmo
/// trecho, contra o que a rota espera para esse trecho.
///
/// Regras (CLAUDE.md seção 15):
/// - **Alta**: distância dentro da tolerância ao redor da esperada **e**
///   curva compatível com o tipo esperado.
/// - **Baixa**: curva significativa detectada muito antes da distância
///   esperada (RF17.1 — possível desvio de rota), **ou** distância muito
///   além da esperada sem checkpoint detectado.
/// - **Intermediária**: qualquer outro caso (evidência insuficiente para
///   alta, mas nenhuma das condições de baixa se aplica).
ConfidenceEvaluation evaluateLegConfidence({
  required double legDistanceMeters,
  required double expectedDistanceMeters,
  required AngularEvidence observedAngularEvidence,
  required NavigationInstructionType expectedInstructionType,
  double distanceToleranceMeters = ConfidenceConstants.distanceToleranceMeters,
  double distanceOverrunMeters = ConfidenceConstants.distanceOverrunMeters,
  double minDistanceFractionBeforeTurn =
      ConfidenceConstants.minDistanceFractionBeforeTurn,
}) {
  final compatible = _isAngularEvidenceCompatible(
    observedAngularEvidence,
    expectedInstructionType,
  );
  final isTurn = observedAngularEvidence != AngularEvidence.straight;

  final ConfidenceLevel level;
  if (isTurn &&
      legDistanceMeters < expectedDistanceMeters * minDistanceFractionBeforeTurn) {
    level = ConfidenceLevel.low;
  } else if (legDistanceMeters > expectedDistanceMeters + distanceOverrunMeters) {
    level = ConfidenceLevel.low;
  } else if ((legDistanceMeters - expectedDistanceMeters).abs() <=
          distanceToleranceMeters &&
      compatible) {
    level = ConfidenceLevel.high;
  } else {
    level = ConfidenceLevel.intermediate;
  }

  return ConfidenceEvaluation(
    level: level,
    legDistanceMeters: legDistanceMeters,
    expectedDistanceMeters: expectedDistanceMeters,
    observedAngularEvidence: observedAngularEvidence,
  );
}
