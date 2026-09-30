import 'dart:async';
import 'dart:convert';

import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:expogo/features/map/expo_map_view.dart';
import 'package:expogo/features/map/explore_map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Comportamento real do mapa (pós-revisão do M3.1): gestos de verdade no
/// `InteractiveViewer`, a planta realmente resolvida e o asset ausente de
/// um clone limpo.
void main() {
  const transform = SpatialCoordinateTransform(maxImageY: 2820);
  final frame = MapFrame.abcasa(transform);

  final graph = NavigableGraph(
    nodes: [
      GraphNode(
        id: 'X|A',
        name: 'A',
        x: 100,
        y: transform.toDomainY(200),
        type: GraphNodeType.crossing,
      ),
      GraphNode(
        id: 'X|B',
        name: 'B',
        x: 300,
        y: transform.toDomainY(200),
        type: GraphNodeType.crossing,
      ),
    ],
    edges: const [
      GraphEdge(
        nodeAId: 'X|A',
        nodeBId: 'X|B',
        weight: 200,
        type: GraphEdgeType.corridor,
        via: 'Rua 1',
        direction: GraphEdgeDirection.bidirectional,
      ),
    ],
  );

  Widget screen(ImageProvider? plan) => MaterialApp(
        theme: ExpoGoTheme.light(),
        home: ExploreMapScreen(graph: graph, transform: transform, plan: plan),
      );

  TransformationController transformation(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!;

  /// Escala visual (x/y) — a que o usuário vê.
  double visualScale(WidgetTester tester) =>
      transformation(tester).value.entry(0, 0);

  Size viewportOf(WidgetTester tester) =>
      tester.getSize(find.byType(InteractiveViewer));

  /// Pinça real com dois dedos no centro do mapa, horizontal, de uma
  /// distância entre dedos [from] para [to] (pixels lógicos).
  var nextPointer = 100;
  Future<void> pinch(WidgetTester tester, double from, double to) async {
    final center = tester.getCenter(find.byType(InteractiveViewer));
    final a = await tester.startGesture(
      center - Offset(from / 2, 0),
      pointer: nextPointer++,
    );
    final b = await tester.startGesture(
      center + Offset(from / 2, 0),
      pointer: nextPointer++,
    );
    await tester.pump();
    const steps = 12;
    for (var i = 1; i <= steps; i++) {
      final half = (from + (to - from) * i / steps) / 2;
      await a.moveTo(center - Offset(half, 0));
      await b.moveTo(center + Offset(half, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  }

  group('gestos reais no InteractiveViewer', () {
    testWidgets('a matriz expõe a escala visual ao InteractiveViewer',
        (tester) async {
      await tester.pumpWidget(screen(null));
      await tester.pumpAndSettle();

      final m = transformation(tester).value;
      final fit = fitPlanScale(viewportOf(tester), frame);
      expect(fit, lessThan(1));
      expect(m.entry(0, 0), closeTo(fit, 1e-9));
      // O InteractiveViewer mede a escala por getMaxScaleOnAxis (x, y e z):
      // com z = 1 ele leria 1, não a escala da planta.
      expect(m.getMaxScaleOnAxis(), closeTo(fit, 1e-9));
    });

    testWidgets('pinça aproxima e afasta a partir do enquadramento',
        (tester) async {
      await tester.pumpWidget(screen(null));
      await tester.pumpAndSettle();
      final fit = visualScale(tester);

      await pinch(tester, 100, 200);
      final zoomed = visualScale(tester);
      expect(zoomed, closeTo(fit * 2, fit * 2 * 0.05));

      await pinch(tester, 200, 100);
      expect(visualScale(tester), closeTo(zoomed / 2, zoomed / 2 * 0.05));
    });

    testWidgets('pinça nunca afasta além da planta inteira (mínimo)',
        (tester) async {
      await tester.pumpWidget(screen(null));
      await tester.pumpAndSettle();
      final fit = visualScale(tester);

      await pinch(tester, 300, 20);

      expect(visualScale(tester), greaterThanOrEqualTo(fit - 1e-9));
      expect(visualScale(tester), closeTo(fit, 1e-6));
    });

    testWidgets('pinça nunca aproxima além do máximo', (tester) async {
      await tester.pumpWidget(screen(null));
      await tester.pumpAndSettle();
      final fit = visualScale(tester);
      final max = fit * ExpoMapView.maxZoomOverFit;

      // Razão 19 > 16 numa pinça só; e mais uma para garantir o teto.
      await pinch(tester, 20, 380);
      await pinch(tester, 20, 380);

      expect(visualScale(tester), lessThanOrEqualTo(max + 1e-9));
      expect(visualScale(tester), closeTo(max, 1e-6));
    });

    testWidgets('gesto e botões compartilham a mesma escala, sem salto',
        (tester) async {
      await tester.pumpWidget(screen(null));
      await tester.pumpAndSettle();
      final fit = visualScale(tester);

      // Botão depois de gesto: parte da escala deixada pela pinça.
      await pinch(tester, 100, 200);
      final afterPinch = visualScale(tester);
      await tester.tap(find.byKey(const Key('map-zoom-in')));
      await tester.pump();
      expect(visualScale(tester), closeTo(afterPinch * 1.6, 1e-9));

      // Gesto depois de botão: parte da escala deixada pelo botão.
      await tester.tap(find.byKey(const Key('map-fit')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('map-zoom-in')));
      await tester.pump();
      expect(visualScale(tester), closeTo(fit * 1.6, 1e-9));
      await pinch(tester, 100, 200);
      expect(visualScale(tester), closeTo(fit * 3.2, fit * 3.2 * 0.05));
    });
  });

  group('planta resolvida de verdade', () {
    // PNG 1×1 válido: decodifica de fato no motor de teste.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwAD'
      'hgGAWjR9awAAAABJRU5ErkJggg==',
    );

    /// Resolve [provider] até a primeira imagem e devolve o próprio handle
    /// (a sonda), mantendo o listener para a imagem continuar viva.
    Future<(ImageInfo, ImageStream, ImageStreamListener)> probe(
      ImageProvider provider,
    ) async {
      final done = Completer<ImageInfo>();
      final stream = provider.resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener(
        (info, _) => done.isCompleted ? info.dispose() : done.complete(info),
        onError: (e, s) => done.completeError(e, s),
      );
      stream.addListener(listener);
      return (await done.future, stream, listener);
    }

    int openHandles(ImageInfo probe) =>
        probe.image.debugGetOpenHandleStackTraces()!.length;

    testWidgets(
      'o listener auxiliar não retém handle da imagem, montado nem depois '
      'de fechar a tela',
      (tester) async {
        final provider = MemoryImage(png);
        final (sonda, stream, listener) =
            (await tester.runAsync(() => probe(provider)))!;
        addTearDown(sonda.dispose);

        // Referência: a mesma imagem só num Image comum.
        await tester.pumpWidget(Image(image: provider));
        final comImageSimples = openHandles(sonda);
        await tester.pumpWidget(const SizedBox());
        final semNada = openHandles(sonda);

        // A tela do mapa: Image + listener auxiliar de falha.
        await tester.pumpWidget(screen(provider));
        await tester.pump();
        expect(find.byKey(const Key('map-plan-missing')), findsNothing);
        expect(
          openHandles(sonda),
          comImageSimples,
          reason: 'o listener auxiliar descarta o handle que recebe',
        );

        // Fecha a tela: todos os listeners saem e nada vaza.
        stream.removeListener(listener);
        var ultimoListenerSaiu = false;
        stream.completer!.addOnLastListenerRemovedCallback(
          () => ultimoListenerSaiu = true,
        );
        await tester.pumpWidget(const SizedBox());

        expect(ultimoListenerSaiu, isTrue,
            reason: 'Image e listener auxiliar removidos no dispose');
        expect(openHandles(sonda), semNada);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('clone limpo: planta configurada mas ausente do bundle', () {
    testWidgets(
      'AssetImage inexistente cai no traçado com aviso, sem exceção',
      (tester) async {
        await tester.pumpWidget(
          screen(const AssetImage('assets/map/nao_existe_no_bundle.png')),
        );

        // A leitura do bundle é assíncrona de verdade.
        for (var i = 0; i < 50; i++) {
          if (find.byKey(const Key('map-plan-missing')).evaluate().isNotEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }

        expect(find.byKey(const Key('map-plan-missing')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // O traçado de reserva está desenhado e o mapa segue utilizável.
        final corredores = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<CorridorsPainter>()
            .single;
        expect(corredores.segments, hasLength(1));

        await tester.tap(find.byKey(const Key('map-validation-toggle')));
        await tester.pump();
        expect(find.byKey(const Key('map-validation-legend')), findsOneWidget);
        await tester.tap(find.byKey(const Key('map-zoom-in')));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
