/// Parâmetros nomeados usados pela heurística de confiança (Módulo 5,
/// CLAUDE.md seção 15). Todos configuráveis, nunca números mágicos
/// espalhados pela heurística (RNF13).
class ConfidenceConstants {
  const ConfidenceConstants._();

  /// Limiar angular (graus) para classificar a evidência angular
  /// observada como curva em vez de trecho reto. Constante própria deste
  /// módulo — não reaproveita
  /// `NavigationConstants.turnAngleThresholdDegrees` (Módulo 3)
  /// cegamente, embora o mesmo valor faça sentido aqui também.
  static const double turnAngleThresholdDegrees = 30;

  /// Tolerância (m) ao redor da distância esperada do trecho para
  /// considerar a distância percorrida "compatível" (condição de
  /// confiança alta).
  static const double distanceToleranceMeters = 3;

  /// Distância (m) além da esperada, sem checkpoint confirmado, a partir
  /// da qual a confiança cai para baixa — possível trecho perdido.
  static const double distanceOverrunMeters = 8;

  /// Fração mínima da distância esperada do trecho que precisa ter sido
  /// percorrida antes de uma curva significativa ser considerada
  /// plausível (RF17.1). Abaixo disso, uma curva detectada é tratada como
  /// possível indício de desvio de rota (confiança baixa), não como o
  /// checkpoint esperado.
  static const double minDistanceFractionBeforeTurn = 0.3;

  /// Fração da distância esperada do trecho a partir da qual se considera
  /// que a navegação está "se aproximando" do próximo checkpoint — usada
  /// para a instrução antecipada do HUD (RF41) e para não oferecer
  /// confirmação de confiança intermediária cedo demais no trecho.
  static const double upcomingInstructionDistanceFraction = 0.7;
}
