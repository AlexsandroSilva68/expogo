import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/confidence/checkpoint_tracker.dart';
import 'package:expogo/domain/confidence/confidence_level.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/navigation/navigation_instruction.dart';
import 'package:expogo/domain/navigation/navigation_instruction_type.dart';
import 'package:expogo/domain/sensors/orientation_calibration.dart';

GraphNode _node(String id) =>
    GraphNode(id: id, name: id, x: 0, y: 0, type: GraphNodeType.crossing);

/// Fixture: 4 instruções (start, turnLeft, turnRight, arrived), 3 trechos
/// de 10m cada. Coordenadas dos nós são irrelevantes aqui — o
/// CheckpointTracker só olha `instruction.type`.
List<NavigationInstruction> _fixtureInstructions() => [
  NavigationInstruction(type: NavigationInstructionType.start, node: _node('a')),
  NavigationInstruction(type: NavigationInstructionType.turnLeft, node: _node('b')),
  NavigationInstruction(type: NavigationInstructionType.turnRight, node: _node('c')),
  NavigationInstruction(type: NavigationInstructionType.arrived, node: _node('d')),
];

CheckpointTracker _fixtureTracker() => CheckpointTracker(
  instructions: _fixtureInstructions(),
  expectedLegDistances: const [10, 10, 10],
);

