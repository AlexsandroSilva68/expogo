import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Entrada por voz: transforma a fala em texto, que entra na busca que o
/// app já tem (a mesma que tolera acentos e caixa). Não interpreta nem
/// decide nada sozinha — só preenche o campo.
///
/// Usa o reconhecimento de fala do próprio aparelho (no Android, o serviço
/// do sistema). Em muitos aparelhos ele precisa de internet; sem ela, a
/// busca digitada continua funcionando.
abstract class VoiceInput {
  /// Começa a ouvir. [onText] recebe o texto parcial e o final
  /// (`isFinal`); [onDone] é chamado uma única vez quando a escuta termina,
  /// com ou sem texto; [onError] recebe uma mensagem para o visitante.
  /// Devolve `false` se a voz não estiver disponível (sem permissão, sem
  /// serviço de reconhecimento) — aí [onError] já foi chamado.
  Future<bool> start({
    required void Function(String text, bool isFinal) onText,
    required void Function() onDone,
    required void Function(String message) onError,
  });

  /// Para de ouvir (o texto já reconhecido fica).
  Future<void> stop();
}

/// Mensagem ao visitante para um erro do reconhecimento.
String voiceErrorMessage(String code) => switch (code) {
  'error_network' || 'error_network_timeout' || 'error_server' =>
    'A busca por voz precisa de internet neste aparelho. Digite o nome, se preferir.',
  'error_no_match' || 'error_speech_timeout' =>
    'Não entendi. Toque no microfone e fale o nome do expositor, da rua ou do ponto.',
  'error_permission' || 'error_insufficient_permissions' =>
    'Sem permissão para usar o microfone. Libere nas configurações do aparelho.',
  _ => 'Não foi possível usar a busca por voz agora. Digite o nome, se preferir.',
};

/// [VoiceInput] com o reconhecimento de fala do aparelho
/// (`speech_to_text`), em português do Brasil.
class DeviceVoiceInput implements VoiceInput {
  DeviceVoiceInput._();

  /// Uma instância por app: o serviço de reconhecimento é único no
  /// aparelho.
  static final DeviceVoiceInput instance = DeviceVoiceInput._();

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;

  // Callbacks da escuta em andamento: o `initialize` só aceita um par de
  // ouvintes por app, então eles encaminham para a escuta atual.
  void Function()? _onDone;
  void Function(String message)? _onError;

  void _finish() {
    final done = _onDone;
    _onDone = null;
    _onError = null;
    done?.call();
  }

  void _status(String status) {
    if (status == SpeechToText.doneStatus ||
        status == SpeechToText.notListeningStatus) {
      _finish();
    }
  }

  void _error(SpeechRecognitionError error) {
    _onError?.call(voiceErrorMessage(error.errorMsg));
    _finish();
  }

  @override
  Future<bool> start({
    required void Function(String text, bool isFinal) onText,
    required void Function() onDone,
    required void Function(String message) onError,
  }) async {
    if (_speech.isListening) await _speech.stop();
    _onDone = onDone;
    _onError = onError;
    try {
      if (!_initialized) {
        // Pede a permissão do microfone na primeira vez.
        _initialized = await _speech.initialize(
          onStatus: _status,
          onError: _error,
        );
      }
    } on Object {
      _initialized = false;
    }
    if (!_initialized) {
      onError('A busca por voz não está disponível neste aparelho, ou o '
          'microfone não foi liberado. Digite o nome, se preferir.');
      _finish();
      return false;
    }
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: 'pt_BR',
        listenFor: const Duration(seconds: 15),
        pauseFor: const Duration(seconds: 3),
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.search,
      ),
      onResult: (SpeechRecognitionResult r) =>
          onText(r.recognizedWords, r.finalResult),
    );
    return true;
  }

  @override
  Future<void> stop() => _speech.stop();
}
