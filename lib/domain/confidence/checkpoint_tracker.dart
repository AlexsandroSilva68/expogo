import '../navigation/navigation_instruction.dart';
import 'angular_evidence.dart';
import 'confidence_evaluation.dart';
import 'confidence_level.dart';

/// Origem de um avanço de checkpoint — só para a UI indicar "avanço
/// automático"; o efeito no estado do [CheckpointTracker] é sempre o
/// mesmo, independente da origem.
enum CheckpointAdvanceReason { automatic, manual }

/// Diálogo/alerta pendente no momento — usado para não repetir a mesma
/// solicitação a cada nova leitura de sensor enquanto o usuário não
/// responder (item 6 do prompt do Módulo 5).
enum CheckpointPromptState { none, pendingIntermediateConfirmation, lowConfidenceAlert }

/// Resultado de uma chamada a [CheckpointTracker.tick]: a avaliação de
/// confiança do momento e o que a UI deve fazer nesta chamada
/// especificamente (nunca repete uma ação já tomada para o mesmo estado
/// pendente).
class CheckpointTickResult {
  final ConfidenceEvaluation? evaluation;
  final bool autoAdvanced;
  final bool shouldShowIntermediateConfirmation;
  final bool shouldShowLowConfidenceAlert;
  final bool arrived;

  const CheckpointTickResult({
    required this.evaluation,
    required this.autoAdvanced,
    required this.shouldShowIntermediateConfirmation,
    required this.shouldShowLowConfidenceAlert,
    required this.arrived,
  });
}

/// Acompanha o progresso da navegação trecho a trecho, combinando a
/// heurística de confiança ([evaluateLegConfidence]) com a *baseline do
/// trecho atual* — distância e ângulo acumulados desde o último
/// checkpoint confirmado (automático ou manual), nunca desde a calibração
/// absoluta.
///
/// **Propositalmente não tem nenhuma referência a `OrientationCalibration`
/// nem a `StepSession`** — só recebe valores já calculados (distância de
/// sessão em metros, ângulo já convertido por `compassAngleToMathAngle`).
/// Isso garante, pela própria arquitetura da classe (não por uma checagem
/// em tempo de execução), que nada aqui pode acionar uma recalibração
/// absoluta (RN18): só quem monta esses valores fora desta classe tem
/// acesso a `OrientationCalibration.calibrate()`, e esta classe nunca o
/// invoca porque nem consegue.
class CheckpointTracker {
  CheckpointTracker({required this.instructions, required this.expectedLegDistances})
    : assert(
        expectedLegDistances.length == instructions.length - 1,
        'expectedLegDistances deve ter um valor por trecho entre '
        'instruções consecutivas (instructions.length - 1)',
      );

  final List<NavigationInstruction> instructions;
  final List<double> expectedLegDistances;

  int _currentIndex = 0;
  double _legStartDistanceMeters = 0;
  double _legStartMathAngleDegrees = 0;
  bool _legBaselineSet = false;
  CheckpointPromptState _promptState = CheckpointPromptState.none;
  CheckpointAdvanceReason? _lastAdvanceReason;

  int get currentIndex => _currentIndex;
  NavigationInstruction get currentInstruction => instructions[_currentIndex];
  bool get hasNextLeg => _currentIndex < instructions.length - 1;
  NavigationInstruction get nextInstruction => instructions[_currentIndex + 1];
  CheckpointPromptState get promptState => _promptState;
  CheckpointAdvanceReason? get lastAdvanceReason => _lastAdvanceReason;
  bool get hasLegBaseline => _legBaselineSet;

  /// Define a baseline do trecho atual — distância/ângulo "zero" a partir
  /// de agora. Chamado ao iniciar a navegação e a cada avanço de
  /// checkpoint (item 1/5 do prompt). Nunca implica alterar a calibração
  /// absoluta (`OrientationCalibration`), que esta classe nem referencia.
  void startLeg({required double sessionDistanceMeters, required double mathAngleDegrees}) {
    _legStartDistanceMeters = sessionDistanceMeters;
    _legStartMathAngleDegrees = mathAngleDegrees;
    _legBaselineSet = true;
    _promptState = CheckpointPromptState.none;
  }

  double _legDistance(double sessionDistanceMeters) =>
      sessionDistanceMeters - _legStartDistanceMeters;

  double _legAngle(double mathAngleDegrees) =>
      _normalizeSigned(mathAngleDegrees - _legStartMathAngleDegrees);

