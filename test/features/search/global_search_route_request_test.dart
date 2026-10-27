import 'dart:async';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/core/design/expogo_theme.dart';
import 'package:expogo/domain/catalog/crossing.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/features/expositores/expositor_details_screen.dart';
import 'package:expogo/features/map/route_planning_map_screen.dart';
import 'package:expogo/features/place_selection/origin_selection_screen.dart';
import 'package:expogo/features/search/global_search_panel.dart';
import 'package:expogo/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'search_host.dart';

/// Pedido de rota a partir da busca global (achado 3 da revisão do Codex e
/// a confirmação de troca de viagem): a trava vale para a operação inteira,
/// antes de qualquer `pop()`; cada pedido fecha a folha/detalhes uma vez e
/// navega uma vez; falha e cancelamento destravam; viagem em curso só é
/// substituída com confirmação.
void main() {
  const bonatto = Place(
    id: 'expositor:EXP292',
    type: PlaceType.expositor,
    displayName: 'BONATTO PRESENTES',
    technicalId: 'EXP292',
    locationLabel: 'Cruzamento Rua 2 × Avenida D',
  );
  const wcSemRota = Place(
    id: 'wc:WC033',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 5 / Avenida J (oeste)',
    technicalId: 'WC033',
    locationLabel: 'Rua 5 · Avenida J',
  );
  const praca = Place(
    id: 'poi:POI002',
    type: PlaceType.poi,
    displayName: 'Praça de Alimentação',
    technicalId: 'POI002',
    locationLabel: 'Rua 15, Rua 14 · Avenida H, Avenida I',
  );
  final rua9D = const Crossing(
    nodeId: 'X|Rua 9|Avenida D',
    rua: 'Rua 9',
    avenida: 'Avenida D',
  ).asOriginPlace;

  late _Observer obs;
  late _CountingController controller;
  late List<Place> escolhidos;
  CreateRouteAction? acaoDetalhes;
  BuildContext? contextoDetalhes;

  setUp(() {
    obs = _Observer();
    controller = _CountingController();
    escolhidos = [];
    acaoDetalhes = null;
    contextoDetalhes = null;
  });

  /// [onSelect] padrão: registra e conclui na hora.
  Future<void> monta(
    WidgetTester tester, {
    Future<void> Function(Place)? onSelect,
    Future<bool> Function(Place)? isRoutable,
    bool ativa = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ExpoGoTheme.light(),
        navigatorObservers: [obs],
        builder: (context, child) =>
            ExpoGoAppScope(link: AppShellLink(), store: null, child: child!),
        home: SearchHost(
          panel: (query) => GlobalSearchPanel(
            controller: controller,
            query: query,
            loadPlaces: () async => [bonatto, wcSemRota, rua9D, praca],
            onSelectDestination: onSelect ?? (p) async => escolhidos.add(p),
            isRoutable: isRoutable ?? (p) async => p.id != wcSemRota.id,
            hasActiveTrip: () => ativa,
            // Detalhes falsos: uma tela de verdade na pilha raiz, para o pop
            // da ação ser real; a ação da busca fica guardada para o teste.
            onOpenExpositor: (context, place, onCreateRoute) {
              acaoDetalhes = onCreateRoute;
              Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute(
                  builder: (c) {
                    contextoDetalhes = c;
                    return const Scaffold(body: Text('DETALHES'));
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> busca(WidgetTester tester, String termo) async {
    await tester.enterText(find.byKey(const Key('busca-global-campo')), termo);
    await tester.pumpAndSettle();
  }

  /// Abre a folha de ações do cruzamento.
  Future<void> folhaDoCruzamento(WidgetTester tester) async {
    await busca(tester, 'rua 9');
    await tester.tap(find.text('Rua 9 × Avenida D'));
    await tester.pumpAndSettle();
  }

  /// Abre os "detalhes" do expositor.
  Future<void> detalhes(WidgetTester tester) async {
    await busca(tester, 'bonatto');
    await tester.tap(find.text('BONATTO PRESENTES'));
    await tester.pumpAndSettle();
    expect(find.text('DETALHES'), findsOneWidget);
  }

  /// Avança quadros com tempo: com operação pendente (diálogo aberto ou
  /// seleção esperando), a barra de progresso anima e `pumpAndSettle`
  /// nunca assentaria.
  Future<void> quadros(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  final rotas = find.byKey(const Key('busca-acao-rotas'));
  final buscaNaPilha = find.byType(GlobalSearchPanel, skipOffstage: false);
  /// Continuações do pedido de rota: "De onde você vai começar?" (folha
  /// "Rotas") ou o mapa em modo de planejamento ("Criar rota até aqui").
  int origens() => obs.pushed
      .where(
        (r) =>
            r.settings.name == originSelectionRouteName ||
            r.settings.name == routePlanningRouteName,
      )
      .length;

  bool resultadosHabilitados(WidgetTester tester) => tester
      .widgetList<ListTile>(find.byType(ListTile))
      .every((t) => t.onTap != null);

  group('Achado 3 — um pedido de rota, uma vez', () {
    testWidgets('A. dois toques rápidos em "Rotas", antes do rebuild: um pop, '
        'uma seleção, uma navegação', (tester) async {
      await monta(tester);
      await folhaDoCruzamento(tester);
      final pops = obs.pops;

      await tester.tap(rotas);
      await tester.tap(rotas, warnIfMissed: false); // mesmo frame
      await tester.pumpAndSettle();

      expect(obs.pops - pops, 1, reason: 'só a folha fecha');
      expect(escolhidos, [rua9D]);
      expect(origens(), 1);
      expect(buscaNaPilha, findsOneWidget);
    });

    testWidgets('B. o callback chamado duas vezes antes de o primeiro '
        'terminar (folha e detalhes): um pop, uma seleção', (tester) async {
      await monta(tester);
      await folhaDoCruzamento(tester);
      final botao = tester.widget<ElevatedButton>(rotas);
      final pops = obs.pops;
      botao.onPressed!();
      botao.onPressed!();
      await tester.pumpAndSettle();
      expect(obs.pops - pops, 1);
      expect(escolhidos, [rua9D]);
      expect(origens(), 1);

      // Mesma garantia pelo "Criar rota até aqui" dos detalhes.
      await tester.pageBack(); // origem → busca
      await tester.pumpAndSettle();
      await detalhes(tester);
      final popsDetalhes = obs.pops;
      acaoDetalhes!(contextoDetalhes!, bonatto);
      acaoDetalhes!(contextoDetalhes!, bonatto);
      await tester.pumpAndSettle();
      expect(obs.pops - popsDetalhes, 1, reason: 'só os detalhes fecham');
      expect(find.text('DETALHES'), findsNothing);
      expect(escolhidos, [rua9D, bonatto]);
      expect(origens(), 2);
      expect(buscaNaPilha, findsOneWidget);
    });

    testWidgets('C. seleção pendente (Completer): novos pedidos são '
        'descartados até ela terminar; depois, uma navegação', (tester) async {
      final pendente = Completer<void>();
      var chamadas = 0;
      await monta(
        tester,
        onSelect: (p) {
          chamadas++;
          return pendente.future;
        },
      );
      await detalhes(tester);
      final pops = obs.pops;

      acaoDetalhes!(contextoDetalhes!, bonatto);
      await quadros(tester);
      expect(find.text('DETALHES'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(resultadosHabilitados(tester), isFalse);

      // Enquanto pende: outra chamada da ação e um toque no resultado.
      acaoDetalhes!(contextoDetalhes!, bonatto);
      await tester.tap(find.text('BONATTO PRESENTES'), warnIfMissed: false);
      await quadros(tester);
      expect(chamadas, 1);
      expect(obs.pops - pops, 1);
      expect(origens(), 0);

      pendente.complete();
      await tester.pumpAndSettle();
      expect(origens(), 1);
      expect(chamadas, 1);
    });

    testWidgets('D. falha na seleção: mensagem, sem navegar, e a busca '
        'destrava (um novo pedido é atendido)', (tester) async {
      var chamadas = 0;
      await monta(
        tester,
        onSelect: (p) async {
          chamadas++;
          if (chamadas == 1) throw StateError('falha');
        },
      );
      await folhaDoCruzamento(tester);
      await tester.tap(rotas);
      await tester.pumpAndSettle();
      expect(
        find.text('Não foi possível selecionar este destino. Tente novamente.'),
        findsOneWidget,
      );
      expect(origens(), 0);
      expect(resultadosHabilitados(tester), isTrue);

      await tester.tap(find.text('Rua 9 × Avenida D'));
      await tester.pumpAndSettle();
      await tester.tap(rotas);
      await tester.pumpAndSettle();
      expect(chamadas, 2);
      expect(origens(), 1);
    });

    testWidgets('E. depois da operação, voltar da origem retorna à busca, com '
        'o termo, destravada', (tester) async {
      await monta(tester);
      await folhaDoCruzamento(tester);
      await tester.tap(rotas);
      await tester.pumpAndSettle();
      expect(find.byType(OriginSelectionScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(GlobalSearchPanel), findsOneWidget);
      expect(find.text('Rua 9 × Avenida D'), findsOneWidget);
      expect(resultadosHabilitados(tester), isTrue);
    });

    testWidgets('F. descartar a busca com a seleção pendente não quebra nada', (
      tester,
    ) async {
      final pendente = Completer<void>();
      await monta(tester, onSelect: (_) => pendente.future);
      await folhaDoCruzamento(tester);
      await tester.tap(rotas);
      await tester.pump(const Duration(milliseconds: 400));

      await tester.pumpWidget(const SizedBox());
      pendente.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(origens(), 0);
    });

    testWidgets('lugar sem nó roteável pedido pelos detalhes: recusado sem '
        'encerrar a viagem', (tester) async {
      await monta(tester, ativa: true);
      await detalhes(tester);
      acaoDetalhes!(contextoDetalhes!, wcSemRota);
      await tester.pumpAndSettle();
      expect(
        find.text('Este local ainda não está disponível para navegação.'),
        findsOneWidget,
      );
      expect(controller.finishes, 0);
      expect(find.byKey(const Key('busca-confirmar-troca')), findsNothing);
      expect(escolhidos, isEmpty);
      expect(resultadosHabilitados(tester), isTrue);
    });
  });

  group('Troca de viagem — confirmação', () {
    testWidgets('sem viagem ativa: nenhuma confirmação', (tester) async {
      await monta(tester);
      await folhaDoCruzamento(tester);
      await tester.tap(rotas);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('busca-confirmar-troca')), findsNothing);
      expect(controller.finishes, 1);
      expect(origens(), 1);
    });

    testWidgets('viagem ativa + "Manter rota atual": nada é encerrado nem '
        'escolhido; a busca destrava', (tester) async {
      await monta(tester, ativa: true);
      await folhaDoCruzamento(tester);
      await tester.tap(rotas);
      await quadros(tester);
      expect(
        find.text(
          'Você já está seguindo uma rota. Deseja substituí-la pelo '
          'novo destino?',
        ),
        findsOneWidget,
      );
      expect(find.text('Manter rota atual'), findsOneWidget);
      expect(find.text('Iniciar nova rota'), findsOneWidget);

      await tester.tap(find.byKey(const Key('busca-manter-rota')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('busca-confirmar-troca')), findsNothing);
      expect(controller.finishes, 0);
      expect(escolhidos, isEmpty);
      expect(origens(), 0);
      expect(resultadosHabilitados(tester), isTrue);
    });

    testWidgets('viagem ativa + fechar o diálogo (toque fora): o mesmo que '
        'manter', (tester) async {
      await monta(tester, ativa: true);
      await folhaDoCruzamento(tester);
      await tester.tap(rotas);
      await quadros(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('busca-confirmar-troca')), findsNothing);
      expect(controller.finishes, 0);
      expect(escolhidos, isEmpty);
      expect(resultadosHabilitados(tester), isTrue);
    });

    testWidgets('viagem ativa + "Iniciar nova rota": encerra uma vez, escolhe '
        'uma vez, navega uma vez', (tester) async {
      await monta(tester, ativa: true);
      await detalhes(tester);
      acaoDetalhes!(contextoDetalhes!, bonatto);
      await quadros(tester);
      // Com o diálogo aberto, outro pedido é descartado.
      acaoDetalhes!(contextoDetalhes!, bonatto);
      await quadros(tester);
      expect(find.byKey(const Key('busca-confirmar-troca')), findsOneWidget);

      await tester.tap(find.byKey(const Key('busca-nova-rota')));
      await tester.pumpAndSettle();
      expect(controller.finishes, 1);
      expect(escolhidos, [bonatto]);
      expect(origens(), 1);
      expect(buscaNaPilha, findsOneWidget);
    });
  });

  group('Segunda auditoria — falha na consulta de roteabilidade', () {
    testWidgets('a 1ª consulta mostra "Rotas"; a 2ª, ao pedir a rota, lança: '
        'mensagem única, viagem preservada, sem navegar nem fechar outra '
        'tela, trava liberada e nova tentativa funciona', (tester) async {
      var consultas = 0;
      await monta(
        tester,
        ativa: true,
        isRoutable: (p) async {
          consultas++;
          if (consultas == 2) throw StateError('SQLite indisponível');
          return true;
        },
      );
      await busca(tester, 'praca');
      await tester.tap(find.text('Praça de Alimentação'));
      await tester.pumpAndSettle();
      expect(rotas, findsOneWidget); // 1ª consulta: roteável
      final pops = obs.pops;

      await tester.tap(rotas); // 2ª consulta: lança
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.text('Não foi possível selecionar este destino. Tente novamente.'),
        findsOneWidget,
      );
      expect(controller.finishes, 0, reason: 'viagem anterior preservada');
      expect(escolhidos, isEmpty);
      expect(find.byKey(const Key('busca-confirmar-troca')), findsNothing);
      expect(origens(), 0);
      expect(obs.pops - pops, 1, reason: 'só a folha fechou');
      expect(find.byType(GlobalSearchPanel), findsOneWidget);
      expect(resultadosHabilitados(tester), isTrue);

      // Nova tentativa: consultas 3 (folha) e 4 (pedido) funcionam.
      await tester.tap(find.text('Praça de Alimentação'));
      await tester.pumpAndSettle();
      await tester.tap(rotas);
      await quadros(tester);
      expect(find.byKey(const Key('busca-confirmar-troca')), findsOneWidget);
      await tester.tap(find.byKey(const Key('busca-nova-rota')));
      await tester.pumpAndSettle();
      expect(consultas, 4);
      expect(controller.finishes, 1);
      expect(escolhidos, [praca]);
      expect(origens(), 1);
    });

    testWidgets('Voltar do Android no diálogo de troca: o mesmo que manter a '
        'rota atual', (tester) async {
      await monta(tester, ativa: true);
      await folhaDoCruzamento(tester);
      await tester.tap(rotas);
      await quadros(tester);
      expect(find.byKey(const Key('busca-confirmar-troca')), findsOneWidget);

      await tester.binding.handlePopRoute(); // botão Voltar do sistema
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('busca-confirmar-troca')), findsNothing);
      expect(find.byType(GlobalSearchPanel), findsOneWidget);
      expect(controller.finishes, 0);
      expect(escolhidos, isEmpty);
      expect(origens(), 0);
      expect(resultadosHabilitados(tester), isTrue);
    });
  });
}

class _CountingController extends NavigationSessionController {
  int finishes = 0;

  @override
  void finishNavigation() {
    finishes++;
    super.finishNavigation();
  }
}

class _Observer extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];
  int pops = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops++;
    super.didPop(route, previousRoute);
  }
}
