import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/features/expositores/expositor_details_screen.dart';
import 'package:expogo/features/minha_feira/visitas_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// "Minhas visitas": deslizar para mudar o status (direita em Planejados,
/// esquerda em Visitados), "Desfazer", cartão de visitado diferenciado e
/// convivência com a alça de reordenação, o toque e o menu. Armazenamento
/// real (SQLite em arquivo temporário, para testar também a reabertura).
void main() {
  setUpAll(sqfliteFfiInit);

  const a = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP001',
    name: 'ALFA CASA',
    category: 'Utilidades',
  );
  const b = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP002',
    name: 'BETA DECOR',
    category: 'Decoração',
  );
  const c = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP003',
    name: 'GAMA FLORES',
    category: 'Flores',
  );

  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('visitas_'));
  tearDown(() => dir.delete(recursive: true));

  MinhaFeiraStore novoStore() => MinhaFeiraStore(
    openDatabase: () => databaseFactoryFfi.openDatabase(
      p.join(dir.path, 'usuario.db'),
      options: OpenDatabaseOptions(singleInstance: false),
    ),
  );

  /// Fecha o store conduzindo quadros: gravações disparadas pela tela
  /// encadeiam a fila dele na zona de tempo simulado.
  Future<void> fechar(WidgetTester tester, MinhaFeiraStore s) async {
    var fechado = false;
    s.close().then((_) => fechado = true);
    for (var i = 0; i < 40 && !fechado; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    expect(fechado, isTrue);
  }

  /// A, B planejados (nessa ordem) e C visitado.
  Future<MinhaFeiraStore> store(WidgetTester tester) async {
    final s = novoStore();
    await tester.runAsync(() async {
      await s.load();
      await s.addVisit(a);
      await s.addVisit(b);
      await s.addVisit(c);
      await s.setVisited(c.id, true);
    });
    addTearDown(() => fechar(tester, s));
    return s;
  }

  /// Espera a gravação real no banco (fora do relógio de teste). Margem
  /// folgada: com a suíte inteira rodando em paralelo, 4 × 60 ms às vezes
  /// não bastava e o teste falhava de forma intermitente.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> abrir(WidgetTester tester, MinhaFeiraStore s) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        builder: (context, child) =>
            ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
        home: VisitasScreen(controller: NavigationSessionController()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> abaVisitados(WidgetTester tester) async {
    await tester.tap(find.textContaining('Visitados ('));
    await tester.pumpAndSettle();
  }

  /// Desliza o cartão de [nome] na horizontal por [dx] (fração da largura
  /// do cartão), pelo **corpo** do cartão (o nome), não pela alça.
  Future<void> deslizar(WidgetTester tester, String nome, double fracao) async {
    final alvo = find.text(nome);
    final largura = tester.getSize(find.byType(Dismissible).first).width;
    await tester.drag(alvo, Offset(largura * fracao, 0));
    await settle(tester);
  }

  List<String> nomes(List<VisitItem> itens) => [
    for (final v in itens) v.place.name,
  ];

  testWidgets('Planejados: deslizar para a direita marca como visitado, '
      'atualiza os contadores e oferece "Desfazer" (volta à mesma posição)', (
    tester,
  ) async {
    final s = await store(tester);
    await abrir(tester, s);
    expect(find.text('Planejados (2)'), findsOneWidget);
    expect(find.text('Visitados (1)'), findsOneWidget);

    // Durante o gesto aparece o fundo azul com check e "Visitado".
    final gesto = await tester.startGesture(
      tester.getCenter(find.text('ALFA CASA')),
    );
    await gesto.moveBy(const Offset(30, 0)); // reconhece o arraste
    await tester.pump();
    await gesto.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(find.byKey(const Key('visitas-swipe-visitado')), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await gesto.up();
    await settle(tester);

    await deslizar(tester, 'ALFA CASA', 0.8);
    expect(nomes(s.planned), ['BETA DECOR']);
    expect(nomes(s.visited), containsAll(['ALFA CASA', 'GAMA FLORES']));
    expect(find.text('Planejados (1)'), findsOneWidget);
    expect(find.text('Visitados (2)'), findsOneWidget);
    expect(find.text('ALFA CASA marcado como visitado.'), findsOneWidget);

    await tester.tap(find.text('Desfazer'));
    await settle(tester);
    expect(nomes(s.planned), [
      'ALFA CASA',
      'BETA DECOR',
    ], reason: 'mesma posição');
    expect(find.text('Planejados (2)'), findsOneWidget);
  });

  testWidgets('o aviso "marcado como visitado" some sozinho em alguns '
      'segundos, sem precisar arrastar', (tester) async {
    final s = await store(tester);
    await abrir(tester, s);
    await deslizar(tester, 'ALFA CASA', 0.8);
    expect(find.text('ALFA CASA marcado como visitado.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('ALFA CASA marcado como visitado.'), findsNothing);
    expect(find.text('Desfazer'), findsNothing);
  });

  testWidgets('gesto curto, toque e rolagem vertical não mudam o status', (
    tester,
  ) async {
    final s = await store(tester);
    await abrir(tester, s);

    await deslizar(tester, 'ALFA CASA', 0.15); // abaixo do limite
    expect(nomes(s.planned), ['ALFA CASA', 'BETA DECOR']);

    await tester.drag(find.text('BETA DECOR'), const Offset(0, -120));
    await settle(tester);
    expect(nomes(s.planned), ['ALFA CASA', 'BETA DECOR']);
    expect(s.visited, hasLength(1));

    // Toque: abre os detalhes, como antes.
    await tester.tap(find.text('ALFA CASA'));
    await tester.pumpAndSettle();
    expect(find.byType(ExpositorDetailsScreen), findsOneWidget);
    expect(s.visited, hasLength(1));
  });

  testWidgets('Visitados: cartão azul-claro com check (ícone + rótulo); '
      'deslizar para a esquerda volta ao FIM dos planejados; "Desfazer" '
      'restaura', (tester) async {
    final s = await store(tester);
    await abrir(tester, s);
    await abaVisitados(tester);

    final cartao = tester.widget<Material>(
      find
          .ancestor(
            of: find.text('GAMA FLORES'),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(cartao.color, const Color(0xFFE6F3FF));
    final borda = (cartao.shape! as RoundedRectangleBorder).side;
    expect(borda.color, const Color(0xFFB8DCFA));
    final check = tester.widget<Icon>(find.byKey(const Key('visitas-check')));
    expect(check.color, const Color(0xFF247DCA));
    expect(check.semanticLabel, 'Visitado');

    await deslizar(tester, 'GAMA FLORES', -0.8);
    expect(s.visited, isEmpty);
    expect(nomes(s.planned), ['ALFA CASA', 'BETA DECOR', 'GAMA FLORES']);
    expect(find.text('Planejados (3)'), findsOneWidget);
    expect(find.text('Visitados (0)'), findsOneWidget);

    await tester.tap(find.text('Desfazer'));
    await settle(tester);
    expect(nomes(s.visited), ['GAMA FLORES']);
    expect(nomes(s.planned), ['ALFA CASA', 'BETA DECOR']);
  });

  testWidgets('cartão planejado continua branco e sem check', (tester) async {
    final s = await store(tester);
    await abrir(tester, s);
    expect(find.byKey(const Key('visitas-check')), findsNothing);
    final cartao = tester.widget<Material>(
      find
          .ancestor(of: find.text('ALFA CASA'), matching: find.byType(Material))
          .first,
    );
    expect(cartao.color, isNot(const Color(0xFFE6F3FF)));
  });

  testWidgets('a alça de seis pontos continua reordenando; arrastar a alça '
      'na horizontal não marca visita', (tester) async {
    final s = await store(tester);
    await abrir(tester, s);
    final alca = find.byIcon(Icons.drag_indicator_rounded);

    await tester.drag(alca.first, const Offset(200, 0));
    await settle(tester);
    expect(s.visited, hasLength(1), reason: 'a alça não desliza o status');

    final altura = tester.getSize(find.byType(Dismissible).first).height;
    final gesto = await tester.startGesture(tester.getCenter(alca.first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 6; i++) {
      await gesto.moveBy(Offset(0, altura * 1.5 / 6));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesto.up();
    await settle(tester);
    expect(nomes(s.planned), ['BETA DECOR', 'ALFA CASA']);
    expect(s.visited, hasLength(1));
  });

  testWidgets('o menu de três pontos segue como alternativa acessível', (
    tester,
  ) async {
    final s = await store(tester);
    await abrir(tester, s);
    await tester.tap(find.byTooltip('Opções de BETA DECOR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marcar como visitado'));
    await settle(tester);
    expect(nomes(s.planned), ['ALFA CASA']);
    expect(find.text('Desfazer'), findsOneWidget);

    await abaVisitados(tester);
    await tester.tap(find.byTooltip('Opções de BETA DECOR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voltar para planejados'));
    await settle(tester);
    expect(nomes(s.planned), ['ALFA CASA', 'BETA DECOR']);
  });

  testWidgets('o status persiste ao fechar e reabrir o armazenamento', (
    tester,
  ) async {
    final s = await store(tester);
    await abrir(tester, s);
    await deslizar(tester, 'BETA DECOR', 0.8);
    await abaVisitados(tester);
    await deslizar(tester, 'GAMA FLORES', -0.8);
    expect(nomes(s.planned), ['ALFA CASA', 'GAMA FLORES']);
    expect(nomes(s.visited), ['BETA DECOR']);
    await tester.pumpWidget(const SizedBox());

    final reaberto = novoStore();
    await tester.runAsync(reaberto.load);
    addTearDown(() => fechar(tester, reaberto));
    expect(nomes(reaberto.planned), ['ALFA CASA', 'GAMA FLORES']);
    expect(nomes(reaberto.visited), ['BETA DECOR']);
    // Nenhum expositor em duas abas.
    expect({
      ...nomes(reaberto.planned),
      ...nomes(reaberto.visited),
    }, hasLength(3));
  });
}
