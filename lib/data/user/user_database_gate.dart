/// Máquina de estados **inerte** da preparação do banco do visitante
/// (F5.3.2B2.1).
///
/// Controla apenas *quando* uma preparação pode começar, quantas tentativas
/// ela tem e em que estado o recurso fica depois. Não abre banco, não lê nem
/// grava arquivos, não consulta o processo nem a plataforma: o trabalho em si
/// é uma operação injetada ([PreparationStep]), simulada nos testes.
///
/// ## Escopo desta etapa
///
/// - O estado vive **só nesta instância**, em memória Dart. Ele **não**
///   sobrevive à recriação do engine Android nem a um novo isolate; garantir
///   isso (marcador de processo) é da próxima etapa.
/// - A [ProcessIdentity] é uma dependência **injetada e abstrata**, só
///   registrada e repassada às operações. Ela **não** prova exclusividade
///   sobre o banco.
/// - Não há cancelamento de operações assíncronas: uma tentativa iniciada é
///   sempre aguardada até o fim (ver [PreparationBudget]).
/// - O gate **não verifica recursos reais**: confia no [StepResult] que a
///   operação informa (ver o contrato de cada subtipo).
library;

/// Estados do recurso controlado.
enum PreparationState {
  /// Nenhuma preparação em andamento; pode começar uma.
  livre,

  /// Uma preparação está em andamento. Novas chamadas são recusadas.
  emPreparacao,

  /// A preparação terminou com sucesso e o resultado foi entregue ao
  /// consumidor. Volta a [livre] só quando ele informa encerramento
  /// confirmado.
  entregue,

  /// Não se sabe se recursos da última operação foram realmente soltos, ou a
  /// preparação terminou por uma falha inesperada (inclusive da fonte de
  /// tempo). **Terminal nesta instância:** nenhuma nova operação é aceita.
  incerto,
}

/// Identidade abstrata do processo, fornecida por quem cria o gate.
///
/// Só um valor opaco para registro e diagnóstico. Nesta etapa não é lida do
/// sistema (PID, `/proc`, arquivos) e **não** é prova de exclusividade.
class ProcessIdentity {
  final String value;

  const ProcessIdentity(this.value);

  @override
  bool operator ==(Object other) =>
      other is ProcessIdentity && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'ProcessIdentity($value)';
}

/// Fonte de tempo **monotônica**: devolve a duração decorrida desde uma
/// origem arbitrária e fixa, e nunca deve retroceder.
///
/// O gate mede o orçamento só por diferenças entre leituras desta fonte —
/// nunca pelo relógio civil (`DateTime.now`), que pode ser ajustado para trás
/// ou para a frente pelo sistema ou pelo usuário.
typedef MonotonicClock = Duration Function();

/// Fonte monotônica padrão: um [Stopwatch] (monotônico no Dart), iniciado
/// quando a fonte é criada.
MonotonicClock stopwatchClock() {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
}

/// Orçamento de uma preparação.
///
/// - [maxAttempts] (≥ 1): número máximo de tentativas.
/// - [maxDuration] (≥ zero): prazo, medido pela fonte monotônica desde o
///   início da preparação, **depois do qual nenhuma tentativa adicional
///   começa**.
///
/// Semântica:
///
/// - A **primeira** tentativa sempre começa, qualquer que seja o prazo
///   válido. Com `maxDuration == Duration.zero`, só ela acontece: nenhuma
///   tentativa adicional é iniciada.
/// - Antes de cada tentativa **adicional**, o tempo decorrido é comparado com
///   o prazo: se `decorrido >= maxDuration` (inclusive na fronteira exata),
///   nenhuma tentativa nova começa.
/// - Uma tentativa já iniciada nunca é cancelada nem abandonada: ela é
///   aguardada até o fim e seu resultado é respeitado, mesmo que termine
///   depois do prazo.
///
/// Configuração inválida é **rejeitada** com [ArgumentError] (não é
/// corrigida em silêncio).
class PreparationBudget {
  final int maxAttempts;
  final Duration maxDuration;

  PreparationBudget({
    this.maxAttempts = 3,
    this.maxDuration = const Duration(seconds: 15),
  }) {
    if (maxAttempts < 1) {
      throw ArgumentError.value(
        maxAttempts,
        'maxAttempts',
        'precisa ser pelo menos 1',
      );
    }
    if (maxDuration < Duration.zero) {
      throw ArgumentError.value(
        maxDuration,
        'maxDuration',
        'não pode ser negativa',
      );
    }
  }
}

/// Contexto entregue a cada tentativa.
class PreparationAttempt {
  /// 1 na primeira tentativa.
  final int number;
  final ProcessIdentity identity;

  /// Tempo decorrido desde o início da preparação, pela fonte monotônica.
  final Duration elapsed;

  const PreparationAttempt({
    required this.number,
    required this.identity,
    required this.elapsed,
  });
}

