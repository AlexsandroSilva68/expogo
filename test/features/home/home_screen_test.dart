import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_dimensions.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/core/design/expogo_wordmark.dart';
import 'package:expogo/data/voice/voice_input.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/assistant/ask_screen.dart';
import 'package:expogo/features/home/home_screen.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:expogo/features/search/global_search_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Início — "Eu sei onde quero ir.", no formato dos apps de mapa: a planta
/// ocupa a tela, a busca e os atalhos flutuam no topo; nada de "Planeje sua
/// visita".
void main() {
  Widget app(
    NavigationSessionController controller, {
    List<NavigatorObserver> observers = const [],
  }) => MaterialApp(
    theme: ExpoGoTheme.light(),
    navigatorObservers: observers,
    home: HomeScreen(controller: controller, mapPlan: null),
  );

  testWidgets('busca e três atalhos no topo, sem marca nem cartão da planta', (
    tester,
  ) async {
    await tester.pumpWidget(app(NavigationSessionController()));
    await tester.pumpAndSettle();

    // Sem a marca grande, a mensagem e o cartão: o mapa é o Início. A
    // marca fica só no selo do canto do mapa, sem o nome da feira.
    expect(find.byType(ExpoGoWordmark), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('home-marca')),
        matching: find.byType(ExpoGoWordmark),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('home-edicao')), findsNothing);
    expect(find.textContaining('Navegue pela feira'), findsNothing);
    expect(find.text('Explore a planta da feira'), findsNothing);

    expect(find.text('Para onde você quer ir?'), findsOneWidget);
    for (final atalho in ['Expositores', 'Ruas e avenidas', 'Pontos de interesse']) {
      expect(find.text(atalho), findsOneWidget, reason: atalho);
    }
    // Atalhos logo abaixo da barra, ainda no topo da tela.
    final barra = tester.getRect(find.byKey(const Key('home-search')));
    final atalho = tester.getRect(find.byKey(const Key('home-shortcut-ruas')));
    expect(atalho.top, greaterThanOrEqualTo(barra.bottom));
    expect(atalho.top - barra.bottom, lessThan(24));
  });

  testWidgets('sem a base carregada, o fundo explica que o mapa vem depois', (
    tester,
  ) async {
    await tester.pumpWidget(app(NavigationSessionController()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-mapa')), findsNothing);
    expect(find.textContaining('O mapa da feira aparece aqui'), findsOneWidget);
  });

  testWidgets('a Home NÃO tem "Planeje sua visita" nem atalhos de Minha '
      'feira', (tester) async {
    await tester.pumpWidget(app(NavigationSessionController()));
    await tester.pumpAndSettle();
    for (final ausente in [
      'Planeje sua visita',
      'Meus favoritos',
      'Minhas visitas',
      'Meus gastos',
      'Favoritos',
      'Perto de você',
      'Promoções',
    ]) {
      expect(find.text(ausente), findsNothing, reason: ausente);
    }
    expect(find.textContaining(' km'), findsNothing);
    expect(find.textContaining('metros'), findsNothing);
    expect(find.textContaining(' min'), findsNothing);
  });

  group('Busca na própria Home (F5.2)', () {
    const bonatto = Place(
      id: 'expositor:EXP292',
      type: PlaceType.expositor,
      displayName: 'BONATTO PRESENTES',
      technicalId: 'EXP292',
      locationLabel: 'Cruzamento Rua 2 × Avenida D',
    );
    Widget homeComBusca(List<NavigatorObserver> observers) => MaterialApp(
      theme: ExpoGoTheme.light(),
      navigatorObservers: observers,
      home: HomeScreen(
        controller: NavigationSessionController(),
        mapPlan: null,
        searchPlaces: () async => [bonatto],
      ),
    );
    final campo = find.byKey(const Key('home-search-campo'));

    testWidgets('tocar na barra a torna editável, com foco e teclado, SEM '
        'abrir outra tela', (tester) async {
      final observer = _PushCountingObserver();
      await tester.pumpWidget(homeComBusca([observer]));
      await tester.pumpAndSettle();
      final antes = observer.pushes.length;

      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();

      expect(observer.pushes.length, antes, reason: 'nenhuma tela nova');
      expect(campo, findsOneWidget);
      final editavel = tester.widget<EditableText>(
        find.descendant(of: campo, matching: find.byType(EditableText)),
      );
      expect(editavel.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      // Sem termo, a Home continua inteira e visível.
      expect(find.byKey(const Key('home-shortcut-ruas')), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('o campo não herda contorno do tema: sem borda interna, '
        'focado ou não — a barra branca é a única moldura', (tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();

      // Decoração EFETIVA (já com os padrões do tema aplicados pelo
      // TextField): o tema do app define contornos para os campos.
      InputDecorator decorador() => tester.widget<InputDecorator>(
        find.descendant(of: campo, matching: find.byType(InputDecorator)),
      );
      void semContorno() {
        final d = decorador().decoration;
        for (final borda in [
          d.border,
          d.enabledBorder,
          d.focusedBorder,
          d.disabledBorder,
        ]) {
          expect(borda, InputBorder.none);
        }
        expect(d.filled, isFalse, reason: 'sem segundo fundo dentro da barra');
      }

      expect(decorador().isFocused, isTrue);
      semContorno();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();
      semContorno();
      // Cursor visível e o "×" à direita, como antes.
      final editavel = tester.widget<EditableText>(
        find.descendant(of: campo, matching: find.byType(EditableText)),
      );
      expect(editavel.showCursor, isNot(false));
      expect(find.byKey(const Key('home-search-fechar')), findsOneWidget);

      // Sem foco (ex.: depois de ir à origem): também sem contorno cinza.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(decorador().isFocused, isFalse);
      semContorno();
    });

    testWidgets('digitar mostra as sugestões logo abaixo da barra, sobre o '
        'conteúdo, sem substituir a Home', (tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();

      expect(find.byType(GlobalSearchPanel), findsOneWidget);
      expect(find.text('BONATTO PRESENTES'), findsOneWidget);
      expect(find.text('Cruzamento Rua 2 × Avenida D'), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('BONATTO PRESENTES')).dy,
        greaterThan(tester.getBottomLeft(campo).dy),
        reason: 'as sugestões ficam abaixo da barra',
      );
    });

    testWidgets('fechar a busca restaura a Home normal', (tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-search-fechar')));
      await tester.pumpAndSettle();
      expect(campo, findsNothing);
      expect(find.byKey(const Key('home-search')), findsOneWidget);
      expect(find.text('Para onde você quer ir?'), findsOneWidget);
      expect(find.text('BONATTO PRESENTES'), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byKey(const Key('home-shortcut-pois')), findsOneWidget);
    });

    testWidgets('Voltar do Android fecha primeiro a busca, sem sair da Home', (
      tester,
    ) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(campo, findsNothing);
      expect(find.text('BONATTO PRESENTES'), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(const Key('home-search')), findsOneWidget);
    });

    /// Retângulos da barra (o Material que contém o campo) e das sugestões
    /// — já com a transformação da camada que as prende à barra.
    Rect barra(WidgetTester tester) => tester.getRect(
      find.ancestor(of: campo, matching: find.byType(Material)).first,
    );
    Rect sugestoes(WidgetTester tester) =>
        tester.getRect(find.byKey(const Key('home-search-sugestoes')));

    void alinhadas(WidgetTester tester, {required double limiteInferior}) {
      final b = barra(tester), s = sugestoes(tester);
      expect(s.left, moreOrLessEquals(b.left), reason: 'mesma esquerda');
      expect(s.width, moreOrLessEquals(b.width), reason: 'mesma largura');
      expect(
        s.top,
        moreOrLessEquals(b.bottom + ExpoGoSpacing.xs),
        reason: 'logo abaixo da barra',
      );
      expect(s.height, greaterThan(0));
      expect(
        s.bottom,
        lessThanOrEqualTo(limiteInferior - ExpoGoSpacing.md + 0.5),
        reason: 'acima do teclado / do fim da área visível',
      );
    }

    Future<void> abreComTermo(WidgetTester tester) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();
      expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    }

    /// Tela de celular pequena (390 × 620).
    void telaPequena(WidgetTester tester) {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 620 * 3);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
    }

    testWidgets('em tela pequena, as sugestões ficam alinhadas à barra', (
      tester,
    ) async {
      telaPequena(tester);
      await abreComTermo(tester);
      alinhadas(tester, limiteInferior: 620);
      expect(
        tester.widget<TextField>(campo).controller!.text,
        'bon',
      );
    });

    testWidgets('redimensionar a tela refaz a largura e a posição', (
      tester,
    ) async {
      telaPequena(tester);
      await abreComTermo(tester);
      final larguraAntes = sugestoes(tester).width;

      tester.view.physicalSize = const Size(600 * 3, 700 * 3);
      await tester.pumpAndSettle();

      expect(sugestoes(tester).width, greaterThan(larguraAntes));
      alinhadas(tester, limiteInferior: 700);
      expect(barra(tester).width, moreOrLessEquals(600 - 2 * 16));
    });

    testWidgets('com o teclado aberto, as sugestões terminam acima dele e '
        'continuam acessíveis', (tester) async {
      telaPequena(tester);
      await abreComTermo(tester);

      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
      await tester.pumpAndSettle();

      alinhadas(tester, limiteInferior: 620 - 300);
      final resultado = tester.getRect(find.text('BONATTO PRESENTES'));
      expect(resultado.bottom, lessThanOrEqualTo(620 - 300));
      expect(
        find.text('BONATTO PRESENTES').hitTestable(),
        findsOneWidget,
        reason: 'alcançável ao toque, fora do teclado',
      );

      // Teclado fechado: o painel volta a ocupar o espaço até o fim.
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      alinhadas(tester, limiteInferior: 620);
      expect(sugestoes(tester).bottom, greaterThan(620 - 300));
    });

    testWidgets('com as sugestões abertas, a Home mantém o layout embaixo', (
      tester,
    ) async {
      await tester.pumpWidget(homeComBusca(const []));
      await tester.pumpAndSettle();
      Rect atalho() => tester.getRect(
        find.byKey(const Key('home-shortcut-ruas'), skipOffstage: false),
      );
      final antes = atalho();
      await tester.tap(find.byKey(const Key('home-search')));
      await tester.pumpAndSettle();
      await tester.enterText(campo, 'bon');
      await tester.pumpAndSettle();
      expect(atalho(), antes, reason: 'nada da Home se mexe por baixo');
      await tester.tap(find.byKey(const Key('home-search-fechar')));
      await tester.pumpAndSettle();
      expect(atalho(), antes);
    });
  });

  // Os três atalhos NÃO mudam com a F5.2: continuam na escolha por categoria.
  for (final (nome, chave, aba) in [
    ('Expositores', 'home-shortcut-expositores', DestinationTab.expositores),
    ('Ruas e avenidas', 'home-shortcut-ruas', DestinationTab.ruas),
    ('Pontos de interesse', 'home-shortcut-pois', DestinationTab.pois),
  ]) {
    testWidgets('$nome abre a busca do DESTINO (aba $aba) exatamente uma vez', (
      tester,
    ) async {
      final observer = _PushCountingObserver();
      await tester.pumpWidget(
        app(NavigationSessionController(), observers: [observer]),
      );
      await tester.pumpAndSettle();
      // Os chips rolam na horizontal: o visitante rola até o atalho.
      await tester.ensureVisible(find.byKey(Key(chave)));
      await tester.pumpAndSettle();
      final antes = observer.pushes.length;

      // Sem `pump()` depois do toque: o `didPush` é síncrono, e não pumpar
      // evita montar a tela seguinte (que consultaria o catálogo real).
      await tester.tap(find.byKey(Key(chave)));

      final novas = observer.pushes.skip(antes).toList();
      expect(novas, hasLength(1), reason: 'um toque, uma navegação');
      final tela = novas.single.builder(
        tester.element(find.byType(HomeScreen)),
      );
      expect(tela, isA<DestinationSelectionScreen>());
      expect((tela as DestinationSelectionScreen).initialTab, aba);
      expect(tela.showTabs, isFalse, reason: 'atalho: só a categoria dele');
    });
  }

  testWidgets('"Começar rota" abre a escolha do destino uma vez', (tester) async {
    final observer = _PushCountingObserver();
    await tester.pumpWidget(
      app(NavigationSessionController(), observers: [observer]),
    );
    await tester.pumpAndSettle();
    final antes = observer.pushes.length;
    await tester.tap(find.byKey(const Key('home-comecar-rota')));
    final novas = observer.pushes.skip(antes).toList();
    expect(novas, hasLength(1));
    final tela = novas.single.builder(tester.element(find.byType(HomeScreen)));
    expect(tela, isA<DestinationSelectionScreen>());
    expect((tela as DestinationSelectionScreen).showTabs, isTrue,
        reason: 'começar rota: todas as categorias');
  });

  testWidgets('"Pergunte" é o primeiro chip e abre o assistente', (tester) async {
    final observer = _PushCountingObserver();
    await tester.pumpWidget(
      app(NavigationSessionController(), observers: [observer]),
    );
    await tester.pumpAndSettle();
    final pergunte = tester.getRect(find.byKey(const Key('home-pergunte')));
    final expositores =
        tester.getRect(find.byKey(const Key('home-shortcut-expositores')));
    expect(pergunte.left, lessThan(expositores.left));
    final antes = observer.pushes.length;
    await tester.tap(find.byKey(const Key('home-pergunte')));
    final novas = observer.pushes.skip(antes).toList();
    expect(novas, hasLength(1));
    expect(
      novas.single.builder(tester.element(find.byType(HomeScreen))),
      isA<AskScreen>(),
    );
  });

  group('Busca por voz', () {
    const bonatto = Place(
      id: 'expositor:EXP292',
      type: PlaceType.expositor,
      displayName: 'BONATTO PRESENTES',
      technicalId: 'EXP292',
    );
    Widget homeComVoz(_FakeVoice voz) => MaterialApp(
      theme: ExpoGoTheme.light(),
      home: HomeScreen(
        controller: NavigationSessionController(),
        mapPlan: null,
        searchPlaces: () async => [bonatto],
        voiceInput: voz,
      ),
    );

    testWidgets('o microfone abre a busca sem teclado e a fala vira o termo', (
      tester,
    ) async {
      final voz = _FakeVoice();
      await tester.pumpWidget(homeComVoz(voz));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-search-voz')));
      await tester.pumpAndSettle();
      expect(voz.starts, 1);
      expect(tester.testTextInput.isVisible, isFalse, reason: 'sem teclado');
      expect(find.text('Ouvindo… fale o destino'), findsOneWidget);

      voz.say('bonatto', isFinal: false);
      await tester.pumpAndSettle();
      expect(find.text('BONATTO PRESENTES'), findsOneWidget);

      voz.say('bonatto presentes', isFinal: true);
      voz.finish();
      await tester.pumpAndSettle();
      final campo = find.byKey(const Key('home-search-campo'));
      expect(tester.widget<TextField>(campo).controller!.text, 'bonatto presentes');
      expect(find.text('BONATTO PRESENTES'), findsOneWidget);
      expect(find.byTooltip('Buscar por voz'), findsOneWidget, reason: 'parou');
    });

    testWidgets('sem voz no aparelho, avisa e a busca digitada continua', (
      tester,
    ) async {
      final voz = _FakeVoice(available: false);
      await tester.pumpWidget(homeComVoz(voz));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search-voz')));
      await tester.pumpAndSettle();
      expect(find.textContaining('busca por voz não está disponível'), findsOneWidget);
      expect(find.byKey(const Key('home-search-campo')), findsOneWidget);
    });

    testWidgets('fechar a busca para de ouvir', (tester) async {
      final voz = _FakeVoice();
      await tester.pumpWidget(homeComVoz(voz));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search-voz')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-search-fechar')));
      await tester.pumpAndSettle();
      expect(voz.stops, 1);
      expect(find.byKey(const Key('home-search-campo')), findsNothing);
    });
  });

  testWidgets('cabe em tela pequena com fonte ampliada', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.25;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: HomeScreen(
            controller: NavigationSessionController(),
            mapPlan: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'nada estoura com a fonte ampliada',
    );
  });
}

/// Registra as rotas empurradas, para afirmar objetivamente "exatamente
/// uma navegação" sem depender de montar a tela seguinte.
class _PushCountingObserver extends NavigatorObserver {
  final List<MaterialPageRoute<dynamic>> pushes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) pushes.add(route);
    super.didPush(route, previousRoute);
  }
}

/// Reconhecedor de voz falso: o teste "fala" com [say] e encerra com
/// [finish].
class _FakeVoice implements VoiceInput {
  _FakeVoice({this.available = true});

  final bool available;
  int starts = 0;
  int stops = 0;
  void Function(String, bool)? _onText;
  void Function()? _onDone;

  void say(String text, {required bool isFinal}) => _onText?.call(text, isFinal);

  void finish() {
    final done = _onDone;
    _onDone = null;
    done?.call();
  }

  @override
  Future<bool> start({
    required void Function(String text, bool isFinal) onText,
    required void Function() onDone,
    required void Function(String message) onError,
  }) async {
    starts++;
    if (!available) {
      onError('A busca por voz não está disponível neste aparelho, ou o '
          'microfone não foi liberado. Digite o nome, se preferir.');
      onDone();
      return false;
    }
    _onText = onText;
    _onDone = onDone;
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
    finish();
  }
}
