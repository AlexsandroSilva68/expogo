import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/confidence/angular_evidence.dart';
import 'package:expogo/domain/confidence/confidence_evaluation.dart';
import 'package:expogo/domain/confidence/confidence_level.dart';
import 'package:expogo/domain/navigation/navigation_instruction_type.dart';

void main() {
  group('evaluateLegConfidence', () {
    test(
      'confiança alta: distância dentro da tolerância e curva compatível',
      () {
        final result = evaluateLegConfidence(
          legDistanceMeters: 9.5,
          expectedDistanceMeters: 10,
          observedAngularEvidence: AngularEvidence.turnLeft,
          expectedInstructionType: NavigationInstructionType.turnLeft,
        );

        expect(result.level, ConfidenceLevel.high);
      },
    );

    test(
      'confiança alta em trecho reto: distância compatível e sem curva',
      () {
        final result = evaluateLegConfidence(
          legDistanceMeters: 10.2,
          expectedDistanceMeters: 10,
          observedAngularEvidence: AngularEvidence.straight,
          expectedInstructionType: NavigationInstructionType.straight,
        );

        expect(result.level, ConfidenceLevel.high);
      },
    );

    test(
      'confiança intermediária: distância compatível, mas curva não bate '
      'com a esperada',
      () {
        final result = evaluateLegConfidence(
          legDistanceMeters: 10,
          expectedDistanceMeters: 10,
          observedAngularEvidence: AngularEvidence.straight,
          expectedInstructionType: NavigationInstructionType.turnLeft,
        );

        expect(result.level, ConfidenceLevel.intermediate);
      },
    );

    test(
      'confiança baixa: distância muito além do esperado sem checkpoint '
      'detectado',
      () {
        final result = evaluateLegConfidence(
          legDistanceMeters: 25,
          expectedDistanceMeters: 10,
          observedAngularEvidence: AngularEvidence.straight,
          expectedInstructionType: NavigationInstructionType.straight,
        );

        expect(result.level, ConfidenceLevel.low);
      },
    );

    test(
      'confiança baixa (RF17.1): curva significativa detectada muito antes '
      'da distância esperada',
      () {
        final result = evaluateLegConfidence(
          legDistanceMeters: 1,
          expectedDistanceMeters: 10,
          observedAngularEvidence: AngularEvidence.turnRight,
          expectedInstructionType: NavigationInstructionType.turnRight,
        );

        expect(result.level, ConfidenceLevel.low);
      },
    );

    test(
      'curva compatível mas ainda longe da distância esperada não é baixa '
      'nem alta — fica intermediária',
      () {
        final result = evaluateLegConfidence(
          legDistanceMeters: 4,
          expectedDistanceMeters: 10,
          observedAngularEvidence: AngularEvidence.turnLeft,
          expectedInstructionType: NavigationInstructionType.turnLeft,
        );

        expect(result.level, ConfidenceLevel.intermediate);
      },
    );

    test('isApproachingExpectedDistance fica true perto do fim do trecho', () {
      final result = evaluateLegConfidence(
        legDistanceMeters: 7.5,
        expectedDistanceMeters: 10,
        observedAngularEvidence: AngularEvidence.straight,
        expectedInstructionType: NavigationInstructionType.turnLeft,
      );

      expect(result.level, ConfidenceLevel.intermediate);
      expect(result.isApproachingExpectedDistance, isTrue);
    });

    test('isApproachingExpectedDistance fica false no início do trecho', () {
      final result = evaluateLegConfidence(
        legDistanceMeters: 1,
        expectedDistanceMeters: 10,
        observedAngularEvidence: AngularEvidence.straight,
        expectedInstructionType: NavigationInstructionType.turnLeft,
      );

      expect(result.isApproachingExpectedDistance, isFalse);
    });

    test('chegada (arrived) é tratada como reta para fins de compatibilidade', () {
      final result = evaluateLegConfidence(
        legDistanceMeters: 10,
        expectedDistanceMeters: 10,
        observedAngularEvidence: AngularEvidence.straight,
        expectedInstructionType: NavigationInstructionType.arrived,
      );

      expect(result.level, ConfidenceLevel.high);
    });
  });
}
