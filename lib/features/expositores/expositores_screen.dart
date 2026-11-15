import 'package:flutter/material.dart';


import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/search/search_text.dart';
import '../../data/base_espacial/catalogo_rows.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../common/expogo_messages.dart';
import '../common/favorite_button.dart';
import '../common/store_feedback.dart';
import '../common/navy_header.dart';
import '../common/place_visuals.dart';
import '../shell/app_shell.dart' show AppShellScope, ExpoGoAppScope;
import 'expositor_details_screen.dart';

/// Ordenações oferecidas ao visitante. Não há ordenação por código: o
/// código interno do expositor não aparece na tela (F5.2).
enum ExpositorOrder { nomeAZ, nomeZA }

/// Expositores — "Não sei exatamente onde quero ir" / "quero descobrir".
///
/// Descoberta por **filtros estruturados** sobre os dados reais da base:
/// categoria, região, ordenação, "só favoritos" e quantidade de resultados
/// (de 1 a 5, ou todos — ex.: categoria Flores, até 3). Categorias e
/// regiões são lidas dos próprios dados — nenhuma é inventada.
///
/// Deslizar um expositor para a direita o coloca em "Minhas visitas". Não há "mais próximo", popularidade, avaliação nem
/// recomendação: a base não tem esses dados, e o ExpoGo não sabe onde o
/// visitante está.
class ExpositoresScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Fonte da lista. Por padrão o catálogo real; testes injetam linhas.
  final Future<List<ExpositorCatalogRow>> Function()? loadRows;

  const ExpositoresScreen({super.key, required this.controller, this.loadRows});

  @override
  State<ExpositoresScreen> createState() => _ExpositoresScreenState();
}

class _ExpositoresScreenState extends State<ExpositoresScreen> {
  Future<List<ExpositorCatalogRow>>? _rows;
  String _query = '';

  /// O texto do campo de busca: "Limpar filtros" esvazia o campo também,
  /// não só a consulta.
  final _search = TextEditingController();
  String? _category;
  String? _region;
  ExpositorOrder _order = ExpositorOrder.nomeAZ;

  /// Só os expositores favoritados (Minha feira).
  bool _onlyFavorites = false;

  /// Até quantos resultados mostrar (1 a 5); `null` mostra todos.
  int? _limit;

