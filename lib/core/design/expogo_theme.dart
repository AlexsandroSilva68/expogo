import 'package:flutter/material.dart';

import 'expogo_colors.dart';
import 'expogo_dimensions.dart';

/// Tema do ExpoGo: aplica a identidade visual a todas as telas de uma vez.
///
/// Toda a hierarquia tipográfica, forma de botão, cor de `AppBar` e estilo
/// de campo vive aqui — as telas não repetem `TextStyle` nem cor. Usa a
/// fonte padrão da plataforma (Roboto no Android): nenhuma dependência de
/// fonte externa foi adicionada nesta fase.
class ExpoGoTheme {
  const ExpoGoTheme._();

  static ThemeData light() {
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: ExpoGoColors.primary,
          brightness: Brightness.light,
        ).copyWith(
          primary: ExpoGoColors.primary,
          onPrimary: Colors.white,
          primaryContainer: ExpoGoColors.primarySoft,
          onPrimaryContainer: ExpoGoColors.navy,
          secondary: ExpoGoColors.navy,
          onSecondary: Colors.white,
          surface: ExpoGoColors.surface,
          onSurface: ExpoGoColors.textPrimary,
          onSurfaceVariant: ExpoGoColors.textSecondary,
          outlineVariant: ExpoGoColors.border,
          error: ExpoGoColors.error,
          onError: Colors.white,
        );

    final textTheme = _textTheme();

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: ExpoGoColors.background,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: ExpoGoColors.navy,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: Colors.white),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: ExpoGoColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: ExpoGoColors.border,
          disabledForegroundColor: ExpoGoColors.textSecondary,
          elevation: 0,
          minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
          padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.xl),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ExpoGoColors.primary,
          minimumSize: const Size.fromHeight(48),
          textStyle: textTheme.labelLarge,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ExpoGoColors.surface,
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: ExpoGoColors.textSecondary,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          borderSide: const BorderSide(color: ExpoGoColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          borderSide: const BorderSide(color: ExpoGoColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          borderSide: const BorderSide(color: ExpoGoColors.primary, width: 1.6),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: ExpoGoColors.primary,
        minVerticalPadding: ExpoGoSpacing.md,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: ExpoGoColors.surface,
        selectedColor: ExpoGoColors.primarySoft,
        side: const BorderSide(color: ExpoGoColors.border),
        labelStyle: textTheme.labelMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: ExpoGoColors.border,
        thickness: 1,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: ExpoGoColors.primary,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ExpoGoColors.navy,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
        ),
      ),
    );
  }

  /// Hierarquia tipográfica: marca, títulos, corpo, labels e legendas.
  static TextTheme _textTheme() {
    return const TextTheme(
      // Marca / número de destaque.
      displaySmall: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: ExpoGoColors.textPrimary,
      ),
      // Títulos de tela.
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: ExpoGoColors.textPrimary,
      ),
      titleLarge: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: ExpoGoColors.textPrimary,
      ),
      // Título de card / instrução em destaque.
      titleMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: ExpoGoColors.textPrimary,
      ),
      // Cabeçalho de seção.
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: ExpoGoColors.textSecondary,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        height: 1.45,
        color: ExpoGoColors.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 14.5,
        height: 1.45,
        color: ExpoGoColors.textSecondary,
      ),
      bodySmall: TextStyle(
        fontSize: 13,
        height: 1.4,
        color: ExpoGoColors.textSecondary,
      ),
      labelLarge: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
      ),
      labelMedium: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: ExpoGoColors.textPrimary,
      ),
    );
  }
}
