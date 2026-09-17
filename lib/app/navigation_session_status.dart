/// Estado do boot da sessão de navegação.
///
/// Representação explícita em vez de múltiplos booleanos independentes
/// (`isLoading`/`hasError`/`initialized`), que permitiriam combinações sem
/// sentido (loading e error ao mesmo tempo, por exemplo).
enum NavigationSessionStatus {
  /// Controller criado, `initialize()` ainda não foi chamado.
  idle,

  /// Abrindo o banco, importando a base (se necessário) e carregando o
  /// grafo. Nunca bloqueia `runApp()` — este estado é observado **depois**
  /// da primeira renderização.
  loading,

  /// Grafo real carregado e disponível.
  ready,

  /// Falha em qualquer etapa do boot. Nunca degrada para um grafo vazio ou
  /// para a fixture antiga — a sessão fica presa em `error` até um novo
  /// `initialize()`/`retry()`.
  error,
}
