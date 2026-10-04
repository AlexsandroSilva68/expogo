import 'dart:async';

import 'package:expogo/features/route/instruction_voice.dart';
import 'package:flutter_test/flutter_test.dart';

/// F04 — falas pendentes durante a inicialização do TTS. O motor aqui é de
/// teste e a inicialização fica pendurada num [Completer] até o teste
/// mandar concluir.
void main() {
  late _ControlledInit init;
  late DeviceInstructionVoice voice;

  setUp(() {
    init = _ControlledInit();
    voice = DeviceInstructionVoice(createEngine: init.create);
  });

  test('speak → init pendente → stop → init conclui → NÃO fala', () async {
    final fala = voice.speak('Siga pela Rua 11 até a Avenida L.');
    await pumpEventQueue();
    expect(init.calls, 1);

    await voice.stop(); // motor ainda não existe
    init.complete();
    await fala;

    expect(init.engine.spoken, isEmpty);
  });

  test('speak → init pendente → dispose → init conclui → NÃO fala; e '
      'nada mais é falado depois', () async {
    final fala = voice.speak('Siga pela Rua 11 até a Avenida L.');
    await pumpEventQueue();

    await voice.dispose();
    init.complete();
    await fala;
    expect(init.engine.spoken, isEmpty);

    await voice.speak('Vire à esquerda.');
    expect(init.engine.spoken, isEmpty, reason: 'descartada não fala');
  });

  test('duas falas durante o init: uma única inicialização e só a última '
      'é falada', () async {
    final a = voice.speak('Siga pela Rua 11 até a Avenida L.');
    final b = voice.speak('Vire à esquerda e siga pela Avenida L até a Rua 7.');
    await pumpEventQueue();
    expect(init.calls, 1, reason: 'sem inicializações concorrentes');

    init.complete();
    await Future.wait([a, b]);

    expect(init.calls, 1);
    expect(init.engine.spoken, [
      'Vire à esquerda e siga pela Avenida L até a Rua 7.',
    ]);
  });

  test('init normal: fala uma vez; as seguintes reusam o motor', () async {
    final fala = voice.speak('Siga pela Rua 11 até a Avenida L.');
    init.complete();
    await fala;
    expect(init.engine.spoken, ['Siga pela Rua 11 até a Avenida L.']);

    await voice.speak('Vire à esquerda e siga pela Avenida L até a Rua 7.');
    expect(init.calls, 1);
    expect(init.engine.spoken, hasLength(2));
  });

  test('stop depois do init normal não impede a próxima fala', () async {
    final fala = voice.speak('A');
    init.complete();
    await fala;
    await voice.stop();
    await voice.speak('B');
    expect(init.engine.spoken, ['A', 'B']);
  });

  test('init que falha: nada é falado, sem exceção, e a próxima fala tenta '
      'de novo', () async {
    final falhando = DeviceInstructionVoice(
      createEngine: () => throw StateError('sem TTS'),
    );
    await falhando.speak('A'); // engolido: a navegação segue sem voz

    var tentativas = 0;
    final engine = _RecordingEngine();
    final recupera = DeviceInstructionVoice(
      createEngine: () async {
        tentativas++;
        if (tentativas == 1) throw StateError('sem TTS');
        return engine;
      },
    );
    await recupera.speak('A');
    await recupera.speak('B');
    expect(tentativas, 2);
    expect(engine.spoken, ['B']);
  });
}

class _ControlledInit {
  final _done = Completer<VoiceEngine>();
  final engine = _RecordingEngine();
  int calls = 0;

  Future<VoiceEngine> create() {
    calls++;
    return _done.future;
  }

  void complete() => _done.complete(engine);
}

class _RecordingEngine implements VoiceEngine {
  final List<String> spoken = [];

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async {}
}