  Future<List<ExpositorCatalogRow>> _load() {
    final loader =
        widget.loadRows ??
        () async {
          final catalog = widget.controller.placeCatalog;
          if (catalog == null) return const <ExpositorCatalogRow>[];
          return catalog.listExpositorRows();
        };
    return loader();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rows ??= _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _hasFilters =>
      _query.isNotEmpty ||
      _category != null ||
      _region != null ||
      _onlyFavorites ||
      _limit != null ||
      _order != ExpositorOrder.nomeAZ;

  void _clear() => setState(() {
    _search.clear();
    _query = '';
    _category = null;
    _region = null;
    _onlyFavorites = false;
    _limit = null;
    _order = ExpositorOrder.nomeAZ;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NavyHeader(
            title: 'Expositores',
            subtitle: 'Descubra expositores da feira',
            // Busca em pílula clara, como a do Início.
            bottom: TextField(
              key: const Key('expositores-busca'),
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Buscar expositor ou categoria...',
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: ExpoGoColors.primary,
                ),
                filled: true,
                fillColor: ExpoGoColors.background,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: const BorderSide(color: ExpoGoColors.primary),
                ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<ExpositorCatalogRow>>(
              future: _rows,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() => _rows = _load()),
                      child: const Text('Tentar novamente'),
                    ),
                  );
                }
                final store = ExpoGoAppScope.storeOf(context);
                final rows = snapshot.data ?? const <ExpositorCatalogRow>[];
                // Com o filtro de favoritos, a lista acompanha o que o
                // visitante favorita ou desfavorita.
                return store == null
                    ? _body(rows, null)
                    : ListenableBuilder(
                        listenable: store,
                        builder: (context, _) => _body(rows, store),
                      );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(List<ExpositorCatalogRow> rows, MinhaFeiraStore? store) {
    final theme = Theme.of(context);
    // Categorias e regiões **presentes nos dados**, por frequência.
    final categories = _byFrequency(rows.map((r) => r.categoria));
    final regions = _byFrequency(rows.map((r) => r.regiao))..sort();

    final matches = rows.where((r) {
      if (_category != null && r.categoria != _category) return false;
      if (_region != null && r.regiao != _region) return false;
      if (_onlyFavorites &&
          !(store?.isFavorite(SavedPlaceKind.expositor, r.idExpositor) ??
              false)) {
        return false;
      }
      return matchesAnySearch([r.nome, r.idExpositor, r.categoria], _query);
    }).toList();
    matches.sort(switch (_order) {
      ExpositorOrder.nomeAZ => (a, b) => a.nome.compareTo(b.nome),
      ExpositorOrder.nomeZA => (a, b) => b.nome.compareTo(a.nome),
    });
    final shown = _limit == null ? matches : matches.take(_limit!).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: ExpoGoSpacing.xl),
      children: [
        const SizedBox(height: ExpoGoSpacing.md),
        SizedBox(
          height: 92,
          child: ListView(
            key: const Key('expositores-categorias'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.lg),
            children: [
              for (final c in categories)
                _CategoryChip(
                  label: c,
                  icon: categoryIcon(c),
                  selected: _category == c,
                  onTap: () =>
                      setState(() => _category = _category == c ? null : c),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.sm,
            ExpoGoSpacing.screen,
            0,
          ),
          child: Wrap(
            spacing: ExpoGoSpacing.sm,
            runSpacing: ExpoGoSpacing.xs,
            children: [
              _MenuChip<String?>(
                key: const Key('filtro-regiao'),
                label: _region ?? 'Região',
                active: _region != null,
                options: [
                  (null, 'Todas as regiões'),
                  for (final r in regions) (r, r),
                ],
                onSelected: (v) => setState(() => _region = v),
              ),
              _MenuChip<ExpositorOrder>(
                key: const Key('filtro-ordenar'),
                label: switch (_order) {
                  ExpositorOrder.nomeAZ => 'Ordenar',
                  ExpositorOrder.nomeZA => 'Nome (Z–A)',
                },
                active: _order != ExpositorOrder.nomeAZ,
                options: const [
                  (ExpositorOrder.nomeAZ, 'Nome (A–Z)'),
                  (ExpositorOrder.nomeZA, 'Nome (Z–A)'),
                ],
                onSelected: (v) => setState(() => _order = v),
              ),
              _MenuChip<int?>(
                key: const Key('filtro-quantidade'),
                label: _limit == null ? 'Quantidade' : 'Até $_limit',
                active: _limit != null,
                options: const [
                  (1, '1'),
                  (2, '2'),
                  (3, '3'),
                  (4, '4'),
                  (5, '5'),
                  (null, 'Todos'),
                ],
                onSelected: (v) => setState(() => _limit = v),
              ),
              if (store != null && store.isLoaded)
                _ToggleChip(
                  key: const Key('filtro-favoritos'),
                  icon: Icons.star_rounded,
                  label: 'Favoritos',
                  active: _onlyFavorites,
                  onTap: () => setState(() => _onlyFavorites = !_onlyFavorites),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.md,
            ExpoGoSpacing.sm,
            ExpoGoSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  shown.length < matches.length
                      ? 'Mostrando ${shown.length} de ${matches.length} '
                            'expositores'
                      : '${matches.length} '
                            '${matches.length == 1 ? 'expositor encontrado' : 'expositores encontrados'}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (_hasFilters)
                TextButton(
                  // O tema dá largura mínima infinita aos botões; numa linha
                  // o tamanho precisa ser explícito.
                  style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: _clear,
                  child: const Text('Limpar filtros'),
                ),
            ],
          ),
        ),
        if (store != null && store.isLoaded && shown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.screen,
              0,
              ExpoGoSpacing.screen,
              ExpoGoSpacing.sm,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.swipe_right_alt_rounded,
                  size: 16,
                  color: ExpoGoColors.textSecondary,
                ),
                const SizedBox(width: ExpoGoSpacing.xs),
                Expanded(
                  child: Text(
                    'Deslize um expositor para a direita para colocá-lo em '
                    'Minhas visitas.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        if (shown.isEmpty && _onlyFavorites)
          const ExpoGoEmptyState(
            compact: true,
            icon: Icons.star_outline_rounded,
            title: 'Nenhum favorito com esses filtros.',
            message: 'Toque na estrela de um expositor para guardá-lo.',
          ),
        for (final r in shown)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.screen,
              0,
              ExpoGoSpacing.screen,
              ExpoGoSpacing.sm,
            ),
            child: _PlanSwipe(
              row: r,
              store: store,
              child: _ExpositorCard(
                row: r,
                onTap: () => openExpositorDetails(
                  context,
                  widget.controller,
                  r.idExpositor,
                ),
              ),
            ),
          ),
      ],
    );
  }

  static List<String> _byFrequency(Iterable<String?> values) {
    final counts = <String, int>{};
    for (final v in values) {
      if (v == null || v.trim().isEmpty) continue;
      counts[v] = (counts[v] ?? 0) + 1;
    }
    return counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  }
}

/// Ícone de uma categoria real (por palavra-chave); categorias sem ícone
/// próprio usam um genérico — o rótulo é sempre o texto da base.
IconData categoryIcon(String category) {
  final c = normalizeForSearch(category);
  if (c.contains('decora')) return Icons.chair_rounded;
  if (c.contains('utilidade')) return Icons.kitchen_rounded;
  if (c.contains('presente')) return Icons.card_giftcard_rounded;
  if (c.contains('flor')) return Icons.local_florist_rounded;
  if (c.contains('textil')) return Icons.checkroom_rounded;
  if (c.contains('festa')) return Icons.celebration_rounded;
  return Icons.category_rounded;
}

class _CategoryChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.xs),
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Categoria $label',
        excludeSemantics: true,
        child: Material(
          color: selected ? ExpoGoColors.primarySoft : ExpoGoColors.surface,
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          child: InkWell(
            key: Key('categoria-$label'),
            borderRadius: BorderRadius.circular(ExpoGoRadius.md),
            onTap: onTap,
            child: Container(
              width: 84,
              padding: const EdgeInsets.all(ExpoGoSpacing.sm),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                border: Border.all(
                  color: selected ? ExpoGoColors.primary : ExpoGoColors.border,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: ExpoGoColors.primary),
                  const SizedBox(height: ExpoGoSpacing.xs),
                  Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, height: 1.15),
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

/// Deslizar para a direita põe o expositor em "Minhas visitas" (no fim dos
/// planejados). O cartão não sai da lista: volta ao lugar, e um aviso com
/// "Desfazer" some sozinho. Sem armazenamento local, não há gesto.
class _PlanSwipe extends StatelessWidget {
  final ExpositorCatalogRow row;
  final MinhaFeiraStore? store;
  final Widget child;

  const _PlanSwipe({required this.row, required this.store, required this.child});

  Future<bool> _plan(BuildContext context) async {
    final store = this.store!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    void show(SnackBar bar) {
      if (messenger == null || !messenger.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(bar);
    }

    if (store.isInVisits(row.idExpositor)) {
      show(SnackBar(content: Text('${row.nome} já está nas suas visitas.')));
      return false;
    }
    final saved = SavedPlace(
      kind: SavedPlaceKind.expositor,
      id: row.idExpositor,
      name: row.nome,
      category: row.categoria,
    );
    final ok = await saveWithFeedback(context, () => store.addVisit(saved));
    if (ok) {
      show(SnackBar(
        content: Text('${row.nome} adicionado às suas visitas.'),
        persist: false,
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () async {
            try {
              await store.removeVisit(row.idExpositor);
            } on MinhaFeiraStoreException catch (e) {
              show(SnackBar(content: Text(storeFailureMessage(e))));
            }
          },
        ),
      ));
    }
    // O cartão sempre volta ao lugar: a lista de expositores não muda.
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final store = this.store;
    if (store == null || !store.isLoaded) return child;
    return Dismissible(
      key: ValueKey('planejar-${row.idExpositor}'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.4},
      background: Container(
        key: const Key('expositores-swipe-visitas'),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: ExpoGoSpacing.lg),
        decoration: BoxDecoration(
          color: ExpoGoColors.primary,
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        ),
        child: Row(
          children: [
            const Icon(Icons.event_note_rounded, color: Colors.white),
            const SizedBox(width: ExpoGoSpacing.sm),
            Text(
              'Adicionar às visitas',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
      confirmDismiss: (_) => _plan(context),
      child: child,
    );
  }
}

/// Filtro liga/desliga em forma de chip (ex.: só favoritos).
class _ToggleChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ToggleChip({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: 'Só $label',
      excludeSemantics: true,
      child: Material(
        color: active ? ExpoGoColors.primarySoft : ExpoGoColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(
            color: active ? ExpoGoColors.primary : ExpoGoColors.border,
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
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: active ? ExpoGoColors.favorite : ExpoGoColors.textSecondary,
                ),
                const SizedBox(width: ExpoGoSpacing.xs),
                Text(
                  label,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Filtro em forma de chip que abre um menu de opções.
class _MenuChip<T> extends StatelessWidget {
  final String label;
  final bool active;
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;

  const _MenuChip({
    super.key,
    required this.label,
    required this.active,
    required this.options,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: label,
      onSelected: (i) => onSelected(options[i].$1),
      itemBuilder: (_) => [
        for (var i = 0; i < options.length; i++)
          PopupMenuItem(value: i, child: Text(options[i].$2)),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: ExpoGoSpacing.md,
          vertical: ExpoGoSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: active ? ExpoGoColors.primarySoft : ExpoGoColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? ExpoGoColors.primary : ExpoGoColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Icon(Icons.expand_more_rounded, size: 18),
          ],
        ),
      ),
    );
  }
}

class _ExpositorCard extends StatelessWidget {
  final ExpositorCatalogRow row;
  final VoidCallback onTap;

  const _ExpositorCard({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final place = Place(
      id: 'expositor:${row.idExpositor}',
      type: PlaceType.expositor,
      displayName: row.nome,
      subtitle: row.categoria,
      technicalId: row.idExpositor,
    );
    final shell = AppShellScope.maybeOf(context);
    final reference = row.referenciaProxima?.trim();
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
          // Nome, categoria e referência: cartão proporcional ao conteúdo.
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.md,
            ExpoGoSpacing.md,
            ExpoGoSpacing.xs,
            ExpoGoSpacing.md,
          ),
          child: Row(
            children: [
              PlaceBadge(place: place, size: 44),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.nome,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: ExpoGoColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    // Só o que ajuda o visitante: o código interno
                    // (`EXP001`) e a região ficam fora do cartão — a região
                    // continua no filtro da lista. A referência próxima
                    // (rua e avenida) ajuda a localizar o estande.
                    if (row.categoria != null &&
                        row.categoria!.trim().isNotEmpty)
                      Text(row.categoria!, style: theme.textTheme.bodySmall),
                    if (reference != null && reference.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.place_outlined,
                              size: 14,
                              color: ExpoGoColors.textSecondary,
                            ),
                            const SizedBox(width: 2),
                            Flexible(
                              child: Text(
                                reference,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              // "Como chegar" direto da lista: o mesmo fluxo de rota dos
              // detalhes (a escolha da origem vem a seguir).
              if (shell != null)
                IconButton(
                  key: Key('expositor-rota-${row.idExpositor}'),
                  tooltip: 'Como chegar',
                  icon: const Icon(
                    Icons.directions_rounded,
                    color: ExpoGoColors.primary,
                  ),
                  onPressed: () => shell.startRouteTo(place),
                ),
              FavoriteButton(
                place: SavedPlace(
                  kind: SavedPlaceKind.expositor,
                  id: row.idExpositor,
                  name: row.nome,
                  category: row.categoria,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
