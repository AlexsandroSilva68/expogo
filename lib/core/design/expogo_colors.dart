import 'package:flutter/material.dart';

/// Paleta do ExpoGo — azul-marinho institucional, azul vivo interativo e
/// superfícies claras.
///
/// Fonte única das cores: nenhuma tela define `Color(0x...)` própria. Os
/// valores foram escolhidos para dar contraste adequado nas combinações
/// que o app realmente usa (texto branco sobre [primary] ≈ 5:1, branco
/// sobre [navy] ≈ 15:1, [textSecondary] sobre [surface] ≈ 6:1), e não
/// copiados de uma imagem de referência.
class ExpoGoColors {
  const ExpoGoColors._();

  /// Base institucional: cabeçalhos e áreas de marca.
  static const Color navy = Color(0xFF0B2545);

  /// Variante mais profunda, para contraste dentro de áreas navy.
  static const Color navyDeep = Color(0xFF06182F);

  /// Cor primária/interativa: ações, links, seleção.
  static const Color primary = Color(0xFF1A66F0);

  /// Primária pressionada/realçada.
  static const Color primaryDark = Color(0xFF0F4FC4);

  /// Tinta suave da primária, para fundos de destaque leve.
  static const Color primarySoft = Color(0xFFE8EFFE);

  /// Fundo das telas.
  static const Color background = Color(0xFFF4F6FA);

  /// Superfície de cards e listas.
  static const Color surface = Color(0xFFFFFFFF);

  /// Bordas e separadores leves.
  static const Color border = Color(0xFFE1E6EF);

  /// Borda de controles (botão contornado): mais visível que [border]
  /// sobre a superfície branca.
  static const Color borderStrong = Color(0xFFC5CDDB);

  /// Fundos suaves das cores semânticas, sempre com ícone e texto.
  static const Color successSoft = Color(0xFFE6F4EC);
  static const Color warningSoft = Color(0xFFFFF4E0);
  static const Color errorSoft = Color(0xFFFCEBEA);

  /// Texto principal.
  static const Color textPrimary = Color(0xFF0E1726);

  /// Texto secundário e legendas.
  static const Color textSecondary = Color(0xFF5A6478);

  /// Cores de categoria do Minha feira (favoritos e relatórios), sempre ao
  /// lado de ícone e rótulo.
  static const Color favorite = Color(0xFFF5B301);
  static const Color insight = Color(0xFF7B5CE6);

  /// Semânticas — usadas junto de ícone ou texto, nunca como único
  /// portador da informação.
  static const Color success = Color(0xFF1E8E5A);
  static const Color warning = Color(0xFFB26A00);
  static const Color error = Color(0xFFB3261E);
}
