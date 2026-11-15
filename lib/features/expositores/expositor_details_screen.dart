import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/base_espacial/catalogo_rows.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../common/favorite_button.dart';
import '../common/place_visuals.dart';
import '../common/store_feedback.dart';
import '../shell/app_shell.dart';

/// Ação "Criar rota até aqui" fornecida por quem abriu os detalhes.
/// Recebe o contexto da própria tela de detalhes (para fechá-la).
typedef CreateRouteAction = Future<void> Function(
  BuildContext detailsContext,
  Place destination,
);

/// Abre os detalhes do expositor [idExpositor] em tela cheia.
///
/// [onCreateRoute] substitui o "Criar rota até aqui" padrão
/// (`AppShellState.startRouteTo`, que recomeça a aba Início) quando quem
/// abriu os detalhes precisa continuar a rota a partir do próprio contexto —
/// a busca global (F5.2) usa isso para não sair da pilha.
Future<void> openExpositorDetails(
  BuildContext context,
  NavigationSessionController controller,
  String idExpositor, {
  CreateRouteAction? onCreateRoute,
}) {
  final catalog = controller.placeCatalog;
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      builder: (_) => ExpositorDetailsScreen(
        load: () async => catalog?.expositorDetails(idExpositor),
        onCreateRoute: onCreateRoute,
      ),
    ),
  );
}

/// Detalhes de um expositor — **só** o que a base tem de verdade: nome,
/// código, categoria, região e referência próxima (`expositores.csv`).
/// Sem foto, logotipo, descrição ou contato, que a base não tem.
///
/// Ações: favoritar, adicionar às visitas planejadas (quando o
/// armazenamento local está disponível) e "Criar rota até aqui", que entra
/// no fluxo real de rota — o mesmo roteador, a mesma escolha de origem.
class ExpositorDetailsScreen extends StatelessWidget {
  /// Carrega a linha cadastral (`PlaceCatalog.expositorDetails`).
  final Future<ExpositorCatalogRow?> Function() load;

  /// "Criar rota até aqui" de quem abriu os detalhes; `null` usa o padrão
  /// do app em abas (`AppShellState.startRouteTo`).
  final CreateRouteAction? onCreateRoute;

  const ExpositorDetailsScreen({
    super.key,
    required this.load,
    this.onCreateRoute,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ExpoGoColors.surface,
      body: FutureBuilder<ExpositorCatalogRow?>(
        future: load(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final row = snapshot.data;
          if (snapshot.hasError || row == null) {
            return Scaffold(
              appBar: AppBar(),
              body: const Center(
                child: Text('Não foi possível carregar este expositor.'),
              ),
            );
          }
          return _Details(row: row, onCreateRoute: onCreateRoute);
        },
      ),
    );
  }
}

class _Details extends StatelessWidget {
  final ExpositorCatalogRow row;
  final CreateRouteAction? onCreateRoute;

  const _Details({required this.row, this.onCreateRoute});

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
    final saved = SavedPlace(
      kind: SavedPlaceKind.expositor,
      id: row.idExpositor,
      name: row.nome,
      category: row.categoria,
    );
    // A referência próxima (rua, avenida) é o que localiza o stand para o
    // visitante; a região só aparece quando não há referência — aí é a
    // única pista espacial cadastrada.
    final hasReference =
        row.referenciaProxima != null &&
        row.referenciaProxima!.trim().isNotEmpty;
    final fields = [
      (Icons.category_outlined, 'Categoria', row.categoria),
      if (!hasReference) (Icons.map_outlined, 'Região', row.regiao),
      (Icons.place_outlined, 'Referência', row.referenciaProxima),
    ];
    final shell = AppShellScope.maybeOf(context);
    final store = ExpoGoAppScope.storeOf(context);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Faixa clara com o selo do expositor (antes azul-marinho), no
        // visual claro do Início; ícones escuros na barra de status.
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
          ),
          child: Container(
          color: ExpoGoColors.primarySoft,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                ExpoGoSpacing.xs,
                ExpoGoSpacing.xs,
                ExpoGoSpacing.screen,
                ExpoGoSpacing.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    tooltip: 'Voltar',
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: ExpoGoColors.textPrimary,
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(height: ExpoGoSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.only(left: ExpoGoSpacing.md),
                    child: PlaceBadge(place: place, size: 64),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.lg,
            ExpoGoSpacing.xs,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                // Só o nome: o código interno (`EXP001`) não é mostrado.
                child: Text(
                  row.nome,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FavoriteButton(place: saved),
            ],
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.md),
        for (final (icon, label, value) in fields)
          if (value != null && value.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ExpoGoSpacing.screen,
                vertical: ExpoGoSpacing.sm,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: ExpoGoColors.background,
                      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                    ),
                    child: Icon(icon, color: ExpoGoColors.primary, size: 22),
                  ),
                  const SizedBox(width: ExpoGoSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: ExpoGoColors.textSecondary,
                          ),
                        ),
                        Text(value, style: theme.textTheme.bodyLarge),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: ExpoGoSpacing.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.screen),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // "Criar rota até aqui" é a ação principal: vem primeiro.
              if (onCreateRoute != null || shell != null) ...[
                ElevatedButton.icon(
                  key: const Key('detalhes-criar-rota'),
                  onPressed: () => onCreateRoute != null
                      ? onCreateRoute!(context, place)
                      : shell!.startRouteTo(place),
                  icon: const Icon(Icons.directions_rounded),
                  label: const Text('Criar rota até aqui'),
                ),
                const SizedBox(height: ExpoGoSpacing.md),
              ],
              if (store != null)
                ListenableBuilder(
                  listenable: store,
                  builder: (context, _) {
                    if (!store.isLoaded) return const SizedBox.shrink();
                    final planned = store.isInVisits(row.idExpositor);
                    return OutlinedButton.icon(
                      key: const Key('detalhes-visitas'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
                      ),
                      onPressed: planned
                          ? null
                          : () => saveWithFeedback(
                              context,
                              () => store.addVisit(saved),
                            ),
                      icon: Icon(
                        planned
                            ? Icons.event_available_rounded
                            : Icons.event_note_rounded,
                      ),
                      label: Text(
                        planned
                            ? 'Nas minhas visitas'
                            : 'Adicionar às minhas visitas',
                      ),
                    );
                  },
                ),
              const SizedBox(height: ExpoGoSpacing.xl),
            ],
          ),
        ),
      ],
    );
  }
}
