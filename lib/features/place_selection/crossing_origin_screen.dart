import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/catalog/crossing.dart';
import '../../domain/catalog/place.dart';
import 'crossing_picker.dart';
import 'route_flow.dart';
import 'searchable_picker.dart';

/// "Em qual rua ou avenida você está?" — primeiro passo da origem por via,
/// no padrão de duas etapas do app ([CrossingViaList]): o visitante começa
/// pela **Rua** ou pela **Avenida** e, depois, vê só as vias que cruzam a
/// escolhida.
///
/// A malha traz os 164 cruzamentos como nós próprios, com `rua` e
/// `avenida` **estruturados**. A tela usa esses campos direto: nenhuma
/// coordenada é criada, nenhum nó é criado e o rótulo nunca é parseado.
class CrossingOriginScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Cruzamentos agrupados por rua. Por padrão o catálogo real; testes
  /// injetam um mapa pronto.
  final Future<Map<String, List<Crossing>>> Function()? loadCrossingsByRua;

  /// Abre a escolha da avenida. Por padrão empurra
  /// [CrossingAvenueSelectionScreen]; testes injetam um espião.
  final void Function(BuildContext context, String rua, List<Crossing> options)?
  onRuaTap;

  const CrossingOriginScreen({
    super.key,
    required this.controller,
    this.loadCrossingsByRua,
    this.onRuaTap,
  });

  @override
  Widget build(BuildContext context) {
    final load =
        loadCrossingsByRua ?? () => controller.placeCatalog!.crossingsByRua();

    return Scaffold(
      appBar: AppBar(title: const Text('Em qual rua ou avenida você está?')),
      body: SafeArea(
        top: false,
        child: CrossingViaList(
          load: load,
          onVia: (listContext, kind, via, crossings) {
            if (kind == ViaKind.rua) {
              final handler = onRuaTap ?? _pushAvenueSelection;
              handler(listContext, via, crossings);
              return;
            }
            _pushStreetSelection(listContext, via, crossings);
          },
        ),
      ),
    );
  }

  /// Começou pela avenida: só as ruas que a cruzam.
  void _pushStreetSelection(
    BuildContext context,
    String avenida,
    List<Crossing> options,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CrossingSecondStepScreen(
          kind: ViaKind.avenida,
          via: avenida,
          crossings: options,
          prompt: 'Com qual rua ela cruza onde você está?',
          onCrossing: (stepContext, crossing) async {
            await controller.selectOrigin(crossing.asOriginPlace);
            if (!stepContext.mounted) return;
            await continueAfterOrigin(stepContext, controller);
          },
        ),
      ),
    );
  }

  void _pushAvenueSelection(
    BuildContext context,
    String rua,
    List<Crossing> options,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CrossingAvenueSelectionScreen(
          controller: controller,
          rua: rua,
          crossings: options,
        ),
      ),
    );
  }
}

/// "Com qual avenida?" — só as avenidas que **realmente** cruzam a rua
/// escolhida.
///
/// A lista já chega filtrada pela estrutura: `Rua 11` oferece 12 avenidas
/// (G a R), e `Avenida A` não está entre elas porque esse cruzamento não
/// existe na planta. Combinação inexistente não chega a ser oferecida — e
/// se fosse pedida por outro caminho, `PlaceCatalog.crossingOf` devolveria
/// `null` em vez de um nó fabricado.
class CrossingAvenueSelectionScreen extends StatelessWidget {
  final NavigationSessionController controller;
  final String rua;

  /// Cruzamentos válidos desta rua, como vieram da estrutura.
  final List<Crossing> crossings;

  /// Confirma a origem. Por padrão delega a `controller.selectOrigin`.
  final Future<void> Function(Place)? onSelect;

  const CrossingAvenueSelectionScreen({
    super.key,
    required this.controller,
    required this.rua,
    required this.crossings,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(rua)),
      body: SafeArea(
        child: SearchablePicker<Crossing>(
          load: () async => crossings,
          emptyText: 'Esta rua não tem cruzamentos cadastrados.',
          header: _Header(rua: rua),
          titleOf: (crossing) => crossing.avenida,
          iconOf: (_) => Icons.add_road_outlined,
          onSelect: (crossing) async {
            await (onSelect ?? controller.selectOrigin)(crossing.asOriginPlace);
            if (!context.mounted) return;
            await continueAfterOrigin(context, controller);
          },
        ),
      ),
    );
  }
}

/// Uma rua com os cruzamentos que ela realmente forma.
class RuaOption {
  final String rua;
  final List<Crossing> crossings;

  const RuaOption(this.rua, this.crossings);
}

class _Header extends StatelessWidget {
  final String rua;

  const _Header({required this.rua});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(rua, style: theme.textTheme.titleLarge),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(
          'Com qual avenida ela cruza onde você está?',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
