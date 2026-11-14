import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';

/// Edição da feira: a edição em uso, as edições publicadas (catálogo do
/// servidor, guardado para uso offline) e a escolha do comprador.
///
/// A troca nunca acontece no meio do uso: a edição escolhida é baixada,
/// validada e passa a valer na próxima abertura do app. Os dados do Minha
/// Feira são separados por edição; os da edição anterior ficam guardados.
class EditionScreen extends StatelessWidget {
  const EditionScreen({super.key, required this.controller});

  final NavigationSessionController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final catalog = c.catalog;
        final active = c.activeEditionId;
        final target = c.targetEditionId;
        final updater = c.packageUpdater;
        return Scaffold(
          appBar: AppBar(title: const Text('Edição da feira')),
          body: RefreshIndicator(
            onRefresh: c.refreshEditionCatalog,
            child: ListView(
              padding: const EdgeInsets.all(ExpoGoSpacing.screen),
              children: [
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.event_available_rounded,
                        color: ExpoGoColors.primary),
                    title: Text(c.activeEditionName ?? active ?? '—'),
                    subtitle: Text('Em uso · revisão ${c.activeRevision?.packageVersion ?? '—'}'),
                  ),
                ),
                if (target != null && target != active)
                  Card(
                    color: ExpoGoColors.primary.withValues(alpha: 0.08),
                    child: ListTile(
                      leading: const Icon(Icons.downloading_rounded),
                      title: Text('Troca para ${catalog?.byId(target)?.name ?? target}'),
                      subtitle: Text(updater?.lastOutcome == null
                          ? 'Baixando e conferindo os dados. Vale na próxima abertura do app.'
                          : 'Situação: ${updater!.state.name}. A troca vale na próxima abertura '
                              'do app, depois de os dados completos serem conferidos.'),
                    ),
                  ),
                const SizedBox(height: ExpoGoSpacing.md),
                Text('Edições publicadas', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: ExpoGoSpacing.sm),
                if (catalog == null)
                  const Text('Ainda sem lista de edições: ela aparece quando houver conexão '
                      'com o servidor. A edição em uso continua funcionando offline.')
                else ...[
                  RadioGroup<String?>(
                    groupValue: c.manualEditionId,
                    onChanged: (v) => c.chooseEdition(v),
                    child: Column(
                      children: [
                        RadioListTile<String?>(
                          value: null,
                          title: const Text('Seguir a edição padrão'),
                          subtitle: Text(catalog.defaultId == null
                              ? 'A organização ainda não definiu uma padrão.'
                              : 'Hoje: ${catalog.byId(catalog.defaultId!)?.name ?? catalog.defaultId}'),
                        ),
                        for (final e in catalog.editions)
                          RadioListTile<String?>(
                            key: Key('edicao-${e.editionId}'),
                            value: e.editionId,
                            title: Text(e.name),
                            subtitle: Text([
                              if (e.isDefault) 'padrão',
                              if (e.editionId == active) 'em uso',
                              'revisão ${e.packageVersion}',
                            ].join(' · ')),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: ExpoGoSpacing.md),
                Text(
                  'A troca de edição é aplicada na próxima abertura do app, só depois de os '
                  'dados completos da edição serem baixados e conferidos. Uma rota em '
                  'andamento nunca muda de edição. Seus favoritos, visitas e gastos ficam '
                  'separados por edição.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
