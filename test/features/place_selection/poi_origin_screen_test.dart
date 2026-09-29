import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/place_selection/poi_origin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Origem por ponto de interesse (Fase 4.6A.1).
///
/// Até a Fase 4.5 a origem tinha de ser um ponto de aproximação de
/// expositor, então quem estava na praça de alimentação não conseguia
/// dizer onde estava. A resolução real do nó e a recusa de POI
/// catalog-only são cobertas contra a base em
/// `test/data/repositories/place_catalog_test.dart` e
/// `test/app/navigation_session_controller_test.dart`.
void main() {
  Widget app(Widget home) =>
      MaterialApp(theme: ExpoGoTheme.light(), home: home);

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
  const banheiro = Place(
    id: 'wc:WC001',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 16 / Avenida K (oeste)',
    subtitle: 'FEIRA',
    technicalId: 'WC001',
  );

  testWidgets('lista os POIs roteáveis pelo nome amigável, sem id técnico', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        PoiOriginScreen(
          controller: NavigationSessionController(),
          loadPois: () async => [agua, praca, banheiro],
          onSelect: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(agua.displayName), findsOneWidget);
    expect(find.text(praca.displayName), findsOneWidget);
    expect(find.text(banheiro.displayName), findsOneWidget);
    expect(find.textContaining('POI003'), findsNothing);
    expect(find.textContaining('WC001'), findsNothing);
  });

  testWidgets('busca tolerante a acento encontra o cadastro nas duas '
      'grafias', (tester) async {
    await tester.pumpWidget(
      app(
        PoiOriginScreen(
          controller: NavigationSessionController(),
          loadPois: () async => [agua, praca, banheiro],
          onSelect: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // "água" com acento encontra "AGUA E CAFÉ", cadastrado sem acento.
    await tester.enterText(find.byType(TextField), 'água');
    await tester.pumpAndSettle();
    expect(find.text(agua.displayName), findsOneWidget);
    expect(find.text(praca.displayName), findsNothing);

    // "praca" sem acento encontra "Praça de Alimentação".
    await tester.enterText(find.byType(TextField), 'praca');
    await tester.pumpAndSettle();
    expect(find.text(praca.displayName), findsOneWidget);
    expect(find.text(agua.displayName), findsNothing);
  });

  testWidgets('escolher um POI repassa exatamente aquele Place', (
    tester,
  ) async {
    Place? origem;
    await tester.pumpWidget(
      app(
        PoiOriginScreen(
          controller: NavigationSessionController(),
          loadPois: () async => [agua, praca],
          onSelect: (place) async => origem = place,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(praca.displayName));
    await tester.pumpAndSettle();

    expect(origem, praca);
    expect(origem!.technicalId, 'POI002');
  });

  testWidgets('POI catalog-only: mensagem amigável, sem detalhe técnico, sem '
      'avançar', (tester) async {
    const catalogOnly = Place(
      id: 'poi:POI001',
      type: PlaceType.poi,
      displayName: 'CREDENCIAMENTO NORTE',
      subtitle: 'PÚBLICA',
      technicalId: 'POI001',
    );

    await tester.pumpWidget(
      app(
        PoiOriginScreen(
          controller: NavigationSessionController(),
          loadPois: () async => [catalogOnly],
          onSelect: (place) async => throw PlaceNotRoutableException(place),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(catalogOnly.displayName));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Ainda não é possível partir deste local'),
      findsOneWidget,
    );
    // Não avançou para a escolha do destino.
    expect(find.text('Para onde você quer ir?'), findsNothing);
    // Nenhum motivo técnico exposto.
    expect(find.textContaining('POI001'), findsNothing);
    expect(find.textContaining('PlaceNotRoutableException'), findsNothing);
  });

  testWidgets('erro inesperado na seleção: mensagem genérica, sem avançar', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        PoiOriginScreen(
          controller: NavigationSessionController(),
          loadPois: () async => [agua],
          onSelect: (_) async => throw StateError('falha inesperada'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(agua.displayName));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Não foi possível usar este local'),
      findsOneWidget,
    );
    expect(find.text('Para onde você quer ir?'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);
    expect(find.textContaining('falha inesperada'), findsNothing);
  });

  testWidgets('falha ao carregar: mensagem amigável e "Tentar novamente" '
      'reexecuta o carregamento', (tester) async {
    var chamadas = 0;
    await tester.pumpWidget(
      app(
        PoiOriginScreen(
          controller: NavigationSessionController(),
          loadPois: () async {
            chamadas++;
            if (chamadas == 1) throw StateError('falha simulada');
            return [agua];
          },
          onSelect: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Não foi possível carregar as opções.'), findsOneWidget);
    expect(find.textContaining('falha simulada'), findsNothing);

    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(chamadas, 2);
    expect(find.text(agua.displayName), findsOneWidget);
  });
}
