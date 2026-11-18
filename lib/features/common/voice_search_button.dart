import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../data/voice/voice_input.dart';

/// Microfone de busca, no mesmo visual do Início: azul parado, vermelho
/// ouvindo. O texto falado vai para [onText] (parcial e final); quem usa
/// decide como associar à base (`matchSpokenPlaces`).
///
/// Tocar de novo enquanto ouve para a escuta. Erros viram uma mensagem
/// curta na parte de baixo da tela; a busca digitada continua valendo.
class VoiceSearchButton extends StatefulWidget {
  /// Fonte da voz. Por padrão o reconhecimento do aparelho; testes
  /// injetam outra.
  final VoiceInput? voiceInput;

  final void Function(String text, bool isFinal) onText;

  /// Chamado antes de começar a ouvir (ex.: esconder o teclado).
  final VoidCallback? onStart;

  const VoiceSearchButton({
    super.key,
    required this.onText,
    this.voiceInput,
    this.onStart,
  });

  @override
  State<VoiceSearchButton> createState() => _VoiceSearchButtonState();
}

class _VoiceSearchButtonState extends State<VoiceSearchButton> {
  bool _listening = false;

  /// O reconhecedor pode avisar o fim da escuta **dentro** do `stop()`
  /// chamado no `dispose`; nada pode ser redesenhado depois disso.
  bool _disposed = false;

  VoiceInput get _voice => widget.voiceInput ?? DeviceVoiceInput.instance;

  @override
  void dispose() {
    _disposed = true;
    if (_listening) _voice.stop();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_listening) {
      await _voice.stop();
      return;
    }
    widget.onStart?.call();
    setState(() => _listening = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await _voice.start(
      onText: (text, isFinal) {
        if (mounted && !_disposed) widget.onText(text, isFinal);
      },
      onDone: () {
        if (mounted && !_disposed) setState(() => _listening = false);
      },
      onError: (message) {
        if (messenger != null && messenger.mounted) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _listening ? 'Parar de ouvir' : 'Falar o nome do local',
      visualDensity: VisualDensity.compact,
      onPressed: _toggle,
      icon: Icon(
        _listening ? Icons.mic_rounded : Icons.mic_none_rounded,
        color: _listening ? ExpoGoColors.error : ExpoGoColors.primary,
      ),
    );
  }
}
