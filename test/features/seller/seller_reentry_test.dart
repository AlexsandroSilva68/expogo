import 'dart:async';
import 'dart:convert';

import 'package:expogo/data/account/buyer_account.dart';
import 'package:expogo/data/api/api_client.dart';
import 'package:expogo/data/feed/seller_service.dart';
import 'package:expogo/data/sync/package_server_client.dart';
import 'package:expogo/features/account/welcome_screen.dart';
import 'package:expogo/features/seller/seller_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Auditoria (P2): toques repetidos sem quadro entre eles, fechamento
/// duplicado e respostas que chegam depois de a tela ser fechada.
///
/// O serviço é imitado com respostas controladas ([Completer]), para que o
/// teste decida quando cada requisição termina.
void main() {
  const link = ExhibitorLink(
    spaceId: 'A', exhibitorName: 'Empresa A', edition: 'abcasa-2026',
    role: 'funcionario', active: true, permissions: {'publicacoes.publicar'},
  );

  /// Aciona o botão diretamente, como um toque que chega antes de qualquer
  /// quadro: o Navigator ainda não teve chance de bloquear a rota que sai,
  /// então só a trava da tela impede a repetição.
  void press(WidgetTester tester, Finder button) {
    final w = tester.widget(button);
    // Galeria e câmera viraram botões de ícone (a barra de baixo da tela).
    (w is IconButton ? w.onPressed : (w as ButtonStyleButton).onPressed)!();
  }

  late _FakeSeller service;
  setUp(() => service = _FakeSeller());

  /// Uma tela de baixo identificável, com um botão que abre [screen].
  Future<void> openOver(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const Key('abrir'),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => screen)),
              child: const Text('Tela de baixo'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('abrir')));
    // Quadros com tempo fixo: a lista mostra um indicador de carregamento
    // animado enquanto a resposta (controlada pelo teste) não chega.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  group('nova publicação', () {
    testWidgets('dois toques em "Publicar" sem quadro entre eles enviam uma única '
        'publicação e fecham só esta tela', (tester) async {
      await openOver(tester, NewPublicationScreen(service: service, link: link));
      await tester.enterText(find.byKey(const Key('nova-titulo')), 'Coleção de verão');
      final enviar = find.byKey(const Key('nova-enviar'));
      await tester.ensureVisible(enviar);
      await tester.pumpAndSettle();

      await tester.tap(enviar);
      await tester.tap(enviar);
      expect(service.calls, ['create']);

      service.pending.single.complete();
      await tester.pump();
      // Toque durante a animação de saída: não envia nem fecha outra tela.
      await tester.tap(enviar, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(service.calls, ['create']);
      expect(find.byType(NewPublicationScreen), findsNothing);
      expect(find.text('Tela de baixo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('falha libera a tela para nova tentativa, sem fechar', (tester) async {
      await openOver(tester, NewPublicationScreen(service: service, link: link));
      await tester.enterText(find.byKey(const Key('nova-titulo')), 'Coleção');
      final enviar = find.byKey(const Key('nova-enviar'));
      await tester.ensureVisible(enviar);
      await tester.pumpAndSettle();
      await tester.tap(enviar);
      service.pending.single.completeError(const ApiException('Sem permissão.', status: 403));
      await tester.pumpAndSettle();
      expect(find.text('Sem permissão.'), findsOneWidget);
      expect(find.byType(NewPublicationScreen), findsOneWidget);

      await tester.tap(enviar);
      expect(service.calls, ['create', 'create']);
    });

    testWidgets('resposta depois de a tela ser fechada não causa erro nem fecha a de baixo',
        (tester) async {
      await openOver(tester, NewPublicationScreen(service: service, link: link));
      await tester.enterText(find.byKey(const Key('nova-titulo')), 'Coleção');
      final enviar = find.byKey(const Key('nova-enviar'));
      await tester.ensureVisible(enviar);
      await tester.pumpAndSettle();
      await tester.tap(enviar);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NewPublicationScreen), findsNothing);

      service.pending.single.complete();
      await tester.pumpAndSettle();
      expect(find.text('Tela de baixo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('nova publicação: foto sendo escolhida', () {
    late Completer<SellerImage?> picked;
    late int pickerCalls;

    Future<void> openWithPicker(WidgetTester tester) async {
      picked = Completer<SellerImage?>();
      pickerCalls = 0;
      await openOver(tester, NewPublicationScreen(
        service: service,
        link: link,
        picker: (_) {
          pickerCalls++;
          return picked.future;
        },
      ));
      await tester.enterText(find.byKey(const Key('nova-titulo')), 'Coleção de verão');
      await tester.ensureVisible(find.byKey(const Key('nova-enviar')));
      await tester.pumpAndSettle();
    }

    final enviar = find.byKey(const Key('nova-enviar'));
    final galeria = find.byKey(const Key('nova-galeria'));
    final jpeg = SellerImage(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='), 'image/png');

    testWidgets('publicar com a seleção pendente não envia; depois envia com a foto',
        (tester) async {
      await openWithPicker(tester);
      // A galeria abre e, antes de ela responder (sem quadro), o callback de
      // "Publicar" ainda capturado é acionado.
      final submitAntigo = tester.widget<ButtonStyleButton>(enviar).onPressed!;
      press(tester, galeria);
      submitAntigo();
      expect(service.calls, isEmpty, reason: 'nada é enviado com a foto pendente');
      expect(pickerCalls, 1);

      // O estado visual reflete a seleção: envio e fotos desabilitados.
      await tester.pump();
      expect(tester.widget<ButtonStyleButton>(enviar).onPressed, isNull);
      expect(tester.widget<IconButton>(galeria).onPressed, isNull);
      submitAntigo();
      expect(service.calls, isEmpty);

      picked.complete(jpeg);
      await tester.pump();
      expect(find.text('Fotos · 1 de 6'), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(enviar).onPressed, isNotNull);
      press(tester, enviar);
      expect(service.calls, ['create']);
      expect(service.sentImages, [1], reason: 'a foto escolhida vai na publicação');
    });

    testWidgets('seleção cancelada libera o envio, sem foto', (tester) async {
      await openWithPicker(tester);
      press(tester, galeria);
      await tester.pump();
      expect(tester.widget<ButtonStyleButton>(enviar).onPressed, isNull);
      picked.complete(null);
      await tester.pump();
      expect(find.byKey(const Key('nova-area-fotos')), findsOneWidget); // sem foto
      press(tester, enviar);
      expect(service.calls, ['create']);
      expect(service.sentImages, [0]);
    });

    testWidgets('falha do seletor mostra o erro e libera o envio, sem foto', (tester) async {
      await openWithPicker(tester);
      press(tester, galeria);
      await tester.pump();
      picked.completeError(PlatformException(code: 'photo_access_denied'));
      await tester.pump();
      expect(find.text('Não foi possível abrir a galeria.'), findsOneWidget);
      expect(find.byKey(const Key('nova-area-fotos')), findsOneWidget); // sem foto
      press(tester, enviar);
      expect(service.calls, ['create']);
      expect(service.sentImages, [0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dois toques na galeria abrem um único seletor', (tester) async {
      await openWithPicker(tester);
      press(tester, galeria);
      press(tester, galeria);
      expect(pickerCalls, 1);
      picked.complete(jpeg);
      await tester.pump();
      expect(find.text('Fotos · 1 de 6'), findsOneWidget);
    });
  });

  group('publicações do vendedor', () {
    Future<void> openList(WidgetTester tester) async {
      await openOver(tester, SellerPublicationsScreen(service: service, link: link));
      service.completeList([
        const SellerPost(id: 'p1', title: 'Rascunho', body: '', status: 'rascunho',
            moderated: false, images: 0, canManage: true, likes: 0, comments: 0),
        const SellerPost(id: 'p2', title: 'No feed', body: '', status: 'publicada',
            moderated: false, images: 0, canManage: true, likes: 0, comments: 0),
      ]);
      await tester.pumpAndSettle();
      service.calls.clear();
    }

    testWidgets('toques repetidos e ações simultâneas iniciam uma única requisição',
        (tester) async {
      await openList(tester);
      await tester.tap(find.byKey(const Key('publicar-p1')));
      await tester.tap(find.byKey(const Key('publicar-p1')));
      await tester.tap(find.byKey(const Key('retirar-p2')));
      await tester.tap(find.byKey(const Key('excluir-p2')));
      expect(service.calls, ['publish']);

      service.pending.single.complete();
      await tester.pump();
      service.completeList(const []);
      await tester.pumpAndSettle();
      expect(service.calls, ['publish', 'list']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Excluir" confirmado repetidamente exclui uma vez e não fecha a lista',
        (tester) async {
      await openList(tester);
      final excluir = find.byKey(const Key('excluir-p1'));
      press(tester, excluir);
      press(tester, excluir);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      // Confirmação repetida e "Cancelar" no mesmo quadro: só a primeira
      // resposta vale, e só o diálogo fecha.
      final confirmar = find.byKey(const Key('excluir-confirmar'));
      press(tester, confirmar);
      press(tester, confirmar);
      press(tester, find.byKey(const Key('excluir-cancelar')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SellerPublicationsScreen), findsOneWidget);
      expect(service.calls, ['delete']);

      service.pending.single.complete();
      await tester.pump();
      service.completeList(const []);
      await tester.pumpAndSettle();
      expect(service.calls, ['delete', 'list']);
      expect(find.byType(SellerPublicationsScreen), findsOneWidget);
    });

    Future<VoidCallback> openDeleteDialog(WidgetTester tester) async {
      await openList(tester);
      press(tester, find.byKey(const Key('excluir-p1')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      // O callback de "Excluir" capturado com o diálogo aberto: é ele que
      // chega atrasado depois do fechamento externo.
      return tester.widget<ButtonStyleButton>(find.byKey(const Key('excluir-confirmar')))
          .onPressed!;
    }

    Future<void> expectListOpenAndNothingDeleted(WidgetTester tester) async {
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SellerPublicationsScreen), findsOneWidget,
          reason: 'a tela de publicações continua aberta');
      expect(find.text('Tela de baixo'), findsNothing);
      expect(service.calls, isEmpty, reason: 'nenhuma exclusão');
      expect(tester.takeException(), isNull);
      // As ações ficam liberadas de novo.
      press(tester, find.byKey(const Key('publicar-p1')));
      expect(service.calls, ['publish']);
    }

    testWidgets('Voltar do Android e "Excluir" antes do próximo quadro: nada é excluído e '
        'a lista não fecha', (tester) async {
      final confirmar = await openDeleteDialog(tester);
      final route = ModalRoute.of(tester.element(find.byType(AlertDialog)))!;
      await tester.binding.handlePopRoute();
      expect(route.isActive, isFalse, reason: 'o Voltar fechou o diálogo');
      confirmar();
      confirmar();
      await expectListOpenAndNothingDeleted(tester);
    });

    testWidgets('toque fora do diálogo e "Excluir" atrasado: nada é excluído e a lista '
        'não fecha', (tester) async {
      final confirmar = await openDeleteDialog(tester);
      final route = ModalRoute.of(tester.element(find.byType(AlertDialog)))!;
      await tester.tapAt(const Offset(4, 4));
      expect(route.isActive, isFalse, reason: 'o toque fora fechou o diálogo');
      confirmar();
      await expectListOpenAndNothingDeleted(tester);
    });

    testWidgets('confirmar normalmente continua excluindo uma vez', (tester) async {
      final confirmar = await openDeleteDialog(tester);
      confirmar();
      confirmar();
      await tester.pumpAndSettle();
      expect(service.calls, ['delete']);
      expect(find.byType(SellerPublicationsScreen), findsOneWidget);
    });

    testWidgets('cancelar a exclusão libera as ações', (tester) async {
      await openList(tester);
      await tester.tap(find.byKey(const Key('excluir-p1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('excluir-cancelar')));
      await tester.pumpAndSettle();
      expect(service.calls, isEmpty);
      await tester.tap(find.byKey(const Key('publicar-p1')));
      expect(service.calls, ['publish']);
    });

    testWidgets('respostas tardias depois de sair da tela (ação e lista) não causam erro',
        (tester) async {
      await openList(tester);
      await tester.tap(find.byKey(const Key('publicar-p1')));
      expect(service.calls, ['publish']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(SellerPublicationsScreen), findsNothing);

      // A ação termina depois do descarte: não recarrega nem mostra nada.
      service.pending.single.complete();
      await tester.pumpAndSettle();
      expect(service.calls, ['publish']);
      expect(find.text('Tela de baixo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('lista que responde depois de a tela ser fechada não causa erro',
        (tester) async {
      await openOver(tester, SellerPublicationsScreen(service: service, link: link));
      await tester.pageBack();
      await tester.pumpAndSettle();
      service.completeList(const []);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('boas-vindas', () {
    testWidgets('"Continuar sem conta" repetido fecha só as boas-vindas, uma vez',
        (tester) async {
      final store = MemoryTokenStore();
      await openOver(tester, WelcomeScreen(account: BuyerAccount(null, store: store)));
      final semConta = find.byKey(const Key('boas-vindas-sem-conta'));
      press(tester, semConta);
      press(tester, semConta);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeScreen), findsNothing);
      expect(find.text('Tela de baixo'), findsOneWidget);
      expect(store.welcome, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Voltar do Android e "Continuar" juntos também fecham uma única vez',
        (tester) async {
      await openOver(tester,
          WelcomeScreen(account: BuyerAccount(null, store: MemoryTokenStore())));
      await tester.tap(find.byKey(const Key('boas-vindas-sem-conta')));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeScreen), findsNothing);
      expect(find.text('Tela de baixo'), findsOneWidget);
    });

    testWidgets('"Entrar" tocado duas vezes abre uma única tela de conta', (tester) async {
      await openOver(tester,
          WelcomeScreen(account: BuyerAccount(null, store: MemoryTokenStore())));
      final entrar = find.byKey(const Key('boas-vindas-entrar'));
      press(tester, entrar);
      press(tester, entrar);
      await tester.pumpAndSettle();
      expect(find.text('Minha conta'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeScreen), findsOneWidget);
    });
  });
}

/// Serviço do vendedor com respostas controladas pelo teste.
class _FakeSeller extends SellerService {
  _FakeSeller()
      : super(
          ApiClient(PackageServerConfig.parse('http://127.0.0.1:9', release: false)),
          BuyerAccount(null, store: MemoryTokenStore()),
        );

  final List<String> calls = [];
  final List<Completer<void>> pending = [];

  /// Quantas fotos cada `create` enviou.
  final List<int> sentImages = [];
  final List<Completer<SellerPage>> _lists = [];

  void completeList(List<SellerPost> items) {
    final open = _lists.where((c) => !c.isCompleted).toList();
    for (final c in open) {
      c.complete(SellerPage(canCreate: true, items: items, maxImages: 6));
    }
  }

  Future<void> _wait(String name) {
    calls.add(name);
    final c = Completer<void>();
    pending
      ..removeWhere((p) => p.isCompleted)
      ..add(c);
    return c.future;
  }

  static const _post = SellerPost(id: 'n', title: 'Nova', body: '', status: 'publicada',
      moderated: false, images: 0, canManage: true, likes: 0, comments: 0);

  @override
  Future<SellerPage> list(String spaceId) {
    calls.add('list');
    final c = Completer<SellerPage>();
    _lists.add(c);
    return c.future;
  }

  @override
  Future<SellerPost> create(String spaceId,
      {required String title, required String body, required bool publish,
      List<SellerImage> images = const []}) async {
    sentImages.add(images.length);
    await _wait('create');
    return _post;
  }

  @override
  Future<SellerPost> publish(String spaceId, String id) async {
    await _wait('publish');
    return _post;
  }

  @override
  Future<SellerPost> withdraw(String spaceId, String id) async {
    await _wait('withdraw');
    return _post;
  }

  @override
  Future<void> delete(String spaceId, String id) => _wait('delete');
}
