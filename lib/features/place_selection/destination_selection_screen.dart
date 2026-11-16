import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/search/search_text.dart';
import '../../domain/catalog/crossing.dart';
import '../../domain/catalog/place.dart';
import '../common/place_visuals.dart';
import '../common/favorite_button.dart';
import 'crossing_picker.dart';
import 'route_flow.dart';

/// Abas da escolha de destino, como na referência visual.
enum DestinationTab {
  /// Expositores (stands).
  expositores,

  /// Cruzamentos de rua com avenida.
  ruas,

  /// Pontos de interesse, banheiros incluídos.
  pois,
}

/// Estado explícito do carregamento dos destinos — nunca um spinner preso
/// para sempre se a fonte falhar.
enum _LoadStatus { loading, loaded, error }

/// "Para onde você quer ir?" — escolha do destino entre expositores,
/// banheiros e demais POIs do catálogo (Fase 4.2, `listExpositores` +
/// `listPois`).
///
/// Nunca escolhe um único ponto de aproximação de expositor — isso
/// continua fora desta fase, é responsabilidade do `MulticriteriaRouter`
/// (Fase 4.4). Nunca deixa um POI sem nó roteável prosseguir como destino
/// (ver [_DestinationSelectionScreenState._select]).
///
/// ## Nenhuma escolha por proximidade (Fase 4.6A.1)
///
/// Quando a busca devolve vários locais equivalentes, **todos** aparecem
/// individualmente e o visitante escolhe. Nada é decidido em silêncio —
/// nem o primeiro da lista, nem o de menor id, nem o "mais próximo", nem o
/// de menor custo de rota. Escolher pelo custo seria especialmente ruim:
/// exigiria rotear antes de o usuário pedir e transformaria uma decisão
/// dele numa otimização invisível.
///
/// Na base atual existe um único "AGUA E CAFÉ ABCasa Fair" cadastrado, e
/// nenhum POI novo foi criado nesta fase. A lista simplesmente continua
/// correta se um dia houver mais de um.
///
/// ## Fluxo
///
/// Escolher o destino leva direto para `RecommendedRouteScreen`. A antiga
/// `TripSummaryScreen` saiu do caminho: ela repetia origem e destino numa
/// tela só para pedir "Continuar", e a tela de rota já mostra as duas
/// coisas junto do resultado.
class DestinationSelectionScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Fonte dos destinos (expositores + POIs). Por padrão combina
  /// `listExpositores()` e `listPois()` do catálogo real; testes de
  /// widget injetam uma lista pronta, sem tocar em SQLite.
  final Future<List<Place>> Function()? loadDestinations;

  /// Chamado ao escolher um destino. Por padrão delega a
  /// `controller.selectDestination` (que resolve roteabilidade real);
  /// testes de widget podem injetar um espião — inclusive lançando
  /// [PlaceNotRoutableException] ou qualquer outro erro — sem precisar de
  /// um controller com banco real aberto.
  final Future<void> Function(Place)? onSelect;

  /// Aba aberta ao entrar (a do atalho tocado na Home); `null` abre em
  /// Expositores.
  final DestinationTab? initialTab;

  /// Abre com o teclado no campo de busca (busca "Para onde você quer
  /// ir?" da Home).
  final bool autofocusSearch;

  /// Mostra as abas das três categorias. `false` (atalhos do Início):
  /// só a categoria de [initialTab], com o título dela.
  final bool showTabs;

  /// Cruzamentos agrupados por rua, para a escolha em duas etapas da aba
  /// "Ruas e Avenidas". Por padrão o catálogo real; testes injetam o seu.
  final Future<Map<String, List<Crossing>>> Function()? loadCrossings;

  const DestinationSelectionScreen({
    super.key,
    required this.controller,
    this.loadDestinations,
    this.onSelect,
    this.initialTab,
    this.autofocusSearch = false,
    this.showTabs = true,
    this.loadCrossings,
  });

  @override
  State<DestinationSelectionScreen> createState() =>
      _DestinationSelectionScreenState();
}

