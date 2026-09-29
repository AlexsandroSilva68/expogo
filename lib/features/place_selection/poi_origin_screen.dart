import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../domain/catalog/place.dart';
import 'destination_selection_screen.dart';
import 'searchable_picker.dart';

/// "Em qual ponto de interesse você está?" — origem por POI.
///
/// ## O que mudou na camada de aplicação
///
/// Até a Fase 4.5 a origem tinha de ser uma referência de ponto, então um
/// visitante parado na praça de alimentação não conseguia dizer onde
/// estava sem procurar o estande mais próximo. `selectOrigin` passou a
/// aceitar POI roteável, resolvendo o nó pela mesma
/// `PlaceCatalog.originNodeIdOf` que o serviço de rota usa — uma fonte só,
/// para que seleção e roteamento não possam divergir.
///
/// ## POI catalog-only
///
/// Parte dos POIs cadastrados fica na zona pública, cuja circulação a
/// planta disponível não desenha — eles não têm nó navegável. Esta lista
/// carrega apenas os roteáveis (`listRoutableOriginPois`), então o
/// visitante não é convidado a escolher algo que será recusado depois. A
/// recusa amigável continua existindo como rede de segurança, para o caso
/// de um lugar chegar por outro caminho.
///
/// Nenhuma entrada ou "lado" de POI é inventado: um POI roteável resolve
/// diretamente para o seu nó, porque é isso que a base representa.
class PoiOriginScreen extends StatelessWidget {
  final NavigationSessionController controller;

  /// Fonte dos POIs roteáveis. Por padrão o catálogo real; testes de
  /// widget injetam uma lista pronta.
  final Future<List<Place>> Function()? loadPois;

  /// Confirma a origem. Por padrão delega a `controller.selectOrigin`,
  /// que lança [PlaceNotRoutableException] para um POI catalog-only.
  final Future<void> Function(Place)? onSelect;

  const PoiOriginScreen({
    super.key,
    required this.controller,
    this.loadPois,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final load =
        loadPois ?? () => controller.placeCatalog!.listRoutableOriginPois();

    return Scaffold(
      appBar: AppBar(title: const Text('Onde você está?')),
      body: SafeArea(
        child: SearchablePicker<Place>(
          load: load,
          searchHint: 'Buscar praça, lounge, banheiro…',
          emptyText: 'Nenhum local encontrado.',
          titleOf: (place) => place.displayName,
          subtitleOf: (place) => place.subtitle,
          iconOf: (place) => place.type == PlaceType.wc
              ? Icons.wc_outlined
              : Icons.local_cafe_outlined,
          onSelect: (place) => _select(context, place),
        ),
      ),
    );
  }

  Future<void> _select(BuildContext context, Place place) async {
    try {
      await (onSelect ?? controller.selectOrigin)(place);
    } on PlaceNotRoutableException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Ainda não é possível partir deste local. Escolha outro ponto '
            'de referência.',
          ),
        ),
      );
      return;
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível usar este local como ponto de partida.',
          ),
        ),
      );
      return;
    }

    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DestinationSelectionScreen(controller: controller),
      ),
    );
  }
}
