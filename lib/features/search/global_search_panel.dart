import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../../domain/catalog/place_search.dart';
import '../../domain/catalog/spoken_place_query.dart';
import '../common/store_feedback.dart';
import '../expositores/expositor_details_screen.dart';
import '../map/route_planning_map_screen.dart';
import '../place_selection/route_flow.dart';
import '../place_selection/searchable_picker.dart';
import '../shell/app_shell.dart';

/// Sugestões da busca global da barra "Para onde você quer ir?" (F5.2),
/// mostradas **na própria Home**, logo abaixo da barra — não é uma tela: o
/// campo é a barra da Home, que passa o termo em [GlobalSearchPanel.query].
///
/// Uma busca só, sem abas, sobre os dados locais (SQLite): expositores,
/// pontos de interesse (banheiros incluídos) e cruzamentos. Funciona sem
/// internet — a base inteira já está no aparelho desde o boot.
///
/// - Sem termo, não mostra nada (a Home aparece normalmente).
/// - Cada sugestão mostra **só** o nome e o endereço legível
///   ([Place.locationLabel], vindo do cadastro) — nenhum id técnico.
/// - Ordem por relevância ([searchPlaces]).
///
/// Ao escolher, só as ações que existem para o tipo:
///
/// - **expositor**: abre os detalhes que já existem (Rotas, Favoritos e
///   Adicionar na lista);
/// - **ponto de interesse**: Rotas (quando ele tem nó roteável) e
///   Favoritos;
/// - **cruzamento**: Rotas.
///
/// "Rotas" segue o fluxo de destino que já existe
/// ([NavigationSessionController.selectDestination] →
/// [continueAfterDestination]): pergunta a origem e calcula a rota. Abrir,
/// pesquisar, favoritar ou fechar a busca não mexem na viagem; se o
/// visitante já está seguindo uma rota, "Rotas" pede confirmação antes de
/// substituí-la.
///
/// Os três atalhos da Home continuam abrindo a escolha por categorias
/// (`DestinationSelectionScreen`), sem mudança.
class GlobalSearchPanel extends StatefulWidget {
  final NavigationSessionController controller;

  /// Termo digitado na barra da Home.
  final String query;

  /// [query] veio do microfone: os resultados associam a fala à base
  /// (`matchSpokenPlaces`) em vez da busca digitada.
  final bool spoken;

  /// Chamado quando um pedido de rota segue para a escolha da origem — a
  /// Home avisa o app em abas, para "Trocar o destino" voltar à busca, e
  /// fecha o teclado.
  final VoidCallback? onRouteRequested;

  /// Fonte dos lugares. Por padrão, o catálogo real (expositores,
  /// cruzamentos e POIs); testes de widget injetam uma lista pronta.
  final Future<List<Place>> Function()? loadPlaces;

  /// Escolhe o lugar como destino. Por padrão,
  /// `controller.selectDestination`.
  final Future<void> Function(Place)? onSelectDestination;

  /// Abre um expositor, recebendo a ação "Criar rota até aqui" da busca.
  /// Por padrão, os detalhes que já existem ([openExpositorDetails]).
  final void Function(
    BuildContext context,
    Place place,
    CreateRouteAction onCreateRoute,
  )?
  onOpenExpositor;

  /// Se um ponto de interesse tem nó roteável. Por padrão,
  /// `PlaceCatalog.routableNodeIdOfPoi`.
  final Future<bool> Function(Place)? isRoutable;

  /// Se o visitante está seguindo uma rota (navegação iniciada). Por
  /// padrão, se o controller tem sessão de checkpoints.
  final bool Function()? hasActiveTrip;

  const GlobalSearchPanel({
    super.key,
    required this.controller,
    required this.query,
    this.spoken = false,
    this.onRouteRequested,
    this.loadPlaces,
    this.onSelectDestination,
    this.onOpenExpositor,
    this.isRoutable,
    this.hasActiveTrip,
  });

  @override
  State<GlobalSearchPanel> createState() => _GlobalSearchPanelState();
}

class _GlobalSearchPanelState extends State<GlobalSearchPanel> {
  PickerStatus _status = PickerStatus.loading;
  List<Place> _places = const [];

