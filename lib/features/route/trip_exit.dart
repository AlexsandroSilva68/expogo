import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';

/// Encerra a viagem atual: **primeiro o estado, depois a pilha**.
///
/// A ordem é o conserto de um problema real observado no aparelho. Limpar
/// só a pilha de navegação deixava a sessão concluída e a rota `ready` de
/// pé, e voltar ao fluxo reaproveitava uma viagem já terminada.
/// `finishNavigation` é quem garante a pós-condição (nenhuma sessão,
/// nenhuma rota, nenhuma origem, nenhum destino); o `popUntil` só reflete
/// isso na navegação.
///
/// Vive num lugar só porque duas telas encerram viagem — a de chegada
/// (`CheckpointNavigationScreen`) e o caso de custo zero da
/// `RecommendedRouteScreen`, em que o visitante já está no destino e
/// nunca chega a ter etapas para confirmar. Duplicar a regra abriria a
/// porta para uma das duas esquecer a ordem.
///
/// [onFinished] substitui apenas o retorno à Home, nunca a limpeza de
/// estado: testes injetam um espião para observar o retorno sem depender
/// da pilha real.
void finishTripAndReturnHome(
  BuildContext context,
  NavigationSessionController controller, {
  void Function(BuildContext context)? onFinished,
}) {
  controller.finishNavigation();
  (onFinished ?? popToHome)(context);
}

/// Volta à raiz da árvore de navegação.
///
/// A Home é a primeira rota (`AppBootScreen` a monta quando o boot
/// conclui), então voltar à primeira remove de uma vez todas as telas da
/// viagem — origem, destino, rota e navegação. Nada fica na pilha
/// apontando para um estado que já não existe.
void popToHome(BuildContext context) {
  Navigator.of(context).popUntil((route) => route.isFirst);
}
