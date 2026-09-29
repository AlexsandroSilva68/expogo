import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../domain/catalog/crossing.dart';
import '../../domain/catalog/place.dart';
import 'destination_selection_screen.dart';
import 'searchable_picker.dart';

/// "Em qual rua você está?" — primeiro passo da origem por via.
///
/// A malha traz os 165 cruzamentos como nós próprios, com `rua` e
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
      appBar: AppBar(title: const Text('Em qual rua você está?')),
      body: SafeArea(
        child: SearchablePicker<RuaOption>(
          load: () async {
            final grouped = await load();
            return [
              for (final entry in grouped.entries)
                RuaOption(entry.key, entry.value),
            ];
          },
          searchHint: 'Buscar rua…',
          emptyText: 'Nenhuma rua encontrada.',
          titleOf: (option) => option.rua,
          subtitleOf: (option) => option.crossings.length == 1
              ? '1 cruzamento'
              : '${option.crossings.length} cruzamentos',
          iconOf: (_) => Icons.signpost_outlined,
          onSelect: (option) async {
            final handler = onRuaTap ?? _pushAvenueSelection;
            handler(context, option.rua, option.crossings);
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
