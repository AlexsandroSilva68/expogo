import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../common/navy_header.dart';
import '../common/pill_tabs.dart';
import '../common/store_feedback.dart';
import '../expositores/expositor_details_screen.dart';
import '../shell/app_shell.dart';
import 'favoritos_screen.dart';
import 'minha_feira_screen.dart';

enum _VisitTab { planejados, visitados }

/// "Minhas visitas" — os expositores que o visitante **pretende** visitar,
/// na ordem que ele escolher (arrastando), e os já visitados.
///
/// A ordem é só a do visitante: o ExpoGo **não** otimiza a sequência de
/// vários destinos — isso exigiria um algoritmo próprio, que não existe
/// nesta versão. Cada rota continua sendo de um destino por vez.
class VisitasScreen extends StatefulWidget {
  final NavigationSessionController controller;

  const VisitasScreen({super.key, required this.controller});

  @override
  State<VisitasScreen> createState() => _VisitasScreenState();
}

class _VisitasScreenState extends State<VisitasScreen> {
  _VisitTab _tab = _VisitTab.planejados;

  Future<void> _add(MinhaFeiraStore store) async {
    final place = await pickExpositor(context, widget.controller);
    if (place == null || !mounted) return;
    await saveWithFeedback(
      context,
      () => store.addVisit(savedExpositor(place)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = ExpoGoAppScope.storeOf(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NavyHeader(title: 'Minhas visitas'),
          if (store == null)
            const Expanded(child: StoreUnavailableNotice())
          else
            Expanded(
              child: ListenableBuilder(
                listenable: store,
                builder: (context, _) {
                  final planned = store.planned;
                  final visited = store.visited;
                  final header = Padding(
                    padding: const EdgeInsets.fromLTRB(
                      ExpoGoSpacing.screen,
                      ExpoGoSpacing.screen,
                      ExpoGoSpacing.screen,
                      ExpoGoSpacing.md,
                    ),
                    child: PillTabs<_VisitTab>(
                      options: [
                        (
                          _VisitTab.planejados,
                          'Planejados (${planned.length})',
                        ),
                        (_VisitTab.visitados, 'Visitados (${visited.length})'),
                      ],
                      selected: _tab,
                      onSelected: (t) => setState(() => _tab = t),
                    ),
                  );
                  final addButton = Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ExpoGoSpacing.screen,
                      vertical: ExpoGoSpacing.sm,
                    ),
                    child: OutlinedButton.icon(
                      key: const Key('visitas-adicionar'),
                      onPressed: () => _add(store),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Adicionar expositor'),
                    ),
                  );

                  if (_tab == _VisitTab.visitados) {
                    return ListView(
                      children: [
                        header,
                        if (visited.isEmpty)
                          _Empty(
                            text:
                                'Nenhuma visita marcada ainda. Na lista de '
                                'planejados, use o menu de um expositor para '
                                'marcá-lo como visitado.',
                          )
                        else
                          for (final v in visited)
                            _VisitTile(
                              item: v,
                              controller: widget.controller,
                              store: store,
                            ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      if (planned.isEmpty)
                        _Empty(
                          text:
                              'Nenhuma visita planejada. Adicione os '
                              'expositores que você pretende visitar.',
                        )
                      else ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: ExpoGoSpacing.screen,
                          ),
                          child: Text(
                            'Ajuste a ordem arrastando os itens.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        const SizedBox(height: ExpoGoSpacing.sm),
                        Flexible(
                          child: ReorderableListView.builder(
                            shrinkWrap: true,
                            buildDefaultDragHandles: false,
                            itemCount: planned.length,
                            onReorderItem: (from, to) => saveWithFeedback(
                              context,
                              () => store.reorderPlanned(from, to),
                            ),
                            itemBuilder: (context, i) => _VisitTile(
                              key: ValueKey(planned[i].place.id),
                              item: planned[i],
                              number: i + 1,
                              controller: widget.controller,
                              store: store,
                              dragIndex: i,
                            ),
                          ),
                        ),
                      ],
                      addButton,
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;

  const _Empty({required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(ExpoGoSpacing.xl),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium,
    ),
  );
}

class _VisitTile extends StatelessWidget {
  final VisitItem item;
  final int? number;
  final int? dragIndex;
  final NavigationSessionController controller;
  final MinhaFeiraStore store;

  const _VisitTile({
    super.key,
    required this.item,
    required this.controller,
    required this.store,
    this.number,
    this.dragIndex,
  });

  @override
  Widget build(BuildContext context) {
    final leading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dragIndex != null)
          ReorderableDragStartListener(
            index: dragIndex!,
            child: Semantics(
              label: 'Arrastar para reordenar',
              child: const Padding(
                padding: EdgeInsets.only(right: ExpoGoSpacing.xs),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  color: ExpoGoColors.textSecondary,
                ),
              ),
            ),
          ),
        if (number != null)
          SizedBox(
            width: 22,
            child: Text(
              '$number',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ExpoGoSpacing.screen,
        0,
        ExpoGoSpacing.screen,
        ExpoGoSpacing.sm,
      ),
      child: SavedPlaceCard(
        place: item.place,
        leading: leading,
        onTap: () => openExpositorDetails(context, controller, item.place.id),
        trailing: PopupMenuButton<String>(
          tooltip: 'Opções de ${item.place.name}',
          onSelected: (action) => saveWithFeedback(
            context,
            () => switch (action) {
              'visitado' => store.setVisited(item.place.id, true),
              'planejado' => store.setVisited(item.place.id, false),
              'remover' => store.removeVisit(item.place.id),
              _ => throw ArgumentError.value(action, 'action'),
            },
          ),
          itemBuilder: (_) => [
            if (item.visited)
              const PopupMenuItem(
                value: 'planejado',
                child: Text('Voltar para planejados'),
              )
            else
              const PopupMenuItem(
                value: 'visitado',
                child: Text('Marcar como visitado'),
              ),
            const PopupMenuItem(value: 'remover', child: Text('Remover')),
          ],
        ),
      ),
    );
  }
}