class _DestinationSelectionScreenState
    extends State<DestinationSelectionScreen> {
  _LoadStatus _status = _LoadStatus.loading;
  List<Place> _destinations = const [];
  String _query = '';
  late DestinationTab _tab = widget.initialTab ?? DestinationTab.expositores;

  /// Trava seleções concorrentes: enquanto uma seleção assíncrona está
  /// pendente, nenhuma outra pode começar. Sem isso, dois toques rápidos
  /// disparariam duas resoluções de roteabilidade em paralelo, e a que
  /// terminasse por último sobrescreveria `_destination` e empilharia uma
  /// segunda navegação — possivelmente para um lugar diferente do que o
  /// usuário viu por último na tela.
  bool _selecting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Carrega os destinos. Reexecutado pelo "Tentar novamente" — nunca
  /// deixa a tela presa em carregamento indefinido se a fonte falhar, e
  /// nunca expõe a exceção técnica ao usuário.
  Future<void> _load() async {
    if (_status != _LoadStatus.loading) {
      setState(() => _status = _LoadStatus.loading);
    }

    final loader = widget.loadDestinations ?? _loadFromCatalog;
    try {
      final destinations = await loader();
      if (!mounted) return;
      setState(() {
        _destinations = destinations;
        _status = _LoadStatus.loaded;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = _LoadStatus.error);
    }
  }

  Future<List<Place>> _loadFromCatalog() async {
    final catalog = widget.controller.placeCatalog!;
    final expositores = await catalog.listExpositores();
    final pois = await catalog.listPoiDestinations();
    // Ruas e Avenidas não entram na lista corrida: a aba usa a escolha em
    // duas etapas ([CrossingViaList]), com os cruzamentos da estrutura.
    return [...expositores, ...pois];
  }

  Future<Map<String, List<Crossing>>> _loadCrossings() =>
      (widget.loadCrossings ??
          () => widget.controller.placeCatalog!.crossingsByRua())();

  /// Uma via foi escolhida na aba "Ruas e Avenidas": só os cruzamentos
  /// dela. O cruzamento escolhido segue como destino ([_select]); o
  /// serviço de rota já aceita cruzamento — o nó é o próprio destino.
  void _openCrossings(
    BuildContext listContext,
    ViaKind kind,
    String via,
    List<Crossing> crossings,
  ) {
    Navigator.of(listContext).push(
      MaterialPageRoute(
        builder: (_) => CrossingSecondStepScreen(
          kind: kind,
          via: via,
          crossings: crossings,
          onCrossing: (_, crossing) => _select(crossing.asOriginPlace),
        ),
      ),
    );
  }

  /// Confirma a seleção. POI/banheiro sem nó roteável nunca prosseguem —
  /// `selectDestination` lança [PlaceNotRoutableException] em vez de
  /// fabricar um nó, e a tela traduz isso numa mensagem amigável, sem
  /// expor o motivo técnico. Qualquer outra falha inesperada recebe uma
  /// mensagem genérica, pelo mesmo motivo.
  ///
  /// Reentrância bloqueada por [_selecting]: uma segunda chamada enquanto
  /// a primeira está pendente é ignorada, então no máximo uma seleção
  /// chega a `Navigator.push`. Todo acesso a `context`/`setState` depois
  /// de um `await` é precedido por `if (!mounted) return` — se o usuário
  /// abandonar esta tela antes da conclusão, a conclusão tardia não
  /// navega nem atualiza nada.
  Future<void> _select(Place place) async {
    if (_selecting) return;
    setState(() => _selecting = true);

    final select = widget.onSelect ?? widget.controller.selectDestination;
    try {
      await select(place);
    } on PlaceNotRoutableException {
      if (!mounted) return;
      setState(() => _selecting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Este local ainda não está disponível para navegação.'),
        ),
      );
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _selecting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível selecionar este destino. Tente novamente.',
          ),
        ),
      );
      return;
    }

    if (!mounted) return;
    // `_selecting` continua true enquanto a tela de rota está no topo —
    // só volta a false quando o usuário retorna a esta tela (`push`
    // resolve no pop), o que também evita reentrância no intervalo entre
    // o fim do `await select(place)` e o `push` em si.
    // Origem ainda não dita → "De onde você vai começar?"; senão, a rota
    // recomendada (tela cheia).
    await continueAfterDestination(context, widget.controller);
    if (!mounted) return;
    setState(() => _selecting = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: switch (_status) {
        _LoadStatus.loading => const Center(child: CircularProgressIndicator()),
        _LoadStatus.error => _LoadErrorView(onRetry: _load),
        _LoadStatus.loaded => _DestinationList(
          destinations: _destinations,
          query: _query,
          tab: _tab,
          showTabs: widget.showTabs,
          selecting: _selecting,
          autofocusSearch: widget.autofocusSearch,
          onQueryChanged: (value) => setState(() => _query = value),
          onTabChanged: (tab) => setState(() => _tab = tab),
          onSelect: _select,
          crossings: CrossingViaList(
            key: const Key('destino-ruas'),
            load: _loadCrossings,
            query: _query,
            onVia: _openCrossings,
          ),
        ),
      },
    );
  }
}

bool _inTab(Place place, DestinationTab tab) => switch (tab) {
  DestinationTab.expositores => place.type == PlaceType.expositor,
  DestinationTab.ruas => place.type == PlaceType.crossing,
  DestinationTab.pois =>
    place.type == PlaceType.poi || place.type == PlaceType.wc,
};

