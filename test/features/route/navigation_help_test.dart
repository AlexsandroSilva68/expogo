import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/recommended_route.dart';
import 'package:expogo/app/route_request_status.dart';
import 'package:expogo/data/voice/voice_input.dart';
import 'package:expogo/domain/catalog/crossing.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_checkpoint.dart';
import 'package:expogo/domain/instructions/route_instruction.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/routing/blocked_passage.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:expogo/features/route/checkpoint_navigation_screen.dart';
import 'package:expogo/features/route/navigation_help.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Preciso de ajuda" na navegação: botão à vista, as duas situações
/// (errei o caminho, caminho bloqueado) e a confirmação do bloqueio.
void main() {
  GraphNode cruz(String id, String rua, String avenida) => GraphNode(
        id: id,
        name: id,
        x: 0,
        y: 0,
        type: GraphNodeType.crossing,
        rua: rua,
        avenida: avenida,
      );

  GraphEdge corr(String id, String a, String b, String via) => GraphEdge(
        id: id,
        nodeAId: a,
        nodeBId: b,
        weight: 10,
        type: GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      );

  // Avenida K: N0 ── N1 ;  Rua 9: N1 ── N2 ── N3
  final nodes = [
    cruz('N0', 'Rua 8', 'Avenida K'),
    cruz('N1', 'Rua 9', 'Avenida K'),
    cruz('N2', 'Rua 9', 'Avenida L'),
    cruz('N3', 'Rua 9', 'Avenida M'),
  ];
  final edges = [
    corr('E1', 'N0', 'N1', 'Avenida K'),
    corr('E2', 'N1', 'N2', 'Rua 9'),
    corr('E3', 'N2', 'N3', 'Rua 9'),
  ];
  final graph = NavigableGraph(nodes: nodes, edges: edges);

  RecommendedRouteFound rota() => RecommendedRouteFound(
        origin: const Place(
          id: 'cruzamento:N0',
          type: PlaceType.crossing,
          displayName: 'Rua 8 × Avenida K',
          technicalId: 'N0',
        ),
        destination: const Place(
          id: 'expositor:EXP001',
          type: PlaceType.expositor,
          displayName: '3UD PLASTIC',
          technicalId: 'EXP001',
        ),
        plan: RoutePlanFound(
          path: [nodes[0], nodes[1], nodes[2]],
          edges: [edges[0], edges[1]],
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

  Future<_Controller> navegando(WidgetTester tester,
      {List<BlockedPassage> passages = const []}) async {
    final c = _Controller(rota(), graph, passages);
    c.startNavigation();
    await tester.pumpWidget(
      MaterialApp(home: CheckpointNavigationScreen(controller: c, mapPlan: null)),
    );
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets('"Preciso de ajuda" fica à vista e abre as duas situações',
      (tester) async {
    await navegando(tester);
    expect(find.text('Preciso de ajuda'), findsOneWidget);

    await tester.tap(find.byKey(const Key('navigation-help')));
    await tester.pumpAndSettle();
    expect(find.text('Como podemos ajudar?'), findsOneWidget);
    expect(find.text('Errei o caminho'), findsOneWidget);
    expect(find.text('O caminho está bloqueado'), findsOneWidget);
    // Sem bloqueio em vigor, não há o que desfazer.
    expect(find.byKey(const Key('ajuda-desfazer')), findsNothing);
  });

  testWidgets('os "⋯" ficam só com alterar destino e encerrar', (tester) async {
    await navegando(tester);
    await tester.tap(find.byKey(const Key('navigation-more')));
    await tester.pumpAndSettle();
    expect(find.text('Alterar destino'), findsOneWidget);
    expect(find.text('Encerrar navegação'), findsOneWidget);
    expect(find.text('Corrigir minha localização'), findsNothing);
    expect(find.text('Informar corredor bloqueado'), findsNothing);
  });

  testWidgets('bloqueio em vigor aparece no painel e pode ser desfeito',
      (tester) async {
    await navegando(tester, passages: const [
      BlockedPassage(via: 'Rua 9', edgeIds: {'E2', 'E3'}, reason: BlockReason.obra),
    ]);
    expect(find.text('Evitando: Rua 9 (obra ou manutenção)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('navigation-help')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ajuda-desfazer')), findsOneWidget);
    expect(find.text('Evitando: Rua 9.'), findsOneWidget);
  });

  testWidgets('"O caminho está bloqueado" pergunta primeiro onde a pessoa está',
      (tester) async {
    await navegando(tester);
    await tester.tap(find.byKey(const Key('navigation-help')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('O caminho está bloqueado'));
    await tester.pumpAndSettle();
    expect(find.text('Onde você está agora?'), findsOneWidget);
    expect(find.textContaining('Primeiro, diga onde você está'), findsOneWidget);
  });

  testWidgets('"Errei o caminho": busca primeiro, dica e os dois atalhos; '
      'sem sugestões "perto do checkpoint"', (tester) async {
    await navegando(tester);
    await tester.tap(find.byKey(const Key('navigation-help')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Errei o caminho'));
    await tester.pumpAndSettle();
    expect(find.text('Onde você está agora?'), findsOneWidget);
    expect(find.byKey(const Key('onde-estou-busca')), findsOneWidget);
    expect(find.textContaining('Digite ou fale o nome do estande'), findsOneWidget);
    expect(find.text('Ou escolha por'), findsOneWidget);
    expect(find.byKey(const Key('onde-estou-voz')), findsOneWidget);
    expect(find.text('Ruas e avenidas'), findsOneWidget);
    expect(find.text('Expositores'), findsOneWidget);
    expect(find.text('Estandes perto da sua rota'), findsNothing);

    // Ao digitar, os atalhos dão lugar aos resultados.
    await tester.enterText(find.byKey(const Key('onde-estou-busca')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Ruas e avenidas'), findsNothing);
    expect(find.textContaining('Nada encontrado'), findsOneWidget);
  });

  testWidgets('microfone: a fala entra na busca e é associada à base',
      (tester) async {
    final voice = _FakeVoice();
    final c = _Controller(rota(), graph, const []);
    await tester.pumpWidget(MaterialApp(
      home: WhereAmIScreen(controller: c, voiceInput: voice),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('onde-estou-voz')));
    await tester.pump();
    voice.say('estou na rua cinco com avenida éle', isFinal: true);
    await tester.pumpAndSettle();
    expect(find.text('estou na rua cinco com avenida éle'), findsOneWidget);
    // Sem catálogo neste teste: nada a associar, e a mensagem fala da voz.
    expect(find.textContaining('Fale de novo'), findsOneWidget);
    voice.finish();
    await tester.pump();
  });

  testWidgets('a escolha da via sugere as vias que ainda estão na rota',
      (tester) async {
    final c = _Controller(rota(), graph, const []);
    c.startNavigation();
    await tester.pumpWidget(MaterialApp(home: BlockedViaScreen(controller: c)));
    await tester.pumpAndSettle();
    expect(find.text('Qual via está fechada?'), findsOneWidget);
    expect(find.byKey(const Key('via-rota-Avenida K')), findsOneWidget);
    expect(find.byKey(const Key('via-rota-Rua 9')), findsOneWidget);
  });

  group('confirmação do bloqueio', () {
    const crossings = [
      Crossing(nodeId: 'N1', rua: 'Rua 9', avenida: 'Avenida K'),
      Crossing(nodeId: 'N2', rua: 'Rua 9', avenida: 'Avenida L'),
      Crossing(nodeId: 'N3', rua: 'Rua 9', avenida: 'Avenida M'),
    ];

    Future<BlockedPassage?> abrir(WidgetTester tester,
        Future<void> Function() interagir) async {
      final c = _Controller(rota(), graph, const []);
      BlockedPassage? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<BlockedPassage>(
                  MaterialPageRoute(
                    builder: (_) => BlockedPassageScreen(
                      controller: c,
                      via: 'Rua 9',
                      crossings: crossings,
                      mapPlan: null,
                    ),
                  ),
                );
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await interagir();
      return result;
    }

    testWidgets('padrão: a via inteira, com o motivo escolhido', (tester) async {
      final p = await abrir(tester, () async {
        expect(find.text('A via toda'), findsOneWidget);
        // O motivo fica recolhido até o visitante pedir.
        expect(find.text('Aglomeração ou fila'), findsNothing);
        await tester.tap(find.byKey(const Key('bloqueio-motivo')));
        await tester.pump();
        await tester.tap(find.text('Aglomeração ou fila'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bloqueio-confirmar')));
        await tester.pumpAndSettle();
      });
      expect(p, isNotNull);
      expect(p!.wholeVia, isTrue);
      expect(p.edgeIds, {'E2', 'E3'});
      expect(p.reason, BlockReason.aglomeracao);
    });

    testWidgets('só um trecho: sem os dois cruzamentos, não confirma',
        (tester) async {
      final p = await abrir(tester, () async {
        await tester.tap(find.text('Só um pedaço'));
        await tester.pump();
        final button = tester.widget<ButtonStyleButton>(
            find.byKey(const Key('bloqueio-confirmar')));
        expect(button.onPressed, isNull);
        expect(find.text('Toque onde o trecho fechado começa'), findsOneWidget);
      });
      expect(p, isNull);
    });

    testWidgets('só um pedaço: dois toques nos cruzamentos marcam o trecho',
        (tester) async {
      final p = await abrir(tester, () async {
        await tester.tap(find.text('Só um pedaço'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('trecho-N2')));
        await tester.pump();
        expect(find.text('Agora toque onde ele termina'), findsOneWidget);
        await tester.tap(find.byKey(const Key('trecho-N3')));
        await tester.pump();
        expect(find.text('Evitar e refazer a rota'), findsOneWidget);
        await tester.tap(find.byKey(const Key('bloqueio-confirmar')));
        await tester.pumpAndSettle();
      });
      expect(p, isNotNull);
      expect(p!.wholeVia, isFalse);
      expect(p.edgeIds, {'E3'});
      expect(p.label, 'Rua 9, entre a Avenida L e a Avenida M');
    });
  });
}

class _Controller extends NavigationSessionController {
  final RecommendedRouteFound _ready;
  final NavigableGraph _g;
  final List<BlockedPassage> _passages;

  _Controller(this._ready, this._g, this._passages);

  @override
  RouteRequestStatus get routeStatus => RouteRequestStatus.ready;

  @override
  RecommendedRouteFound? get route => _ready;

  @override
  NavigableGraph? get graph => _g;

  @override
  List<BlockedPassage> get blockedPassages => _passages;

  @override
  Set<String> get blockedEdges => {for (final p in _passages) ...p.edgeIds};
}

/// Reconhecedor de voz falso: o teste "fala" com [say].
class _FakeVoice implements VoiceInput {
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
    _onText = onText;
    _onDone = onDone;
    return true;
  }

  @override
  Future<void> stop() async => finish();
}
