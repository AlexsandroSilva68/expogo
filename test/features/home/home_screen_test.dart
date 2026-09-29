import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_wordmark.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/features/home/home_screen.dart';
import 'package:expogo/features/place_selection/origin_selection_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Home do ExpoGo (Fase 4.6A).
///
/// Testa comportamento e honestidade da tela — marca presente, CTA
/// entrando no fluxo real uma única vez, nenhuma funcionalidade futura
/// aparecendo como ação pronta, e layout sem overflow em tamanhos
/// diferentes. Não testa padding, sombra nem coordenada.
void main() {
  Widget app(NavigationSessionController controller) => MaterialApp(
    theme: ExpoGoTheme.light(),
    home: HomeScreen(controller: controller),
  );

  testWidgets('mostra marca, saudação e a ação principal', (tester) async {
    await tester.pumpWidget(app(NavigationSessionController()));
    await tester.pumpAndSettle();

    expect(find.byType(ExpoGoWordmark), findsOneWidget);
    expect(find.text('Navegue. Descubra. Conecte-se.'), findsOneWidget);
    expect(find.text('Olá, visitante!'), findsOneWidget);
    expect(find.text('Começar uma rota'), findsOneWidget);
    expect(find.text('COMO FUNCIONA'), findsOneWidget);
  });

  testWidgets(
    'a ação principal empurra o fluxo real de origem exatamente uma vez',
    (tester) async {
      final controller = NavigationSessionController();
      final observer = _PushCountingObserver();

      await tester.pumpWidget(
        MaterialApp(
          theme: ExpoGoTheme.light(),
          navigatorObservers: [observer],
          home: HomeScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      final antes = observer.pushes.length;

      // Sem `pump()` depois do toque: `Navigator.push` e o `didPush` do
      // observer acontecem de forma síncrona, e não pumpar evita montar a
      // tela de origem — que, sem boot, tentaria consultar o catálogo real.
      await tester.tap(find.text('Começar uma rota'));

      final novas = observer.pushes.skip(antes).toList();
      expect(novas, hasLength(1), reason: 'um toque, uma navegação');
      // E é o fluxo já existente das Fases 4.3–4.5 que foi aberto.
      expect(
        novas.single.builder(tester.element(find.byType(HomeScreen))),
        isA<OriginSelectionScreen>(),
      );
    },
  );

  testWidgets(
    'não expõe funcionalidades futuras como ações prontas nem distância '
    'em metros',
    (tester) async {
      await tester.pumpWidget(app(NavigationSessionController()));
      await tester.pumpAndSettle();

      // Nada de mapa, busca global, favoritos, "Minha visita" ou perfil
      // nesta fase — nem como botão desabilitado.
      for (final ausente in [
        'Abrir mapa',
        'Explorar a feira',
        'Favoritos',
        'Minha visita',
        'Lista de visitas',
        'Visitados',
        'Orçamento',
        'Notificações',
        'Entrar',
      ]) {
        expect(find.text(ausente), findsNothing, reason: ausente);
      }

      // Sem campo de busca e sem navegação inferior falsa.
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(BottomNavigationBar), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);

      // Sem distância física nem tempo estimado: `weight` é custo
      // geométrico relativo, não metro.
      expect(find.textContaining(' m '), findsNothing);
      expect(find.textContaining('metros'), findsNothing);
      expect(find.textContaining('minutos'), findsNothing);

      // A única ação da Home é a CTA real.
      expect(find.byType(ElevatedButton), findsOneWidget);
    },
  );

  testWidgets('a marca não estoura a linha com fonte ampliada', (tester) async {
    final controller = NavigationSessionController();

    // Tela pequena de Android (equivalente a ~320x568 lógicos).
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.25;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Começar uma rota'), findsOneWidget);

    // Mesma tela com texto bem maior.
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: HomeScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isNull,
      reason: 'a Home precisa rolar em vez de estourar',
    );
    expect(find.text('Olá, visitante!'), findsOneWidget);
  });
}

/// Registra as rotas empurradas, para afirmar objetivamente "exatamente
/// uma navegação" sem depender de montar a tela de destino.
class _PushCountingObserver extends NavigatorObserver {
  final List<MaterialPageRoute<dynamic>> pushes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) pushes.add(route);
    super.didPush(route, previousRoute);
  }
}
