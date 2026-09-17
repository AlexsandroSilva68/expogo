/// Estado do cálculo da rota recomendada (Fase 4.4).
///
/// Separado de `NavigationSessionStatus`: aquele descreve o boot da base
/// espacial, este descreve uma requisição de rota dentro de uma sessão já
/// pronta. Enum explícito em vez de booleanos soltos, pelo mesmo motivo —
/// combinações sem sentido não ficam representáveis.
enum RouteRequestStatus {
  /// Nenhum cálculo pedido ainda nesta sessão, ou a seleção mudou e
  /// invalidou o resultado anterior.
  idle,

  /// Cálculo em andamento. Enquanto está aqui, um novo pedido é ignorado —
  /// nunca dois cálculos concorrentes.
  calculating,

  /// Rota recomendada disponível.
  ready,

  /// Nenhuma rota — com motivo categórico em
  /// `NavigationSessionController.routeUnavailableReason`.
  unavailable,

  /// Falha inesperada durante o cálculo. A UI mostra mensagem genérica e
  /// oferece nova tentativa; nunca o erro interno.
  error,
}
