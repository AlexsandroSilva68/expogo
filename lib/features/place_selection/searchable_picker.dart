import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/search/search_text.dart';

/// Estado explícito do carregamento — nunca um spinner preso para sempre
/// se a fonte falhar (mesma regra das Fases 4.1/4.3).
enum PickerStatus { loading, loaded, error }

/// Lista pesquisável com estados explícitos, usada por todas as etapas de
/// seleção de origem e pelas listas simples de destino.
///
/// Existe porque a Fase 4.6A.1 passou a ter quatro listas com exatamente o
/// mesmo comportamento (carregar, tratar falha com "Tentar novamente",
/// filtrar por texto tolerante a acento, travar seleção concorrente).
/// Repetir isso quatro vezes garantiria que uma delas ficasse sem uma das
/// proteções.
///
/// A busca usa [matchesAnySearch] — tolerante a caixa e acento. A lista
/// nunca reordena nem agrupa itens por conta própria: a ordem que chega em
/// [load] é a ordem exibida, e nenhum item é colapsado com outro.
class SearchablePicker<T> extends StatefulWidget {
  /// Fonte dos itens. Reexecutada pelo "Tentar novamente".
  final Future<List<T>> Function() load;

  /// Texto do campo de busca. `null` esconde o campo — usado nas listas
  /// curtas (ex.: os lados de um expositor), onde buscar não ajuda.
  final String? searchHint;

  final String emptyText;

  final String Function(T item) titleOf;
  final String? Function(T item)? subtitleOf;

  /// Campos adicionais que a busca deve considerar além de título e
  /// subtítulo (ex.: a categoria de um expositor).
  final List<String?> Function(T item)? extraSearchFieldsOf;

  final IconData Function(T item)? iconOf;

  /// Ação de seleção. Pode ser assíncrona: enquanto uma seleção está
  /// pendente, nenhuma outra começa.
  final Future<void> Function(T item) onSelect;

  /// Conteúdo fixo acima da lista (ex.: uma explicação curta da etapa).
  final Widget? header;

  const SearchablePicker({
    super.key,
    required this.load,
    required this.emptyText,
    required this.titleOf,
    required this.onSelect,
    this.searchHint,
    this.subtitleOf,
    this.extraSearchFieldsOf,
    this.iconOf,
    this.header,
  });

  @override
  State<SearchablePicker<T>> createState() => _SearchablePickerState<T>();
}

class _SearchablePickerState<T> extends State<SearchablePicker<T>> {
  PickerStatus _status = PickerStatus.loading;
  List<T> _items = const [];
  String _query = '';

  /// Trava seleções concorrentes. Sem isso, dois toques rápidos
  /// dispararariam duas resoluções em paralelo, e a última a terminar
  /// sobrescreveria a escolha que o usuário viu por último.
  bool _selecting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Na primeira chamada `_status` já nasce `loading` — chamar `setState`
    // durante `initState` seria durante a construção do widget.
    if (_status != PickerStatus.loading) {
      setState(() => _status = PickerStatus.loading);
    }
    try {
      final items = await widget.load();
      if (!mounted) return;
      setState(() {
        _items = items;
        _status = PickerStatus.loaded;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = PickerStatus.error);
    }
  }

  Future<void> _select(T item) async {
    if (_selecting) return;
    setState(() => _selecting = true);
    try {
      await widget.onSelect(item);
    } finally {
      // A tela pode ter sido substituída pela próxima etapa antes de o
      // `await` voltar; nesse caso não há nada a destravar.
      if (mounted) setState(() => _selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (_status) {
      PickerStatus.loading => const Center(child: CircularProgressIndicator()),
      PickerStatus.error => PickerErrorView(onRetry: _load),
      PickerStatus.loaded => _buildList(context),
    };
  }

  Widget _buildList(BuildContext context) {
    final filtered = _items.where((item) {
      return matchesAnySearch([
        widget.titleOf(item),
        widget.subtitleOf?.call(item),
        ...?widget.extraSearchFieldsOf?.call(item),
      ], _query);
    }).toList();

    return Column(
      children: [
        if (_selecting) const LinearProgressIndicator(minHeight: 2),
        if (widget.header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.screen,
              ExpoGoSpacing.lg,
              ExpoGoSpacing.screen,
              0,
            ),
            child: widget.header!,
          ),
        if (widget.searchHint != null)
          Padding(
            padding: const EdgeInsets.all(ExpoGoSpacing.lg),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: widget.searchHint,
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          )
        else
          const SizedBox(height: ExpoGoSpacing.lg),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(ExpoGoSpacing.xl),
                    child: Text(
                      widget.emptyText,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: ExpoGoSpacing.xl),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final subtitle = widget.subtitleOf?.call(item);
                    return ListTile(
                      leading: widget.iconOf == null
                          ? null
                          : Icon(widget.iconOf!(item)),
                      title: Text(widget.titleOf(item)),
                      subtitle: subtitle == null ? null : Text(subtitle),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: _selecting ? null : () => _select(item),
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
class PickerErrorView extends StatelessWidget {
  final VoidCallback onRetry;

  const PickerErrorView({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 48,
              color: ExpoGoColors.textSecondary,
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            const Text(
              'Não foi possível carregar as opções.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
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