/// Resultado de uma tentativa, informado pela operação.
///
/// **Contrato:** é responsabilidade de quem implementa a operação informar o
/// subtipo correto. O gate não verifica recursos reais (conexões, arquivos)
/// nesta etapa; ele decide o próximo estado só a partir deste resultado.
sealed class StepResult<T> {
  const StepResult();
}

/// A tentativa concluiu e produziu [value]; o recurso passa a
/// [PreparationState.entregue]. O consumidor do valor passa a ser
/// responsável por ele até [UserDatabaseGate.releaseDelivery].
class StepSucceeded<T> extends StepResult<T> {
  final T value;
  const StepSucceeded(this.value);
}

/// A operação falhou de forma **recuperável** e **não deixou recursos
/// pendentes**. Outra tentativa pode ser feita, se o orçamento permitir.
class StepRetryable<T> extends StepResult<T> {
  final String motivo;
  const StepRetryable(this.motivo);
}

/// A operação foi **recusada definitivamente** (por exemplo, banco não
/// reconhecido) e **não deixou recursos pendentes**. Não há nova tentativa;
/// o recurso volta a [PreparationState.livre].
class StepRefused<T> extends StepResult<T> {
  final String motivo;
  const StepRefused(this.motivo);
}

/// Há **dúvida** sobre o encerramento ou a liberação de recursos (por
/// exemplo, um fechamento que falhou). O recurso passa a
/// [PreparationState.incerto].
class StepUncertain<T> extends StepResult<T> {
  final String motivo;
  const StepUncertain(this.motivo);
}

/// Uma tentativa da preparação.
typedef PreparationStep<T> =
    Future<StepResult<T>> Function(PreparationAttempt attempt);

/// Por que uma preparação não entregou resultado.
enum RefusalReason {
  /// Já existe uma preparação em andamento (reentrância).
  ocupado,

  /// O resultado anterior ainda está entregue e não foi liberado.
  entregue,

  /// A instância está ou ficou em estado incerto.
  incerto,

  /// A operação recusou de forma definitiva.
  recusadoPelaOperacao,

  /// As tentativas ou o tempo acabaram antes de um sucesso.
  orcamentoEsgotado,
}

/// Resultado de [UserDatabaseGate.prepare].
sealed class PreparationOutcome<T> {
  const PreparationOutcome();
}

class PreparationAccepted<T> extends PreparationOutcome<T> {
  final T value;
  final int attempts;
  const PreparationAccepted(this.value, this.attempts);
}

class PreparationRefused<T> extends PreparationOutcome<T> {
  final RefusalReason reason;

  /// Motivos das tentativas (ou do estado), para diagnóstico.
  final List<String> motivos;
  final int attempts;

  const PreparationRefused(this.reason, this.motivos, this.attempts);

  @override
  String toString() => 'PreparationRefused($reason, $motivos, $attempts)';
}

/// Controla a preparação de **um** recurso (um banco do visitante).
///
/// Transições permitidas:
///
/// ```
/// livre        ──prepare──────────────────────► emPreparacao
/// emPreparacao ──StepSucceeded────────────────► entregue
/// emPreparacao ──StepRefused / orçamento──────► livre
/// emPreparacao ──StepUncertain / exceção──────► incerto
///                (inclusive exceção ou retrocesso da fonte de tempo)
/// entregue     ──releaseDelivery(confirmado)──► livre
/// entregue     ──releaseDelivery(incerto)─────► incerto
/// incerto      ──(nenhuma)
/// ```
///
/// Qualquer outra transição é proibida: [prepare] fora de [livre] devolve
/// [PreparationRefused] (sem esperar e sem chamar a operação), e
/// [releaseDelivery] fora de [entregue] lança [StateError].
///
/// [prepare] **nunca** termina com o estado em
/// [PreparationState.emPreparacao]: toda saída define o estado final.
class UserDatabaseGate {
  UserDatabaseGate({
    required this.identity,
    MonotonicClock? clock,
    PreparationBudget? budget,
  }) : _clock = clock ?? stopwatchClock(),
       budget = budget ?? PreparationBudget();

  final ProcessIdentity identity;
  final PreparationBudget budget;
  final MonotonicClock _clock;

  PreparationState _state = PreparationState.livre;
  PreparationState get state => _state;

  String? _uncertainReason;

  /// Motivo que levou a [PreparationState.incerto], se for o caso.
  String? get uncertainReason => _uncertainReason;

