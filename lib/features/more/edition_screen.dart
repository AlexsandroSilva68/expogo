import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../common/expogo_messages.dart';

/// Edição da feira: só informa a edição em uso. O visitante não escolhe:
/// o app segue automaticamente a edição definida pela organização (a
/// padrão do catálogo do servidor), guardada para uso offline.
///
/// Quando a organização muda a edição, a nova é baixada, conferida e passa
/// a valer na próxima abertura do app — nunca no meio do uso. Os dados do
/// Minha Feira ficam separados por edição.
class EditionScreen extends StatelessWidget {
  const EditionScreen({super.key, required this.controller});

  final NavigationSessionController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final theme = Theme.of(context);
        final active = c.activeEditionId;
        final target = c.targetEditionId;
        final next = target != null && target != active
            ? (c.catalog?.byId(target)?.name ?? target)
            : null;
        return Scaffold(
          appBar: AppBar(title: const Text('Edição da feira')),
          body: RefreshIndicator(
            onRefresh: c.refreshEditionCatalog,
            child: ListView(
              padding: const EdgeInsets.all(ExpoGoSpacing.screen),
              children: [
                ExpoGoCard(
                  key: const Key('edicao-em-uso'),
                  padding: const EdgeInsets.all(ExpoGoSpacing.lg),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: ExpoGoColors.primarySoft,
                          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                        ),
                        child: const Icon(Icons.event_available_rounded,
                            color: ExpoGoColors.primary),
                      ),
                      const SizedBox(width: ExpoGoSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Edição em uso', style: theme.textTheme.bodySmall),
                            Text(c.activeEditionName ?? active ?? '—',
                                style: theme.textTheme.titleMedium),
                            Text('Revisão ${c.activeRevision?.packageVersion ?? '—'}',
                                style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (next != null) ...[
                  const SizedBox(height: ExpoGoSpacing.md),
                  ExpoGoInlineMessage(
                    text: 'A organização passou a usar $next. Os dados estão sendo '
                        'baixados e conferidos; a nova edição vale na próxima abertura '
                        'do app.',
                  ),
                ],
                const SizedBox(height: ExpoGoSpacing.lg),
                Text(
                  'O ExpoGo usa automaticamente a edição definida pela organização da '
                  'feira. Quando ela mudar, a troca acontece sozinha na próxima abertura '
                  'do app, nunca no meio de uma rota. Seus favoritos, visitas e gastos '
                  'ficam separados por edição.',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
