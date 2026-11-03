import 'dart:async';
import 'dart:io';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/data/user/user_database_coordinator.dart';
import 'package:expogo/data/user/user_database_v1_migrator.dart';
import 'package:expogo/data/user/user_database_v1_protocol.dart';
import 'package:expogo/features/common/favorite_button.dart';
import 'package:expogo/features/minha_feira/favoritos_screen.dart';
import 'package:expogo/features/minha_feira/minha_feira_screen.dart';
import 'package:expogo/features/minha_feira/minha_feira_status.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// F5.3.2C — painel de situação do Minha Feira (preparação, falha
/// temporária, tentativa manual, bloqueio). Stores fictícios; nenhum banco
/// real.
void main() {
  setUpAll(sqfliteFfiInit);
  final controller = NavigationSessionController();
  const tecnico = 'SQLITE_BUSY detalhe técnico interno';

  Widget app(Widget home, MinhaFeiraStore s) => MaterialApp(
    theme: ExpoGoTheme.light(),
    builder: (context, child) =>
        ExpoGoAppScope(link: AppShellLink(), store: s, child: child!),
    home: home,
  );

  void telaDeCelular(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  MinhaFeiraStore bloqueado(String codigo, {required bool manual}) =>
      MinhaFeiraStore.v1(
        editionId: 'abcasa-2026',
        openPrepared: ({bool manualRetry = false}) async => throw UserDatabaseUnavailable(
          V1Block(codigo, tecnico, manualRetryAllowed: manual),
        ),
      );

  Future<void> carregar(WidgetTester tester, MinhaFeiraStore s) async {
    await tester.runAsync(s.load);
    await tester.pump();
  }

  group('classificação (sem interface)', () {
    test('códigos de bloqueio → situação', () async {
      Future<MinhaFeiraStatus> de(String c, bool manual) async {
        final s = bloqueado(c, manual: manual);
        await s.load();
        return MinhaFeiraStatus.of(s);
      }

      expect(await de('leituraFalhou', true), MinhaFeiraStatus.falhaTemporaria);
      expect(await de('emUso', true), MinhaFeiraStatus.falhaTemporaria);
      expect(await de('interrupcoesRepetidas', true), MinhaFeiraStatus.tentativaManual);
      expect(await de('falhaEstrutural', true), MinhaFeiraStatus.tentativaManual);
      expect(await de('marcadorInvalido', false), MinhaFeiraStatus.bloqueado);
      expect(await de('classe_v1Divergente', false), MinhaFeiraStatus.bloqueado);
      expect(await de('preValidacao', false), MinhaFeiraStatus.bloqueado);
    });

    test('fluxo atual: erro de abertura → indisponível, sem novo comportamento', () async {
      final s = MinhaFeiraStore(openDatabase: () async => throw const FileSystemException('x'));
      await s.load();
      expect(MinhaFeiraStatus.of(s), MinhaFeiraStatus.indisponivel);
      expect(s.canRetry, isFalse);
      // Fluxo atual abrindo: o conteúdo não é trocado pelo painel.
      final abrindo = MinhaFeiraStore(openDatabase: () => Completer<Database>().future);
      unawaited(abrindo.load());
      expect(MinhaFeiraStatus.blocksContent(abrindo), isFalse);
    });
  });

  testWidgets('preparação em andamento: mensagem e progresso, sem botão', (tester) async {
    telaDeCelular(tester);
    final gate = Completer<Database>();
    final s = MinhaFeiraStore.v1(
      editionId: 'abcasa-2026',
      openPrepared: ({bool manualRetry = false}) => gate.future,
    );
    unawaited(s.load());
    await tester.pumpWidget(app(MinhaFeiraScreen(controller: controller), s));
    expect(find.byKey(const Key('minha-feira-status-preparando')), findsOneWidget);
    expect(find.text('Preparando seus dados'), findsOneWidget);
    // Preparação prolongada: nenhum prazo é prometido ao visitante.
    expect(find.textContaining('segundo'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byKey(const Key('minha-feira-tentar-novamente')), findsNothing);
    expect(find.byKey(const Key('minha-feira-favoritos')), findsNothing);
  });

  final casos = <String, (String, bool, String, bool)>{
    'falha temporária': ('leituraFalhou', true, 'Não foi possível abrir agora', true),
    'tentativa manual': ('interrupcoesRepetidas', true, 'Falta só uma confirmação', true),
    'bloqueio estrutural': ('marcadorInvalido', false, 'Minha feira está indisponível neste aparelho', false),
  };
  casos.forEach((caso, c) {
    testWidgets('$caso: mensagem simples, botão só se permitido, sem detalhe técnico', (tester) async {
      telaDeCelular(tester);
      final s = bloqueado(c.$1, manual: c.$2);
      await tester.pumpWidget(app(MinhaFeiraScreen(controller: controller), s));
      await carregar(tester, s);
      expect(find.text(c.$3), findsOneWidget);
      expect(
        find.byKey(const Key('minha-feira-tentar-novamente')),
        c.$4 ? findsOneWidget : findsNothing,
      );
      expect(find.textContaining('SQLITE'), findsNothing);
      expect(find.textContaining(c.$1), findsNothing);
      expect(find.textContaining('técnico'), findsNothing);
      if (!c.$4) {
        expect(find.textContaining('nada foi apagado'), findsOneWidget);
        expect(find.textContaining('Mapa, rotas e expositores'), findsOneWidget);
      }
    });
  });

  testWidgets('subtela também mostra o painel (favoritos)', (tester) async {
    telaDeCelular(tester);
    final s = bloqueado('marcadorInvalido', manual: false);
    await tester.pumpWidget(app(FavoritosScreen(controller: controller), s));
    await carregar(tester, s);
    expect(find.byKey(const Key('minha-feira-status-bloqueado')), findsOneWidget);
  });

  testWidgets('o restante do app segue: botão de favorito some sem erro', (tester) async {
    telaDeCelular(tester);
    final s = bloqueado('marcadorInvalido', manual: false);
    await tester.pumpWidget(app(
      const Scaffold(
        body: FavoriteButton(
          place: SavedPlace(kind: SavedPlaceKind.expositor, id: 'EXP094', name: 'x'),
        ),
      ),
      s,
    ));
    await carregar(tester, s);
    expect(tester.takeException(), isNull);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('"Tentar novamente": nova abertura com manualRetry e dados liberados', (tester) async {
    telaDeCelular(tester);
    late Directory dir;
    late String path;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('expogo_status_');
      path = p.join(dir.path, 'v1.db');
      final o = await UserDatabaseV1Migrator(factory: databaseFactoryFfi, path: path).createNew();
      expect(o, isA<V1Migrated>());
    });
    addTearDown(() async => tester.runAsync(() => dir.delete(recursive: true)));

    final pedidos = <bool>[];
    final s = MinhaFeiraStore.v1(
      editionId: 'abcasa-2026',
      openPrepared: ({bool manualRetry = false}) async {
        pedidos.add(manualRetry);
        if (!manualRetry) {
          throw const UserDatabaseUnavailable(
            V1Block('interrupcoesRepetidas', tecnico, manualRetryAllowed: true),
          );
        }
        return databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(singleInstance: false),
        );
      },
    );
    addTearDown(() async => tester.runAsync(s.close));
    await tester.pumpWidget(app(MinhaFeiraScreen(controller: controller), s));
    await carregar(tester, s);
    expect(find.text('Falta só uma confirmação'), findsOneWidget);

    await tester.tap(find.byKey(const Key('minha-feira-tentar-novamente')));
    await tester.pump();
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && !s.isLoaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(pedidos, [false, true]);
    expect(s.isLoaded, isTrue);
    expect(find.byKey(const Key('minha-feira-favoritos')), findsOneWidget);
  });

  test('retry fora do permitido não faz nada', () async {
    final s = bloqueado('marcadorInvalido', manual: false);
    await s.load();
    expect(s.canRetry, isFalse);
    await s.retry();
    expect(MinhaFeiraStatus.of(s), MinhaFeiraStatus.bloqueado);
  });
}
