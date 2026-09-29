import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/search/search_text.dart';
import '../../domain/catalog/place.dart';
import '../route/recommended_route_screen.dart';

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

  const DestinationSelectionScreen({
    super.key,
    required this.controller,
    this.loadDestinations,
    this.onSelect,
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
  PlaceType? _typeFilter;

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
    final pois = await catalog.listPois();
    return [...expositores, ...pois];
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
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RecommendedRouteScreen(controller: widget.controller),
      ),
    );
    if (!mounted) return;
    setState(() => _selecting = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Para onde você quer ir?')),
      body: switch (_status) {
        _LoadStatus.loading => const Center(child: CircularProgressIndicator()),
        _LoadStatus.error => _LoadErrorView(onRetry: _load),
        _LoadStatus.loaded => _DestinationList(
          destinations: _destinations,
          query: _query,
          typeFilter: _typeFilter,
          selecting: _selecting,
          onQueryChanged: (value) => setState(() => _query = value),
          onTypeFilterChanged: (type) => setState(() => _typeFilter = type),
          onSelect: _select,
        ),
      },
    );
  }
}

class _DestinationList extends StatelessWidget {
  final List<Place> destinations;
  final String query;
  final PlaceType? typeFilter;
  final bool selecting;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<PlaceType?> onTypeFilterChanged;
  final ValueChanged<Place> onSelect;

  const _DestinationList({
    required this.destinations,
    required this.query,
    required this.typeFilter,
    required this.selecting,
    required this.onQueryChanged,
    required this.onTypeFilterChanged,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    // Busca tolerante a caixa e acento: parte dos nomes cadastrados tem
    // acento ("Praça de Alimentação") e parte não ("AGUA E CAFÉ ABCasa
    // Fair"), então nenhuma das grafias pode ser exigida do visitante.
    final filtered = destinations.where((place) {
      if (typeFilter != null && place.type != typeFilter) return false;
      return matchesAnySearch([place.displayName, place.subtitle], query);
    }).toList();

    return Column(
      children: [
        // Feedback visual simples de que uma seleção está em andamento —
        // junto da trava em [selecting], que já desabilita os itens.
        if (selecting) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Buscar expositor, banheiro ou local…',
              border: OutlineInputBorder(),
            ),
            onChanged: onQueryChanged,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            children: [
              _TypeFilterChip(
                label: 'Todos',
                selected: typeFilter == null,
                onSelected: () => onTypeFilterChanged(null),
              ),
              _TypeFilterChip(
                label: 'Expositores',
                selected: typeFilter == PlaceType.expositor,
                onSelected: () => onTypeFilterChanged(PlaceType.expositor),
              ),
              _TypeFilterChip(
                label: 'Banheiros',
                selected: typeFilter == PlaceType.wc,
                onSelected: () => onTypeFilterChanged(PlaceType.wc),
              ),
              // "Outros locais", não "POIs": ponto de interesse é termo
              // interno do catálogo, não vocabulário de visitante. O
              // conceito interno (`PlaceType.poi`) continua o mesmo.
              _TypeFilterChip(
                label: 'Outros locais',
                selected: typeFilter == PlaceType.poi,
                onSelected: () => onTypeFilterChanged(PlaceType.poi),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('Nenhum destino encontrado.'))
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final place = filtered[index];
                    return ListTile(
                      leading: Icon(_iconOf(place.type)),
                      title: Text(place.displayName),
                      subtitle: place.subtitle == null
                          ? null
                          : Text(place.subtitle!),
                      onTap: selecting ? null : () => onSelect(place),
                    );
                  },
                ),
        ),
      ],
    );
  }

  static IconData _iconOf(PlaceType type) => switch (type) {
    PlaceType.expositor => Icons.storefront_outlined,
    PlaceType.wc => Icons.wc_outlined,
    PlaceType.poi => Icons.local_cafe_outlined,
    PlaceType.referencePoint => Icons.place_outlined,
    PlaceType.crossing => Icons.signpost_outlined,
  };
}

class _TypeFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  const _TypeFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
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
