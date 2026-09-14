/// Um problema encontrado ao interpretar uma linha da base espacial.
///
/// Linha malformada **nunca é silenciada nem descartada** (`CLAUDE.md`
/// §7.4 / Fase 1): qualquer ocorrência reprova a validação e precisa
/// identificar arquivo, linha e motivo, para que a divergência possa ser
/// corrigida na origem — nunca corrigida automaticamente pelo app.
class BaseEspacialParseError {
  /// Nome do arquivo de origem (ex.: `nos.csv`).
  final String file;

  /// Número da linha no arquivo, **base 1, contando o cabeçalho** — é o
  /// número que aparece no editor ao abrir o CSV.
  final int line;

  /// Explicação do problema, em português, específica o bastante para
  /// localizar o erro sem reabrir o arquivo.
  final String reason;

  const BaseEspacialParseError({
    required this.file,
    required this.line,
    required this.reason,
  });

  @override
  String toString() => '$file:$line — $reason';
}
