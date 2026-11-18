import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../../data/metrics/metrics_queue.dart';
import '../expositores/expositores_screen.dart';
import '../feed/feed_screen.dart';
import '../home/home_screen.dart';
import '../map/explore_map_screen.dart';
import '../map/route_planning_map_screen.dart';
import '../minha_feira/minha_feira_screen.dart';
import '../account/login_required.dart';
import '../account/welcome_screen.dart';
import '../place_selection/destination_selection_screen.dart';

/// Nomes das rotas do fluxo de rota dentro da aba Início — é para elas que
/// os "×" da tela de rota voltam.
const String originSelectionRouteName = '/origem';
const String destinationSelectionRouteName = '/destino';

/// Liga as telas abertas em tela cheia (rota, navegação, chegada,
/// detalhes) ao app em abas, que fica **abaixo** delas na pilha e por isso
/// não é ancestral delas na árvore de widgets.
class AppShellLink {
  AppShellState? _state;
  AppShellState? get state => _state;
}

/// Serviços do app disponíveis para todas as telas (acima do Navigator):
/// o elo com as abas e os dados pessoais do visitante.
class ExpoGoAppScope extends InheritedWidget {
  final AppShellLink link;

  /// Favoritos, visitas, gastos e preferências. `null` fora do app real
  /// (testes de widget isolados) — as telas então omitem esses recursos.
  final MinhaFeiraStore? store;

  const ExpoGoAppScope({
    super.key,
    required this.link,
    required this.store,
    required super.child,
  });

  static ExpoGoAppScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ExpoGoAppScope>();

  /// O store **da conta** em uso (`null` sem login). Registra dependência:
  /// quem o lê é reconstruído quando a conta (e o store) muda.
  static MinhaFeiraStore? storeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ExpoGoAppScope>()?.store;

  @override
  bool updateShouldNotify(ExpoGoAppScope oldWidget) =>
      link != oldWidget.link || store != oldWidget.store;
}

/// Estrutura principal depois do boot: Início, Minha feira, Expositores e
/// Novidades.
///
/// - **Início**: "Eu sei onde quero ir." — busca, atalhos e a planta.
/// - **Minha feira**: favoritos, visitas planejadas e gastos.
/// - **Expositores**: descoberta por categoria, região e busca.
/// - **Novidades**: publicações dos expositores da edição.
///
/// Conta e configurações não são aba: ficam no Perfil, pelo ícone no canto
/// superior direito da aba Início (`ProfileButton`).
///
/// O mapa não é aba: abre pela Home ("Explore a planta da feira") e é o
/// centro da rota recomendada e da navegação.
///
/// As abas Início e Minha feira têm navegação própria (as telas internas
/// abrem com a barra visível). Rota, navegação, chegada e detalhes abrem por
/// cima de tudo. Nenhum estado de viagem vive aqui — continua no
/// [NavigationSessionController].
class AppShell extends StatefulWidget {
  final NavigationSessionController controller;

  const AppShell({super.key, required this.controller});

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  final GlobalKey<NavigatorState> _homeNavigator = GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _feiraNavigator = GlobalKey<NavigatorState>();
  int _tab = 0;
  AppShellLink? _link;

  int get currentTab => _tab;