  /// Avalia a confiança do trecho atual com as leituras mais recentes, sem
  /// alterar nenhum estado (nem avançar, nem marcar prompt como mostrado).
  ConfidenceEvaluation evaluate({
    required double sessionDistanceMeters,
    required double mathAngleDegrees,
  }) {
    final legDistance = _legDistance(sessionDistanceMeters);
    final legAngle = _legAngle(mathAngleDegrees);
    return evaluateLegConfidence(
      legDistanceMeters: legDistance,
      expectedDistanceMeters: expectedLegDistances[_currentIndex],
      observedAngularEvidence: classifyAngularEvidence(legAngle),
      expectedInstructionType: nextInstruction.type,
    );
  }

  /// Avança para o próximo checkpoint. [reason] só documenta a origem da
  /// decisão para a UI; o efeito é sempre: soma o índice e reinicia a
  /// baseline do próximo trecho.
  void advance({
    required CheckpointAdvanceReason reason,
    required double sessionDistanceMeters,
    required double mathAngleDegrees,
  }) {
    _currentIndex++;
    _lastAdvanceReason = reason;
    startLeg(sessionDistanceMeters: sessionDistanceMeters, mathAngleDegrees: mathAngleDegrees);
  }

  /// Usuário respondeu "Ainda não" à confirmação de confiança
  /// intermediária, ou fechou o alerta de confiança baixa sem atualizar a
  /// localização — libera um novo diálogo/alerta caso a situação
  /// persista ou mude numa leitura futura.
  void dismissPrompt() {
    _promptState = CheckpointPromptState.none;
  }

  /// Avalia a leitura mais recente e decide o que a UI deve fazer,
  /// evitando repetir a mesma solicitação enquanto ela estiver pendente
  /// (item 6 do prompt do Módulo 5).
  CheckpointTickResult tick({
    required double sessionDistanceMeters,
    required double mathAngleDegrees,
  }) {
    if (!hasNextLeg || !_legBaselineSet) {
      return const CheckpointTickResult(
        evaluation: null,
        autoAdvanced: false,
        shouldShowIntermediateConfirmation: false,
        shouldShowLowConfidenceAlert: false,
        arrived: true,
      );
    }

    final evaluation = evaluate(
      sessionDistanceMeters: sessionDistanceMeters,
      mathAngleDegrees: mathAngleDegrees,
    );

    switch (evaluation.level) {
      case ConfidenceLevel.high:
        advance(
          reason: CheckpointAdvanceReason.automatic,
          sessionDistanceMeters: sessionDistanceMeters,
          mathAngleDegrees: mathAngleDegrees,
        );
        return CheckpointTickResult(
          evaluation: evaluation,
          autoAdvanced: true,
          shouldShowIntermediateConfirmation: false,
          shouldShowLowConfidenceAlert: false,
          arrived: false,
        );

      case ConfidenceLevel.intermediate:
        final alreadyPending =
            _promptState == CheckpointPromptState.pendingIntermediateConfirmation;
        final tooEarly = !evaluation.isApproachingExpectedDistance;
        if (alreadyPending || tooEarly) {
          return CheckpointTickResult(
            evaluation: evaluation,
            autoAdvanced: false,
            shouldShowIntermediateConfirmation: false,
            shouldShowLowConfidenceAlert: false,
            arrived: false,
          );
        }
        _promptState = CheckpointPromptState.pendingIntermediateConfirmation;
        return CheckpointTickResult(
          evaluation: evaluation,
          autoAdvanced: false,
          shouldShowIntermediateConfirmation: true,
          shouldShowLowConfidenceAlert: false,
          arrived: false,
        );

      case ConfidenceLevel.low:
        final alreadyShown = _promptState == CheckpointPromptState.lowConfidenceAlert;
        if (alreadyShown) {
          return CheckpointTickResult(
            evaluation: evaluation,
            autoAdvanced: false,
            shouldShowIntermediateConfirmation: false,
            shouldShowLowConfidenceAlert: false,
            arrived: false,
          );
        }
        _promptState = CheckpointPromptState.lowConfidenceAlert;
        return CheckpointTickResult(
          evaluation: evaluation,
          autoAdvanced: false,
          shouldShowIntermediateConfirmation: false,
          shouldShowLowConfidenceAlert: true,
          arrived: false,
        );
    }
  }
}

double _normalizeSigned(double degrees) {
  var normalized = degrees % 360;
  if (normalized <= -180) normalized += 360;
  if (normalized > 180) normalized -= 360;
  return normalized;
}
