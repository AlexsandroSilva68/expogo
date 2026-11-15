import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../common/expogo_messages.dart';
import '../common/navy_header.dart';
import '../common/pill_tabs.dart';
import '../common/store_feedback.dart';
import '../expositores/expositor_details_screen.dart';
import '../shell/app_shell.dart';
import 'favoritos_screen.dart';
import 'minha_feira_screen.dart';
import 'minha_feira_status.dart';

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
                  if (MinhaFeiraStatus.blocksSubscreen(store)) {
                    return MinhaFeiraStatusView(store: store);
                  }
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
                                'planejados, deslize um expositor para a '
                                'direita (ou use o menu dele) para marcá-lo '
                                'como visitado.',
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
                            'Arraste pela alça para mudar a ordem; deslize '
                            'para a direita para marcar como visitado.',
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
  Widget build(BuildContext context) => ExpoGoEmptyState(
    compact: true,
    icon: Icons.event_note_outlined,
    title: text,
  );
}

/// Azul dos cartões já visitados (fundo, borda e ícone de check).
const Color _visitedBackground = Color(0xFFE6F3FF);
const Color _visitedBorder = Color(0xFFB8DCFA);
const Color _visitedCheck = Color(0xFF247DCA);

/// Fração da largura que o deslize precisa percorrer para valer: um toque
/// ou um arraste curto não muda o status.
const double _swipeThreshold = 0.4;

/// Um expositor da lista. Deslizar pelo **corpo** do cartão muda o status
/// (planejados → visitados para a direita; visitados → planejados para a
/// esquerda). A alça de seis pontos continua sendo só da reordenação: o
/// arraste dela começa no toque e vence o deslize. O menu de três pontos é
/// a alternativa acessível aos gestos.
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

  /// Marca como visitado. "Desfazer" devolve aos planejados na mesma
  /// posição (a ordem gravada não muda ao marcar).
  Future<bool> _markVisited(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await saveWithFeedback(
      context,
      () => store.setVisited(item.place.id, true),
    );
    if (ok) {
      _showUndo(
        messenger,
        '${item.place.name} marcado como visitado.',
        () => store.restoreVisit(
          item.place.id,
          visited: false,
          order: item.order,
        ),
      );
    }
    return ok;
  }

  /// Volta para o fim dos planejados. "Desfazer" restaura o status e a
  /// posição de antes.
  Future<bool> _returnToPlanned(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await saveWithFeedback(
      context,
      () => store.returnToPlanned(item.place.id),
    );
    if (ok) {
      _showUndo(
        messenger,
        '${item.place.name} voltou para planejados.',
        () => store.restoreVisit(
          item.place.id,
          visited: true,
          order: item.order,
        ),
      );
    }
    return ok;
  }

  /// Mensagem discreta com "Desfazer". Uma falha ao desfazer não perde
  /// nada: o item fica onde a operação anterior o deixou, e o visitante é
  /// avisado.
  static void _showUndo(
    ScaffoldMessengerState? messenger,
    String text,
    Future<void> Function() undo,
  ) {
    if (messenger == null || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          // Com ação, o SnackBar ficaria na tela até ser arrastado; aqui
          // ele some sozinho depois de alguns segundos.
          persist: false,
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'Desfazer',
            onPressed: () async {
              try {
                await undo();
              } on MinhaFeiraStoreException catch (e) {
                if (messenger.mounted) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(storeFailureMessage(e))),
                  );
                }
              }
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final visited = item.visited;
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
        // Status por ícone (com rótulo acessível), não só pela cor.
        if (visited)
          const Padding(
            padding: EdgeInsets.only(right: ExpoGoSpacing.sm),
            child: Tooltip(
              message: 'Visitado',
              child: Icon(
                Icons.check_circle_rounded,
                key: Key('visitas-check'),
                color: _visitedCheck,
                semanticLabel: 'Visitado',
              ),
            ),
          ),
      ],
    );
    final card = SavedPlaceCard(
      place: item.place,
      leading: leading,
      color: visited ? _visitedBackground : null,
      borderColor: visited ? _visitedBorder : null,
      onTap: () => openExpositorDetails(context, controller, item.place.id),
      trailing: PopupMenuButton<String>(
        tooltip: 'Opções de ${item.place.name}',
        onSelected: (action) => switch (action) {
          'visitado' => _markVisited(context),
          'planejado' => _returnToPlanned(context),
          'remover' => saveWithFeedback(
            context,
            () => store.removeVisit(item.place.id),
          ),
          _ => throw ArgumentError.value(action, 'action'),
        },
        itemBuilder: (_) => [
          if (visited)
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
    );
    final status = visited ? 'v' : 'p';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ExpoGoSpacing.screen,
        0,
        ExpoGoSpacing.screen,
        ExpoGoSpacing.sm,
      ),
      child: Dismissible(
        key: ValueKey('visita-${item.place.id}-$status'),
        direction: visited
            ? DismissDirection.endToStart
            : DismissDirection.startToEnd,
        dismissThresholds: const {
          DismissDirection.startToEnd: _swipeThreshold,
          DismissDirection.endToStart: _swipeThreshold,
        },
        background: visited
            ? const _SwipeBackground(
                key: Key('visitas-swipe-planejados'),
                color: ExpoGoColors.navy,
                icon: Icons.undo_rounded,
                label: 'Voltar para planejados',
                alignment: Alignment.centerRight,
              )
            : const _SwipeBackground(
                key: Key('visitas-swipe-visitado'),
                color: _visitedCheck,
                icon: Icons.check_rounded,
                label: 'Visitado',
                alignment: Alignment.centerLeft,
              ),
        // Só sai da lista se o banco gravou de fato; numa falha o cartão
        // volta ao lugar e o visitante é avisado.
        confirmDismiss: (_) =>
            visited ? _returnToPlanned(context) : _markVisited(context),
        child: card,
      ),
    );
  }
}

/// Fundo revelado durante o deslize: cor, ícone e texto da ação.
class _SwipeBackground extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String label;
  final Alignment alignment;

  const _SwipeBackground({
    super.key,
    required this.color,
    required this.icon,
    required this.label,
    required this.alignment,
  });

  @override
  Widget build(BuildContext context) {
    final content = [
      Icon(icon, color: Colors.white),
      const SizedBox(width: ExpoGoSpacing.sm),
      Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
    ];
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.lg),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: alignment == Alignment.centerRight
            ? content.reversed.toList()
            : content,
      ),
    );
  }
}
