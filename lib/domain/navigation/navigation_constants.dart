/// Parâmetros nomeados usados pela derivação de instruções de navegação.
///
/// Ver RNF13 em docs/requisitos_v2.md — limiares como este precisam ser
/// constantes nomeadas e configuráveis, não números mágicos espalhados
/// pelo código.
class NavigationConstants {
  const NavigationConstants._();

  /// Ângulo mínimo, em graus, entre a direção do trecho anterior e a do
  /// próximo trecho, para que a mudança de direção em um nó seja
  /// classificada como curva (`turnLeft`/`turnRight`) em vez de `straight`.
  static const double turnAngleThresholdDegrees = 30;
}
