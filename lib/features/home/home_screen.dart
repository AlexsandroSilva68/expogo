import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../profile/profile_button.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../../domain/catalog/place.dart';
import '../map/explore_map_screen.dart';
import '../more/edition_screen.dart';
import '../map/map_assets.dart';
import '../place_selection/destination_selection_screen.dart';
import '../search/global_search_panel.dart';
import '../shell/app_shell.dart';

/// Início — "Eu sei onde quero ir."
///
/// Só o que começa uma navegação:
///
/// - **"Para onde você quer ir?"**: busca global (F5.2) **na própria Home**
///   — tocar na barra a torna editável, com o teclado aberto, e as
///   sugestões (expositores, ruas e avenidas e pontos de interesse, numa
///   busca só) aparecem logo abaixo dela, sobrepondo o conteúdo só enquanto
///   há termo. Fechar a busca (ou o Voltar) restaura a Home.
/// - **Atalhos** (Expositores, Ruas e avenidas, Pontos de interesse): a
///   escolha do destino por categoria, já na aba do atalho.
/// - **"Explore a planta da feira"**: abre o mapa real da feira.
///
/// Favoritos, visitas e gastos ficam em "Minha feira" — não aqui. Nada de
/// distância, tempo ou "perto de você": a posição vem do checkpoint que o
/// visitante confirma (`CLAUDE.md` §11.1, §14).
class HomeScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Planta usada no cartão do mapa: a do pacote ([kPackagePlan]). Testes
  /// injetam outra, ou `null`.
  final ImageProvider? mapPlan;

  /// Fonte dos lugares da busca. Por padrão, o catálogo real; testes de
  /// widget injetam uma lista pronta.
  final Future<List<Place>> Function()? searchPlaces;

  const HomeScreen({
    super.key,
    required this.controller,
    this.mapPlan = kPackagePlan,
    this.searchPlaces,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchText = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final OverlayPortalController _suggestions = OverlayPortalController();
  final GlobalKey _searchBar = GlobalKey();
  final ScrollController _scroll = ScrollController();

  /// Liga as sugestões à barra: a posição é aplicada na pintura, a cada
  /// quadro, seguindo a barra na rolagem sem reconstruir nada.
  final LayerLink _barLink = LayerLink();

  /// A barra está em modo de busca (editável, sugestões abaixo dela).
  bool _searching = false;

  /// Altura disponível para as sugestões, da barra até o fim da área
  /// visível (acima do teclado e da barra inferior). Medida DEPOIS do
  /// layout ([_measureSuggestions]), nunca durante o build.
  double? _suggestionsHeight;

  /// Tamanho do overlay na última medição: muda com redimensionamento e
  /// com o teclado (que encolhe a área da aba).
  Size? _overlaySize;
  bool _measureScheduled = false;

  @override
  void dispose() {
    _searchText.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _startRoute(BuildContext context, DestinationTab tab) {
    final shell = AppShellScope.maybeOf(context);
    if (shell != null) {
      shell.startRoute(destinationTab: tab);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: destinationSelectionRouteName),
        builder: (_) => DestinationSelectionScreen(
          controller: widget.controller,
          initialTab: tab,
        ),
      ),
    );
  }

  /// Abre a busca na própria barra. Não encerra a viagem em curso.
  void _openSearch() {
    if (_searching) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _searching = true);
    _suggestions.show();
    _scheduleMeasure();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery (teclado, tamanho da tela) mudou: refaz a altura.
    if (_searching) _scheduleMeasure();
  }

  /// Agenda uma medição para depois do layout deste quadro (no máximo uma
  /// por quadro).
  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      _measureSuggestions();
    });
  }

  /// Espaço vertical entre a barra e o fim da área visível: o fim do
  /// overlay da aba ou o topo do teclado, o que vier antes. Só reconstrói
  /// se o valor mudou de fato.
  void _measureSuggestions() {
    if (!mounted || !_searching) return;
    final bar = _searchBar.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (bar == null || overlay == null || !bar.hasSize || !overlay.hasSize) {
      return;
    }
    final media = MediaQuery.of(context);
    final barBottom = bar.localToGlobal(Offset(0, bar.size.height)).dy;
    final limit = math.min(
      overlay.localToGlobal(Offset(0, overlay.size.height)).dy,
      media.size.height - media.viewInsets.bottom,
    );
    final height = math.max(
      0.0,
      limit - barBottom - ExpoGoSpacing.xs - ExpoGoSpacing.md,
    );
    if (_suggestionsHeight == null ||
        (height - _suggestionsHeight!).abs() > 0.5) {
      setState(() => _suggestionsHeight = height);
    }
  }

  /// Fecha a busca: limpa o termo, esconde o teclado e as sugestões.
  void _closeSearch() {
    if (!_searching) return;
    _searchText.clear();
    _searchFocus.unfocus();
    _suggestions.hide();
    setState(() => _searching = false);
  }

  /// Um resultado seguiu para a escolha da origem: o app em abas passa a
  /// saber que o destino veio da busca da Home ("Trocar o destino" volta a
  /// ela, com o termo), e o teclado fecha. A busca continua aberta.
  void _onRouteRequested() {
    _searchFocus.unfocus();
    AppShellScope.maybeOf(context)?.noteDestinationFromHomeSearch();
  }

  void _openMap(BuildContext context) {
    final shell = AppShellScope.maybeOf(context);
    if (shell != null) {
      shell.openMap();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExploreMapScreen(
          graph: widget.controller.graph,
          frame: widget.controller.mapFrame,
          plan: resolveMapPlan(widget.mapPlan, widget.controller),
        ),
      ),
    );
  }

  /// Sugestões presas logo abaixo da barra ([CompositedTransformFollower]
  /// no [_barLink]) e da largura dela: a largura sai das restrições do
  /// overlay (a barra ocupa a largura da Home menos a margem [_barInset] dos
  /// dois lados), então redimensionar a tela a refaz no próprio layout. O
  /// [ClipRect] nos limites do overlay impede o painel de invadir o teclado
  /// ou a barra inferior. Só ocupam espaço quando há termo — sem termo, a
  /// Home aparece e responde normalmente.
  Widget _buildSuggestions(BuildContext overlayContext) {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.biggest != _overlaySize) {
            _overlaySize = constraints.biggest;
            _scheduleMeasure();
          }
          final height = _suggestionsHeight;
          if (height == null) return const SizedBox.shrink();
          return ClipRect(
            child: Stack(
              children: [
                CompositedTransformFollower(
                  link: _barLink,
                  showWhenUnlinked: false,
                  targetAnchor: Alignment.bottomLeft,
                  offset: const Offset(0, ExpoGoSpacing.xs),
                  child: SizedBox(
                    key: const Key('home-search-sugestoes'),
                    width: math.max(0.0, constraints.maxWidth - 2 * _barInset),
                    height: height,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                      child: GlobalSearchPanel(
                        controller: widget.controller,
                        query: _searchText.text,
                        loadPlaces: widget.searchPlaces,
                        onRouteRequested: _onRouteRequested,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Com a busca aberta, o Voltar do Android fecha a busca primeiro (o
      // teclado, se aberto, o sistema fecha antes).
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      child: OverlayPortal(
        controller: _suggestions,
        overlayChildBuilder: _buildSuggestions,
        child: Scaffold(
          backgroundColor: ExpoGoColors.background,
          // A posição das sugestões segue a barra sozinha (camada); a altura
          // disponível é refeita quando a rolagem termina.
          body: NotificationListener<ScrollEndNotification>(
            onNotification: (_) {
              if (_searching) _scheduleMeasure();
              return false;
            },
            child: ListView(
              controller: _scroll,
              padding: EdgeInsets.zero,
              children: [
                _Header(
                  barKey: _searchBar,
                  barLink: _barLink,
                  searching: _searching,
                  searchText: _searchText,
                  searchFocus: _searchFocus,
                  onSearch: _openSearch,
                  onQueryChanged: (_) => setState(() {}),
                  onClose: _closeSearch,
                  editionName: widget.controller.activeEditionName,
                  onEdition: () => Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute(
                      builder: (_) => EditionScreen(controller: widget.controller),
                    ),
                  ),
                ),
                Container(
                  // Folha clara sobre o fim do cabeçalho azul-marinho.
                  transform: Matrix4.translationValues(0, -ExpoGoSpacing.xl, 0),
                  decoration: const BoxDecoration(
                    color: ExpoGoColors.background,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(ExpoGoRadius.xl),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(
                    ExpoGoSpacing.screen,
                    ExpoGoSpacing.xl,
                    ExpoGoSpacing.screen,
                    ExpoGoSpacing.xl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _Shortcut(
                                key: const Key('home-shortcut-expositores'),
                                icon: Icons.storefront_rounded,
                                label: 'Expositores',
                                onTap: () => _startRoute(
                                  context,
                                  DestinationTab.expositores,
                                ),
                              ),
                            ),
                            const SizedBox(width: ExpoGoSpacing.md),
                            Expanded(
                              child: _Shortcut(
                                key: const Key('home-shortcut-ruas'),
                                icon: Icons.add_road_rounded,
                                label: 'Ruas e\navenidas',
                                onTap: () =>
                                    _startRoute(context, DestinationTab.ruas),
                              ),
                            ),
                            const SizedBox(width: ExpoGoSpacing.md),
                            Expanded(
                              child: _Shortcut(
                                key: const Key('home-shortcut-pois'),
                                icon: Icons.star_rounded,
                                label: 'Pontos de\ninteresse',
                                onTap: () =>
                                    _startRoute(context, DestinationTab.pois),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: ExpoGoSpacing.lg),
                      _MapCard(
                        plan: resolveMapPlan(widget.mapPlan, widget.controller),
                        onTap: () => _openMap(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Margem horizontal do cabeçalho — e, portanto, da barra de busca. Fonte
/// única: as sugestões usam o mesmo valor para ter a largura da barra.
const double _barInset = ExpoGoSpacing.screen;

/// Faixa azul-marinho com a marca, a mensagem e a busca. A barra é a mesma
/// nos dois estados: um botão ("Para onde você quer ir?") ou, com a busca
/// aberta, o próprio campo de texto, no mesmo lugar e com o mesmo visual.
class _Header extends StatelessWidget {
  final GlobalKey barKey;
  final LayerLink barLink;
  final bool searching;
  final TextEditingController searchText;
  final FocusNode searchFocus;
  final VoidCallback onSearch;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClose;

  /// Edição em uso (do pacote ativo); `null` sem pacote com nome.
  final String? editionName;
  final VoidCallback onEdition;

  const _Header({
    required this.editionName,
    required this.onEdition,
    required this.barKey,
    required this.barLink,
    required this.searching,
    required this.searchText,
    required this.searchFocus,
    required this.onSearch,
    required this.onQueryChanged,
    required this.onClose,
  });

  static const _hintStyle = TextStyle(
    color: ExpoGoColors.textSecondary,
    fontSize: 15,
  );

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      color: ExpoGoColors.navy,
      padding: EdgeInsets.fromLTRB(
        _barInset,
        top + ExpoGoSpacing.xl,
        _barInset,
        ExpoGoSpacing.xl * 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: ExpoGoWordmark(fontSize: 40, onDark: true, showSymbol: false),
              ),
              ProfileButton(),
            ],
          ),
          const SizedBox(height: ExpoGoSpacing.sm),
          Text(
            'Navegue pela feira\ncom mais facilidade',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: Colors.white, fontWeight: FontWeight.w500),
          ),
          if (editionName != null) ...[
            const SizedBox(height: ExpoGoSpacing.md),
            _EditionChip(name: editionName!, onTap: onEdition),
          ],
          const SizedBox(height: ExpoGoSpacing.xl),
          CompositedTransformTarget(
            link: barLink,
            child: Material(
              key: barKey,
              color: ExpoGoColors.surface,
              borderRadius: BorderRadius.circular(ExpoGoRadius.md),
              child: searching ? _field() : _button(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _button() {
    return Semantics(
      button: true,
      label: 'Para onde você quer ir? Buscar destino',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('home-search'),
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onSearch,
        child: const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: ExpoGoSpacing.lg,
            vertical: ExpoGoSpacing.lg,
          ),
          child: Row(
            children: [
              Icon(Icons.search, color: ExpoGoColors.textSecondary),
              SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Text(
                  'Para onde você quer ir?',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _hintStyle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ExpoGoSpacing.lg,
        vertical: ExpoGoSpacing.lg,
      ),
      child: Row(
        children: [
          const Icon(Icons.search, color: ExpoGoColors.textSecondary),
          const SizedBox(width: ExpoGoSpacing.md),
          Expanded(
            child: TextField(
              key: const Key('home-search-campo'),
              controller: searchText,
              focusNode: searchFocus,
              autofocus: true,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                color: ExpoGoColors.textPrimary,
                fontSize: 15,
              ),
              // Todas as bordas explícitas: `InputDecoration.collapsed` só
              // zera `border`, e o tema do app preencheria `focusedBorder`
              // (contorno azul) e `enabledBorder` (cinza) — um segundo campo
              // dentro da barra. A barra branca é a única moldura.
              decoration: const InputDecoration(
                isCollapsed: true,
                hintText: 'Para onde você quer ir?',
                hintStyle: _hintStyle,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
              ),
              onChanged: onQueryChanged,
            ),
          ),
          Semantics(
            button: true,
            label: 'Fechar busca',
            excludeSemantics: true,
            child: InkResponse(
              key: const Key('home-search-fechar'),
              onTap: onClose,
              radius: 20,
              child: const Icon(
                Icons.close_rounded,
                color: ExpoGoColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Edição em uso, discreta sobre o cabeçalho: o visitante confere de
/// relance qual feira está aberta; tocar abre a tela "Edição da feira".
class _EditionChip extends StatelessWidget {
  final String name;
  final VoidCallback onTap;

  const _EditionChip({required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Edição em uso: $name. Abrir edição da feira',
      excludeSemantics: true,
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const Key('home-edicao'),
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.md,
              ExpoGoSpacing.sm,
              ExpoGoSpacing.sm,
              ExpoGoSpacing.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.event_available_rounded,
                  size: 16,
                  color: ExpoGoColors.primarySoft,
                ),
                const SizedBox(width: ExpoGoSpacing.sm),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 18,
                  color: Colors.white70,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Atalho quadrado: ícone azul e rótulo.
class _Shortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _Shortcut({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ExpoGoColors.surface,
      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      elevation: 1,
      shadowColor: Colors.black26,
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: ExpoGoSpacing.lg,
            horizontal: ExpoGoSpacing.xs,
          ),
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: ExpoGoColors.primarySoft,
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                child: Icon(icon, color: ExpoGoColors.primary, size: 28),
              ),
              const SizedBox(height: ExpoGoSpacing.sm),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.3,
                  color: ExpoGoColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Explore a planta da feira" — a planta real, que abre o mapa.
class _MapCard extends StatelessWidget {
  final ImageProvider? plan;
  final VoidCallback onTap;

  const _MapCard({required this.plan, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Explore a planta da feira. Abre o mapa.',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        child: Material(
          color: ExpoGoColors.navy,
          child: InkWell(
            key: const Key('home-map-card'),
            onTap: onTap,
            child: SizedBox(
              height: 220,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (plan != null)
                    Image(
                      image: plan!,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -0.1),
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x110B2545), Color(0xE60B2545)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: ExpoGoSpacing.lg,
                    right: ExpoGoSpacing.lg,
                    bottom: ExpoGoSpacing.lg,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Explore a planta da feira',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: ExpoGoSpacing.xs),
                              Text(
                                'Encontre expositores, pontos de interesse '
                                'e crie sua rota.',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: ExpoGoSpacing.md),
                        Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.chevron_right_rounded,
                            color: ExpoGoColors.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