void main() {
  group('CheckpointTracker — baseline por trecho', () {
    test('evidência do trecho anterior não vaza para o próximo', () {
      final tracker = _fixtureTracker()
        ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

      // Trecho 1 (a->b, turnLeft esperado): avança automaticamente com
      // confiança alta.
      final tick1 = tracker.tick(sessionDistanceMeters: 10, mathAngleDegrees: 90);
      expect(tick1.autoAdvanced, isTrue);
      expect(tracker.currentIndex, 1);

      // Se a baseline do trecho 2 não tivesse sido reiniciada, avaliar com
      // os MESMOS valores absolutos do avanço anterior (10m, 90°) daria
      // legDistance=10/legAngle=90 de novo (evidência "vazada"). Com a
      // baseline reiniciada corretamente, deve dar 0/0.
      final evaluation = tracker.evaluate(
        sessionDistanceMeters: 10,
        mathAngleDegrees: 90,
      );
      expect(evaluation.legDistanceMeters, closeTo(0, 1e-9));
    });

    test(
      'avanço manual também reinicia a baseline do trecho (não só o automático)',
      () {
        final tracker = _fixtureTracker()
          ..startLeg(sessionDistanceMeters: 5, mathAngleDegrees: 20);

        tracker.advance(
          reason: CheckpointAdvanceReason.manual,
          sessionDistanceMeters: 12,
          mathAngleDegrees: 50,
        );

        expect(tracker.currentIndex, 1);
        final evaluation = tracker.evaluate(
          sessionDistanceMeters: 12,
          mathAngleDegrees: 50,
        );
        expect(evaluation.legDistanceMeters, closeTo(0, 1e-9));
      },
    );
  });

  group('CheckpointTracker — cenários de confiança via tick', () {
    test('confiança alta avança automaticamente para o próximo trecho', () {
      final tracker = _fixtureTracker()
        ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

      final result = tracker.tick(sessionDistanceMeters: 10, mathAngleDegrees: 90);

      expect(result.evaluation!.level, ConfidenceLevel.high);
      expect(result.autoAdvanced, isTrue);
      expect(tracker.lastAdvanceReason, CheckpointAdvanceReason.automatic);
      expect(tracker.currentIndex, 1);
    });

    test('confiança baixa por excesso de distância não avança sozinha', () {
      final tracker = _fixtureTracker()
        ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

      final result = tracker.tick(sessionDistanceMeters: 25, mathAngleDegrees: 0);

      expect(result.evaluation!.level, ConfidenceLevel.low);
      expect(result.autoAdvanced, isFalse);
      expect(tracker.currentIndex, 0);
    });
  });

  group('CheckpointTracker — debounce de diálogo/alerta (item 6)', () {
    test(
      'confirmação de confiança intermediária pendente não é repetida em '
      'leituras seguintes no mesmo estado',
      () {
        final tracker = _fixtureTracker()
          ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

        // Perto da distância esperada, mas curva não bate com turnLeft
        // esperado -> intermediária.
        final first = tracker.tick(sessionDistanceMeters: 8, mathAngleDegrees: 0);
        expect(first.evaluation!.level, ConfidenceLevel.intermediate);
        expect(first.shouldShowIntermediateConfirmation, isTrue);

        final second = tracker.tick(sessionDistanceMeters: 8.5, mathAngleDegrees: 0);
        expect(second.evaluation!.level, ConfidenceLevel.intermediate);
        expect(
          second.shouldShowIntermediateConfirmation,
          isFalse,
          reason: 'não deve pedir confirmação de novo enquanto a primeira '
              'ainda está pendente',
        );
      },
    );

    test(
      'depois de dismissPrompt, uma nova leitura no mesmo nível pode pedir '
      'confirmação de novo',
      () {
        final tracker = _fixtureTracker()
          ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

        tracker.tick(sessionDistanceMeters: 8, mathAngleDegrees: 0);
        tracker.dismissPrompt();

        final afterDismiss = tracker.tick(
          sessionDistanceMeters: 8.2,
          mathAngleDegrees: 0,
        );
        expect(afterDismiss.shouldShowIntermediateConfirmation, isTrue);
      },
    );

    test('alerta de confiança baixa também não é repetido enquanto pendente', () {
      final tracker = _fixtureTracker()
        ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

      final first = tracker.tick(sessionDistanceMeters: 25, mathAngleDegrees: 0);
      expect(first.shouldShowLowConfidenceAlert, isTrue);

      final second = tracker.tick(sessionDistanceMeters: 26, mathAngleDegrees: 0);
      expect(second.shouldShowLowConfidenceAlert, isFalse);
    });

    test(
      'confirmação intermediária pendente não impede um tick seguinte de '
      'avançar automaticamente se a evidência virar confiança alta',
      () {
        final tracker = _fixtureTracker()
          ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

        final pending = tracker.tick(sessionDistanceMeters: 8, mathAngleDegrees: 0);
        expect(pending.shouldShowIntermediateConfirmation, isTrue);

        final resolved = tracker.tick(sessionDistanceMeters: 10, mathAngleDegrees: 90);
        expect(resolved.autoAdvanced, isTrue);
        expect(tracker.currentIndex, 1);
      },
    );
  });

  group('CheckpointTracker — nunca aciona recalibração absoluta', () {
    test(
      'uma sequência de avanços automáticos nunca chama '
      'OrientationCalibration.calibrate — arquiteturalmente, o tracker nem '
      'tem referência a essa classe',
      () {
        final calibration = OrientationCalibration()..calibrate(123);
        final referenceRelative = calibration.relativeAngleDegrees(123);

        final tracker = _fixtureTracker()
          ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0);

        // Simula uma sequência de checkpoints avançando automaticamente.
        tracker.tick(sessionDistanceMeters: 10, mathAngleDegrees: 90);
        tracker.tick(sessionDistanceMeters: 20, mathAngleDegrees: 0);

        expect(tracker.currentIndex, 2);
        // A calibração absoluta permanece exatamente a mesma: a mesma
        // leitura bruta continua dando o mesmo ângulo relativo.
        expect(calibration.relativeAngleDegrees(123), referenceRelative);
        expect(calibration.isCalibrated, isTrue);
      },
    );
  });

  group('CheckpointTracker — chegada ao destino', () {
    test('tick no último trecho reporta chegada quando não há mais trechos', () {
      final tracker = _fixtureTracker()
        ..startLeg(sessionDistanceMeters: 0, mathAngleDegrees: 0)
        ..advance(
          reason: CheckpointAdvanceReason.automatic,
          sessionDistanceMeters: 10,
          mathAngleDegrees: 90,
        )
        ..advance(
          reason: CheckpointAdvanceReason.automatic,
          sessionDistanceMeters: 20,
          mathAngleDegrees: 0,
        )
        ..advance(
          reason: CheckpointAdvanceReason.automatic,
          sessionDistanceMeters: 30,
          mathAngleDegrees: -90,
        );

      expect(tracker.hasNextLeg, isFalse);
      final result = tracker.tick(sessionDistanceMeters: 30, mathAngleDegrees: -90);
      expect(result.arrived, isTrue);
    });
  });
}