class _DestinationList extends StatelessWidget {
  final List<Place> destinations;
  final String query;
  final DestinationTab tab;
  final bool showTabs;
  final bool selecting;
  final bool autofocusSearch;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<DestinationTab> onTabChanged;
  final ValueChanged<Place> onSelect;

  /// Conteúdo da aba "Ruas e Avenidas" (escolha em duas etapas).
  final Widget crossings;

  const _DestinationList({
    required this.destinations,
    required this.query,
    required this.tab,
    required this.showTabs,
    required this.crossings,
    required this.selecting,
    this.autofocusSearch = false,
    required this.onQueryChanged,
    required this.onTabChanged,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Busca tolerante a caixa e acento, pelo nome e pelo código.
    final filtered = destinations.where((place) {
      if (!_inTab(place, tab)) return false;
      return matchesAnySearch([
        place.displayName,
        place.subtitle,
        placeCode(place),
      ], query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selecting) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            0,
            ExpoGoSpacing.screen,
            ExpoGoSpacing.lg,
          ),
          child: Text(
            showTabs
                ? 'Para onde você\nquer ir?'
                : switch (tab) {
                    DestinationTab.expositores => 'Expositores',
                    DestinationTab.ruas => 'Ruas e avenidas',
                    DestinationTab.pois => 'Pontos de interesse',
                  },
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: ExpoGoColors.textPrimary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.screen),
          child: TextField(
            autofocus: autofocusSearch,
            // Busca em pílula clara, como a do Início.
            decoration: InputDecoration(
              hintText: switch (tab) {
                DestinationTab.expositores => 'Buscar expositor...',
                DestinationTab.ruas => 'Buscar rua ou avenida...',
                DestinationTab.pois => 'Buscar ponto de interesse...',
              },
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: ExpoGoColors.primary,
              ),
              filled: true,
              fillColor: ExpoGoColors.surface,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: const BorderSide(color: ExpoGoColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: const BorderSide(color: ExpoGoColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: const BorderSide(color: ExpoGoColors.primary),
              ),
            ),
            onChanged: onQueryChanged,
          ),
        ),
        if (showTabs)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.lg,
            ExpoGoSpacing.screen,
            ExpoGoSpacing.sm,
          ),
          child: Row(
            children: [
              for (final (value, label) in const [
                (DestinationTab.expositores, 'Expositores'),
                (DestinationTab.ruas, 'Ruas e Avenidas'),
                (DestinationTab.pois, 'POIs'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: ExpoGoSpacing.xs),
                  child: _TabPill(
                    label: label,
                    selected: value == tab,
                    onTap: () => onTabChanged(value),
                  ),
                ),
            ],
          ),
        ),
        if (tab == DestinationTab.ruas)
          Expanded(child: crossings)
        else
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('Nenhum destino encontrado.'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    ExpoGoSpacing.screen,
                    ExpoGoSpacing.sm,
                    ExpoGoSpacing.screen,
                    ExpoGoSpacing.lg,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: ExpoGoSpacing.sm),
                  itemBuilder: (context, index) => _DestinationCard(
                    place: filtered[index],
                    onTap: selecting ? null : () => onSelect(filtered[index]),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Aba em forma de pílula: preenchida quando selecionada.
class _TabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? ExpoGoColors.primary : ExpoGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? ExpoGoColors.primary : ExpoGoColors.border,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ExpoGoSpacing.md,
            vertical: ExpoGoSpacing.sm,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : ExpoGoColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Cartão de um destino: selo, nome e código (ou detalhe).
class _DestinationCard extends StatelessWidget {
  final Place place;
  final VoidCallback? onTap;

  const _DestinationCard({required this.place, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Expositor: a categoria. Ponto de interesse: a localização cadastrada,
    // que distingue homônimos. Nunca o código interno (EXP094, POI002).
    final detail = place.subtitle;
    return Material(
      color: ExpoGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        side: const BorderSide(color: ExpoGoColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ExpoGoSpacing.md),
          child: Row(
            children: [
              PlaceBadge(place: place),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.displayName,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: ExpoGoColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (detail != null)
                      Text(detail, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              FavoriteButton.forPlace(place),
            ],
          ),
        ),
      ),
    );
  }
}

/// Estado de erro de carregamento — mensagem amigável e "Tentar novamente",
/// nunca a exceção técnica (mesmo padrão de `_BootErrorView`, Fase 4.1).
class _LoadErrorView extends StatelessWidget {
  final VoidCallback onRetry;

  const _LoadErrorView({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.red),
            const SizedBox(height: 16),
            const Text(
              'Não foi possível carregar as opções.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onRetry,
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }
}