  bool _welcomeChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeWelcome());
  }

  void _onAccountRestored() {
    if (widget.controller.account.restored) _maybeWelcome();
  }

  /// Boas-vindas (entrar, criar conta ou continuar sem conta) na primeira
  /// abertura com servidor e sem conta. Espera a sessão guardada ser
  /// conferida, para não pedir login a quem já entrou.
  Future<void> _maybeWelcome() async {
    final account = widget.controller.account;
    if (_welcomeChecked || !mounted) return;
    if (!account.restored) {
      account.removeListener(_onAccountRestored);
      account.addListener(_onAccountRestored);
      return;
    }
    _welcomeChecked = true;
    account.removeListener(_onAccountRestored);
    if (!await account.shouldWelcome() || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
        fullscreenDialog: true, builder: (_) => WelcomeScreen(account: account)));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final link = ExpoGoAppScope.maybeOf(context)?.link;
    if (link != _link) {
      if (_link?._state == this) _link!._state = null;
      _link = link;
      _link?._state = this;
    }
  }

  @override
  void dispose() {
    widget.controller.account.removeListener(_onAccountRestored);
    if (_link?._state == this) _link!._state = null;
    super.dispose();
  }

  NavigatorState? get _rootNavigator =>
      mounted ? Navigator.of(context, rootNavigator: true) : null;

  void selectTab(int index) {
    if (index != _tab) {
      // As abas ficam montadas (IndexedStack): um campo focado na aba que sai
      // — a busca da Home, por exemplo — não pode manter o teclado aberto na
      // outra nem receber digitação escondido. O IndexedStack do Flutter
      // atual já exclui o foco das abas ocultas (ExcludeFocus); esta linha
      // garante o mesmo sem depender desse detalhe interno. O termo digitado
      // fica onde estava, e voltar à aba não reabre o teclado: o visitante
      // retoma tocando na barra.
      FocusManager.instance.primaryFocus?.unfocus();
    }
    if (index == _tab) {
      // Tocar de novo na aba volta ao começo dela.
      final nav = switch (index) {
        0 => _homeNavigator,
        1 => _feiraNavigator,
        _ => null,
      };
      nav?.currentState?.popUntil((r) => r.isFirst);
    }
    setState(() => _tab = index);
  }

  /// Volta à Home: fecha o que estiver aberto por cima e o fluxo da aba.
  void goHome() {
    _rootNavigator?.popUntil((r) => r.isFirst);
    _homeNavigator.currentState?.popUntil((r) => r.isFirst);
    if (mounted) setState(() => _tab = 0);
  }

  /// "Eu sei onde quero ir": começa uma rota nova pelo **destino** (busca
  /// e atalhos da Home); a origem é perguntada em seguida.
  ///
  /// [onlyCategory] (atalhos do Início): abre só a categoria de
  /// [destinationTab], sem as abas das outras.
  void startRoute({
    DestinationTab destinationTab = DestinationTab.expositores,
    bool focusSearch = false,
    bool onlyCategory = false,
  }) {
    _destinationFromHomeSearch = false;
    widget.controller.finishNavigation();
    goHome();
    _homeNavigator.currentState?.push(
      MaterialPageRoute(
        settings: const RouteSettings(name: destinationSelectionRouteName),
        builder: (_) => DestinationSelectionScreen(
          controller: widget.controller,
          initialTab: destinationTab,
          autofocusSearch: focusSearch,
          showTabs: !onlyCategory,
        ),
      ),
    );
  }

  /// O destino da viagem em preparo veio da **busca da Home** (F5.2), que
  /// não é uma tela da pilha: "Trocar o destino" volta à Home (com a busca
  /// e o termo) em vez de abrir a escolha por categoria. Qualquer outro
  /// começo de rota ([startRoute], [startRouteTo]) desfaz a marca.
  bool _destinationFromHomeSearch = false;

  /// A busca da Home levou um resultado à escolha da origem.
  void noteDestinationFromHomeSearch() => _destinationFromHomeSearch = true;

  /// "Criar rota até aqui" (detalhes do expositor): o destino já está
  /// escolhido; fecha os detalhes e abre o **mapa em modo de
  /// planejamento**, com o destino preenchido e a origem ("Seu local") a
  /// informar. A aba de onde os detalhes vieram fica intacta por baixo.
  Future<void> startRouteTo(Place destination, {bool recordRequest = true}) async {
    // "Como chegar"/"Criar rota até aqui": solicitação de rota (métrica do
    // expositor). Quem já registrou com a publicação de origem (feed)
    // passa `recordRequest: false`.
    if (recordRequest) {
      widget.controller.recordMetric(MetricKind.rotaSolicitada, destination);
    }
    _destinationFromHomeSearch = false;
    widget.controller.finishNavigation();
    await widget.controller.selectDestination(destination);
    if (!mounted) return;
    final root = _rootNavigator;
    if (root == null) return;
    root.popUntil((r) => r.isFirst);
    // Sem esperar a tela fechar: o pedido termina quando o mapa abre.
    root.push(routePlanningRoute(widget.controller));
  }

  /// Volta da rota recomendada à escolha nomeada ([originSelectionRouteName]
  /// ou [destinationSelectionRouteName]). Se ela não estiver na pilha,
  /// começa uma rota nova.
  void backToSelection(String routeName) {
    final nav = _homeNavigator.currentState;
    if (nav == null) return;
    _rootNavigator?.popUntil((r) => r.isFirst);
    var found = false;
    nav.popUntil((r) {
      if (r.settings.name == routeName) found = true;
      return found || r.isFirst;
    });
    if (!found &&
        routeName == destinationSelectionRouteName &&
        _destinationFromHomeSearch) {
      // O destino veio da busca da Home: a pilha já voltou à Home, que
      // mantém a busca aberta com o termo.
      setState(() => _tab = 0);
    } else if (!found) {
      startRoute();
    } else {
      setState(() => _tab = 0);
    }
  }

  /// Abre a planta da feira (o mapa não é aba; abre em tela cheia).
  void openMap() {
    _rootNavigator?.push(
      MaterialPageRoute(
        builder: (_) => ExploreMapScreen(
          graph: widget.controller.graph,
          frame: widget.controller.mapFrame,
          plan: widget.controller.mapPlan,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AppShellScope(
      state: this,
      child: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            _TabNavigator(
              navigatorKey: _homeNavigator,
              active: _tab == 0,
              root: HomeScreen(controller: controller),
            ),
            _TabNavigator(
              navigatorKey: _feiraNavigator,
              active: _tab == 1,
              // Favoritos, visitas e gastos são pessoais: só com a conta,
              // e guardados no banco local **da conta**.
              root: LoginRequired(
                key: const Key('aba-minha-feira'),
                account: controller.account,
                title: 'Minha feira',
                subtitle: 'Organize sua visita à feira',
                icon: Icons.event_note_rounded,
                headline: 'Entre para usar a Minha feira',
                message: 'Favoritos, visitas planejadas e gastos ficam '
                    'guardados na sua conta, só para você.',
                builder: (_) => MinhaFeiraScreen(controller: controller),
              ),
            ),
            ExpositoresScreen(controller: controller),
            // O servidor também só entrega o feed com login.
            LoginRequired(
              key: const Key('aba-novidades'),
              account: controller.account,
              title: 'Novidades',
              subtitle: 'Publicações dos expositores',
              icon: Icons.campaign_rounded,
              headline: 'Entre para ver as novidades',
              message: 'Lançamentos e promoções dos expositores da feira, '
                  'com curtidas e comentários.',
              builder: (_) => FeedScreen(controller: controller),
            ),
          ],
        ),
        bottomNavigationBar: ExpoGoBottomBar(
          currentIndex: _tab,
          onSelected: selectTab,
        ),
      ),
    );
  }
}