  /// Trava de um pedido de rota por vez. Ligada **antes** de qualquer
  /// `pop()` e de qualquer espera (ver [_requestRoute]); desligada sempre no
  /// fim, com sucesso, falha ou cancelamento.
  bool _selecting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_status != PickerStatus.loading) {
      setState(() => _status = PickerStatus.loading);
    }
    try {
      final places = await (widget.loadPlaces ?? _loadFromCatalog)();
      if (!mounted) return;
      setState(() {
        _places = places;
        _status = PickerStatus.loaded;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = PickerStatus.error);
    }
  }

  Future<List<Place>> _loadFromCatalog() async {
    final catalog = widget.controller.placeCatalog!;
    return [
      ...await catalog.listExpositores(),
      for (final lista in (await catalog.crossingsByRua()).values)
        for (final c in lista) c.asOriginPlace,
      ...await catalog.listPoiDestinations(),
    ];
  }

  /// Cruzamento é o próprio nó e expositor tem pontos de aproximação: só
  /// ponto de interesse pode não ter nó roteável.
  Future<bool> _isRoutable(Place place) async {
    if (place.type != PlaceType.poi && place.type != PlaceType.wc) return true;
    if (widget.isRoutable != null) return widget.isRoutable!(place);
    final catalog = widget.controller.placeCatalog;
    if (catalog == null) return false;
    return await catalog.routableNodeIdOfPoi(place.technicalId) != null;
  }

  void _open(Place place) {
    if (place.type == PlaceType.expositor) {
      // "Criar rota até aqui" continua DAQUI: fecha os detalhes e abre o
      // mapa em modo de planejamento, com o destino preenchido; a busca
      // fica por baixo (voltar do mapa volta a ela). O padrão do app
      // recomeçaria a aba Início e apagaria o contexto da busca.
      Future<void> createRoute(
        BuildContext detailsContext,
        Place destination,
      ) => _requestRoute(
        destination,
        closeOverlay: () => Navigator.of(detailsContext).pop(),
        planOnMap: true,
      );
      final open =
          widget.onOpenExpositor ??
          (context, place, onCreateRoute) => openExpositorDetails(
            context,
            widget.controller,
            place.technicalId,
            onCreateRoute: onCreateRoute,
          );
      open(context, place, createRoute);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => _PlaceActionsSheet(
        place: place,
        routable: _isRoutable(place),
        onRoute: () => _requestRoute(
          place,
          closeOverlay: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    );
  }

  bool get _hasActiveTrip =>
      widget.hasActiveTrip?.call() ??
      widget.controller.checkpointSession != null;

  /// Pedido de rota ("Rotas" da folha ou "Criar rota até aqui" dos
  /// detalhes abertos pela busca) — o único caminho, e protegido por
  /// inteiro:
  ///
  /// 1. a trava [_selecting] é conferida e ligada **antes** de tudo: um
  ///    segundo toque (ou uma segunda chamada do callback) antes de a tela
  ///    reconstruir é descartado sem `pop()` nem navegação;
  /// 2. só então a folha/detalhes ([closeOverlay]) é fechada — uma vez;
  /// 3. lugar sem nó roteável é recusado **sem** mexer na viagem atual;
  /// 4. com o visitante seguindo uma rota, pergunta se substitui; "Manter
  ///    rota atual" (ou fechar o diálogo) preserva origem, destino, rota e
  ///    checkpoints;
  /// 5. rota nova: encerra a viagem anterior, escolhe o destino e segue o
  ///    fluxo existente (a origem é perguntada de novo);
  /// 6. a trava é desligada no `finally` — sucesso, falha, cancelamento ou
  ///    tela descartada —, então a busca nunca fica bloqueada.
  ///
  /// Com [planOnMap] ("Criar rota até aqui"), o passo seguinte ao destino é
  /// o mapa em modo de planejamento, e não "De onde você vai começar?".
  Future<void> _requestRoute(
    Place place, {
    VoidCallback? closeOverlay,
    bool planOnMap = false,
  }) async {
    if (_selecting) return;
    _selecting = true;
    setState(() {});
    try {
      closeOverlay?.call();
      // A consulta de roteabilidade vai ao SQLite e pode falhar mesmo depois
      // de a folha ter mostrado "Rotas": nada da viagem foi tocado ainda,
      // então só avisa (no contexto da busca, que continua montada) e o
      // `finally` destrava para uma nova tentativa.
      final bool routable;
      try {
        routable = await _isRoutable(place);
      } catch (_) {
        _showMessage(
          'Não foi possível selecionar este destino. Tente novamente.',
        );
        return;
      }
      if (!routable) {
        _showMessage('Este local ainda não está disponível para navegação.');
        return;
      }
      if (!mounted) return;
      if (_hasActiveTrip && !await _confirmReplaceTrip()) return;
      if (!mounted) return;

      widget.controller.finishNavigation();
      final select =
          widget.onSelectDestination ?? widget.controller.selectDestination;
      try {
        await select(place);
      } on PlaceNotRoutableException {
        _showMessage('Este local ainda não está disponível para navegação.');
        return;
      } catch (_) {
        _showMessage(
          'Não foi possível selecionar este destino. Tente novamente.',
        );
        return;
      }
      if (!mounted) return;
      widget.onRouteRequested?.call();
      if (planOnMap) {
        await openRoutePlanningMap(context, widget.controller);
      } else {
        await continueAfterDestination(context, widget.controller);
      }
    } finally {
      _selecting = false;
      if (mounted) setState(() {});
    }
  }

  /// "Você já está seguindo uma rota…" — `true` só com "Iniciar nova rota".
  Future<bool> _confirmReplaceTrip() async {
    final replace = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('busca-confirmar-troca'),
        content: const Text(
          'Você já está seguindo uma rota. Deseja substituí-la pelo novo '
          'destino?',
        ),
        actions: [
          TextButton(
            key: const Key('busca-manter-rota'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Manter rota atual'),
          ),
          ElevatedButton(
            key: const Key('busca-nova-rota'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Iniciar nova rota'),
          ),
        ],
      ),
    );
    return replace == true;
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.query.trim().isEmpty) return const SizedBox.shrink();
    return Material(
      color: ExpoGoColors.surface,
      elevation: 4,
      child: switch (_status) {
        PickerStatus.loading => const Center(
          child: CircularProgressIndicator(),
        ),
        PickerStatus.error => PickerErrorView(onRetry: _load),
        PickerStatus.loaded => _results(context),
      },
    );
  }

  Widget _results(BuildContext context) {
    final theme = Theme.of(context);
    final results = widget.spoken
        ? matchSpokenPlaces(_places, widget.query)
        : searchPlaces(_places, widget.query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_selecting) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: results.isEmpty
              ? const _Message('Nenhum resultado encontrado.')
              : ListView.separated(
                  padding: EdgeInsets.zero,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final place = results[index];
                    return ListTile(
                      key: Key('busca-resultado-${place.id}'),
                      title: Text(
                        place.displayName,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: place.locationLabel == null
                          ? null
                          : Text(place.locationLabel!),
                      onTap: _selecting ? null : () => _open(place),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message(this.text);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: ExpoGoColors.textSecondary),
        ),
      ),
    );
  }
}

