@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/data/voice/voice_input.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/map/expo_map_view.dart';
import 'package:expogo/features/map/route_planning_map_screen.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:expogo/features/route/checkpoint_navigation_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// F5.2 — "Criar rota até aqui" no estilo dos apps de navegação: mapa com
/// a caixa de origem ("Seu local") e destino, sobre a base real.
void main() {
  late BaseEspacialLoadResult realLoad;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    String read(String n) => File('assets/base_espacial/$n').readAsStringSync();
    realLoad = const BaseEspacialLoader().loadFromContents(
      nodesCsv: read('nos.csv'),
      edgesCsv: read('arestas.csv'),
      edgeGeometryCsv: read('arestas_geometria.csv'),
      expositoresCsv: read('expositores.csv'),
      poisCsv: read('pois.csv'),
      referenciasCsv: read('referencias_ponto.csv'),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> desmonta(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Future<NavigationSessionController> boot(WidgetTester tester) async {
    late NavigationSessionController controller;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('expogo_planejar_');
      addTearDown(() => dir.delete(recursive: true));
      controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(p.join(dir.path, 'e.db')),
        loader: _PrebuiltLoader(realLoad),
      );
      await controller.initialize();
    });
    addTearDown(
      () => tester.runAsync(() async => controller.database?.close()),
    );
    return controller;
  }

  Future<Place> expositor(
    WidgetTester tester,
    NavigationSessionController c,
    String id,
  ) async => (await tester.runAsync(c.placeCatalog!.listExpositores))!
      .singleWhere((p) => p.technicalId == id);

  /// O planejamento aberto direto, com o destino já escolhido (o que o
  /// "Criar rota até aqui" faz). Planta ausente: o mapa usa o traçado.
  Future<NavigationSessionController> planeja(
    WidgetTester tester, {
    String destino = 'EXP292',
    VoiceInput? voice,
  }) async {
    final controller = await boot(tester);
    final place = await expositor(tester, controller, destino);
    await tester.runAsync(() => controller.selectDestination(place));
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: RoutePlanningMapScreen(
          controller: controller,
          mapPlan: null,
          voiceInput: voice,
        ),
      ),
    );
    await settle(tester);
    return controller;
  }

  /// Toca num campo da caixa, digita e escolhe o resultado [resultado].
  Future<void> escolhe(
    WidgetTester tester,
    String campo,
    String termo,
    String resultado,
  ) async {
    await tester.tap(find.byKey(Key(campo)));
    await settle(tester);
    await tester.enterText(find.byKey(Key('$campo-campo')), termo);
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('planejar-resultados')),
        matching: find.text(resultado),
      ),
    );
    await settle(tester);
  }

  final iniciar = find.byKey(const Key('planejar-iniciar'));

  testWidgets('abre com o destino preenchido e a origem "Seu local"; sem '
      'origem não há rota', (tester) async {
    final controller = await planeja(tester);
    expect(find.byKey(const Key('planejar-caixa')), findsOneWidget);
    expect(find.text('Seu local'), findsOneWidget);
    expect(find.text('BONATTO PRESENTES'), findsOneWidget);
    expect(
      find.text('Toque em “Seu local” e informe onde você está na feira.'),
      findsOneWidget,
    );
    expect(controller.routeStatus, RouteRequestStatus.idle);
    expect(find.byKey(const Key('planejar-mapa')), findsOneWidget);
    await desmonta(tester);
  });

  testWidgets('campo aberto e vazio: dica e os dois atalhos, com título; ao '
      'digitar, viram resultados', (tester) async {
    await planeja(tester);
    await tester.tap(find.byKey(const Key('planejar-origem')));
    await settle(tester);
    expect(find.byKey(const Key('planejar-atalhos')), findsOneWidget);
    expect(find.textContaining('Digite ou fale o nome do estande à sua frente'),
        findsOneWidget);
    expect(find.text('Ou escolha por'), findsOneWidget);
    expect(find.text('Ruas e avenidas'), findsOneWidget);
    expect(find.text('Expositores'), findsOneWidget);
    expect(find.byKey(const Key('planejar-origem-voz')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('planejar-origem-campo')), 'zeek');
    await settle(tester);
    expect(find.byKey(const Key('planejar-atalhos')), findsNothing);
    expect(find.byKey(const Key('planejar-resultados')), findsOneWidget);
    await desmonta(tester);
  });

  testWidgets('microfone: "estou na rua cinco com avenida éle" sugere o '
      'cruzamento da base, e escolhê-lo vira a origem', (tester) async {
    final voice = _PlanVoice();
    final controller = await planeja(tester, voice: voice);
    await tester.tap(find.byKey(const Key('planejar-origem')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('planejar-origem-voz')));
    await settle(tester);
    voice.say('estou na rua cinco com avenida éle');
    await settle(tester);
    final resultados = find.byKey(const Key('planejar-resultados'));
    expect(resultados, findsOneWidget);
    final primeiro = find.descendant(
      of: resultados,
      matching: find.text('Rua 5 × Avenida L'),
    );
    expect(primeiro, findsOneWidget);
    await tester.tap(primeiro);
    await settle(tester);
    expect(controller.origin?.technicalId, 'X|Rua 5|Avenida L');

    // Nome dito com pequena diferença (singular, letra a menos).
    await tester.tap(find.byKey(const Key('planejar-destino')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('planejar-destino-voz')));
    await settle(tester);
    voice.say('bonato presente');
    await settle(tester);
    expect(
      find.descendant(of: resultados, matching: find.text('BONATTO PRESENTES')),
      findsOneWidget,
    );
    voice.done();
    await desmonta(tester);
  });

  testWidgets('origem por cruzamento → rota calculada e desenhada, com as '
      'etapas e "Iniciar navegação"', (tester) async {
    final controller = await planeja(tester);
    await escolhe(
      tester,
      'planejar-origem',
      'rua 10 com a avenida g',
      'Rua 10 × Avenida G',
    );
    expect(controller.origin?.type, PlaceType.crossing);
    expect(controller.routeStatus, RouteRequestStatus.ready);
    expect(controller.route!.destination.technicalId, 'EXP292');
    expect(find.byKey(const Key('planejar-etapas')), findsOneWidget);
    expect(iniciar, findsOneWidget);
    expect(find.textContaining('etapa'), findsWidgets);

    // Iniciar: a navegação por etapas de sempre, sobre esta rota.
    final route = controller.route;
    await tester.tap(iniciar);
    await settle(tester);
    expect(find.byType(CheckpointNavigationScreen), findsOneWidget);
    expect(controller.checkpointSession, isNotNull);
    expect(controller.route, same(route), reason: 'nada recalculado');
    await desmonta(tester);
  });

  testWidgets('expositor como origem pergunta o lado; só os lados próprios '
      'dele aparecem', (tester) async {
    final controller = await planeja(tester);
    await escolhe(tester, 'planejar-origem', 'zeek', 'ZEEK');
    expect(find.text('Por qual lado você está?'), findsOneWidget);
    expect(controller.origin, isNull, reason: 'nada escolhido ainda');
    final lados = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('planejar-lado-'),
    );
    expect(lados, findsWidgets);
    await tester.tap(lados.first);
    await settle(tester);
    expect(controller.origin?.type, PlaceType.referencePoint);
    expect(controller.origin?.displayName, 'ZEEK');
    expect(controller.routeStatus, RouteRequestStatus.ready);
    await desmonta(tester);
  });

  testWidgets('trocar o destino recalcula; inverter pede o lado do '
      'expositor que vira origem', (tester) async {
    final controller = await planeja(tester);
    await escolhe(
      tester,
      'planejar-origem',
      'rua 10 com a avenida g',
      'Rua 10 × Avenida G',
    );
    final cruzamento = controller.origin!;

    // Destino trocado por um ponto de interesse.
    await escolhe(
      tester,
      'planejar-destino',
      'praca',
      'Praça de Alimentação',
    );
    expect(controller.destination?.technicalId, 'POI002');
    expect(controller.routeStatus, RouteRequestStatus.ready);
    expect(controller.route!.destination.technicalId, 'POI002');

    // Volta ao expositor e inverte: o expositor vira origem (pede o lado)
    // e o cruzamento vira destino.
    await escolhe(tester, 'planejar-destino', 'bonatto', 'BONATTO PRESENTES');
    await tester.tap(find.byKey(const Key('planejar-inverter')));
    await settle(tester);
    expect(find.text('Por qual lado você está?'), findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('planejar-lado-'),
      ).first,
    );
    await settle(tester);
    expect(controller.destination, cruzamento);
    expect(controller.origin?.type, PlaceType.referencePoint);
    expect(controller.origin?.displayName, 'BONATTO PRESENTES');
    expect(controller.routeStatus, RouteRequestStatus.ready);

    // Inverter de novo: o cruzamento já é ponto, nada é perguntado.
    await tester.tap(find.byKey(const Key('planejar-inverter')));
    await settle(tester);
    expect(find.text('Por qual lado você está?'), findsNothing);
    expect(controller.origin, cruzamento);
    expect(controller.destination?.type, PlaceType.referencePoint);
    expect(controller.routeStatus, RouteRequestStatus.ready);
    await desmonta(tester);
  });

  testWidgets('origem igual ao destino: aviso compreensível, sem rota',
      (tester) async {
    final controller = await planeja(tester);
    await escolhe(
      tester,
      'planejar-origem',
      'rua 10 com a avenida g',
      'Rua 10 × Avenida G',
    );
    await escolhe(
      tester,
      'planejar-destino',
      'rua 10 com a avenida g',
      'Rua 10 × Avenida G',
    );
    expect(
      find.text('A origem e o destino são o mesmo local. Escolha outro ponto.'),
      findsOneWidget,
    );
    expect(controller.routeStatus, RouteRequestStatus.idle);
    expect(iniciar, findsNothing);
    await desmonta(tester);
  });

  testWidgets('voltar com a busca aberta só fecha a busca; "Cancelar" tira a '
      'caixa e deixa o mapa normal', (tester) async {
    final controller = await planeja(tester);
    await tester.tap(find.byKey(const Key('planejar-origem')));
    await settle(tester);
    expect(find.byKey(const Key('planejar-origem-campo')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('planejar-origem-campo')),
      'rua 10',
    );
    await settle(tester);
    expect(find.byKey(const Key('planejar-resultados')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byKey(const Key('planejar-resultados')), findsNothing);
    expect(find.byKey(const Key('planejar-origem-campo')), findsNothing);
    expect(find.byType(RoutePlanningMapScreen), findsOneWidget);
    expect(controller.destination?.technicalId, 'EXP292');

    await tester.tap(find.byKey(const Key('planejar-cancelar')));
    await settle(tester);
    expect(find.byKey(const Key('planejar-caixa')), findsNothing);
    expect(find.text('Mapa da feira'), findsOneWidget);
    expect(find.byKey(const Key('planejar-mapa')), findsOneWidget);
    expect(controller.origin, isNull);
    expect(controller.destination, isNull);
    await desmonta(tester);
  });

  // ======================================================================
  // Refinamento visual: mapa visível na busca e controles sempre acessíveis
  // ======================================================================

  final mapa = find.byKey(const Key('planejar-mapa'));
  final cartao = find.byKey(const Key('planejar-resultados'));
  final campoOrigem = find.byKey(const Key('planejar-origem-campo'));
  final rotaDesenhada = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is RouteOverlayPainter,
  );
  Finder botao(String nome) => find.byKey(Key('planejar-mapa-$nome'));

  /// O botão está na tela e acima do painel de baixo (não coberto).
  void expectBotaoVisivel(WidgetTester tester, String nome) {
    expect(botao(nome), findsOneWidget);
    final painel = find.byKey(const Key('planejar-painel'));
    if (painel.evaluate().isNotEmpty) {
      expect(
        tester.getRect(botao(nome)).bottom,
        lessThanOrEqualTo(tester.getRect(painel).top),
        reason: '$nome não pode ficar sob o painel',
      );
    }
    expect(
      tester.getRect(botao(nome)).top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(const Key('planejar-caixa'))).bottom,
      ),
      reason: '$nome não pode ficar sob a caixa',
    );
  }

  testWidgets('A. campo sem contorno azul; mapa visível na busca, resultados '
      'num cartão; toque no mapa fecha a busca, arraste não', (tester) async {
    final controller = await planeja(tester);
    await tester.tap(find.byKey(const Key('planejar-origem')));
    await settle(tester);

    // Campo vazio: nenhuma camada branca nem mensagem grande; o mapa segue.
    expect(campoOrigem, findsOneWidget);
    expect(cartao, findsNothing);
    expect(mapa, findsOneWidget);
    final decoration =
        tester.widget<TextField>(campoOrigem).decoration!;
    expect(decoration.focusedBorder, InputBorder.none);
    expect(decoration.enabledBorder, InputBorder.none);

    await tester.enterText(campoOrigem, 'rua 10');
    await settle(tester);
    expect(cartao, findsOneWidget);
    expect(mapa, findsOneWidget, reason: 'o mapa continua por trás');
    final areaMapa = tester.getRect(mapa);
    expect(
      tester.getRect(cartao).height,
      lessThan(areaMapa.height),
      reason: 'o cartão não cobre o mapa inteiro',
    );

    // Um resultado só: o cartão fica curto e sobra mapa livre embaixo.
    await tester.enterText(campoOrigem, 'rua 10 com a avenida g');
    await settle(tester);
    expect(
      tester.getRect(cartao).bottom,
      lessThan(areaMapa.bottom - 80),
    );

    // Arrastar o mapa não fecha a busca.
    await tester.dragFrom(
      areaMapa.bottomLeft + const Offset(60, -60),
      const Offset(-40, -30),
    );
    await settle(tester);
    expect(campoOrigem, findsOneWidget);

    // Tocar no mapa fora do cartão fecha.
    await tester.tapAt(areaMapa.bottomLeft + const Offset(60, -60));
    await settle(tester);
    expect(campoOrigem, findsNothing);
    expect(cartao, findsNothing);
    expect(controller.origin, isNull, reason: 'nada foi escolhido');
    await desmonta(tester);
  });

  testWidgets('A. teclado aberto: o cartão termina acima do teclado e o '
      'resultado continua selecionável', (tester) async {
    addTearDown(tester.view.reset);
    final controller = await planeja(tester);
    final ratio = tester.view.devicePixelRatio;
    final altura = tester.view.physicalSize.height / ratio;
    const teclado = 300.0;
    tester.view.viewInsets = FakeViewPadding(bottom: teclado * ratio);
    await tester.tap(find.byKey(const Key('planejar-origem')));
    await settle(tester);
    await tester.enterText(campoOrigem, 'rua');
    await settle(tester);
    expect(cartao, findsOneWidget);
    expect(
      tester.getRect(cartao).bottom,
      lessThanOrEqualTo(altura - teclado + 0.5),
    );

    tester.view.resetViewInsets();
    await escolhe(
      tester,
      'planejar-origem',
      'rua 10 com a avenida g',
      'Rua 10 × Avenida G',
    );
    expect(controller.origin?.type, PlaceType.crossing);
    await desmonta(tester);
  });

  testWidgets('A/B. controles no topo direito do mapa, acessíveis antes e '
      'depois da rota; arraste e pinça mantêm a rota desenhada', (
    tester,
  ) async {
    final controller = await planeja(tester);
    // Antes: camadas e enquadrar (sem rota, não há destino a centralizar).
    expectBotaoVisivel(tester, 'camadas');
    expectBotaoVisivel(tester, 'enquadrar');
    expect(botao('destino'), findsNothing);
    await tester.tap(botao('enquadrar'));
    await tester.tap(botao('camadas'));
    await settle(tester);

    await escolhe(
      tester,
      'planejar-origem',
      'rua 10 com a avenida g',
      'Rua 10 × Avenida G',
    );
    expect(controller.routeStatus, RouteRequestStatus.ready);
    expect(rotaDesenhada, findsOneWidget);
    // Depois: os três, nenhum sob o painel de etapas.
    for (final nome in ['camadas', 'destino', 'enquadrar']) {
      expectBotaoVisivel(tester, nome);
    }
    await tester.tap(botao('destino'));
    await settle(tester);
    await tester.tap(botao('enquadrar'));
    await settle(tester);

    // Arraste e pinça sobre o mapa: a rota continua desenhada.
    final centro = tester.getCenter(mapa);
    await tester.dragFrom(centro, const Offset(50, 40));
    await settle(tester);
    final a = await tester.startGesture(centro - const Offset(30, 0));
    final b = await tester.startGesture(centro + const Offset(30, 0));
    await a.moveBy(const Offset(-40, 0));
    await b.moveBy(const Offset(40, 0));
    await a.up();
    await b.up();
    await settle(tester);
    expect(rotaDesenhada, findsOneWidget);
    expect(controller.routeStatus, RouteRequestStatus.ready);
    expect(find.byKey(const Key('planejar-etapas')), findsOneWidget);
    expect(iniciar, findsOneWidget);
    await desmonta(tester);
  });

  testWidgets('no app em abas: "Criar rota até aqui" (shell) abre o '
      'planejamento sem trocar de aba; os atalhos da Home continuam abrindo '
      'a escolha por categoria', (tester) async {
    final controller = await boot(tester);
    late MinhaFeiraStore store;
    await tester.runAsync(() async {
      store = MinhaFeiraStore(
        openDatabase: () =>
            databaseFactoryFfi.openDatabase(inMemoryDatabasePath),
      );
      await store.load();
    });
    addTearDown(() => tester.runAsync(store.close));
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        builder: (context, child) =>
            ExpoGoAppScope(link: AppShellLink(), store: store, child: child!),
        home: AppShell(controller: controller),
      ),
    );
    await settle(tester);
    final shell = tester.state<AppShellState>(find.byType(AppShell));

    shell.selectTab(2); // Expositores
    await settle(tester);
    final destino = await expositor(tester, controller, 'EXP292');
    await tester.runAsync(() => shell.startRouteTo(destino));
    await settle(tester);
    expect(find.byType(RoutePlanningMapScreen), findsOneWidget);
    expect(controller.destination?.technicalId, 'EXP292');

    await tester.pageBack();
    await settle(tester);
    expect(find.byType(RoutePlanningMapScreen), findsNothing);
    expect(controller.destination, isNull);

    // Atalho da Home: a escolha por categoria de sempre.
    shell.startRoute();
    await settle(tester);
    expect(find.byType(DestinationSelectionScreen), findsOneWidget);
    expect(find.byType(RoutePlanningMapScreen), findsNothing);
    await desmonta(tester);
  });
}

class _PrebuiltLoader extends BaseEspacialLoader {
  final BaseEspacialLoadResult result;
  const _PrebuiltLoader(this.result);

  @override
  Future<BaseEspacialLoadResult> loadFromAssets() async => result;

  @override
  Future<String> computeAssetsFingerprint() async => 'fp-planejar';
}

/// Reconhecedor de voz falso do planejamento.
class _PlanVoice implements VoiceInput {
  void Function(String, bool)? _onText;
  void Function()? _onDone;

  void say(String text) => _onText?.call(text, true);

  void done() {
    final d = _onDone;
    _onDone = null;
    d?.call();
  }

  @override
  Future<bool> start({
    required void Function(String text, bool isFinal) onText,
    required void Function() onDone,
    required void Function(String message) onError,
  }) async {
    _onText = onText;
    _onDone = onDone;
    return true;
  }

  @override
  Future<void> stop() async => done();
}
