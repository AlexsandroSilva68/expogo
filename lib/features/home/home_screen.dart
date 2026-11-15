import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../../data/voice/voice_input.dart';
import '../../domain/catalog/place.dart';
import '../../domain/map/map_diagnostics.dart';
import '../../domain/map/map_frame.dart';
import '../assistant/ask_screen.dart';
import '../map/expo_map_view.dart';
import '../map/map_assets.dart';
import '../place_selection/destination_selection_screen.dart';
import '../profile/profile_button.dart';
import '../search/global_search_panel.dart';
import '../shell/app_shell.dart';

/// Início — "Eu sei onde quero ir.", no formato dos apps de mapa:
///
/// - **A planta da feira ocupa a tela**, com arrastar e pinça para zoom
///   (o mesmo [ExpoMapView] das outras telas de mapa). Só a planta: sem
///   rota, posição ou "você está aqui" — o ExpoGo não sabe onde o visitante
///   está (`CLAUDE.md` §11.1).
/// - **"Para onde você quer ir?"** flutua no topo, com o perfil dentro da
///   barra. Tocar a torna editável, com o teclado aberto, e as sugestões
///   (expositores, ruas e avenidas e pontos de interesse) aparecem logo
///   abaixo dela, por cima do mapa, só enquanto há termo. Fechar a busca
///   (ou o Voltar) restaura o Início.
/// - **Atalhos** (Expositores, Ruas e avenidas, Pontos de interesse) em
///   chips abaixo da busca: a escolha do destino por categoria.
/// - A edição em uso fica num selo discreto no canto do mapa.
///
/// Favoritos, visitas e gastos ficam em "Minha feira" — não aqui. Nada de
/// distância, tempo ou "perto de você" (`CLAUDE.md` §11.1, §14).
class HomeScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Planta desenhada no mapa: a do pacote ([kPackagePlan]). Testes
  /// injetam outra, ou `null`.
  final ImageProvider? mapPlan;

  /// Fonte dos lugares da busca. Por padrão, o catálogo real; testes de
  /// widget injetam uma lista pronta.
  final Future<List<Place>> Function()? searchPlaces;

  /// Busca por voz. Por padrão, o reconhecimento do aparelho; testes
  /// injetam um falso.
  final VoiceInput? voiceInput;

  const HomeScreen({
    super.key,
    required this.controller,
    this.mapPlan = kPackagePlan,
    this.searchPlaces,
    this.voiceInput,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchText = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final OverlayPortalController _suggestions = OverlayPortalController();
  final GlobalKey _searchBar = GlobalKey();

  /// Liga as sugestões à barra: a posição é aplicada na pintura, a cada
  /// quadro, seguindo a barra sem reconstruir nada.
  final LayerLink _barLink = LayerLink();

  /// A barra está em modo de busca (editável, sugestões abaixo dela).
  bool _searching = false;

  /// O microfone está ouvindo: a fala vai preenchendo o campo.
  bool _listening = false;

  /// A busca foi aberta pelo microfone: o campo não pede o teclado.
  bool _openedByVoice = false;

  VoiceInput get _voice => widget.voiceInput ?? DeviceVoiceInput.instance;

  /// Altura disponível para as sugestões, da barra até o fim da área
  /// visível (acima do teclado e da barra inferior). Medida DEPOIS do
  /// layout ([_measureSuggestions]), nunca durante o build.
  double? _suggestionsHeight;

  /// Tamanho do overlay na última medição: muda com redimensionamento e
  /// com o teclado.
  Size? _overlaySize;
  bool _measureScheduled = false;

  /// Traçado dos corredores para quando a planta não carrega, calculado
  /// uma vez por referencial.
  MapFrame? _corridorsFrame;
  List<MapSegment> _corridors = const [];

  @override
  void dispose() {
    if (_listening) _voice.stop();
    _searchText.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Microfone: abre a busca (sem teclado) e preenche o campo com o que o
  /// visitante fala. O texto entra na mesma busca de quem digita.
  Future<void> _startVoice() async {
    if (_listening) {
      await _voice.stop();
      return;
    }
    if (!_searching) {
      _openedByVoice = true;
      _openSearch();
    }
    _searchFocus.unfocus();
    setState(() => _listening = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await _voice.start(
      onText: (text, _) {
        if (!mounted || !_searching) return;
        _searchText.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
        setState(() {});
      },
      onDone: () {
        if (mounted) setState(() => _listening = false);
      },
      onError: (message) {
        if (messenger != null && messenger.mounted) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        }
      },
    );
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
    if (_listening) {
      _voice.stop();
      _listening = false;
    }
    _openedByVoice = false;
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

  /// Corredores do grafo no referencial [frame] (só para o mapa sem
  /// planta), recalculados apenas quando o referencial muda.
  List<MapSegment> _corridorsFor(MapFrame frame) {
    if (!identical(frame, _corridorsFrame)) {
      _corridorsFrame = frame;
      final graph = widget.controller.graph;
      _corridors = graph == null
          ? const []
          : MapDiagnostics.corridors(graph, frame);
    }
    return _corridors;
  }

  /// Sugestões presas logo abaixo da barra ([CompositedTransformFollower]
  /// no [_barLink]) e da largura dela: a largura sai das restrições do
  /// overlay (a barra ocupa a largura do Início menos a margem [_barInset]
  /// dos dois lados), então redimensionar a tela a refaz no próprio layout.
  /// O [ClipRect] nos limites do overlay impede o painel de invadir o
  /// teclado ou a barra inferior. Só ocupam espaço quando há termo — sem
  /// termo, o mapa aparece e responde normalmente.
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
                      borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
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
    final frame = widget.controller.mapFrame;
    final editionName = widget.controller.activeEditionName;
    return PopScope(
      // Com a busca aberta, o Voltar do Android fecha a busca primeiro (o
      // teclado, se aberto, o sistema fecha antes).
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      // Mapa claro sob a barra de status: ícones escuros.
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
        ),
        child: OverlayPortal(
          controller: _suggestions,
          overlayChildBuilder: _buildSuggestions,
          child: Scaffold(
            backgroundColor: ExpoGoColors.background,
            // O teclado não encolhe o mapa: as sugestões já terminam acima
            // dele ([_measureSuggestions]).
            resizeToAvoidBottomInset: false,
            body: Stack(
              children: [
                Positioned.fill(
                  child: frame == null
                      ? const _MapUnavailable()
                      : ExpoMapView(
                          key: const Key('home-mapa'),
                          frame: frame,
                          plan: resolveMapPlan(widget.mapPlan, widget.controller),
                          fallbackCorridors: _corridorsFor(frame),
                          // Os controles de zoom sobem para dar lugar ao
                          // botão de começar rota.
                          controlsBottom: ExpoGoSpacing.md + 56 + ExpoGoSpacing.md,
                        ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: ExpoGoSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: _barInset,
                            ),
                            child: _SearchBar(
                              barKey: _searchBar,
                              barLink: _barLink,
                              searching: _searching,
                              listening: _listening,
                              autofocus: !_openedByVoice,
                              searchText: _searchText,
                              searchFocus: _searchFocus,
                              onSearch: _openSearch,
                              onMic: _startVoice,
                              onQueryChanged: (_) => setState(() {}),
                              onClose: _closeSearch,
                            ),
                          ),
                          const SizedBox(height: ExpoGoSpacing.sm),
                          _Shortcuts(
                            onAsk: () =>
                                openAskScreen(context, widget.controller),
                            onSelected: (tab) => _startRoute(context, tab),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Marca e edição no canto inferior esquerdo, onde os apps de
                // mapa põem a marca deles.
                Positioned(
                  left: ExpoGoSpacing.md,
                  bottom: ExpoGoSpacing.md,
                  child: _BrandChip(editionName: editionName),
                ),
                // "Começar rota": abre a escolha do destino, o mesmo fluxo
                // da busca e dos atalhos.
                Positioned(
                  right: ExpoGoSpacing.md,
                  bottom: ExpoGoSpacing.md,
                  child: FloatingActionButton(
                    key: const Key('home-comecar-rota'),
                    heroTag: null,
                    tooltip: 'Começar rota',
                    onPressed: () =>
                        _startRoute(context, DestinationTab.expositores),
                    child: const Icon(Icons.directions_rounded, size: 28),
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

/// Margem horizontal da barra de busca. Fonte única: as sugestões usam o
/// mesmo valor para ter a largura da barra.
const double _barInset = ExpoGoSpacing.lg;

/// Sombra das peças que flutuam sobre o mapa (barra, chips, selo).
const List<BoxShadow> _floatShadow = [
  BoxShadow(color: Color(0x290B2545), blurRadius: 8, offset: Offset(0, 2)),
];

/// A barra de busca flutuante. É a mesma nos dois estados: um botão ("Para
/// onde você quer ir?", com o perfil à direita) ou, com a busca aberta, o
/// próprio campo de texto, no mesmo lugar e com o mesmo visual.
class _SearchBar extends StatelessWidget {
  final GlobalKey barKey;
  final LayerLink barLink;
  final bool searching;
  final bool listening;

  /// Pede o teclado ao abrir a busca (não quando ela abre pelo microfone).
  final bool autofocus;
  final TextEditingController searchText;
  final FocusNode searchFocus;
  final VoidCallback onSearch;
  final VoidCallback onMic;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClose;

  const _SearchBar({
    required this.barKey,
    required this.barLink,
    required this.searching,
    required this.listening,
    required this.autofocus,
    required this.searchText,
    required this.searchFocus,
    required this.onSearch,
    required this.onMic,
    required this.onQueryChanged,
    required this.onClose,
  });

  /// Microfone: azul parado, vermelho ouvindo.
  Widget _mic() {
    return IconButton(
      key: const Key('home-search-voz'),
      tooltip: listening ? 'Parar de ouvir' : 'Buscar por voz',
      onPressed: onMic,
      icon: Icon(
        listening ? Icons.mic_rounded : Icons.mic_none_rounded,
        color: listening ? ExpoGoColors.error : ExpoGoColors.primary,
      ),
    );
  }

  static const _hintStyle = TextStyle(
    color: ExpoGoColors.textSecondary,
    fontSize: 16,
  );

  static const double _height = 56;

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: barLink,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_height / 2),
          boxShadow: _floatShadow,
        ),
        child: Material(
          key: barKey,
          color: ExpoGoColors.surface,
          borderRadius: BorderRadius.circular(_height / 2),
          child: SizedBox(
            height: _height,
            child: searching ? _field() : _button(),
          ),
        ),
      ),
    );
  }

  Widget _button() {
    // A área de toque da busca ocupa a altura toda da barra.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: 'Para onde você quer ir? Buscar destino',
            excludeSemantics: true,
            child: InkWell(
              key: const Key('home-search'),
              borderRadius: BorderRadius.circular(_height / 2),
              onTap: onSearch,
              child: const Padding(
                padding: EdgeInsets.only(left: ExpoGoSpacing.lg),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, color: ExpoGoColors.primary),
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
          ),
        ),
        _mic(),
        const Padding(
          padding: EdgeInsets.only(right: ExpoGoSpacing.xs),
          child: ProfileButton(onDark: false),
        ),
      ],
    );
  }

  Widget _field() {
    return Padding(
      padding: const EdgeInsets.only(
        left: ExpoGoSpacing.lg,
        right: ExpoGoSpacing.lg,
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, color: ExpoGoColors.primary),
          const SizedBox(width: ExpoGoSpacing.md),
          Expanded(
            child: TextField(
              key: const Key('home-search-campo'),
              controller: searchText,
              focusNode: searchFocus,
              autofocus: autofocus,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                color: ExpoGoColors.textPrimary,
                fontSize: 16,
              ),
              // Todas as bordas explícitas: `InputDecoration.collapsed` só
              // zera `border`, e o tema do app preencheria `focusedBorder`
              // (contorno azul) e `enabledBorder` (cinza) — um segundo campo
              // dentro da barra. A barra branca é a única moldura.
              decoration: InputDecoration(
                isCollapsed: true,
                hintText: listening
                    ? 'Ouvindo… fale o destino'
                    : 'Para onde você quer ir?',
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
          _mic(),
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

/// "Pergunte" e os três atalhos em chips, roláveis na horizontal (como as
/// categorias dos apps de mapa). Cada atalho abre a escolha do destino na
/// aba dele; "Pergunte" abre o assistente.
class _Shortcuts extends StatelessWidget {
  final VoidCallback onAsk;
  final ValueChanged<DestinationTab> onSelected;

  const _Shortcuts({required this.onAsk, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _barInset),
        clipBehavior: Clip.none,
        children: [
          _ShortcutChip(
            key: const Key('home-pergunte'),
            icon: Icons.auto_awesome_rounded,
            label: 'Pergunte',
            highlighted: true,
            onTap: onAsk,
          ),
          _ShortcutChip(
            key: const Key('home-shortcut-expositores'),
            icon: Icons.storefront_rounded,
            label: 'Expositores',
            onTap: () => onSelected(DestinationTab.expositores),
          ),
          _ShortcutChip(
            key: const Key('home-shortcut-ruas'),
            icon: Icons.add_road_rounded,
            label: 'Ruas e avenidas',
            onTap: () => onSelected(DestinationTab.ruas),
          ),
          _ShortcutChip(
            key: const Key('home-shortcut-pois'),
            icon: Icons.star_rounded,
            label: 'Pontos de interesse',
            onTap: () => onSelected(DestinationTab.pois),
          ),
        ],
      ),
    );
  }
}

/// Chip de atalho: ícone azul e rótulo, em pílula branca.
class _ShortcutChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Contorno azul (o "Pergunte", que não é categoria).
  final bool highlighted;

  const _ShortcutChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Alvo de toque de 48 de altura; a pílula visível tem 36.
      padding: const EdgeInsets.only(right: ExpoGoSpacing.sm),
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Center(
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.md),
              decoration: BoxDecoration(
                color: ExpoGoColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: highlighted
                    ? Border.all(color: ExpoGoColors.primary, width: 1.5)
                    : null,
                boxShadow: _floatShadow,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: ExpoGoColors.primary),
                  const SizedBox(width: ExpoGoSpacing.xs + 2),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: ExpoGoColors.textPrimary,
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

/// Marca ExpoGo e a edição em uso, discretas no canto do mapa: o visitante
/// confere de relance qual feira está aberta. Só informa — a edição é
/// escolhida pela organização, automaticamente.
class _BrandChip extends StatelessWidget {
  final String? editionName;

  const _BrandChip({required this.editionName});

  @override
  Widget build(BuildContext context) {
    final name = editionName;
    return Semantics(
      label: name == null ? 'ExpoGo' : 'ExpoGo. Edição em uso: $name',
      excludeSemantics: true,
      child: Container(
        key: const Key('home-edicao'),
        padding: const EdgeInsets.symmetric(
          horizontal: ExpoGoSpacing.md,
          vertical: ExpoGoSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: ExpoGoColors.surface,
          borderRadius: BorderRadius.circular(999),
          boxShadow: _floatShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ExpoGoWordmark(fontSize: 15, showSymbol: false),
            if (name != null) ...[
              Container(
                width: 1,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.sm),
                color: ExpoGoColors.border,
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ExpoGoColors.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Antes de a base da feira terminar de carregar não há referencial para o
/// mapa: o fundo explica, sem inventar planta.
class _MapUnavailable extends StatelessWidget {
  const _MapUnavailable();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Text(
          'O mapa da feira aparece aqui assim que a base terminar de '
          'carregar.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}
