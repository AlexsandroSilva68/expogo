import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
      // Barra clara, como o Início: texto escuro, linha fina embaixo e
      // ícones escuros na barra de status.
      appBarTheme: AppBarTheme(
        backgroundColor: ExpoGoColors.surface,
        foregroundColor: ExpoGoColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        shape: const Border(
          bottom: BorderSide(color: ExpoGoColors.border),
        ),
        systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
        ),
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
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
      // FilledButton e OutlinedButton com a mesma forma do ElevatedButton
      // (canto de 12, altura confortável), mas sem largura total
      // obrigatória: eles também aparecem lado a lado em linhas.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ExpoGoColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: ExpoGoColors.border,
          disabledForegroundColor: ExpoGoColors.textSecondary,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.xl),
          shape: _buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ExpoGoColors.primary,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.lg),
          side: const BorderSide(color: ExpoGoColors.borderStrong),
          shape: _buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ExpoGoColors.primary,
          minimumSize: const Size.fromHeight(48),
          shape: _buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: ExpoGoColors.surface,
          foregroundColor: ExpoGoColors.textPrimary,
          selectedBackgroundColor: ExpoGoColors.primarySoft,
          selectedForegroundColor: ExpoGoColors.primaryDark,
          side: const BorderSide(color: ExpoGoColors.border),
          minimumSize: const Size(0, 44),
          textStyle: textTheme.labelMedium,
        ),
      ),
      cardTheme: CardThemeData(
        color: ExpoGoColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.xs),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
          side: const BorderSide(color: ExpoGoColors.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ExpoGoColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.xl),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: ExpoGoColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(ExpoGoRadius.xl),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: ExpoGoColors.primary,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.lg),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ExpoGoColors.primary : null,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ExpoGoColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: ExpoGoSpacing.lg,
          vertical: ExpoGoSpacing.lg,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: ExpoGoColors.textSecondary,
        ),
        labelStyle: textTheme.bodyMedium,
        floatingLabelStyle: textTheme.bodyMedium?.copyWith(
          color: ExpoGoColors.primary,
          fontWeight: FontWeight.w600,
        ),
        helperStyle: textTheme.bodySmall,
        helperMaxLines: 3,
        errorMaxLines: 3,
        prefixIconColor: ExpoGoColors.textSecondary,
        suffixIconColor: ExpoGoColors.textSecondary,
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          borderSide: const BorderSide(color: ExpoGoColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          borderSide: const BorderSide(color: ExpoGoColors.error, width: 1.6),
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

  /// Forma única dos botões do app.
  static final _buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(ExpoGoRadius.md),
  );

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
