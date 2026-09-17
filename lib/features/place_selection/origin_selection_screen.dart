import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../domain/catalog/place.dart';
import 'destination_selection_screen.dart';

/// Estado explícito do carregamento das origens — nunca um spinner preso
/// para sempre se a fonte falhar.
enum _LoadStatus { loading, loaded, error }

/// "Onde você está?" — escolha da origem entre os pontos de referência
/// reconhecíveis do catálogo (Fase 4.2, `PlaceCatalog.listOrigins`).
///
/// Nunca mostra id técnico (`P|PAxxxx`) como informação principal; nunca
/// infere a posição por GPS, sensor ou pedômetro — a origem continua
/// sendo sempre uma escolha explícita do usuário (CLAUDE.md §9).
class OriginSelectionScreen extends StatefulWidget {
  final NavigationSessionController controller;

  /// Fonte das origens. Por padrão usa
  /// `controller.placeCatalog!.listOrigins()` (base real); testes de
  /// widget injetam uma lista pronta, sem tocar em SQLite.
  final Future<List<Place>> Function()? loadOrigins;

  /// Chamado ao escolher uma origem. Por padrão delega a
  /// `controller.selectOrigin`; testes de widget podem injetar um espião
  /// sem precisar de um controller com banco real aberto.
  final void Function(Place)? onSelect;

  const OriginSelectionScreen({
    super.key,
    required this.controller,
    this.loadOrigins,
    this.onSelect,
  });

  @override
  State<OriginSelectionScreen> createState() => _OriginSelectionScreenState();
}

class _OriginSelectionScreenState extends State<OriginSelectionScreen> {
  _LoadStatus _status = _LoadStatus.loading;
  List<Place> _origins = const [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Carrega as origens. Reexecutado pelo "Tentar novamente" — nunca deixa
  /// a tela presa em carregamento indefinido se a fonte falhar, e nunca
  /// expõe a exceção técnica ao usuário.
  Future<void> _load() async {
    // Só chama `setState` aqui numa reexecução (retry): na primeira
    // chamada, disparada por `initState`, `_status` já nasce `loading` —
    // chamar `setState` nesse momento seria durante a construção do
    // widget.
    if (_status != _LoadStatus.loading) {
      setState(() => _status = _LoadStatus.loading);
    }

    final loader =
        widget.loadOrigins ??
        () => widget.controller.placeCatalog!.listOrigins();
    try {
      final origins = await loader();
      if (!mounted) return;
      setState(() {
        _origins = origins;
        _status = _LoadStatus.loaded;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = _LoadStatus.error);
    }
  }

  void _select(Place place) {
    (widget.onSelect ?? widget.controller.selectOrigin)(place);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            DestinationSelectionScreen(controller: widget.controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Onde você está?')),
      body: switch (_status) {
        _LoadStatus.loading => const Center(child: CircularProgressIndicator()),
        _LoadStatus.error => _LoadErrorView(onRetry: _load),
        _LoadStatus.loaded => _OriginList(
          origins: _origins,
          query: _query,
          onQueryChanged: (value) => setState(() => _query = value),
          onSelect: _select,
        ),
      },
    );
  }
}

class _OriginList extends StatelessWidget {
  final List<Place> origins;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<Place> onSelect;

  const _OriginList({
    required this.origins,
    required this.query,
    required this.onQueryChanged,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final filtered = origins.where((place) {
      if (query.isEmpty) return true;
      final normalized = query.toLowerCase();
      return place.displayName.toLowerCase().contains(normalized) ||
          (place.subtitle?.toLowerCase().contains(normalized) ?? false);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Buscar por rua, avenida ou expositor…',
              border: OutlineInputBorder(),
            ),
            onChanged: onQueryChanged,
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('Nenhum ponto encontrado.'))
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final place = filtered[index];
                    return ListTile(
                      leading: const Icon(Icons.place_outlined),
                      title: Text(place.displayName),
                      subtitle: place.subtitle == null
                          ? null
                          : Text(place.subtitle!),
                      onTap: () => onSelect(place),
                    );
                  },
                ),
        ),
      ],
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
