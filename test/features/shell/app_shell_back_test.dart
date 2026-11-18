import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/features/home/home_screen.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// F01 — o Voltar do sistema recua **só a aba ativa**. As abas Início e
/// Minha feira têm pilhas próprias, montadas lado a lado no IndexedStack;
/// a aba oculta não pode responder ao Voltar nem perder a pilha dela.
void main() {
  Widget comApp(Widget home) {
    final link = AppShellLink();
    return MaterialApp(
      theme: ExpoGoTheme.light(),
      builder: (context, child) =>
          ExpoGoAppScope(link: link, store: null, child: child!),
      home: home,
    );
  }

  /// O Voltar do Android, como o engine o entrega ao Flutter.
  Future<void> voltarDoSistema(WidgetTester tester) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      SystemChannels.navigation.codec.encodeMethodCall(
        const MethodCall('popRoute'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  NavigatorState pilhaDe(WidgetTester tester, Type raiz) =>
      Navigator.of(tester.element(find.byType(raiz, skipOffstage: false)));

  /// Empilha [n] telas simples na pilha da aba cuja raiz é [raiz].
  Future<void> empilhar(
    WidgetTester tester,
    Type raiz,
    String prefixo,
    int n,
  ) async {
    final nav = pilhaDe(tester, raiz);
    for (var i = 1; i <= n; i++) {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: Text('$prefixo-$i')),
        ),
      );
      await tester.pumpAndSettle();
    }
  }

  Finder texto(String t) => find.text(t, skipOffstage: false);

  testWidgets('duas pilhas não vazias: o Voltar recua só a aba ativa e a '
      'oculta fica intacta', (tester) async {
    final logado = NavigationSessionController();
    // Minha feira só abre com a conta.
    logado.account.debugSignIn(email: 'maria@exemplo.com');
    await tester.pumpWidget(
      comApp(AppShell(controller: logado)),
    );
    await tester.pumpAndSettle();
    final shell = tester.state<AppShellState>(find.byType(AppShell));

    await empilhar(tester, HomeScreen, 'inicio', 2);
    shell.selectTab(1);
    await tester.pumpAndSettle();
    await empilhar(tester, MinhaFeiraScreen, 'feira', 2);
    expect(shell.currentTab, 1);

    // Aba ativa: Minha feira. Um Voltar tira só "feira-2".
    await voltarDoSistema(tester);
    expect(shell.currentTab, 1);
    expect(texto('feira-2'), findsNothing);
    expect(find.text('feira-1'), findsOneWidget);
    expect(texto('inicio-2'), findsOneWidget, reason: 'Início intacta');
    expect(texto('inicio-1'), findsOneWidget, reason: 'Início intacta');

    // Mais um: Minha feira volta à raiz; Início continua com as duas.
    await voltarDoSistema(tester);
    expect(texto('feira-1'), findsNothing);
    expect(find.byType(MinhaFeiraScreen), findsOneWidget);
    expect(texto('inicio-2'), findsOneWidget);
    expect(texto('inicio-1'), findsOneWidget);

    // Na Início, o Voltar recua a pilha dela, não a de Minha feira.
    await empilhar(tester, MinhaFeiraScreen, 'feira', 1);
    shell.selectTab(0);
    await tester.pumpAndSettle();
    await voltarDoSistema(tester);
    expect(shell.currentTab, 0);
    expect(texto('inicio-2'), findsNothing);
    expect(find.text('inicio-1'), findsOneWidget);
    expect(texto('feira-1'), findsOneWidget, reason: 'Minha feira intacta');
  });

  testWidgets('raiz das abas: com a ativa na raiz, o Voltar não mexe na '
      'pilha da aba oculta', (tester) async {
    final logado = NavigationSessionController();
    // Minha feira só abre com a conta.
    logado.account.debugSignIn(email: 'maria@exemplo.com');
    await tester.pumpWidget(
      comApp(AppShell(controller: logado)),
    );
    await tester.pumpAndSettle();
    final shell = tester.state<AppShellState>(find.byType(AppShell));

    await empilhar(tester, HomeScreen, 'inicio', 1);
    shell.selectTab(1);
    await tester.pumpAndSettle();

    // Minha feira está na raiz: nada a recuar nela. A aba Início (oculta,
    // com uma tela empilhada) não pode ser recuada no lugar dela.
    expect(pilhaDe(tester, MinhaFeiraScreen).canPop(), isFalse);
    await voltarDoSistema(tester);
    expect(texto('inicio-1'), findsOneWidget, reason: 'Início intacta');
    expect(pilhaDe(tester, HomeScreen).canPop(), isTrue);

    // As abas sem pilha própria (Expositores) também não recuam a Início.
    shell.selectTab(2);
    await tester.pumpAndSettle();
    await voltarDoSistema(tester);
    expect(texto('inicio-1'), findsOneWidget, reason: 'Início intacta');

    // Já na Início, na raiz depois de um Voltar: nada mais a recuar nela.
    shell.selectTab(0);
    await tester.pumpAndSettle();
    await voltarDoSistema(tester);
    expect(texto('inicio-1'), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(pilhaDe(tester, HomeScreen).canPop(), isFalse);
  });
}
