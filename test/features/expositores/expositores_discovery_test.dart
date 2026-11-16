import 'dart:io';

import 'package:csv/csv.dart';
import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/base_espacial/catalogo_rows.dart';
import 'package:expogo/features/expositores/expositores_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Expositores como **descoberta**: categorias e regiões lidas dos dados
/// reais (`expositores.csv`), filtro por categoria e quantidade ("3
/// expositores de flores"). Nada inventado: nenhuma categoria que não
/// exista, nada de distância ou popularidade.
void main() {
  // Os 372 expositores reais da base.
  final rows = () {
    final data = const CsvToListConverter(eol: '\n', shouldParseNumbers: false)
        .convert(
          File('assets/base_espacial/expositores.csv')
              .readAsStringSync()
              .replaceAll('\r\n', '\n')
              .trim(),
        );
    final h = data.first.cast<String>();
    return [
      for (final r in data.skip(1))
        ExpositorCatalogRow(
          idExpositor: r[h.indexOf('id_expositor')] as String,
          nome: r[h.indexOf('nome')] as String,
          categoria: r[h.indexOf('categoria')] as String,
          regiao: r[h.indexOf('regiao')] as String,
          referenciaProxima: r[h.indexOf('referencia_proxima')] as String,
        ),
    ];
  }();

  Future<void> abrir(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        home: ExpositoresScreen(
          controller: NavigationSessionController(),
          loadRows: () async => rows,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// As categorias ficam num carrossel horizontal: rola até a pedida.
  Future<void> mostrarCategoria(WidgetTester tester, String c) async {
    final carrossel = find.byKey(const Key('expositores-categorias'));
    // Volta ao começo e avança até a categoria pedida.
    await tester.drag(carrossel, const Offset(3000, 0));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.byKey(Key('categoria-$c')),
      carrossel,
      const Offset(-80, 0),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('título, busca e as categorias REAIS da base', (tester) async {
    await abrir(tester);
    expect(find.text('Expositores'), findsOneWidget);
    expect(find.text('Descubra expositores da feira'), findsOneWidget);
    expect(find.text('Buscar expositor ou categoria...'), findsOneWidget);

    final reais = rows.map((r) => r.categoria!).toSet();
    expect(reais, hasLength(8));
    for (final c in reais) {
      await mostrarCategoria(tester, c);
      expect(find.byKey(Key('categoria-$c')), findsOneWidget, reason: c);
    }
    // Categorias da imagem de referência que NÃO existem na base.
    for (final inexistente in ['Cozinha', 'Móveis']) {
      expect(find.byKey(Key('categoria-$inexistente')), findsNothing);
    }
    // Sem filtro, não há contagem: a lista começa direto.
    expect(find.textContaining('encontrado'), findsNothing);
  });

  testWidgets('"3 expositores de flores": categoria Flores + quantidade 3 '
      '(opções de 1 a 5)', (tester) async {
    await abrir(tester);
    final flores = rows.where((r) => r.categoria == 'Flores').toList();
    expect(flores, hasLength(18));

    await mostrarCategoria(tester, 'Flores');
    await tester.tap(find.byKey(const Key('categoria-Flores')));
    await tester.pumpAndSettle();
    expect(find.text('18 expositores encontrados'), findsOneWidget);

    await tester.tap(find.byKey(const Key('filtro-quantidade')));
    await tester.pumpAndSettle();
    for (final opcao in ['1', '2', '3', '4', '5', 'Todos']) {
      expect(find.widgetWithText(PopupMenuItem<int>, opcao), findsOneWidget,
          reason: opcao);
    }
    expect(find.widgetWithText(PopupMenuItem<int>, '10'), findsNothing);
    await tester.tap(find.widgetWithText(PopupMenuItem<int>, '3'));
    await tester.pumpAndSettle();
    expect(find.text('Mostrando 3 de 18 expositores'), findsOneWidget);

    // Os primeiros da lista são de fato de Flores (ordem por nome).
    final esperados = (flores..sort((a, b) => a.nome.compareTo(b.nome)))
        .take(3)
        .map((r) => r.nome);
    for (final nome in esperados) {
      expect(find.text(nome), findsOneWidget, reason: nome);
    }

    await tester.tap(find.text('Limpar filtros'));
    await tester.pumpAndSettle();
    // Sem filtro, não há contagem: a lista começa direto.
    expect(find.textContaining('encontrado'), findsNothing);
  });

  testWidgets('região: só as regiões reais; busca por código', (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const Key('filtro-regiao')));
    await tester.pumpAndSettle();
    final regioes = rows.map((r) => r.regiao!).toSet();
    expect(regioes, hasLength(10));
    await tester.tap(find.text('Sul / Centro-Leste').last);
    await tester.pumpAndSettle();
    final n = rows.where((r) => r.regiao == 'Sul / Centro-Leste').length;
    expect(find.text('$n expositores encontrados'), findsOneWidget);

    await tester.tap(find.text('Limpar filtros'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('expositores-busca')),
      'EXP094',
    );
    await tester.pumpAndSettle();
    expect(find.text('5L TREVISAN'), findsOneWidget);
    expect(find.text('1 expositor encontrado'), findsOneWidget);
  });

  testWidgets('"Limpar filtros" esvazia também o campo de busca (F06)', (
    tester,
  ) async {
    await abrir(tester);
    final busca = find.byKey(const Key('expositores-busca'));
    await tester.enterText(busca, 'TREVISAN');
    await tester.pumpAndSettle();
    await mostrarCategoria(tester, 'Decoração');
    await tester.tap(find.byKey(const Key('categoria-Decoração')));
    await tester.pumpAndSettle();
    expect(find.text('1 expositor encontrado'), findsOneWidget);

    await tester.tap(find.text('Limpar filtros'));
    await tester.pumpAndSettle();
    // O campo, não só a consulta interna: nada de texto "fantasma".
    expect(tester.widget<TextField>(busca).controller!.text, isEmpty);
    expect(find.text('TREVISAN'), findsNothing);
    expect(find.text('Buscar expositor ou categoria...'), findsOneWidget);
    // Resultado sem nenhum filtro.
    // Sem filtro, não há contagem: a lista começa direto.
    expect(find.textContaining('encontrado'), findsNothing);
    expect(find.text('Limpar filtros'), findsNothing);

    // Digitar de novo parte do campo vazio, não do texto antigo.
    await tester.enterText(busca, 'EXP094');
    await tester.pumpAndSettle();
    expect(find.text('1 expositor encontrado'), findsOneWidget);
  });

  testWidgets('nada de distância, proximidade ou popularidade', (tester) async {
    await abrir(tester);
    for (final ausente in [
      'Mais próximo',
      'Perto de você',
      'Populares',
      'Avaliação',
      ' km',
      ' m ',
    ]) {
      expect(find.textContaining(ausente), findsNothing, reason: ausente);
    }
  });
}
