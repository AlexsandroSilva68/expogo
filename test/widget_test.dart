import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/features/boot/app_boot_screen.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// `AppBootScreen` é o entry point de produção (Fase 4.1). Este teste prova
/// o ciclo completo `loading -> ready` usando o **loader real**
/// (`BaseEspacialLoader().loadFromAssets()`, via `rootBundle`) — o mesmo
/// caminho que `main.dart` usa.
///
/// ## Duas descobertas de ambiente, registradas para não se repetirem
///
/// 1. `testWidgets`/`pumpAndSettle()` rodam numa zona `FakeAsync`,
///    incompatível com I/O real: o mesmo boot que termina em ~385ms fora de
///    um widget test nunca resolve dentro de `pumpAndSettle()`.
///    `WidgetTester.runAsync` existe para isso — roda o I/O real na zona
///    verdadeira. Por isso o boot automático do `initState` é desligado
///    aqui (`autoInitialize: false`) e disparado manualmente por
///    `runAsync`.
///
/// 2. Mesmo com `runAsync`, abrir o SQLite via FFI num **arquivo real**
///    (`AppDatabase.open(caminho)`) trava indefinidamente sob `testWidgets`
///    neste ambiente — isolado num diagnóstico à parte, que reproduziu o
///    travamento com a abertura pura, sem nenhuma importação. Abrir em
///    `inMemoryDatabasePath` resolve instantaneamente pela mesma via.
///
///    Por isso, só aqui, usa-se `inMemoryDatabasePath` em vez de um
///    arquivo temporário. Isso **não repete** o problema de falso
///    isolamento já documentado em fase anterior — aquele era sobre
///    *vários* testes no mesmo arquivo compartilhando a mesma conexão
///    `:memory:` (o segundo via reabria o banco já populado pelo
///    primeiro). Este arquivo tem um **único** `testWidgets`, então não há
///    outro teste para compartilhar estado.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    // `databaseFactoryFfi` roda cada operação numa isolate à parte, o que
    // trava dentro da zona de tempo "fake" que `testWidgets`/`pumpAndSettle`
    // usa. `NoIsolate` evita isso, rodando tudo na isolate do teste.
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  testWidgets(
    'AppBootScreen mostra loading e depois ready sobre a base espacial real',
    (WidgetTester tester) async {
      // `inMemoryDatabasePath` aqui é seguro APENAS porque este arquivo tem
      // um único `testWidgets` usando SQLite. Isso não é o padrão do
      // projeto (ver `newTempDbPath()`/arquivo temporário em
      // `test/app/navigation_session_controller_test.dart`) — é uma
      // exceção pontual, justificada no doc comment do arquivo, para um
      // travamento de FFI com arquivo real sob `testWidgets` neste
      // ambiente. Se este arquivo ganhar um SEGUNDO teste com SQLite, ele
      // **não pode** reusar esta mesma conexão `:memory:` nem repetir este
      // padrão sem dar a si mesmo isolamento próprio — senão volta o
      // problema de falso isolamento já visto em fase anterior (um teste
      // encontrando o banco que o teste anterior deixou populado).
      final controller = NavigationSessionController(
        openDatabase: () async => AppDatabase.open(inMemoryDatabasePath),
      );
      addTearDown(() => controller.database?.close());

      await tester.pumpWidget(
        MaterialApp(
          home: AppBootScreen(controller: controller, autoInitialize: false),
        ),
      );

      // Primeiro frame: `initialize()` ainda não foi chamado (autoInitialize
      // é false) — o controller está em `idle`, que renderiza a mesma tela
      // de carregamento do `loading`.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('Carregando'), findsOneWidget);
      // Ainda não é a Home.
      expect(find.text('Para onde você quer ir?'), findsNothing);
      expect(controller.status, NavigationSessionStatus.idle);

      // Dispara o boot de verdade na zona real (fora do FakeAsync de
      // pumpAndSettle) — abre o banco, importa a base real dos assets via
      // rootBundle e carrega o grafo.
      await tester.runAsync(() => controller.initialize());

      // O controller já terminou (`notifyListeners()` disparou); um pump
      // basta para a árvore de widgets refletir o novo estado.
      await tester.pump();

      // Boot pronto: o app em abas entra em cena, aberto na Home.
      expect(find.byType(AppShell), findsOneWidget);
      expect(find.text('Para onde você quer ir?'), findsOneWidget);
      for (final aba in ['Início', 'Minha feira', 'Expositores', 'Novidades']) {
        expect(find.byKey(Key('tab-$aba')), findsOneWidget, reason: aba);
      }

      // A garantia de que é a base REAL (e não o corredor fictício de 7
      // nós) continua asserida no controller — a Home não expõe contagem
      // técnica ao visitante.
      expect(controller.status, NavigationSessionStatus.ready);
      expect(controller.graph!.nodes, hasLength(1100));
      expect(controller.graph!.edges, hasLength(2112));
      expect(controller.graph!.nodes.length, isNot(7));
    },
  );
}
