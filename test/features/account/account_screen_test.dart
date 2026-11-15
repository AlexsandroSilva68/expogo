import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/account/buyer_account.dart';
import 'package:expogo/data/api/api_client.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:expogo/features/account/account_screen.dart';
import 'package:expogo/features/account/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Conta ligada a um servidor que nunca é chamado nestes testes: as
/// validações locais barram o envio antes.
BuyerAccount _conta() => BuyerAccount(
      ApiClient(PackageServerConfig.parse('http://127.0.0.1:9', release: false)),
      store: MemoryTokenStore(),
    );

Widget _app(Widget home) => MaterialApp(theme: ExpoGoTheme.light(), home: home);

void main() {
  testWidgets('Entrar sem preencher mostra o que falta, sem chamar o servidor',
      (tester) async {
    await tester.pumpWidget(_app(AccountScreen(account: _conta())));
    expect(find.text('Entrar na sua conta'), findsOneWidget);

    await tester.tap(find.byKey(const Key('conta-enviar')));
    await tester.pump();
    expect(find.text('Informe o seu e-mail.'), findsOneWidget);
    expect(find.text('Informe a senha.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'E-mail'), 'sem-arroba');
    await tester.tap(find.byKey(const Key('conta-enviar')));
    await tester.pump();
    expect(find.text('Confira o e-mail: ele precisa ter "@".'), findsOneWidget);
  });

  testWidgets('Criar conta exige nome e senha de 12 caracteres', (tester) async {
    await tester.pumpWidget(
        _app(AccountScreen(account: _conta(), initialMode: AccountMode.register)));
    expect(find.text('Mínimo de 12 caracteres.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'E-mail'), 'vera@exemplo.com');
    await tester.enterText(find.widgetWithText(TextFormField, 'Senha'), 'curta');
    await tester.tap(find.byKey(const Key('conta-enviar')));
    await tester.pump();
    expect(find.text('Informe o seu nome.'), findsOneWidget);
    expect(find.text('A senha precisa ter pelo menos 12 caracteres.'), findsOneWidget);
  });

  testWidgets('a senha começa oculta e o olho a mostra', (tester) async {
    await tester.pumpWidget(_app(AccountScreen(account: _conta())));
    EditableText campo() => tester.widget<EditableText>(find.descendant(
        of: find.widgetWithText(TextFormField, 'Senha'), matching: find.byType(EditableText)));
    expect(campo().obscureText, isTrue);
    await tester.tap(find.byTooltip('Mostrar senha'));
    await tester.pump();
    expect(campo().obscureText, isFalse);
    expect(find.byTooltip('Ocultar senha'), findsOneWidget);
  });

  testWidgets('trocar de modo mantém o e-mail digitado e limpa os avisos', (tester) async {
    await tester.pumpWidget(_app(AccountScreen(account: _conta())));
    await tester.tap(find.byKey(const Key('conta-enviar')));
    await tester.pump();
    expect(find.text('Informe a senha.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'E-mail'), 'vera@exemplo.com');

    // Sem abas no topo: só os links de troca de modo.
    expect(find.byType(SegmentedButton<AccountMode>), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('conta-ir-confirmar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('conta-ir-confirmar')));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar e-mail'), findsWidgets);
    expect(find.text('Informe a senha.'), findsNothing);
    expect(find.text('vera@exemplo.com'), findsOneWidget);
    // Com o e-mail, "Enviar código" fica disponível.
    final enviar = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Enviar código'));
    expect(enviar.onPressed, isNotNull);
  });

  testWidgets('os links levam a criar conta e de volta a entrar', (tester) async {
    await tester.pumpWidget(_app(AccountScreen(account: _conta())));
    await tester.ensureVisible(find.byKey(const Key('conta-ir-criar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('conta-ir-criar')));
    await tester.pumpAndSettle();
    expect(find.text('Seu nome'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('conta-ir-entrar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('conta-ir-entrar')));
    await tester.pumpAndSettle();
    expect(find.text('Entrar na sua conta'), findsOneWidget);
    expect(find.text('Seu nome'), findsNothing);
  });

  testWidgets('sem servidor, a conta aparece como indisponível', (tester) async {
    await tester.pumpWidget(
        _app(AccountScreen(account: BuyerAccount(null, store: MemoryTokenStore()))));
    expect(find.text('Conta indisponível'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });

  for (final altura in [560.0, 900.0]) {
    testWidgets('boas-vindas: as três opções cabem sem cortar (altura $altura)',
        (tester) async {
      tester.view.physicalSize = Size(360, altura);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(WelcomeScreen(account: _conta())));
      for (final chave in ['boas-vindas-entrar', 'boas-vindas-criar', 'boas-vindas-sem-conta']) {
        final rect = tester.getRect(find.byKey(Key(chave)));
        expect(rect.bottom, lessThanOrEqualTo(altura), reason: chave);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
