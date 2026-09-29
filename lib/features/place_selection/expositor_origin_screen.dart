import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/catalog/expositor_approach_point.dart';
import '../../domain/catalog/place.dart';
import 'destination_selection_screen.dart';
import 'searchable_picker.dart';

/// "Em qual expositor você está?" — busca sobre os **expositores**, não
/// sobre as referências de ponto.
///
/// É a correção direta do problema observado no aparelho: pesquisar na
/// lista de referências fazia o texto de vizinhança (`rotulo_app`) entrar
/// no resultado, e pontos da 3UD PLASTIC apareciam numa busca por `ZEEK`.
/// Aqui o nome pesquisado é o do próprio expositor
/// (`catalogo_expositores.nome`), então só existe uma resposta possível.
class ExpositorOriginScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Fonte dos expositores. Por padrão `listExpositores()` do catálogo
  /// real; testes de widget injetam uma lista pronta.
  final Future<List<Place>> Function()? loadExpositores;

  /// Abre a escolha do lado. Por padrão empurra
  /// [ExpositorSideSelectionScreen]; testes injetam um espião.
  final void Function(BuildContext context, Place expositor)? onExpositorTap;

  const ExpositorOriginScreen({
    super.key,
    required this.controller,
    this.loadExpositores,
    this.onExpositorTap,
  });

  @override
  Widget build(BuildContext context) {
    final load =
        loadExpositores ?? () => controller.placeCatalog!.listExpositores();

    return Scaffold(
      appBar: AppBar(title: const Text('Em qual expositor você está?')),
      body: SafeArea(
        child: SearchablePicker<Place>(
          load: load,
          searchHint: 'Buscar expositor…',
          emptyText: 'Nenhum expositor encontrado.',
          titleOf: (place) => place.displayName,
          subtitleOf: (place) => place.subtitle,
          iconOf: (_) => Icons.storefront_outlined,
          onSelect: (place) async {
            final handler = onExpositorTap ?? _pushSideSelection;
            handler(context, place);
          },
        ),
      ),
    );
  }

  void _pushSideSelection(BuildContext context, Place expositor) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExpositorSideSelectionScreen(
          controller: controller,
          expositor: expositor,
        ),
      ),
    );
  }
}

/// "Por qual lado você está?" — os pontos de aproximação **próprios** do
/// expositor escolhido.
///
/// ## Pertencimento é estrutural
///
/// A lista vem de `PlaceCatalog.approachPointsOfExpositor`, que lê
/// `catalogo_referencias.id_expositor`. Nunca de `contains` no rótulo,
/// nunca do nome de um vizinho. Para a ZEEK (EXP371) isso dá exatamente
/// dois lados — `Rua 11` e `Avenida Q`. `Avenida P` **não** aparece: ela é
/// um ponto da 3UD PLASTIC, cujo rótulo apenas menciona a ZEEK.
///
/// ## Nenhum ponto é colapsado
///
/// Um expositor pode ter dois lados próprios na mesma via — há 8 casos
/// assim na base atual. Cada um continua sendo uma entrada, com o rótulo
/// completo do cadastro como contexto de desempate. Tratar "mesma via"
/// como "mesmo lugar" esconderia um lado real do estande.
class ExpositorSideSelectionScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Expositor escolhido no passo anterior — usado como nome principal da
  /// origem ("ZEEK") e para resolver seus pontos próprios.
  final Place expositor;

  /// Fonte dos pontos próprios. Por padrão o catálogo real; testes
  /// injetam uma lista pronta.
  final Future<List<ExpositorApproachPoint>> Function()? loadPoints;

  /// Confirma a origem. Por padrão delega a `controller.selectOrigin`.
  final Future<void> Function(Place)? onSelect;

  const ExpositorSideSelectionScreen({
    super.key,
    required this.controller,
    required this.expositor,
    this.loadPoints,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final load =
        loadPoints ??
        () => controller.placeCatalog!.approachPointsOfExpositor(
          expositor.technicalId,
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Por qual lado você está?')),
      body: SafeArea(
        child: SearchablePicker<ExpositorApproachPoint>(
          load: load,
          // Sem campo de busca: são poucos lados (1 a 7 na base atual) e
          // buscar entre eles não ajudaria ninguém.
          emptyText:
              'Este expositor ainda não tem pontos de referência '
              'cadastrados.',
          header: _Header(expositorName: expositor.displayName),
          titleOf: (point) => point.label,
          iconOf: (_) => Icons.place_outlined,
          onSelect: (point) async {
            // `asOriginPlace` mantém o nó (`technicalId`) como identidade e
            // usa o nome do expositor como apresentação — é o que produz
            // "ZEEK / Avenida Q" na tela de rota.
            final place = point.asOriginPlace(expositor.displayName);
            await (onSelect ?? controller.selectOrigin)(place);
            if (!context.mounted) return;
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    DestinationSelectionScreen(controller: controller),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String expositorName;

  const _Header({required this.expositorName});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(expositorName, style: theme.textTheme.titleLarge),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(
          'Escolha a via em que você está agora.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
