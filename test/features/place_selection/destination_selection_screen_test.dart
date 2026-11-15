import 'dart:async';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/domain/catalog/crossing.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/features/place_selection/destination_selection_screen.dart';
import 'package:expogo/features/place_selection/origin_selection_screen.dart';
import 'package:expogo/features/route/recommended_route_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testes de widget da seleção de destino — usam
/// `loadDestinations`/`onSelect` injetados (dados sintéticos), nunca
/// SQLite. A resolução real de roteabilidade
/// (`PlaceCatalog.routableNodeIdOfPoi`,
/// `NavigationSessionController.selectDestination`) já é coberta em
/// `test/app/navigation_session_controller_test.dart`.
///
/// Na Fase 4.6A.1 o destino passou a levar **direto** para
/// `RecommendedRouteScreen`: a `TripSummaryScreen` saiu do fluxo.
///
/// A proteção contra "markNeedsBuild during build" migrou junto, mas ela
/// **não** é reproduzível com esta tela sozinha: `DestinationSelectionScreen`
/// não observa o controller. Quem observa em produção é a Home envolvida
/// pelo `ListenableBuilder` de `AppBootScreen`, que continua montada
/// enquanto o fluxo é empilhado. O grupo "Proteção contra notifyListeners()
/// durante build" reproduz essa montagem e comprova, com uma tela
/// deliberadamente errada, que ela detecta a regressão.
void main() {
  const expositorA = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    subtitle: 'Utilidades',
    technicalId: 'EXP001',
  );
  const expositorB = Place(
    id: 'expositor:EXP094',
    type: PlaceType.expositor,
    displayName: '5L TREVISAN',
    subtitle: 'Decoração',
    technicalId: 'EXP094',
  );
  const wcRoteavel = Place(
    id: 'wc:WC001',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 16 / Avenida K (oeste)',
    subtitle: 'FEIRA',
    technicalId: 'WC001',
  );
  const wcCatalogOnly = Place(
    id: 'wc:WC033',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 5 / Avenida J (oeste)',
    subtitle: 'PÚBLICA',
    technicalId: 'WC033',
  );
  const agua = Place(
    id: 'poi:POI003',
    type: PlaceType.poi,
    displayName: 'AGUA E CAFÉ ABCasa Fair',
    subtitle: 'FEIRA',
    technicalId: 'POI003',
  );
  const praca = Place(
    id: 'poi:POI002',
    type: PlaceType.poi,
    displayName: 'Praça de Alimentação',
    subtitle: 'FEIRA',
    technicalId: 'POI002',
  );

  testWidgets('aba Expositores: nome e categoria; nenhum código interno '
      '(EXP, P|PA) aparece', (tester) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, wcRoteavel],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Para onde você\nquer ir?'), findsOneWidget);
    expect(find.text(expositorA.displayName), findsOneWidget);
    expect(find.text('Utilidades'), findsOneWidget);
    expect(find.textContaining('EXP001'), findsNothing);
    // Banheiro fica na aba POIs, não na de expositores.
    expect(find.text(wcRoteavel.displayName), findsNothing);
    expect(find.textContaining('P|PA'), findsNothing);
  });

  const rua7ComL = Crossing(nodeId: 'X|Rua 7|Avenida L', rua: 'Rua 7', avenida: 'Avenida L');
  const rua7ComM = Crossing(nodeId: 'X|Rua 7|Avenida M', rua: 'Rua 7', avenida: 'Avenida M');
  const rua10ComL = Crossing(nodeId: 'X|Rua 10|Avenida L', rua: 'Rua 10', avenida: 'Avenida L');
  Future<Map<String, List<Crossing>>> cruzamentos() async => {
    'Rua 7': [rua7ComL, rua7ComM],
    'Rua 10': [rua10ComL],
  };

  testWidgets('abas Expositores / Ruas e Avenidas / POIs restringem a lista; '
      'ruas e avenidas em duas etapas', (tester) async {
    final controller = NavigationSessionController();
    final selecionados = <Place>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, wcRoteavel, agua],
          loadCrossings: cruzamentos,
          onSelect: (place) async => selecionados.add(place),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Expositores'), findsOneWidget);
    expect(find.text('Ruas e Avenidas'), findsOneWidget);
    expect(find.text('POIs'), findsOneWidget);
    expect(find.text(expositorA.displayName), findsOneWidget);

    // 1ª etapa: começa pela rua — as ruas, em ordem natural.
    await tester.tap(find.text('Ruas e Avenidas'));
    await tester.pumpAndSettle();
    expect(find.text(expositorA.displayName), findsNothing);
    expect(
      tester.getTopLeft(find.text('Rua 7')).dy,
      lessThan(tester.getTopLeft(find.text('Rua 10')).dy),
      reason: 'Rua 7 antes de Rua 10',
    );
    expect(find.text('2 cruzamentos'), findsOneWidget);
    expect(find.textContaining('X|'), findsNothing, reason: 'nunca o id do nó');

    // 2ª etapa: só as avenidas que cruzam a Rua 7.
    await tester.tap(find.text('Rua 7'));
    await tester.pumpAndSettle();
    expect(find.text('Com qual avenida?'), findsOneWidget);
    expect(find.text('Avenida L'), findsOneWidget);
    expect(find.text('Avenida M'), findsOneWidget);
    await tester.tap(find.text('Avenida M'));
    await tester.pumpAndSettle();
    expect(selecionados.single.technicalId, 'X|Rua 7|Avenida M');
  });

  testWidgets('começando pela avenida, a 2ª etapa traz só as ruas que a '
      'cruzam', (tester) async {
    final selecionados = <Place>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: NavigationSessionController(),
          loadDestinations: () async => [expositorA],
          loadCrossings: cruzamentos,
          initialTab: DestinationTab.ruas,
          onSelect: (place) async => selecionados.add(place),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('via-avenida')));
    await tester.pumpAndSettle();
    expect(find.text('Avenida L'), findsOneWidget);
    expect(find.text('Avenida M'), findsOneWidget);
    await tester.tap(find.text('Avenida L'));
    await tester.pumpAndSettle();
    expect(find.text('Com qual rua?'), findsOneWidget);
    expect(find.text('Rua 7'), findsOneWidget);
    expect(find.text('Rua 10'), findsOneWidget);
    await tester.tap(find.text('Rua 10'));
    await tester.pumpAndSettle();
    expect(selecionados.single.technicalId, 'X|Rua 10|Avenida L');
  });

  testWidgets('atalho de categoria: só a lista dela, sem as outras abas', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: NavigationSessionController(),
          loadDestinations: () async => [expositorA, wcRoteavel, agua],
          initialTab: DestinationTab.pois,
          showTabs: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pontos de interesse'), findsOneWidget);
    expect(find.text('Para onde você\nquer ir?'), findsNothing);
    expect(find.text('Ruas e Avenidas'), findsNothing);
    expect(find.text('POIs'), findsNothing);
    expect(find.text(agua.displayName), findsOneWidget);
    expect(find.text(expositorA.displayName), findsNothing);
  });

  testWidgets('a aba inicial pode vir do atalho da Home', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: NavigationSessionController(),
          initialTab: DestinationTab.pois,
          loadDestinations: () async => [expositorA, agua],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(agua.displayName), findsOneWidget);
    expect(find.text(expositorA.displayName), findsNothing);
  });

  testWidgets('busca textual filtra a lista carregada', (tester) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, wcRoteavel],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '3UD');
    await tester.pumpAndSettle();

    expect(find.text(expositorA.displayName), findsOneWidget);
    expect(find.text(wcRoteavel.displayName), findsNothing);
  });

  testWidgets('a busca ignora acento nos dois sentidos', (tester) async {
    final controller = NavigationSessionController();
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: controller,
          initialTab: DestinationTab.pois,
          loadDestinations: () async => [agua, praca, expositorA],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Consulta acentuada encontra o nome cadastrado sem acento...
    await tester.enterText(find.byType(TextField), 'água');
    await tester.pumpAndSettle();
    expect(find.text(agua.displayName), findsOneWidget);
    expect(find.text(expositorA.displayName), findsNothing);

    // ...e consulta sem acento encontra o nome cadastrado com acento.
    await tester.enterText(find.byType(TextField), 'praca');
    await tester.pumpAndSettle();
    expect(find.text(praca.displayName), findsOneWidget);
    expect(find.text(agua.displayName), findsNothing);
  });

  testWidgets('dois locais com o mesmo nome: cada um é selecionável '
      'individualmente, e o escolhido é o que foi tocado', (tester) async {
    // Hoje a base tem um único "AGUA E CAFÉ"; este teste usa dois POIs
    // homônimos sintéticos para provar que a tela não colapsa por nome nem
    // escolhe por conta própria se um dia houver mais de um. Nenhum POI
    // novo foi cadastrado na base.
    const primeiro = Place(
      id: 'poi:POI900',
      type: PlaceType.poi,
      displayName: 'Água e Café',
      subtitle: 'Rua 5 / Avenida A',
      technicalId: 'POI900',
    );
    const segundo = Place(
      id: 'poi:POI901',
      type: PlaceType.poi,
      displayName: 'Água e Café',
      subtitle: 'Rua 11 / Avenida K',
      technicalId: 'POI901',
    );

    final controller = _NotifyingRouteController();
    final observer = _PushCountingNavigatorObserver();
    final selecionados = <Place>[];

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: DestinationSelectionScreen(
          controller: controller,
          initialTab: DestinationTab.pois,
          loadDestinations: () async => [primeiro, segundo],
          onSelect: (place) async => selecionados.add(place),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'agua');
    await tester.pumpAndSettle();

    // Os dois aparecem, cada um com o seu contexto amigável — e sem
    // metros para "ajudar" a escolher.
    expect(find.text('Água e Café'), findsNWidgets(2));
    expect(find.text('Rua 5 / Avenida A'), findsOneWidget);
    expect(find.text('Rua 11 / Avenida K'), findsOneWidget);
    expect(find.textContaining('metros'), findsNothing);
    expect(find.textContaining(' m '), findsNothing);
    // Nada foi escolhido só por aparecer na lista.
    expect(selecionados, isEmpty);
    final pushesAntes = observer.pushed.length;

    // Toca no SEGUNDO, localizado pelo seu contexto: o nome principal é
    // ambíguo de propósito, então a única forma de acertar o item certo é
    // pela linha inteira daquele registro.
    await tester.tap(find.text('Rua 11 / Avenida K'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Exatamente uma seleção, e é a do item tocado — não a do primeiro
    // homônimo, e não uma "fusão" dos dois.
    expect(selecionados, hasLength(1));
    expect(
      selecionados.single.technicalId,
      'POI901',
      reason: 'quem sempre escolhe o primeiro homônimo falha aqui',
    );
    expect(selecionados.single.id, segundo.id);
    // E exatamente uma navegação, para a tela de rota.
    expect(observer.pushed.length - pushesAntes, 1);
    expect(find.text('Rota recomendada'), findsOneWidget);
  });

  testWidgets('sem origem escolhida (fluxo "destino primeiro" da Home), o '
      'próximo passo é "De onde você vai começar?"', (tester) async {
    final observer = _PushCountingNavigatorObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: DestinationSelectionScreen(
          controller: NavigationSessionController(),
          loadDestinations: () async => [expositorA],
          onSelect: (place) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final antes = observer.pushed.length;

    await tester.tap(find.text(expositorA.displayName));
    await tester.pumpAndSettle();

    final novas = observer.pushed.skip(antes).toList();
    expect(novas, hasLength(1));
    expect(
      novas.single.builder(tester.element(find.byType(MaterialApp))),
      isA<OriginSelectionScreen>(),
    );
    expect(find.text('De onde você vai\ncomeçar?'), findsOneWidget);
  });

  testWidgets('destino roteável: navega DIRETO para a rota recomendada, sem '
      'tela de confirmação intermediária', (tester) async {
    final controller = _NotifyingRouteController();
    final observer = _PushCountingNavigatorObserver();
    Place? selecionado;

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA],
          onSelect: (place) async => selecionado = place,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final antes = observer.pushed.length;

    await tester.tap(find.text(expositorA.displayName));
    // Pumps explícitos: a tela de rota abre no estado "calculando", cujo
    // `CircularProgressIndicator` anima indefinidamente e nunca deixaria a
    // árvore assentar.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(selecionado, expositorA);
    // Uma navegação só, e é a tela de rota — verificado pelo widget que a
    // rota constrói, não só pelo texto do cabeçalho.
    final novas = observer.pushed.skip(antes).toList();
    expect(novas, hasLength(1));
    expect(
      novas.single.builder(tester.element(find.byType(MaterialApp))),
      isA<RecommendedRouteScreen>(),
    );
    expect(find.text('Rota recomendada'), findsOneWidget);
    // Nenhuma etapa "Confirmar/Continuar" no caminho.
    expect(find.text('Confirmar'), findsNothing);
    expect(find.text('Continuar'), findsNothing);
    // O cálculo foi disparado exatamente uma vez, por entrar na tela.
    expect(controller.calculateCalls, 1);
    expect(find.textContaining('Calculando'), findsOneWidget);

    // Estado coerente ao final: o cálculo conclui e a rota aparece.
    controller.concluir();
    await tester.pump();
    expect(find.text('Siga pela Rua 1 até 3UD PLASTIC.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Proteção contra notifyListeners() durante build', () {
    // Por que a árvore destes testes tem uma "Home" observadora:
    //
    // O risco existe porque em **produção** há um observador do controller
    // que permanece montado durante todo o fluxo — `AppBootScreen` envolve
    // a Home num `ListenableBuilder`, e origem, destino e rota são
    // empilhadas em cima dela. Um `notifyListeners()` síncrono no
    // `initState` da tela de rota marca esse observador (que está fora do
    // subárvore em construção) para rebuild no meio do build, e é
    // exatamente o "setState() or markNeedsBuild() called during build".
    //
    // `DestinationSelectionScreen` **não** observa o controller. Um teste
    // só com ela não teria ninguém para sofrer a notificação e ficaria
    // verde mesmo se o pós-frame fosse removido. `_HomeObservadora`
    // reproduz o ancestral de produção, e o primeiro teste deste grupo
    // comprova que a montagem é capaz de detectar a regressão.

    testWidgets('a montagem DETECTA a regressão: disparo direto no '
        'initState quebra o build', (tester) async {
      final controller = _NotifyingRouteController();

      await tester.pumpWidget(
        _AppComHomeObservadora(
          controller: controller,
          // Versão ERRADA da tela de rota: chama `calculateRoute()` direto
          // no `initState`, sem `addPostFrameCallback`.
          abrir: (_) => _RotaSemPosFrame(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Abrir fluxo'));
      await tester.pump();

      final erro = tester.takeException();
      expect(
        erro,
        isFlutterError,
        reason:
            'sem o pós-frame, a notificação síncrona atinge o '
            'ListenableBuilder da Home no meio do build',
      );
      expect(
        erro.toString(),
        contains('markNeedsBuild'),
        reason: 'é exatamente a regressão que o pós-frame evita',
      );
    });

    testWidgets('a implementação real, na MESMA montagem e pelo fluxo real, '
        'não lança nada', (tester) async {
      final controller = _NotifyingRouteController();

      await tester.pumpWidget(
        _AppComHomeObservadora(
          controller: controller,
          abrir: (_) => DestinationSelectionScreen(
            controller: controller,
            loadDestinations: () async => [expositorA],
            onSelect: (place) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir fluxo'));
      await tester.pumpAndSettle();

      // O observador da Home está montado e mostrando o estado inicial.
      expect(
        find.text('rota: idle', skipOffstage: false),
        findsOneWidget,
        reason: 'há de fato um observador vivo para sofrer a notificação',
      );

      await tester.tap(find.text(expositorA.displayName));
      // Pumps explícitos: a tela de rota abre com um spinner infinito.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(
        tester.takeException(),
        isNull,
        reason: 'notifyListeners() síncrono não pode acontecer durante build',
      );
      expect(controller.calculateCalls, 1);
      expect(find.text('Rota recomendada'), findsOneWidget);
      // E o observador reconstruiu com o estado novo — prova de que a
      // notificação chegou nele, só num momento seguro.
      expect(
        find.text('rota: calculating', skipOffstage: false),
        findsOneWidget,
      );

      controller.concluir();
      await tester.pump();
      expect(find.text('rota: ready', skipOffstage: false), findsOneWidget);
    });
  });

  testWidgets(
    'POI catalog-only: mensagem amigável, sem detalhe técnico, sem avançar',
    (tester) async {
      final controller = NavigationSessionController();
      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: controller,
            initialTab: DestinationTab.pois,
            loadDestinations: () async => [wcCatalogOnly],
            onSelect: (place) async => throw PlaceNotRoutableException(place),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(wcCatalogOnly.displayName));
      await tester.pumpAndSettle();

      expect(
        find.text('Este local ainda não está disponível para navegação.'),
        findsOneWidget,
      );
      // Não avançou para a rota.
      expect(find.text('Rota recomendada'), findsNothing);
      // Nenhum motivo técnico exposto ao usuário.
      expect(find.textContaining(wcCatalogOnly.technicalId), findsNothing);
      expect(find.textContaining('PlaceNotRoutableException'), findsNothing);
    },
  );

  testWidgets(
    'erro ao carregar destinos: mensagem amigável com "Tentar novamente", '
    'sem spinner infinito e sem expor a exceção técnica',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: NavigationSessionController(),
            loadDestinations: () async =>
                throw StateError('falha simulada de leitura'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.textContaining('falha simulada'), findsNothing);
      expect(find.text('Não foi possível carregar as opções.'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
    },
  );

  testWidgets('"Tentar novamente" reexecuta o carregamento real — sucesso após '
      'falha mostra a lista', (tester) async {
    var chamadas = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DestinationSelectionScreen(
          controller: NavigationSessionController(),
          loadDestinations: () async {
            chamadas++;
            if (chamadas == 1) {
              throw StateError('falha simulada de leitura');
            }
            return [expositorA];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tentar novamente'), findsOneWidget);

    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(chamadas, 2);
    expect(find.text('Tentar novamente'), findsNothing);
    expect(find.text(expositorA.displayName), findsOneWidget);
  });

  testWidgets(
    'erro inesperado (não PlaceNotRoutableException) durante a seleção: '
    'mensagem genérica, sem detalhe técnico, sem avançar',
    (tester) async {
      final controller = NavigationSessionController();
      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: controller,
            initialTab: DestinationTab.pois,
            loadDestinations: () async => [wcRoteavel],
            onSelect: (place) async =>
                throw StateError('falha inesperada de resolução'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(wcRoteavel.displayName));
      await tester.pumpAndSettle();

      expect(
        find.text('Não foi possível selecionar este destino. Tente novamente.'),
        findsOneWidget,
      );
      expect(find.text('Rota recomendada'), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.textContaining('falha inesperada'), findsNothing);
    },
  );

  testWidgets('seleção concorrente: a trava interna (_selecting) bloqueia a '
      'reentrância, não só o onTap desabilitado após rebuild; exatamente um '
      'push de rota ocorre', (tester) async {
    final controller = _NotifyingRouteController();
    final completer = Completer<void>();
    var chamadas = 0;
    Place? selecionadoNaChamada;
    final observer = _PushCountingNavigatorObserver();

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: DestinationSelectionScreen(
          controller: controller,
          loadDestinations: () async => [expositorA, expositorB],
          onSelect: (place) async {
            chamadas++;
            selecionadoNaChamada = place;
            await completer.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pushesAntes = observer.pushed.length;

    // Primeiro toque: inicia a seleção e fica pendente (o `Completer`
    // controla deterministicamente quando ela termina — sem
    // `Future.delayed` arbitrário).
    await tester.tap(find.text(expositorA.displayName));

    // Segundo toque IMEDIATAMENTE em seguida — sem `pump()` entre os
    // dois. A árvore de widgets ainda não foi reconstruída neste ponto
    // (rebuild só acontece num frame, disparado por `pump`), então o
    // cartão de `expositorB` continua com o `onTap` do build
    // anterior (não `null`). Este toque chega de fato a chamar
    // `_select` de novo e é a trava interna `if (_selecting) return`
    // — não a desabilitação visual, que ainda nem foi aplicada — quem
    // precisa impedir uma segunda chamada a `onSelect`.
    await tester.tap(find.text(expositorB.displayName));

    expect(
      chamadas,
      1,
      reason:
          'a trava interna deveria ter bloqueado a reentrância mesmo '
          'com o onTap ainda não desabilitado pelo rebuild',
    );
    expect(selecionadoNaChamada, expositorA);

    // Só agora um pump, para refletir visualmente o estado
    // "selecionando" (a desabilitação e o indicador de progresso).
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    // Conclui a primeira (e única) operação pendente.
    completer.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(chamadas, 1);
    expect(find.text('Rota recomendada'), findsOneWidget);
    // Prova objetiva de exatamente UMA navegação — um
    // `find.text('Rota recomendada')` sozinho não distinguiria duas rotas
    // empilhadas (a de cima cobriria a de baixo de qualquer forma).
    expect(observer.pushed.length - pushesAntes, 1);
    expect(controller.calculateCalls, 1);
  });

  testWidgets(
    'abandonar a tela antes da conclusão da seleção não causa navegação '
    'tardia',
    (tester) async {
      final controller = NavigationSessionController();
      final completer = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: DestinationSelectionScreen(
            controller: controller,
            loadDestinations: () async => [expositorA],
            onSelect: (place) async => completer.future,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(expositorA.displayName));
      await tester.pump();

      // Abandona a tela (equivalente a voltar/trocar de rota) enquanto a
      // seleção ainda está pendente — desmonta `DestinationSelectionScreen`.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Outra tela'))),
      );
      await tester.pumpAndSettle();

      // Só agora a operação pendente conclui — depois que a tela que a
      // originou já não existe mais.
      completer.complete();
      await tester.pumpAndSettle();

      // Nenhuma navegação tardia para a rota.
      expect(find.text('Rota recomendada'), findsNothing);
    },
  );
}

/// Conta e guarda as rotas empurradas — prova objetiva de "exatamente uma
/// navegação, e foi para esta tela", que `find.text(...)` sozinho não
/// garante (uma segunda rota empilhada por cima também deixaria o texto da
/// primeira "encontrável" na árvore).
class _PushCountingNavigatorObserver extends NavigatorObserver {
  final List<MaterialPageRoute<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute) pushed.add(route);
    super.didPush(route, previousRoute);
  }
}

/// Reproduz o contrato assíncrono real de `calculateRoute`: estado +
/// `notifyListeners()` síncronos antes do primeiro `await`, conclusão
/// controlada por `Completer` — sem SQLite e sem roteamento.
///
/// É isso que reproduz o risco de "markNeedsBuild during build" na
/// transição, já que a tela de destino continua montada observando o mesmo
/// controller quando a de rota dispara o cálculo.
class _NotifyingRouteController extends NavigationSessionController {
  int calculateCalls = 0;

  /// Origem já escolhida (o fluxo começou pela origem, ou a origem está
  /// sendo trocada): escolher o destino leva direto à rota recomendada.
  @override
  Place? get origin => const Place(
    id: 'referencia:P|PA0001',
    type: PlaceType.referencePoint,
    displayName: 'ZEEK',
    technicalId: 'P|PA0001',
  );
  RouteRequestStatus _status = RouteRequestStatus.idle;
  RecommendedRouteFound? _result;
  final Completer<void> _gate = Completer<void>();

  @override
  RouteRequestStatus get routeStatus => _status;

  @override
  RecommendedRouteFound? get route => _result;

  @override
  Future<void> calculateRoute() async {
    calculateCalls++;
    _status = RouteRequestStatus.calculating;
    notifyListeners();

    await _gate.future;

    _status = RouteRequestStatus.ready;
    _result = _fakeRoute();
    notifyListeners();
  }

  /// Libera a conclusão do cálculo, de forma determinística.
  void concluir() => _gate.complete();

  static RecommendedRouteFound _fakeRoute() {
    const noOrigem = GraphNode(
      id: 'O',
      name: 'O',
      x: 0,
      y: 0,
      type: GraphNodeType.crossing,
    );
    const noDestino = GraphNode(
      id: 'D',
      name: 'D',
      x: 10,
      y: 0,
      type: GraphNodeType.exhibitorAccess,
    );
    const aresta = GraphEdge(
      nodeAId: 'O',
      nodeBId: 'D',
      weight: 10,
      type: GraphEdgeType.corridor,
      via: 'Rua 1',
      direction: GraphEdgeDirection.bidirectional,
    );

    return const RecommendedRouteFound(
      origin: Place(
        id: 'referencia:P|PA0883',
        type: PlaceType.referencePoint,
        displayName: 'ZEEK',
        subtitle: 'Avenida Q',
        technicalId: 'P|PA0883',
      ),
      destination: Place(
        id: 'expositor:EXP001',
        type: PlaceType.expositor,
        displayName: '3UD PLASTIC',
        subtitle: 'Utilidades',
        technicalId: 'EXP001',
      ),
      plan: RoutePlanFound(
        path: [noOrigem, noDestino],
        edges: [aresta],
        totalWeight: 10,
        viaChanges: 0,
        destinationNodeId: 'D',
        dminWeight: 10,
        weightLimit: 10.2,
      ),
      instructions: RouteInstructions(instructions: [], checkpoints: []),
      instructionTexts: ['Siga pela Rua 1 até 3UD PLASTIC.'],
    );
  }
}

/// Reproduz a montagem de produção: uma Home que **observa o controller**
/// e permanece montada enquanto as telas do fluxo são empilhadas sobre
/// ela — igual a `AppBootScreen`, que envolve a Home num
/// `ListenableBuilder`.
///
/// É essa presença que torna a regressão de "markNeedsBuild during build"
/// reproduzível: o observador fica fora da subárvore que está sendo
/// construída quando a tela de rota é montada.
class _AppComHomeObservadora extends StatelessWidget {
  final NavigationSessionController controller;

  /// A tela de fluxo aberta pelo botão da Home.
  final WidgetBuilder abrir;

  const _AppComHomeObservadora({required this.controller, required this.abrir});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: _HomeObservadora(controller: controller, abrir: abrir),
    );
  }
}

class _HomeObservadora extends StatelessWidget {
  final NavigationSessionController controller;
  final WidgetBuilder abrir;

  const _HomeObservadora({required this.controller, required this.abrir});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Torna visível que este observador reconstrói de fato.
              Text('rota: ${controller.routeStatus.name}'),
              ElevatedButton(
                onPressed: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute(builder: abrir)),
                child: const Text('Abrir fluxo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A versão **errada** da tela de rota: dispara `calculateRoute()`
/// diretamente no `initState`, sem `addPostFrameCallback`.
///
/// Existe só para comprovar que a montagem dos testes acima detecta a
/// regressão. A tela de produção (`RecommendedRouteScreen`) não foi
/// alterada.
class _RotaSemPosFrame extends StatefulWidget {
  final NavigationSessionController controller;

  const _RotaSemPosFrame({required this.controller});

  @override
  State<_RotaSemPosFrame> createState() => _RotaSemPosFrameState();
}

class _RotaSemPosFrameState extends State<_RotaSemPosFrame> {
  @override
  void initState() {
    super.initState();
    widget.controller.calculateRoute();
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('Rota sem pós-frame')));
}
