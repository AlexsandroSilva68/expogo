import 'dart:async';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/api/api_client.dart';
import 'package:expogo/data/assistant/assistant_service.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:expogo/data/voice/voice_input.dart';
import 'package:expogo/features/assistant/ask_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serviço falso: o teste decide quando e como cada pergunta responde.
class _FakeService extends AssistantService {
  _FakeService()
      : super(ApiClient(PackageServerConfig.parse('http://127.0.0.1:9', release: false)));

  final List<String> questions = [];
  final List<Completer<AssistantAnswer>> pending = [];

  @override
  Future<AssistantAnswer> ask(String editionId, String question) {
    questions.add(question);
    final c = Completer<AssistantAnswer>();
    pending.add(c);
    return c.future;
  }
}

class _FakeVoice implements VoiceInput {
  void Function(String, bool)? onText;
  void Function()? onDone;

  @override
  Future<bool> start({
    required void Function(String text, bool isFinal) onText,
    required void Function() onDone,
    required void Function(String message) onError,
  }) async {
    this.onText = onText;
    this.onDone = onDone;
    return true;
  }

  @override
  Future<void> stop() async => onDone?.call();
}

const _flores = AssistantAnswer('Encontrei um expositor de flores.', [
  AssistantPlace(kind: 'expositor', code: 'EXP002', name: 'FLORES DA SERRA', detail: 'Flores'),
]);

void main() {
  Widget app(AskScreen screen) => MaterialApp(theme: ExpoGoTheme.light(), home: screen);

  testWidgets('sem servidor, o Pergunte aparece como indisponível', (tester) async {
    await tester.pumpWidget(app(AskScreen(controller: NavigationSessionController())));
    expect(find.text('Pergunte indisponível'), findsOneWidget);
    expect(find.byKey(const Key('pergunte-campo')), findsNothing);
  });

  testWidgets('sugestão vira pergunta; a resposta traz o texto e os lugares '
      'com "Como chegar"', (tester) async {
    final service = _FakeService();
    await tester.pumpWidget(app(AskScreen(
        controller: NavigationSessionController(),
        service: service,
        editionId: 'abcasa-2026')));
    expect(find.text('Olá!'), findsOneWidget);
    expect(find.textContaining('Precisa de internet'), findsOneWidget);

    await tester.tap(find.text('Onde tem expositores de flores?'));
    await tester.pump();
    expect(service.questions, ['Onde tem expositores de flores?']);
    expect(find.text('Procurando na base da feira…'), findsOneWidget);

    service.pending.single.complete(_flores);
    await tester.pumpAndSettle();
    expect(find.text('Encontrei um expositor de flores.'), findsOneWidget);
    expect(find.text('FLORES DA SERRA'), findsOneWidget);
    expect(find.byKey(const Key('pergunte-rota-EXP002')), findsOneWidget);
  });

  testWidgets('enviar duas vezes seguidas manda uma pergunta só', (tester) async {
    final service = _FakeService();
    await tester.pumpWidget(app(AskScreen(
        controller: NavigationSessionController(),
        service: service,
        editionId: 'abcasa-2026')));
    await tester.enterText(find.byKey(const Key('pergunte-campo')), 'onde tem flores?');
    await tester.pump();
    final enviar = tester.widget<IconButton>(find.byKey(const Key('pergunte-enviar')));
    enviar.onPressed!();
    enviar.onPressed!();
    await tester.pump();
    expect(service.questions, ['onde tem flores?']);
  });

  testWidgets('sem internet, avisa que o Pergunte precisa de conexão', (tester) async {
    final service = _FakeService();
    await tester.pumpWidget(app(AskScreen(
        controller: NavigationSessionController(),
        service: service,
        editionId: 'abcasa-2026')));
    await tester.enterText(find.byKey(const Key('pergunte-campo')), 'flores');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    service.pending.single.completeError(
        const ApiException('sem rede', unavailable: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('O Pergunte precisa de internet'), findsOneWidget);
  });

  testWidgets('a pergunta falada é enviada quando a fala termina', (tester) async {
    final service = _FakeService();
    final voz = _FakeVoice();
    await tester.pumpWidget(app(AskScreen(
        controller: NavigationSessionController(),
        service: service,
        voiceInput: voz,
        editionId: 'abcasa-2026')));
    await tester.tap(find.byKey(const Key('pergunte-voz')));
    await tester.pump();
    voz.onText!('onde tem', false);
    voz.onText!('onde tem flores', true);
    voz.onDone!();
    await tester.pump();
    expect(service.questions, ['onde tem flores']);
  });
}
