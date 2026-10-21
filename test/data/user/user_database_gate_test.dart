import 'dart:async';

import 'package:expogo/data/user/user_database_gate.dart';
import 'package:flutter_test/flutter_test.dart';

/// F5.3.2B2.1 — máquina de estados inerte. Só operações simuladas e fonte de
/// tempo falsa: nenhum SQLite, nenhum arquivo, nenhuma espera real.
void main() {
  const id = ProcessIdentity('processo-ficticio-A');

  /// Fonte monotônica falsa, avançada pelos próprios testes.
  late Duration mono;
  Duration clock() => mono;

  setUp(() => mono = const Duration(hours: 1));

  UserDatabaseGate gate({
    ProcessIdentity identity = id,
    PreparationBudget? budget,
    MonotonicClock? source,
  }) => UserDatabaseGate(
    identity: identity,
    clock: source ?? clock,
    budget: budget,
  );

  /// Operação simulada que registra as chamadas e devolve [results] em ordem,
  /// avançando a fonte monotônica em [advance] a cada tentativa.
  ({PreparationStep<String> step, List<PreparationAttempt> calls}) script(
    List<StepResult<String>> results, {
    Duration advance = Duration.zero,
  }) {
    final calls = <PreparationAttempt>[];
    Future<StepResult<String>> step(PreparationAttempt a) async {
      calls.add(a);
      mono += advance;
      return results[calls.length - 1];
    }

    return (step: step, calls: calls);
  }

  Matcher refused(RefusalReason reason, {int? attempts}) =>
      isA<PreparationRefused<String>>()
          .having((o) => o.reason, 'reason', reason)
          .having((o) => attempts == null || o.attempts == attempts,
              'attempts == $attempts', isTrue);

  group('transições válidas', () {
    test('começa livre, com a identidade injetada', () {
      final g = gate();
      expect(g.state, PreparationState.livre);
      expect(g.identity, id);
      expect(g.uncertainReason, isNull);
    });

    test('livre → emPreparacao → entregue (sucesso)', () async {
      final g = gate();
      final future = g.prepare(script([const StepSucceeded('conexão')]).step);
      expect(g.state, PreparationState.emPreparacao,
          reason: 'muda antes de qualquer await');
      expect(await future, isA<PreparationAccepted<String>>()
          .having((o) => o.value, 'value', 'conexão')
          .having((o) => o.attempts, 'attempts', 1));
      expect(g.state, PreparationState.entregue);
    });

    test('entregue → livre com encerramento confirmado; nova preparação '
        'possível', () async {
      final g = gate();
      await g.prepare(script([const StepSucceeded('a')]).step);
      g.releaseDelivery(closeConfirmed: true);
      expect(g.state, PreparationState.livre);
      expect(await g.prepare(script([const StepSucceeded('b')]).step),
          isA<PreparationAccepted<String>>());
    });

    test('entregue → incerto quando o encerramento não é confirmado',
        () async {
      final g = gate();
      await g.prepare(script([const StepSucceeded('a')]).step);
      g.releaseDelivery(closeConfirmed: false, motivo: 'close lançou');
      expect(g.state, PreparationState.incerto);
      expect(g.uncertainReason, 'close lançou');
    });

    test('falha recuperável seguida de sucesso', () async {
      final g = gate();
      final s = script([
        const StepRetryable('cópia divergente'),
        const StepSucceeded('ok'),
      ]);
      expect(await g.prepare(s.step), isA<PreparationAccepted<String>>()
          .having((o) => o.attempts, 'attempts', 2));
      expect(s.calls.map((c) => c.number), [1, 2]);
      expect(g.state, PreparationState.entregue);
    });

    test('recusa definitiva: volta a livre (contrato: sem recursos '
        'pendentes), sem nova tentativa e sem virar incerto', () async {
      final g = gate();
      final s = script([const StepRefused('banco desconhecido')]);
      expect(await g.prepare(s.step),
          refused(RefusalReason.recusadoPelaOperacao, attempts: 1));
      expect(s.calls, hasLength(1));
      expect(g.state, PreparationState.livre);
    });
  });

  group('transições proibidas', () {
    test('releaseDelivery fora de entregue lança StateError', () async {
      final g = gate();
      expect(() => g.releaseDelivery(closeConfirmed: true), throwsStateError);

      final pending = Completer<StepResult<String>>();
      final future = g.prepare((_) => pending.future);
      expect(() => g.releaseDelivery(closeConfirmed: true), throwsStateError);
      pending.complete(const StepUncertain('simulado'));
      await future;

      expect(g.state, PreparationState.incerto);
      expect(() => g.releaseDelivery(closeConfirmed: true), throwsStateError);
      expect(g.state, PreparationState.incerto);
    });

    test('prepare com o resultado ainda entregue é recusado sem chamar a '
        'operação', () async {
      final g = gate();
      await g.prepare(script([const StepSucceeded('a')]).step);
      final s = script([const StepSucceeded('b')]);
      expect(await g.prepare(s.step), refused(RefusalReason.entregue));
      expect(s.calls, isEmpty);
      expect(g.state, PreparationState.entregue);
    });
  });

  group('reentrância', () {
    test('segunda chamada durante a preparação é recusada na hora, sem fila',
        () async {
      final g = gate();
      final pending = Completer<StepResult<String>>();
      var calls = 0;
      final first = g.prepare((_) {
        calls++;
        return pending.future;
      });

      final second = await g.prepare<String>(
        (_) async => const StepSucceeded('não deveria'),
      );
      expect(second, refused(RefusalReason.ocupado, attempts: 0));
      expect(calls, 1);
      expect(g.state, PreparationState.emPreparacao);

      pending.complete(const StepSucceeded('primeira'));
      expect(await first, isA<PreparationAccepted<String>>());
    });

    test('reentrância de dentro da própria operação é recusada', () async {
      final g = gate();
      PreparationOutcome<String>? inner;
      var innerCalls = 0;
      final outcome = await g.prepare<String>((_) async {
        inner = await g.prepare<String>((_) async {
          innerCalls++;
          return const StepSucceeded('interna');
        });
        return const StepSucceeded('externa');
      });
      expect(inner, refused(RefusalReason.ocupado, attempts: 0));
      expect(innerCalls, 0);
      expect(outcome, isA<PreparationAccepted<String>>()
          .having((o) => o.value, 'value', 'externa'));
    });
  });

  group('estado incerto', () {
    test('StepUncertain → incerto; nova chamada recusada sem executar nada',
        () async {
      final g = gate();
      expect(await g.prepare(script([const StepUncertain('close lançou')]).step),
          refused(RefusalReason.incerto));
      expect(g.state, PreparationState.incerto);
      expect(g.uncertainReason, 'close lançou');

      final s = script([const StepSucceeded('x')]);
      expect(await g.prepare(s.step), refused(RefusalReason.incerto));
      expect(s.calls, isEmpty);
    });

    test('exceção da operação → incerto (conservador)', () async {
      final g = gate();
      expect(
        await g.prepare<String>((_) async => throw StateError('simulada')),
        refused(RefusalReason.incerto, attempts: 1),
      );
      expect(g.state, PreparationState.incerto);
      expect(g.uncertainReason, contains('simulada'));
    });

    test('incerto depois de uma falha recuperável: sem nova tentativa',
        () async {
      final g = gate();
      final s = script([
        const StepRetryable('primeira'),
        const StepUncertain('segunda'),
        const StepSucceeded('nunca'),
      ]);
      await g.prepare(s.step);
      expect(s.calls, hasLength(2));
      expect(g.state, PreparationState.incerto);
    });
  });

  group('falhas da fonte de tempo → incerto, nunca preso em emPreparacao', () {
    test('fonte lança na primeira leitura: resultado explícito, incerto, '
        'nenhuma operação executada', () async {
      final g = gate(source: () => throw StateError('relógio quebrado'));
      final s = script([const StepSucceeded('nunca')]);
      final outcome = await g.prepare(s.step);
      expect(outcome, refused(RefusalReason.incerto, attempts: 0));
      expect(g.state, PreparationState.incerto);
      expect(g.uncertainReason, contains('relógio quebrado'));
      expect(s.calls, isEmpty);

      final again = script([const StepSucceeded('nunca')]);
      expect(await g.prepare(again.step), refused(RefusalReason.incerto));
      expect(again.calls, isEmpty);
    });

    test('fonte lança depois de uma falha recuperável: incerto, sem '
        'tentativa adicional', () async {
      var reads = 0;
      final g = gate(source: () {
        reads++;
        // 1ª e 2ª leituras (início e antes da 1ª tentativa) funcionam; a
        // leitura antes da 2ª tentativa lança.
        if (reads >= 3) throw StateError('relógio falhou');
        return mono;
      });
      final s = script([
        const StepRetryable('recuperável'),
        const StepSucceeded('nunca'),
      ]);
      final outcome = await g.prepare(s.step);
      expect(outcome, refused(RefusalReason.incerto, attempts: 1));
      expect((outcome as PreparationRefused<String>).motivos,
          contains('recuperável'));
      expect(s.calls, hasLength(1));
      expect(g.state, PreparationState.incerto);
      expect(await g.prepare(script([const StepSucceeded('x')]).step),
          refused(RefusalReason.incerto));
    });

    test('fonte que retrocede é rejeitada (incerto), sem tentativa extra',
        () async {
      final g = gate();
      final s = script([
        const StepRetryable('r'),
        const StepSucceeded('nunca'),
      ], advance: const Duration(minutes: -30));
      final outcome = await g.prepare(s.step);
      expect(outcome, refused(RefusalReason.incerto, attempts: 1));
      expect(g.uncertainReason, contains('retrocedeu'));
      expect(s.calls, hasLength(1));
    });
  });

  group('orçamento (padrão 3 tentativas e 15 s; fonte monotônica)', () {
    test('valores iniciais', () {
      final b = PreparationBudget();
      expect(b.maxAttempts, 3);
      expect(b.maxDuration, const Duration(seconds: 15));
    });

    test('configuração inválida é rejeitada explicitamente', () {
      expect(() => PreparationBudget(maxAttempts: 0), throwsArgumentError);
      expect(() => PreparationBudget(maxAttempts: -1), throwsArgumentError);
      expect(
        () => PreparationBudget(maxDuration: const Duration(milliseconds: -1)),
        throwsArgumentError,
      );
    });

    test('maxDuration zero: a primeira tentativa começa; nenhuma adicional',
        () async {
      final g = gate(budget: PreparationBudget(maxDuration: Duration.zero));
      final s = script([
        const StepRetryable('r'),
        const StepSucceeded('nunca'),
      ]);
      expect(await g.prepare(s.step),
          refused(RefusalReason.orcamentoEsgotado, attempts: 1));
      expect(s.calls, hasLength(1));

      final g2 = gate(budget: PreparationBudget(maxDuration: Duration.zero));
      expect(await g2.prepare(script([const StepSucceeded('ok')]).step),
          isA<PreparationAccepted<String>>());
    });

    test('3 falhas recuperáveis esgotam as tentativas → livre', () async {
      final g = gate();
      final s = script([
        const StepRetryable('r1'),
        const StepRetryable('r2'),
        const StepRetryable('r3'),
        const StepSucceeded('nunca'),
      ]);
      final outcome = await g.prepare(s.step);
      expect(outcome, refused(RefusalReason.orcamentoEsgotado, attempts: 3));
      expect((outcome as PreparationRefused<String>).motivos.take(3),
          ['r1', 'r2', 'r3']);
      expect(g.state, PreparationState.livre);
    });

    test('fronteira exata de 15 s: nenhuma tentativa nova', () async {
      final g = gate();
      final s = script(
        [const StepRetryable('r'), const StepSucceeded('nunca')],
        advance: const Duration(seconds: 15),
      );
      expect(await g.prepare(s.step),
          refused(RefusalReason.orcamentoEsgotado, attempts: 1));
      expect(s.calls, hasLength(1));
    });

    test('logo antes da fronteira (14,999 s): a tentativa adicional começa',
        () async {
      final g = gate();
      final s = script(
        [const StepRetryable('r'), const StepSucceeded('ok')],
        advance: const Duration(seconds: 14, milliseconds: 999),
      );
      expect(await g.prepare(s.step), isA<PreparationAccepted<String>>()
          .having((o) => o.attempts, 'attempts', 2));
      expect(s.calls.map((c) => c.elapsed), [
        Duration.zero,
        const Duration(seconds: 14, milliseconds: 999),
      ]);
    });

    test('retrocesso do relógio civil não afeta o orçamento: só a fonte '
        'monotônica é lida', () async {
      // O relógio civil "volta" 1 h durante a preparação; o gate não o lê.
      var civil = DateTime.utc(2026, 10, 20, 12);
      final g = gate();
      final s = script(
        [const StepRetryable('r1'), const StepRetryable('r2'),
          const StepSucceeded('nunca')],
        advance: const Duration(seconds: 10),
      );
      Future<StepResult<String>> wrapped(PreparationAttempt a) {
        civil = civil.subtract(const Duration(hours: 1));
        return s.step(a);
      }
      expect(await g.prepare(wrapped),
          refused(RefusalReason.orcamentoEsgotado, attempts: 2));
      expect(civil.isBefore(DateTime.utc(2026, 10, 20, 12)), isTrue);
    });

    test('fonte padrão (Stopwatch) é monotônica', () {
      final source = stopwatchClock();
      var previous = source();
      for (var i = 0; i < 1000; i++) {
        final next = source();
        expect(next >= previous, isTrue);
        previous = next;
      }
    });

    test('sem cancelamento fictício: tentativa além do prazo é aguardada e o '
        'resultado tardio é respeitado', () async {
      final g = gate();
      final pending = Completer<StepResult<String>>();
      var done = false;
      final future = g.prepare((_) => pending.future).then((o) {
        done = true;
        return o;
      });

      mono += const Duration(minutes: 5);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse, reason: 'o gate não abandona a operação ativa');
      expect(g.state, PreparationState.emPreparacao);

      pending.complete(const StepSucceeded('tardia'));
      expect(await future, isA<PreparationAccepted<String>>()
          .having((o) => o.value, 'value', 'tardia'));
      expect(g.state, PreparationState.entregue);
    });
  });

  group('identidade injetada', () {
    test('cada tentativa recebe a identidade do gate; identidades diferentes '
        'são independentes', () async {
      final a = gate();
      final b = gate(identity: const ProcessIdentity('processo-ficticio-B'));
      final sa = script([const StepUncertain('a incerto')]);
      final sb = script([const StepSucceeded('b ok')]);
      await a.prepare(sa.step);
      expect(await b.prepare(sb.step), isA<PreparationAccepted<String>>());
      expect(sa.calls.single.identity, id);
      expect(sb.calls.single.identity,
          const ProcessIdentity('processo-ficticio-B'));
      expect(a.state, PreparationState.incerto);
      expect(b.state, PreparationState.entregue);
    });

    test('duas instâncias com a MESMA identidade continuam independentes',
        () async {
      final a = gate();
      final b = gate();
      await a.prepare(script([const StepUncertain('a')]).step);
      expect(a.state, PreparationState.incerto);
      expect(b.state, PreparationState.livre);
      expect(await b.prepare(script([const StepSucceeded('b')]).step),
          isA<PreparationAccepted<String>>());
    });

    test('igualdade por valor', () {
      expect(const ProcessIdentity('x'), const ProcessIdentity('x'));
      expect(const ProcessIdentity('x') == const ProcessIdentity('y'), isFalse);
    });
  });

  group('sem efeitos colaterais', () {
    test('recusas por estado não executam a operação, não mudam o estado e '
        'não leem a fonte de tempo', () async {
      var reads = 0;
      final g = gate(source: () {
        reads++;
        return mono;
      });
      await g.prepare(script([const StepUncertain('fixo')]).step);
      final readsAfterFirst = reads;

      final s = script([const StepSucceeded('x')]);
      for (var i = 0; i < 3; i++) {
        await g.prepare(s.step);
      }
      expect(s.calls, isEmpty);
      expect(g.state, PreparationState.incerto);
      expect(g.uncertainReason, 'fixo');
      expect(reads, readsAfterFirst);
    });
  });
}
