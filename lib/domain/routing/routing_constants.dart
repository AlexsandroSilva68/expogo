/// Parâmetros do critério oficial de rota da Fase 2.
class RoutingConstants {
  const RoutingConstants._();

  /// Tolerância sobre a menor rota geométrica global (`Dmin`).
  ///
  /// Uma rota só é admissível quando `weight <= Dmin * viaToleranceFactor`.
  /// Configurável por construtor do roteador — este é apenas o padrão.
  static const double viaToleranceFactor = 1.02;

  /// Folga **relativa** minúscula usada só para absorver erro de
  /// arredondamento de ponto flutuante ao comparar o peso acumulado de um
  /// caminho (uma soma de muitas parcelas) contra o limite (um produto).
  ///
  /// É deliberadamente pequena demais para ampliar materialmente a
  /// tolerância de 2%: com `Dmin = 100`, o limite é 102 e a folga vale
  /// 1,02e-7 — ou seja, cerca de 0,0000001% a mais, não 2,000001%.
  ///
  /// Nunca aumente este valor para fazer um teste passar: se uma rota
  /// legítima está sendo rejeitada, o problema está no cálculo, não aqui.
  static const double toleranceRelativeEpsilon = 1e-9;

  /// Se [weight] cabe dentro de [limit], com a folga numérica acima.
  static bool withinLimit(double weight, double limit) =>
      weight <= limit + limit.abs() * toleranceRelativeEpsilon;
}
