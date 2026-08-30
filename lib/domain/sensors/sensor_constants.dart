/// Parâmetros nomeados usados pela camada de sensores (Módulo 4).
class SensorConstants {
  const SensorConstants._();

  /// Distância aproximada (m) percorrida por passo, usada para estimar o
  /// deslocamento a partir da contagem de passos. Estimativa aproximada,
  /// nunca posição exata (RN15) — não há calibração individual de
  /// comprimento de passada por usuário no MVP (CLAUDE.md, seção 13).
  static const double metersPerStep = 0.7;
}