/// Aba com navegação própria; o "voltar" do Android recua dentro dela.
class _TabNavigator extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget root;

  /// Só a aba visível responde ao Voltar. As ocultas continuam montadas
  /// (o [IndexedStack] preserva a pilha delas), mas não podem recuar.
  final bool active;

  const _TabNavigator({
    required this.navigatorKey,
    required this.root,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    return NavigatorPopHandler<Object?>(
      // Desligado, não bloqueia o Voltar; e o callback ainda é chamado
      // quando OUTRA aba bloqueia — daí a segunda checagem.
      enabled: active,
      onPopWithResult: (_) {
        if (active) navigatorKey.currentState?.maybePop();
      },
      child: Navigator(
        key: navigatorKey,
        onGenerateRoute: (settings) =>
            MaterialPageRoute(settings: settings, builder: (_) => root),
      ),
    );
  }
}

/// Acesso à [AppShellState] de qualquer tela — dentro das abas ou aberta
/// por cima delas (via [ExpoGoAppScope]).
class AppShellScope extends InheritedWidget {
  final AppShellState state;

  const AppShellScope({super.key, required this.state, required super.child});

  static AppShellState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppShellScope>()?.state ??
      ExpoGoAppScope.maybeOf(context)?.link.state;

  @override
  bool updateShouldNotify(AppShellScope oldWidget) => state != oldWidget.state;
}

/// Barra inferior: Início, Minha feira, Expositores e Novidades. Perfil e
/// configurações ficam no ícone do canto superior direito.
class ExpoGoBottomBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelected;

  const ExpoGoBottomBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
  });

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Início'),
    (Icons.bookmarks_outlined, Icons.bookmarks_rounded, 'Minha feira'),
    (Icons.storefront_outlined, Icons.storefront_rounded, 'Expositores'),
    (Icons.campaign_outlined, Icons.campaign_rounded, 'Novidades'),
  ];

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: ExpoGoColors.surface,
        border: Border(top: BorderSide(color: ExpoGoColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == currentIndex,
                    label: 'Aba ${_items[i].$3}',
                    excludeSemantics: true,
                    child: InkWell(
                      key: Key('tab-${_items[i].$3}'),
                      onTap: () => onSelected(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Indicador em pílula atrás do ícone da aba
                          // atual: a seleção não depende só da cor.
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut,
                            width: 56,
                            height: 30,
                            decoration: BoxDecoration(
                              color: i == currentIndex
                                  ? ExpoGoColors.primarySoft
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: Icon(
                              i == currentIndex ? _items[i].$2 : _items[i].$1,
                              size: 22,
                              color: i == currentIndex
                                  ? ExpoGoColors.primary
                                  : ExpoGoColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _items[i].$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: i == currentIndex
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: i == currentIndex
                                  ? ExpoGoColors.primary
                                  : ExpoGoColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
