import 'package:flutter_tts/flutter_tts.dart';

/// Leitura em voz alta das instruções da navegação (ícone de som da tela
/// de navegação): orientação por voz e acessibilidade.
///
/// Só lê o **texto que já está na tela** — a instrução atual e a chegada.
/// Não cria instrução nova, não anuncia distância nem tempo (`CLAUDE.md`
/// §7.1) e nunca decide sozinha que um checkpoint foi alcançado.
abstract class InstructionVoice {
  Future<void> speak(String text);
  Future<void> stop();
}

/// O motor de voz já configurado (o TTS do aparelho, ou um de teste).
abstract class VoiceEngine {
  Future<void> speak(String text);
  Future<void> stop();
}

/// Cria e configura um [VoiceEngine]. Pode demorar (o TTS do aparelho
/// inicializa de forma assíncrona) e pode falhar.
typedef VoiceEngineFactory = Future<VoiceEngine> Function();

/// Voz do aparelho (TTS do Android/iOS), em português do Brasil.
///
/// Falhas do motor de voz (aparelho sem TTS, plugin indisponível) são
/// engolidas de propósito: a voz é apoio, e a navegação continua idêntica
/// sem ela.
///
/// ## Falas pendentes
///
/// O motor inicializa **uma única vez**, compartilhado por todas as falas
/// pedidas enquanto ele não fica pronto. Cada [speak] recebe um número de
/// geração; [stop] e [dispose] avançam a geração — mesmo antes de o motor
/// existir —, e a fala só sai se, quando o motor fica pronto, ela ainda for
/// a mais recente. Assim, desligar o som (ou sair da tela) durante a
/// inicialização não deixa uma instrução "atrasada" ser falada depois; e
/// duas falas pedidas durante a inicialização resultam só na última.
class DeviceInstructionVoice implements InstructionVoice {
  final VoiceEngineFactory _createEngine;

  /// Taxa de fala lida a cada fala (a preferência "Velocidade da voz" do
  /// Perfil). `null` mantém a taxa padrão do motor.
  final double? Function()? speechRate;

  DeviceInstructionVoice({VoiceEngineFactory? createEngine, this.speechRate})
    : _createEngine = createEngine ?? _flutterTtsEngine;

  /// Inicialização em andamento ou concluída (compartilhada).
  Future<VoiceEngine?>? _init;
  VoiceEngine? _engine;
  int _generation = 0;
  bool _disposed = false;

  Future<VoiceEngine?> _engineOnce() => _init ??= () async {
    try {
      // `Future.sync`: mesmo um erro síncrono da fábrica chega aqui só
      // depois de `_init` estar atribuído, e o `_init = null` vale.
      final engine = await Future.sync(_createEngine);
      _engine = engine;
      return engine;
    } catch (_) {
      // Falhou: a próxima fala tenta de novo (uma inicialização por vez).
      _init = null;
      return null;
    }
  }();

  bool _isCurrent(int ticket) => !_disposed && ticket == _generation;

  @override
  Future<void> speak(String text) async {
    if (_disposed) return;
    final ticket = ++_generation;
    try {
      final engine = await _engineOnce();
      if (engine == null || !_isCurrent(ticket)) return;
      await engine.stop();
      if (!_isCurrent(ticket)) return;
      final rate = speechRate?.call();
      if (rate != null && engine is SpeechRateEngine) {
        await (engine as SpeechRateEngine).setRate(rate);
      }
      await engine.speak(speechFriendly(text));
    } catch (_) {}
  }

  /// Interrompe a fala atual e **cancela as pendentes** — inclusive as que
  /// esperam o motor inicializar.
  @override
  Future<void> stop() async {
    _generation++;
    try {
      await _engine?.stop();
    } catch (_) {}
  }

  /// Fim de uso (a tela saiu): cancela tudo e não fala mais nada.
  Future<void> dispose() async {
    _disposed = true;
    await stop();
  }

  static Future<VoiceEngine> _flutterTtsEngine() async {
    final tts = FlutterTts();
    await tts.setLanguage('pt-BR');
    await tts.setSpeechRate(0.5);
    return _FlutterTtsEngine(tts);
  }
}

/// Motor que aceita mudar a velocidade da fala.
abstract class SpeechRateEngine {
  Future<void> setRate(double rate);
}

class _FlutterTtsEngine implements VoiceEngine, SpeechRateEngine {
  final FlutterTts _tts;

  _FlutterTtsEngine(this._tts);

  @override
  Future<void> speak(String text) => _tts.speak(text);

  @override
  Future<void> setRate(double rate) => _tts.setSpeechRate(rate);

  @override
  Future<void> stop() => _tts.stop();
}

/// O texto como deve ser **falado**. Nomes de expositor vêm em maiúsculas
/// no cadastro ("DAYHOME"), e o sintetizador lê palavra toda em maiúsculas
/// como sigla, letra por letra. Para a fala, toda palavra em maiúsculas
/// vira "Dayhome", menos as siglas reais da feira ([_spokenAcronyms]). A
/// tela continua mostrando o nome como no cadastro.
String speechFriendly(String text) => text.replaceAllMapped(
  RegExp(r'(?<![A-Za-zÀ-ÿ])[A-ZÀ-Ý]{2,}(?![A-Za-zÀ-ÿ])'),
  (m) {
    final w = m.group(0)!;
    if (_spokenAcronyms.contains(w)) return w;
    return w[0] + w.substring(1).toLowerCase();
  },
);

/// Siglas que devem continuar sendo lidas letra por letra.
const Set<String> _spokenAcronyms = {'WC', 'ABC', 'VIP', 'CAEX'};
