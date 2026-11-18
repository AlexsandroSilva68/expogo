import 'package:expogo/data/feed/feed_service.dart';
import 'package:expogo/features/feed/feed_screen.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reações como no Facebook: segurar "Reagir" abre a barra de emojis e
/// arrastar o dedo até um deles escolhe ao soltar. Achado no aparelho: um
/// `Tooltip` no botão roubava o "segurar" e a barra nunca abria.
void main() {
  final post = FeedPost(
    id: 'p1', title: 'Título', body: 'Legenda', publishedAt: DateTime(2026, 11, 18),
    images: const [], exhibitorName: '3UD PLASTIC', exhibitorCategory: null,
    exhibitorCode: 'EXP001', stands: const [], likes: 0, comments: 0, likedByMe: false,
  );

  Future<(String? Function(), int Function())> montar(WidgetTester tester) async {
    ReactionDrag? drag;
    String? escolhida;
    var toques = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: FeedActionBar(
            post: post, busy: false, inVisits: false,
            onReact: () => toques++,
            onDragStart: (anchor) => drag = ReactionDrag.show(anchor),
            onDragMove: (g) => drag?.update(g),
            onDragEnd: (_) => escolhida = drag?.finish(),
            onComment: () {}, onVisit: () {},
          ),
        ),
      ),
    ));
    return (() => escolhida, () => toques);
  }

  testWidgets('o botão de reagir não tem Tooltip (ele roubava o segurar)', (tester) async {
    await montar(tester);
    expect(find.descendant(of: find.byKey(const Key('like-p1')), matching: find.byType(Tooltip)),
        findsNothing);
    expect(find.ancestor(of: find.byKey(const Key('like-p1')), matching: find.byType(Tooltip)),
        findsNothing);
  });

  testWidgets('toque curto curte', (tester) async {
    final (_, toques) = await montar(tester);
    await tester.tap(find.byKey(const Key('like-p1')));
    await tester.pump();
    expect(toques(), 1);
  });

  testWidgets('segurar abre os 5 emojis; arrastar até o 3º e soltar escolhe ele',
      (tester) async {
    final (escolhida, toques) = await montar(tester);
    final inicio = tester.getCenter(find.byKey(const Key('like-p1')));
    final gesto = await tester.startGesture(inicio);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (final r in feedReactions) {
      expect(find.text(r.emoji), findsOneWidget, reason: r.label);
    }
    // Arrasta até o centro do 3º emoji da barra.
    final alvo = tester.getCenter(find.text(feedReactions[2].emoji));
    await gesto.moveTo(Offset(alvo.dx, inicio.dy - 10));
    await tester.pump();
    await gesto.moveTo(alvo);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(feedReactions[2].label), findsOneWidget, reason: 'nome do emoji sob o dedo');
    await gesto.up();
    await tester.pumpAndSettle();
    expect(escolhida(), feedReactions[2].key);
    expect(toques(), 0, reason: 'segurar não é toque curto');
    for (final r in feedReactions) {
      expect(find.text(r.emoji), findsNothing, reason: 'a barra fecha ao soltar');
    }
  });

  testWidgets('Visitar nos dois sentidos: "Nas visitas" continua tocável e '
      'avisa que tira das visitas', (tester) async {
    var toques = 0;
    Future<void> barra(bool nas) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: FeedActionBar(
              post: post, busy: false, inVisits: nas,
              onReact: () {}, onDragStart: (_) {}, onDragMove: (_) {}, onDragEnd: (_) {},
              onComment: () {}, onVisit: () => toques++,
            ),
          ),
        ));
    await barra(false);
    expect(find.text('Visitar'), findsOneWidget);
    await barra(true);
    expect(find.text('Nas visitas'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.hint == 'Tirar das minhas visitas'), findsOneWidget);
    await tester.tap(find.byKey(const Key('visitar-p1')));
    expect(toques, 1, reason: 'o segundo toque também chama a ação (que tira)');
  });
}
