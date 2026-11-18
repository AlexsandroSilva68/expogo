import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/instructions/route_checkpoint.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_reference.dart';
import 'package:expogo/domain/instructions/stand_side.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/features/route/checkpoint_navigation_screen.dart';
import 'package:expogo/features/route/instruction_voice.dart';
import 'package:expogo/features/route/recommended_route_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fluxo visível da Fase 4.5, refinado na 4.6A.1: rota recomendada ->
/// iniciar navegação -> etapa atual -> confirmar -> chegada -> finalizar.
///
/// Usa um controller de teste com a rota já pronta (sem SQLite e sem
/// roteamento), mas com a **sessão real** (`CheckpointSession`) e os
/// métodos reais de confirmação e de encerramento do controller — a
/// progressão testada aqui é a de produção.
void main() {
  const origem = Place(
    id: 'referencia:P|PA0001',
    type: PlaceType.referencePoint,
    displayName: 'ZEEK',
    subtitle: 'Avenida Q',
    technicalId: 'P|PA0001',
  );
  const destino = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    technicalId: 'EXP001',
  );

  GraphNode no(String id) =>
      GraphNode(id: id, name: id, x: 0, y: 0, type: GraphNodeType.crossing);

  /// Cruzamento com os campos estruturados preenchidos, como os 165 da
  /// base real. É deles que sai o nome exibido ao visitante.
  GraphNode cruzamento(String id, String rua, String avenida) => GraphNode(
    id: id,
    // Nome técnico propositalmente diferente do par rua/avenida: se a tela
    // usasse o rótulo, este teste acusaria.
    name: 'rotulo tecnico $id',
    x: 0,
    y: 0,
    type: GraphNodeType.crossing,
    rua: rua,
    avenida: avenida,
  );

  /// Rota com dois trechos: 2 instruções e 3 checkpoints, como o gerador da
  /// Fase 3 produz.
  RecommendedRouteFound rotaDeDuasEtapas({bool comViasCadastradas = true}) {
    final nodes = [
      no('N0'),
      comViasCadastradas ? cruzamento('N1', 'Rua 9', 'Avenida L') : no('N1'),
      no('N2'),
    ];
    final edges = [
      GraphEdge(
        nodeAId: 'N0',
        nodeBId: 'N1',
        weight: 10,
        type: GraphEdgeType.corridor,
        via: 'Avenida K',
        direction: GraphEdgeDirection.bidirectional,
      ),
      GraphEdge(
        nodeAId: 'N1',
        nodeBId: 'N2',
        weight: 10,
        type: GraphEdgeType.corridor,
        via: 'Rua 9',
        direction: GraphEdgeDirection.bidirectional,
      ),
    ];

    return RecommendedRouteFound(
      origin: origem,
      destination: destino,
      plan: RoutePlanFound(
        path: nodes,
        edges: edges,
        totalWeight: 20,
        viaChanges: 1,
        destinationNodeId: 'N2',
        dminWeight: 20,
        weightLimit: 20.4,
      ),
      instructions: RouteInstructions(
        instructions: [
          RouteInstruction(
            index: 0,
            kind: RouteInstructionKind.departure,
            direction: null,
            via: 'Avenida K',
            decisionNode: nodes[0],
            segmentEdges: [edges[0]],
            endsAtDestination: false,
            destinationNode: null,
          ),
          RouteInstruction(
            index: 1,
            kind: RouteInstructionKind.turnRight,
            direction: null,
            via: 'Rua 9',
            decisionNode: nodes[1],
            segmentEdges: [edges[1]],
            endsAtDestination: true,
            destinationNode: nodes[2],
          ),
        ],
        checkpoints: [
          RouteCheckpoint(
            index: 0,
            kind: RouteCheckpointKind.origin,
            node: nodes[0],
            nextVia: 'Avenida K',
            instructionIndex: 0,
          ),
          RouteCheckpoint(
            index: 1,
            kind: RouteCheckpointKind.viaChange,
            node: nodes[1],
            nextVia: 'Rua 9',
            instructionIndex: 1,
          ),
          RouteCheckpoint(
            index: 2,
            kind: RouteCheckpointKind.arrival,
            node: nodes[2],
            nextVia: null,
            instructionIndex: null,
          ),
        ],
      ),
      instructionTexts: const [
        'Siga pela Avenida K até o próximo cruzamento.',
        'Vire à direita na Rua 9 e siga até 3UD PLASTIC.',
      ],
    );
  }

  testWidgets(
    'da rota recomendada até a chegada: iniciar, confirmar cada etapa e '
    'não passar do fim',
    (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());

      await tester.pumpWidget(
        MaterialApp(
          home: RecommendedRouteScreen(
            controller: controller,
            autoCalculate: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Inicia a navegação a partir da rota já calculada.
      await tester.tap(find.text('Iniciar navegação'));
      await tester.pumpAndSettle();

      expect(find.text('Próximo checkpoint'), findsOneWidget);
      expect(find.text('Etapa 1 de 2'), findsOneWidget);
      expect(
        find.text('Siga pela Avenida K até o próximo cruzamento.'),
        findsOneWidget,
      );
      expect(find.text('Cheguei aqui'), findsOneWidget);
      // Posição lógica inicial é a origem: nada confirmado ainda.
      expect(controller.checkpointSession!.confirmedSteps, 0);
      expect(
        controller.checkpointSession!.logicalPosition.kind,
        RouteCheckpointKind.origin,
      );

      // Confirma a primeira etapa.
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();

      expect(find.text('Etapa 2 de 2'), findsOneWidget);
      expect(
        find.text('Vire à direita na Rua 9 e siga até 3UD PLASTIC.'),
        findsOneWidget,
      );
      expect(controller.checkpointSession!.confirmedSteps, 1);

      // Confirma a última: chegada.
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();

      expect(find.text('Você chegou a'), findsOneWidget);
      expect(find.text('3UD PLASTIC'), findsOneWidget);
      // Só o nome: o código interno do stand não aparece (F5.2).
      expect(find.textContaining('EXP001'), findsNothing);
      expect(find.text('Cheguei aqui'), findsNothing);
      expect(find.text('Etapa 2 de 2'), findsNothing);
      expect(controller.checkpointSession!.hasArrived, isTrue);
      // Encerramento explícito, nova rota — e correção ainda possível.
      expect(find.text('Finalizar rota'), findsOneWidget);
      expect(find.text('Nova rota'), findsOneWidget);
      expect(find.text('Voltar uma etapa'), findsOneWidget);
      // Nenhum id de nó e nenhuma distância física na tela.
      expect(find.textContaining('N2'), findsNothing);
      expect(find.textContaining('metros'), findsNothing);
      expect(find.textContaining('minutos'), findsNothing);
    },
  );

  testWidgets(
    'dois toques rápidos em "Cheguei aqui" avançam apenas uma etapa',
    (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();

      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Etapa 1 de 2'), findsOneWidget);

      // Sem `pump()` entre os toques: a árvore ainda não foi reconstruída,
      // então o segundo toque usa o botão que aponta para o checkpoint já
      // confirmado — e o controller o ignora.
      await tester.tap(find.text('Cheguei aqui'));
      await tester.tap(find.text('Cheguei aqui'));

      expect(
        controller.checkpointSession!.confirmedSteps,
        1,
        reason: 'o segundo toque não pode pular uma etapa',
      );

      await tester.pumpAndSettle();
      expect(find.text('Etapa 2 de 2'), findsOneWidget);
    },
  );

  testWidgets('voltar uma etapa desfaz a confirmação', (tester) async {
    final controller = _RouteReadyController(rotaDeDuasEtapas());
    controller.startNavigation();

    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    // Na origem não há o que voltar.
    expect(find.text('Voltar uma etapa'), findsNothing);

    await tester.tap(find.text('Cheguei aqui'));
    await tester.pumpAndSettle();
    expect(find.text('Etapa 2 de 2'), findsOneWidget);

    await tester.tap(find.text('Voltar uma etapa'));
    await tester.pumpAndSettle();

    expect(find.text('Etapa 1 de 2'), findsOneWidget);
    expect(controller.checkpointSession!.confirmedSteps, 0);
    expect(find.text('Voltar uma etapa'), findsNothing);
  });

  testWidgets('rota de custo zero não oferece etapa para confirmar', (
    tester,
  ) async {
    final semDeslocamento = RecommendedRouteFound(
      origin: origem,
      destination: destino,
      plan: RoutePlanFound(
        path: [no('N0')],
        edges: const [],
        totalWeight: 0,
        viaChanges: 0,
        destinationNodeId: 'N0',
        dminWeight: 0,
        weightLimit: 0,
      ),
      instructions: RouteInstructions(
        instructions: const [],
        checkpoints: [
          RouteCheckpoint(
            index: 0,
            kind: RouteCheckpointKind.arrival,
            node: no('N0'),
            nextVia: null,
            instructionIndex: null,
          ),
        ],
      ),
      instructionTexts: const [],
    );
    final controller = _RouteReadyController(semDeslocamento);
    controller.startNavigation();

    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Você chegou a'), findsOneWidget);
    expect(find.text('Cheguei aqui'), findsNothing);
    expect(find.textContaining(' de '), findsNothing);
    // Já chegou sem andar: não há confirmação a desfazer.
    expect(find.text('Voltar uma etapa'), findsNothing);
    // Mas ainda é preciso encerrar a viagem explicitamente.
    expect(find.text('Finalizar rota'), findsOneWidget);
  });

  // --------------------------------------------------------------------
  // Fase 4.6A.1 — progresso visual, semântica das setas e finalização
  // --------------------------------------------------------------------

  /// Fração mostrada pela barra de progresso.
  double? progresso(WidgetTester tester) => tester
      .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
      .value;

  testWidgets('o progresso visual acompanha confirmedSteps — e nada mais', (
    tester,
  ) async {
    final controller = _RouteReadyController(rotaDeDuasEtapas());
    controller.startNavigation();

    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(progresso(tester), 0, reason: 'nada confirmado');
    expect(find.text('2 etapas restantes'), findsOneWidget);

    await tester.tap(find.text('Cheguei aqui'));
    await tester.pumpAndSettle();
    expect(progresso(tester), 0.5, reason: 'uma de duas etapas confirmada');
    expect(find.text('1 etapa restante'), findsOneWidget);
    expect(controller.checkpointSession!.confirmedSteps, 1);

    // Voltar uma etapa também desfaz o progresso visual.
    await tester.tap(find.text('Voltar uma etapa'));
    await tester.pumpAndSettle();
    expect(progresso(tester), 0);

    // E o progresso nunca afirma distância, tempo nem percentual.
    expect(find.textContaining('%'), findsNothing);
    expect(find.textContaining('metros'), findsNothing);
    expect(find.textContaining(' km'), findsNothing);
    expect(find.textContaining(' m '), findsNothing);
  });

  testWidgets('esquerda/direita vêm da semântica estrutural da instrução, '
      'não do texto', (tester) async {
    // A tabela é a ligação direta entre `RouteInstructionKind` e o glifo.
    expect(
      ManeuverIcon.iconOf(RouteInstructionKind.turnLeft),
      Icons.turn_left_rounded,
    );
    expect(
      ManeuverIcon.iconOf(RouteInstructionKind.turnRight),
      Icons.turn_right_rounded,
    );
    // Partida e continuação usam representação neutra: o app não sabe para
    // onde o aparelho aponta, então não afirma uma direção absoluta.
    expect(
      ManeuverIcon.iconOf(RouteInstructionKind.departure),
      Icons.signpost_rounded,
    );
    expect(
      ManeuverIcon.iconOf(RouteInstructionKind.continueAhead),
      Icons.signpost_rounded,
    );
    // Nenhuma seta de orientação absoluta para nenhum tipo de instrução.
    for (final kind in RouteInstructionKind.values) {
      expect(ManeuverIcon.iconOf(kind), isNot(Icons.arrow_upward_rounded));
      expect(ManeuverIcon.iconOf(kind), isNot(Icons.navigation_rounded));
    }

    // E a tela usa essa tabela: a rota começa em `departure`, e a segunda
    // etapa é `turnRight` — sem que nada leia o texto da instrução.
    final controller = _RouteReadyController(rotaDeDuasEtapas());
    controller.startNavigation();

    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.signpost_rounded), findsOneWidget);
    expect(find.byIcon(Icons.turn_right_rounded), findsNothing);

    await tester.tap(find.text('Cheguei aqui'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.turn_right_rounded), findsOneWidget);
    expect(find.byIcon(Icons.turn_left_rounded), findsNothing);
  });

  testWidgets('"Voltar uma etapa" continua possível depois da chegada, antes '
      'de finalizar', (tester) async {
    final controller = _RouteReadyController(rotaDeDuasEtapas());
    controller.startNavigation();

    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cheguei aqui'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cheguei aqui'));
    await tester.pumpAndSettle();
    expect(find.text('Você chegou a'), findsOneWidget);

    // Confirmação acidental na chegada: dá para voltar.
    await tester.tap(find.text('Voltar uma etapa'));
    await tester.pumpAndSettle();

    expect(find.text('Etapa 2 de 2'), findsOneWidget);
    expect(find.text('Você chegou a'), findsNothing);
    expect(find.text('Finalizar rota'), findsNothing);
    expect(controller.checkpointSession!.confirmedSteps, 1);
  });

  testWidgets('"Finalizar navegação" limpa o estado da viagem e só então '
      'volta à Home', (tester) async {
    final controller = _RouteReadyController(rotaDeDuasEtapas());
    controller.startNavigation();
    var voltouParaHome = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: CheckpointNavigationScreen(
          controller: controller,
          onFinished: (_) => voltouParaHome++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    while (!controller.checkpointSession!.hasArrived) {
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Finalizar rota'));
    await tester.pumpAndSettle();

    // O estado foi limpo pelo controller — não só a pilha de navegação.
    expect(controller.finishCalls, 1);
    expect(controller.checkpointSession, isNull);
    expect(controller.origin, isNull);
    expect(controller.destination, isNull);
    // E o retorno à Home aconteceu uma vez.
    expect(voltouParaHome, 1);
  });

  testWidgets('finalizar de verdade remove as telas da viagem da pilha', (
    tester,
  ) async {
    final controller = _RouteReadyController(rotaDeDuasEtapas());
    controller.startNavigation();

    // Home como raiz, com a tela de navegação empilhada em cima — o mesmo
    // arranjo de produção (`AppBootScreen` monta a Home na raiz).
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        CheckpointNavigationScreen(controller: controller),
                  ),
                ),
                child: const Text('Home de teste'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home de teste'));
    await tester.pumpAndSettle();
    expect(find.text('Próximo checkpoint'), findsOneWidget);

    while (!controller.checkpointSession!.hasArrived) {
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Finalizar rota'));
    await tester.pumpAndSettle();

    // Voltou à raiz, e a tela de navegação saiu da pilha.
    expect(find.text('Home de teste'), findsOneWidget);
    expect(find.text('Próximo checkpoint'), findsNothing);
    expect(controller.checkpointSession, isNull);
  });

  // --------------------------------------------------------------------
  // Correção pós-teste físico — o alvo da confirmação fica visível
  // --------------------------------------------------------------------

  group('O que o "Cheguei aqui" confirma', () {
    test('o rótulo do alvo usa os campos estruturados, não o rótulo do nó', () {
      // Prova direta da regra, sem widget: um cruzamento cujo `name` mente
      // continua sendo nomeado pela `rua`/`avenida`.
      const mentiroso = GraphNode(
        id: 'X|mentiroso',
        name: 'Rua 99 × Avenida Z',
        x: 0,
        y: 0,
        type: GraphNodeType.crossing,
        rua: 'Rua 9',
        avenida: 'Avenida L',
      );
      expect(CrossingReference.of(mentiroso)!.fullName, 'Rua 9 × Avenida L');
    });

    testWidgets('a etapa intermediária nomeia o cruzamento em que a etapa '
        'termina', (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();

      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rua 9 / Avenida L'), findsOneWidget);
      // E o id técnico continua fora da tela.
      expect(find.textContaining('X|'), findsNothing);
    });

    testWidgets('na última etapa, o alvo da confirmação é o próprio destino', (
      tester,
    ) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();

      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();

      expect(find.text('3UD PLASTIC'), findsOneWidget);
    });

    testWidgets('sem via cadastrada no nó, nenhum nome é inventado', (
      tester,
    ) async {
      final controller = _RouteReadyController(
        rotaDeDuasEtapas(comViasCadastradas: false),
      );
      controller.startNavigation();

      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ponto indicado na instrução'), findsOneWidget);
      expect(find.textContaining('×'), findsNothing);
      expect(find.textContaining('N1'), findsNothing);
    });

    testWidgets('o rótulo e o botão falam do MESMO checkpoint — a '
        'autorização por identidade continua valendo', (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();
      final pendenteAntes = controller.checkpointSession!.pendingCheckpoint!;

      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      // O nome exibido é o do checkpoint pendente...
      expect(find.text('Rua 9 / Avenida L'), findsOneWidget);
      // ...e tocar no botão confirma exatamente aquela instância (se a
      // tela tivesse recriado um checkpoint para exibir, `identical`
      // falharia e a sessão não avançaria).
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();

      expect(controller.checkpointSession!.confirmedSteps, 1);
      expect(
        identical(pendenteAntes, controller.checkpointSession!.checkpoints[1]),
        isTrue,
      );
    });
  });

  group('Prévia e navegação mostram a MESMA instrução', () {
    testWidgets('o texto da etapa ativa é o mesmo texto listado na prévia', (
      tester,
    ) async {
      final rota = rotaDeDuasEtapas();
      final controller = _RouteReadyController(rota);

      // Prévia.
      await tester.pumpWidget(
        MaterialApp(
          home: RecommendedRouteScreen(
            controller: controller,
            autoCalculate: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final texto in rota.instructionTexts) {
        expect(find.text(texto), findsOneWidget);
      }

      // Navegação: a etapa ativa é a primeira frase, sem nenhuma redação
      // própria da tela.
      await tester.tap(find.text('Iniciar navegação'));
      await tester.pumpAndSettle();
      expect(find.text(rota.instructionTexts.first), findsOneWidget);

      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
      expect(find.text(rota.instructionTexts[1]), findsOneWidget);
    });
  });

  group('Voz e chegada (referência visual)', () {
    testWidgets('tocar no texto da instrução lê de novo, mesmo com a voz '
        'automática desligada', (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();
      final voz = _FakeVoice();
      await tester.pumpWidget(
        MaterialApp(
          home: CheckpointNavigationScreen(controller: controller, voice: voz),
        ),
      );
      await tester.pumpAndSettle();
      expect(voz.falas, isEmpty);
      await tester.tap(find.byKey(const Key('navigation-repeat')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('navigation-repeat')));
      await tester.pump();
      expect(voz.falas, [
        'Siga pela Avenida K até o próximo cruzamento.',
        'Siga pela Avenida K até o próximo cruzamento.',
      ]);
    });

    testWidgets('o ícone de som lê em voz alta exatamente a instrução da '
        'tela — e a próxima depois de confirmar', (tester) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();
      final voz = _FakeVoice();

      await tester.pumpWidget(
        MaterialApp(
          home: CheckpointNavigationScreen(controller: controller, voice: voz),
        ),
      );
      await tester.pumpAndSettle();
      expect(voz.falas, isEmpty, reason: 'a voz começa desligada');

      await tester.tap(find.byKey(const Key('navigation-voice')));
      await tester.pumpAndSettle();
      expect(voz.falas, ['Siga pela Avenida K até o próximo cruzamento.']);

      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
      expect(voz.falas.last, 'Vire à direita na Rua 9 e siga até 3UD PLASTIC.');

      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
      expect(voz.falas.last, 'Você chegou a 3UD PLASTIC.');
      // Nenhuma distância nem tempo na fala.
      expect(
        voz.falas.where((f) => f.contains('metro') || f.contains('min')),
        isEmpty,
      );

      // Desligar para a fala.
      await tester.tap(find.text('Voltar uma etapa'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('navigation-voice')));
      await tester.pumpAndSettle();
      expect(voz.paradas, greaterThan(0));
    });

    testWidgets('a chegada repete o lado do stand que a frase final afirma', (
      tester,
    ) async {
      final base = rotaDeDuasEtapas();
      final comLado = RecommendedRouteFound(
        origin: base.origin,
        destination: base.destination,
        plan: base.plan,
        instructions: base.instructions,
        instructionTexts: base.instructionTexts,
        arrivalStandSide: StandSide.left,
      );
      final controller = _RouteReadyController(comLado);
      controller.startNavigation();
      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();

      expect(find.text('O stand fica à sua esquerda.'), findsOneWidget);
      // Sem catálogo carregado, não há detalhes reais a abrir: o botão
      // não aparece (nenhum botão sem função).
      expect(find.text('Ver detalhes do expositor'), findsNothing);
    });

    testWidgets('sem lado comprovado, a chegada não afirma lado nenhum', (
      tester,
    ) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();
      await tester.pumpWidget(
        MaterialApp(home: CheckpointNavigationScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cheguei aqui'));
      await tester.pumpAndSettle();
      expect(find.textContaining('O stand fica'), findsNothing);
    });

    testWidgets('o "×" pede confirmação antes de encerrar a navegação', (
      tester,
    ) async {
      final controller = _RouteReadyController(rotaDeDuasEtapas());
      controller.startNavigation();
      final voltou = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CheckpointNavigationScreen(
            controller: controller,
            onFinished: (_) => voltou.add(true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('navigation-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(controller.finishCalls, 0, reason: 'cancelar não encerra');

      await tester.tap(find.byKey(const Key('navigation-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Encerrar'));
      await tester.pumpAndSettle();
      expect(controller.finishCalls, 1);
      expect(voltou, [true]);
    });
  });
}

/// Voz de teste: registra o que seria falado.
class _FakeVoice implements InstructionVoice {
  final List<String> falas = [];
  int paradas = 0;

  @override
  Future<void> speak(String text) async => falas.add(text);

  @override
  Future<void> stop() async => paradas++;
}

/// Controller de teste que só **fornece uma rota pronta** sem banco.
///
/// `startNavigation`, `confirmCheckpoint`, `goBackOneCheckpoint`,
/// `checkpointSession` e `finishNavigation` usam o comportamento real: a
/// progressão e o encerramento exercitados por estes testes são os de
/// produção. O único acréscimo é a contagem de finalizações e o fato de a
/// rota deixar de ser oferecida depois do encerramento — que é o que o
/// controller real faz ao limpar `_route`.
class _RouteReadyController extends NavigationSessionController {
  final RecommendedRouteFound _ready;

  _RouteReadyController(this._ready);

  int finishCalls = 0;
  bool _finished = false;

  @override
  RouteRequestStatus get routeStatus =>
      _finished ? RouteRequestStatus.idle : RouteRequestStatus.ready;

  @override
  RecommendedRouteFound? get route => _finished ? null : _ready;

  @override
  void finishNavigation() {
    finishCalls++;
    _finished = true;
    super.finishNavigation();
  }
}