  /// Executa uma preparação com até [PreparationBudget.maxAttempts]
  /// tentativas de [step].
  ///
  /// A verificação de estado e a mudança para [PreparationState.emPreparacao]
  /// acontecem **antes de qualquer `await`** e antes de qualquer leitura do
  /// relógio: uma segunda chamada, mesmo feita logo em seguida (ou de dentro
  /// da própria operação), já encontra o recurso ocupado e é recusada na
  /// hora — sem fila e sem executar a operação.
  ///
  /// Qualquer exceção inesperada depois disso — da operação, da fonte de
  /// tempo ou interna — produz um [PreparationRefused] com
  /// [RefusalReason.incerto] e deixa a instância em
  /// [PreparationState.incerto].
  Future<PreparationOutcome<T>> prepare<T>(PreparationStep<T> step) async {
    switch (_state) {
      case PreparationState.emPreparacao:
        return PreparationRefused(
          RefusalReason.ocupado,
          const ['preparação já em andamento'],
          0,
        );
      case PreparationState.entregue:
        return PreparationRefused(
          RefusalReason.entregue,
          const ['resultado anterior ainda entregue'],
          0,
        );
      case PreparationState.incerto:
        return PreparationRefused(
          RefusalReason.incerto,
          ['instância incerta: $_uncertainReason'],
          0,
        );
      case PreparationState.livre:
        break;
    }

    _state = PreparationState.emPreparacao;
    final run = _Run();
    try {
      final outcome = await _runAttempts(step, run);
      // Defesa: todo caminho de _runAttempts define o estado final.
      if (_state == PreparationState.emPreparacao) {
        _becomeUncertain('preparação terminou sem estado final definido');
        return PreparationRefused(
          RefusalReason.incerto,
          [...run.motivos, _uncertainReason!],
          run.attempts,
        );
      }
      return outcome;
    } catch (e) {
      _becomeUncertain(
        run.attempts == 0
            ? 'falha inesperada antes da primeira tentativa: $e'
            : 'falha inesperada na tentativa ${run.attempts}: $e',
      );
      return PreparationRefused(
        RefusalReason.incerto,
        [...run.motivos, _uncertainReason!],
        run.attempts,
      );
    }
  }

  Future<PreparationOutcome<T>> _runAttempts<T>(
    PreparationStep<T> step,
    _Run run,
  ) async {
    final start = _clock();
    var last = start;

    while (true) {
      final now = _clock();
      if (now < last) {
        throw StateError(
          'fonte de tempo retrocedeu ($last → $now); não é monotônica',
        );
      }
      last = now;
      final elapsed = now - start;

      if (run.attempts >= budget.maxAttempts) {
        _state = PreparationState.livre;
        return PreparationRefused(
          RefusalReason.orcamentoEsgotado,
          [...run.motivos, 'tentativas esgotadas (${run.attempts})'],
          run.attempts,
        );
      }
      // Só tentativas ADICIONAIS são limitadas pelo prazo; a primeira
      // sempre começa (inclusive com prazo zero).
      if (run.attempts > 0 && elapsed >= budget.maxDuration) {
        _state = PreparationState.livre;
        return PreparationRefused(
          RefusalReason.orcamentoEsgotado,
          [...run.motivos, 'tempo esgotado (${elapsed.inMilliseconds} ms)'],
          run.attempts,
        );
      }

      run.attempts++;
      // Sempre aguardada até o fim: não há cancelamento nem abandono. Uma
      // exceção aqui sobe para prepare(), que a converte em incerto.
      final result = await step(
        PreparationAttempt(
          number: run.attempts,
          identity: identity,
          elapsed: elapsed,
        ),
      );

      switch (result) {
        case StepSucceeded<T>(:final value):
          _state = PreparationState.entregue;
          return PreparationAccepted(value, run.attempts);
        case StepRefused<T>(:final motivo):
          _state = PreparationState.livre;
          return PreparationRefused(
            RefusalReason.recusadoPelaOperacao,
            [...run.motivos, motivo],
            run.attempts,
          );
        case StepUncertain<T>(:final motivo):
          _becomeUncertain(motivo);
          return PreparationRefused(
            RefusalReason.incerto,
            [...run.motivos, motivo],
            run.attempts,
          );
        case StepRetryable<T>(:final motivo):
          run.motivos.add(motivo);
      }
    }
  }

  /// Libera o resultado entregue. Com [closeConfirmed] `true`, o recurso
  /// volta a [PreparationState.livre]; com `false`, fica
  /// [PreparationState.incerto] nesta instância.
  ///
  /// Chamar fora de [PreparationState.entregue] é erro de programação.
  void releaseDelivery({required bool closeConfirmed, String? motivo}) {
    if (_state != PreparationState.entregue) {
      throw StateError('releaseDelivery no estado $_state');
    }
    if (closeConfirmed) {
      _state = PreparationState.livre;
    } else {
      _becomeUncertain(motivo ?? 'encerramento da entrega não confirmado');
    }
  }

  void _becomeUncertain(String motivo) {
    _state = PreparationState.incerto;
    _uncertainReason = motivo;
  }
}

/// Contadores de uma execução de [UserDatabaseGate.prepare], visíveis ao
/// tratamento de exceção.
class _Run {
  int attempts = 0;
  final List<String> motivos = [];
}
