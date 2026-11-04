import 'package:flutter/widgets.dart';

import '../../app/navigation_session_controller.dart';

/// Marcador "a planta do pacote espacial" (ADR-F53-001, Fase 2): o valor
/// padrão do parâmetro de planta das telas.
///
/// A planta vem da origem do pacote ([NavigationSessionController.mapPlan]);
/// a tela não conhece caminho de arquivo nenhum. Os testes continuam podendo
/// injetar outra imagem, ou `null` para desenhar só o traçado. É só um
/// marcador comparado por identidade, nunca carregado.
const ImageProvider kPackagePlan = AssetImage('expogo:planta-do-pacote');

/// A planta a desenhar: a do pacote para [kPackagePlan]; senão, a injetada
/// ([requested], inclusive `null`). `null` também quando o pacote não tem a
/// planta (o arquivo é local e opcional, ver `assets/map/README.md`): o mapa
/// mostra só o traçado da base.
ImageProvider? resolveMapPlan(
  ImageProvider? requested,
  NavigationSessionController controller,
) =>
    identical(requested, kPackagePlan) ? controller.mapPlan : requested;
