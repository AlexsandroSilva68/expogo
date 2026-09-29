/// Espaçamentos e raios do ExpoGo.
///
/// Existe para que as telas não espalhem números mágicos: qualquer ajuste
/// de densidade ou arredondamento acontece aqui, uma vez.
class ExpoGoSpacing {
  const ExpoGoSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Margem lateral padrão das telas.
  static const double screen = 20;
}

class ExpoGoRadius {
  const ExpoGoRadius._();

  static const double sm = 8;
  static const double md = 12;

  /// Raio dos cards — arredondamento moderado, sem virar "pílula".
  static const double lg = 16;
  static const double xl = 20;
}

/// Alvos de toque confortáveis, acima do mínimo de 48dp do Material.
class ExpoGoTouch {
  const ExpoGoTouch._();

  static const double minHeight = 52;
}
