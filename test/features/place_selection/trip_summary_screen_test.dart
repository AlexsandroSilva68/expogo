import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/place_selection/trip_summary_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// `selectOrigin` (referencePoint) e `selectDestination` de um expositor
/// não tocam `placeCatalog`/SQLite — por isso estes testes podem usar o
/// controller real diretamente, sem loader/banco algum.
void main() {
  const origem = Place(
    id: 'referencia:P|PA0001',
    type: PlaceType.referencePoint,
    displayName: 'Rua 11 — entre a Avenida P e a Avenida Q — ao lado de ZEEK',
    technicalId: 'P|PA0001',
  );
  const destino = Place(
    id: 'expositor:EXP001',
    type: PlaceType.expositor,
    displayName: '3UD PLASTIC',
    technicalId: 'EXP001',
  );

  testWidgets('mostra os nomes amigáveis de origem e destino escolhidos', (
    tester,
  ) async {
    final controller = NavigationSessionController();
    controller.selectOrigin(origem);
    await controller.selectDestination(destino);

    await tester.pumpWidget(
      MaterialApp(home: TripSummaryScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Você está em: ${origem.displayName}'), findsOneWidget);
    expect(find.text('Destino: ${destino.displayName}'), findsOneWidget);
    expect(find.textContaining('P|PA0001'), findsNothing);
    expect(find.textContaining('EXP001'), findsNothing);
  });

  testWidgets('"Continuar" fica desabilitado sem origem e destino', (
    tester,
  ) async {
    final controller = NavigationSessionController();

    await tester.pumpWidget(
      MaterialApp(home: TripSummaryScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Continuar'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('"Continuar" habilita só quando origem e destino existem, e não '
      'calcula rota — só encaminha ao placeholder da Fase 4.4', (tester) async {
    final controller = NavigationSessionController();
    controller.selectOrigin(origem);
    await controller.selectDestination(destino);

    await tester.pumpWidget(
      MaterialApp(home: TripSummaryScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Continuar'),
    );
    expect(button.onPressed, isNotNull);

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();

    expect(
      find.text('O cálculo da rota chega na próxima fase.'),
      findsOneWidget,
    );
  });
}