/// Ações de um ponto de interesse ou cruzamento escolhido na busca — só as
/// que existem para o tipo. Favoritos só para POI (cruzamento não é
/// favoritável) e só com o armazenamento local disponível; "Adicionar na
/// lista" não aparece: a lista de visitas é só de expositores.
class _PlaceActionsSheet extends StatelessWidget {
  final Place place;
  final Future<bool> routable;
  final VoidCallback onRoute;

  const _PlaceActionsSheet({
    required this.place,
    required this.routable,
    required this.onRoute,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final store = ExpoGoAppScope.storeOf(context);
    final favoritable =
        place.type == PlaceType.poi || place.type == PlaceType.wc;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ExpoGoSpacing.screen,
          0,
          ExpoGoSpacing.screen,
          ExpoGoSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              place.displayName,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (place.locationLabel != null)
              Text(place.locationLabel!, style: theme.textTheme.bodyMedium),
            const SizedBox(height: ExpoGoSpacing.lg),
            FutureBuilder<bool>(
              future: routable,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.data != true) {
                  return const Text(
                    'Este local ainda não está disponível para navegação.',
                    textAlign: TextAlign.center,
                  );
                }
                return ElevatedButton.icon(
                  key: const Key('busca-acao-rotas'),
                  onPressed: onRoute,
                  icon: const Icon(Icons.directions_rounded),
                  label: const Text('Rotas'),
                );
              },
            ),
            if (favoritable && store != null)
              ListenableBuilder(
                listenable: store,
                builder: (context, _) {
                  if (!store.isLoaded) return const SizedBox.shrink();
                  final saved = SavedPlace(
                    kind: SavedPlaceKind.poi,
                    id: place.technicalId,
                    name: place.displayName,
                    category: place.subtitle,
                  );
                  final on = store.isFavorite(saved.kind, saved.id);
                  return Padding(
                    padding: const EdgeInsets.only(top: ExpoGoSpacing.md),
                    child: OutlinedButton.icon(
                      key: const Key('busca-acao-favoritos'),
                      onPressed: () => saveWithFeedback(
                        context,
                        () => store.toggleFavorite(saved),
                      ),
                      icon: Icon(
                        on ? Icons.star_rounded : Icons.star_outline_rounded,
                      ),
                      label: Text(
                        on
                            ? 'Remover dos favoritos'
                            : 'Adicionar aos favoritos',
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
