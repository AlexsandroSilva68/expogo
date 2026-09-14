/// Nível de confiança de que o usuário atingiu o próximo checkpoint da
/// rota, combinando distância percorrida e curva observada no trecho
/// atual (CLAUDE.md seção 15). Heurística por regras — nunca um filtro
/// probabilístico (Kalman, partículas, etc.).
enum ConfidenceLevel {
  /// Avança automaticamente para a próxima instrução.
  high,

  /// Solicita confirmação simples ao usuário (sim/ainda não).
  intermediate,

  /// Interrompe a orientação automática e solicita atualização manual da
  /// localização.
  low,
}
