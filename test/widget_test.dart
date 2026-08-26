import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/main.dart';

void main() {
  testWidgets('ExpoGoApp abre a tela de teste de rota e calcula um caminho', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ExpoGoApp());

    expect(find.text('ExpoGo — Teste de rota (Módulo 1)'), findsOneWidget);

    await tester.tap(find.text('Calcular rota'));
    await tester.pump();

    expect(find.textContaining('Distância total:'), findsOneWidget);
    expect(find.byType(ListTile), findsWidgets);
  });
}
