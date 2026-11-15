import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../app/recommended_route.dart';
import '../../domain/catalog/place.dart';
import '../place_selection/crossing_picker.dart';
import '../place_selection/searchable_picker.dart';
import 'trip_exit.dart';

/// Opções durante a navegação, cada uma com um efeito diferente e claro:
///
/// - **Corrigir minha localização**: o comprador escolhe um ponto
///   navegável (lado de expositor, cruzamento ou ponto de interesse) e a
///   rota é recalculada dele até o **mesmo destino**;
/// - **Informar corredor bloqueado**: o trecho escolhido sai do cálculo
///   **só desta jornada** (nunca do grafo certificado) e a rota é
///   recalculada a partir do último ponto confirmado; dá para desfazer;
/// - **Alterar destino**: encerra esta rota e começa outra;
/// - **Encerrar navegação**.
///
/// Em qualquer recálculo, a rota atual só é trocada se a nova for
/// encontrada; sem alternativa, a navegação continua como estava.
Future<void> showNavigationOptions(
  BuildContext context,
  NavigationSessionController controller, {
  required VoidCallback onFinish,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const Key('nav-corrigir'),
            leading: const Icon(Icons.my_location_rounded),
            title: const Text('Corrigir minha localização'),
            subtitle: const Text('Escolha onde você está; a rota até o mesmo destino é refeita.'),
            onTap: () => Navigator.pop(context, 'corrigir'),
          ),
          ListTile(
            key: const Key('nav-bloqueio'),
            leading: const Icon(Icons.block_rounded),
            title: const Text('Informar corredor bloqueado'),
            subtitle: const Text('Só para esta rota; procura um caminho alternativo.'),
            onTap: () => Navigator.pop(context, 'bloquear'),
          ),
          if (controller.blockedEdges.isNotEmpty)
            ListTile(
              key: const Key('nav-desbloquear'),
              leading: const Icon(Icons.undo_rounded),
              title: const Text('Desfazer bloqueios'),
              subtitle: Text('${controller.blockedEdges.length} trecho(s) evitado(s) nesta rota.'),
              onTap: () => Navigator.pop(context, 'desbloquear'),
            ),
          ListTile(
            leading: const Icon(Icons.edit_location_alt_outlined),
            title: const Text('Alterar destino'),
            subtitle: const Text('Encerra esta rota e escolhe outro destino.'),
            onTap: () => Navigator.pop(context, 'destino'),
          ),
          ListTile(
            leading: const Icon(Icons.close_rounded),
            title: const Text('Encerrar navegação'),
            onTap: () => Navigator.pop(context, 'encerrar'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case 'corrigir':
      final place = await Navigator.of(context).push<Place>(MaterialPageRoute(
          builder: (_) => _LocationPicker(controller: controller)));
      if (place != null && context.mounted) {
        await _reroute(context, controller, controller.reroute(newOrigin: place),
            'Localização corrigida: rota refeita a partir de ${place.displayName}.');
      }
    case 'bloquear':
      final edges = await _pickBlockedSegment(context, controller);
      if (edges != null && edges.isNotEmpty && context.mounted) {
        await _reroute(context, controller, controller.reroute(block: edges),
            'Trecho evitado: rota alternativa a partir do último ponto confirmado.');
      }
    case 'desbloquear':
      await _reroute(context, controller,
          controller.reroute(unblock: controller.blockedEdges),
          'Bloqueios desfeitos: rota refeita a partir do último ponto confirmado.');
    case 'destino':
      finishTripAndStartNewRoute(context, controller);
    case 'encerrar':
      onFinish();
  }
}

Future<void> _reroute(BuildContext context, NavigationSessionController controller,
    Future<RecommendedRouteResult?> pending, String success) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await pending;
  final text = switch (result) {
    RecommendedRouteFound() => success,
    RecommendedRouteUnavailable(:final reason) => switch (reason) {
        RecommendedRouteUnavailableReason.noRouteFound =>
          'Não há caminho alternativo com essa restrição. A rota anterior continua valendo.',
        RecommendedRouteUnavailableReason.originNotInGraph =>
          'Esse ponto não está no mapa navegável. A rota anterior continua valendo.',
        RecommendedRouteUnavailableReason.destinationNotRoutable =>
          'O destino não tem acesso navegável. A rota anterior continua valendo.',
      },
    null => 'Não foi possível recalcular agora. A rota anterior continua valendo.',
  };
  messenger.showSnackBar(SnackBar(content: Text(text)));
}

/// Trechos restantes da rota (a partir da etapa atual), para o comprador
/// apontar qual está bloqueado. Devolve os ids das arestas do trecho.
Future<Set<String>?> _pickBlockedSegment(
    BuildContext context, NavigationSessionController controller) {
  final session = controller.checkpointSession;
  if (session == null) return Future.value(null);
  final texts = session.route.instructionTexts;
  final options = <(String, Set<String>)>[];
  for (var i = session.confirmedSteps; i < session.instructions.length; i++) {
    final ids = {
      for (final e in session.instructions[i].segmentEdges)
        if (e.id != null) e.id!,
    };
    if (ids.isEmpty) continue;
    options.add(('Etapa ${i + 1}: ${i < texts.length ? texts[i] : ''}', ids));
  }
  return showModalBottomSheet<Set<String>>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('Qual trecho está bloqueado?'),
            subtitle: Text('O trecho é evitado só nesta rota. O mapa da feira não muda.'),
          ),
          if (options.isEmpty)
            const ListTile(title: Text('Não há trechos restantes para evitar.')),
          for (final (label, ids) in options)
            ListTile(
              leading: const Icon(Icons.do_not_step_rounded),
              title: Text(label, maxLines: 3, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.pop(context, ids),
            ),
        ],
      ),
    ),
  );
}

/// Escolha de um ponto navegável identificável: lados de expositor,
/// cruzamentos e pontos de interesse com acesso. Nunca uma coordenada
/// livre, GPS ou sensor.
class _LocationPicker extends StatelessWidget {
  const _LocationPicker({required this.controller});

  final NavigationSessionController controller;

  Future<List<Place>> _load() async {
    final catalog = controller.placeCatalog;
    if (catalog == null) return const [];
    // Cruzamentos ficam fora da lista corrida: entram pelo atalho "Rua e
    // avenida", na escolha em duas etapas.
    return [
      ...await catalog.listOrigins(),
      ...await catalog.listRoutableOriginPois(),
    ];
  }

  Future<void> _byStreet(BuildContext context) async {
    final catalog = controller.placeCatalog;
    if (catalog == null) return;
    final crossing = await pickCrossing(
      context,
      load: catalog.crossingsByRua,
      title: 'Em qual rua ou avenida você está?',
    );
    if (crossing != null && context.mounted) {
      Navigator.pop(context, crossing.asOriginPlace);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Onde você está?')),
      body: SearchablePicker<Place>(
        load: _load,
        searchHint: 'Expositor, rua, avenida ou ponto de interesse',
        emptyText: 'Nenhum ponto encontrado.',
        header: ListTile(
          key: const Key('onde-estou-rua-avenida'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.signpost_outlined),
          title: const Text('Rua e avenida'),
          subtitle: const Text('Escolha a rua ou a avenida e depois o cruzamento'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _byStreet(context),
        ),
        titleOf: (p) => p.displayName,
        subtitleOf: (p) => p.subtitle ?? p.locationLabel,
        onSelect: (p) async => Navigator.pop(context, p),
      ),
    );
  }
}
