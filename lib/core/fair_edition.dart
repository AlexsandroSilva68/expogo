/// Edição da feira (ADR-F53-001): a identidade dos dados do visitante.
///
/// **Única definição** da edição ativa no app. Enquanto o manifesto do
/// pacote (F5.3.2+) não existir, ela é fixa; quando existir, só esta
/// definição muda de origem. Nenhum outro arquivo escreve o identificador
/// literal.
class FairEdition {
  const FairEdition._();

  /// Edição ativa: a revisão 1 do conteúdo embutido no APK.
  static const String currentId = 'abcasa-2026';

  /// Tamanho máximo de um identificador de edição.
  static const int maxIdLength = 64;

  static final RegExp _idFormat = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

  /// Formato aceito pelo banco do visitante v1: só `a-z`, `0-9` e hífen
  /// simples entre blocos, de 1 a [maxIdLength] caracteres. É a mesma regra
  /// dos `CHECK` e gatilhos de `user_database_v1_sql.dart`, aplicada no Dart
  /// **antes** de gravar.
  static bool isValidId(String id) =>
      id.length <= maxIdLength && _idFormat.hasMatch(id);
}
