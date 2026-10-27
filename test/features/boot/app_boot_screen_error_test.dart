import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/features/boot/app_boot_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// F5.2 — falha no boot: o visitante vê uma mensagem amigável e "Tentar
/// novamente"; o texto técnico do erro vai só para o log de diagnóstico.
void main() {
  testWidgets('erro de boot: mensagem amigável na tela, detalhe técnico só '
      'no log (uma vez)', (tester) async {
    const tecnico =
        'SqliteException(14): unable to open database file '
        '/data/user/0/com.expogo.expogo/databases/expogo.db';
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    // Restaurado no próprio corpo do teste: o framework confere as
    // variáveis de depuração antes do tearDown.
    try {
      final controller = NavigationSessionController(
        openDatabase: () async => throw StateError(tecnico),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AppBootScreen(controller: controller, autoInitialize: false),
        ),
      );
      await tester.runAsync(controller.initialize);
      await tester.pumpAndSettle();

      expect(controller.status, NavigationSessionStatus.error);
      expect(
        find.text('Não foi possível carregar os dados da feira'),
        findsOneWidget,
      );
      expect(find.text('Tentar novamente'), findsOneWidget);
      // Nada técnico na tela: nem a exceção, nem caminho, nem tipo de erro.
      for (final trecho in [
        'SqliteException',
        '/data/user',
        'expogo.db',
        'StateError',
        'Bad state',
      ]) {
        expect(find.textContaining(trecho), findsNothing, reason: trecho);
      }

      // O detalhe técnico ficou no log de diagnóstico, uma vez só, mesmo com
      // novas reconstruções da tela.
      await tester.pump();
      final registros = logs.where((l) => l.contains(tecnico)).toList();
      expect(registros, hasLength(1));
      expect(registros.single, startsWith('ExpoGo boot:'));
    } finally {
      debugPrint = original;
    }
  });
}
