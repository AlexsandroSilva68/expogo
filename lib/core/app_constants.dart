/// Constantes globais do app, sem dependência de nenhuma outra camada.
class AppConstants {
  const AppConstants._();

  static const String appName = 'ExpoGo';

  /// Assinatura da marca, usada no cabeçalho da Home.
  static const String tagline = 'Navegue. Descubra. Conecte-se.';

  /// `versionCode` do app (`version: x.y.z+N` do `pubspec.yaml`; um teste
  /// confere que os dois são iguais). Comparado com o `appMinimo` do
  /// manifesto do pacote espacial.
  static const int versionCode = 1;
}
