import 'package:flutter/material.dart';

/// Paleta oficial de UPSGlam extraída de la identidad del logo:
/// azul medianoche profundo para resaltar fotografías + dorado champán y oro rosa.
abstract final class AppColors {
  static const midnightDeep = Color(0xFF050B18);
  static const midnightSurface = Color(0xFF0C172E);
  static const midnightElevated = Color(0xFF132342);
  static const midnightGlow = Color(0xFF163566);

  static const champagneLight = Color(0xFFF6E3B4);
  static const gold = Color(0xFFD9B26F);
  static const roseGold = Color(0xFFC8926B);

  static const textPrimary = Color(0xFFF6F2E9);
  static const textSecondary = Color(0xFF9AA8C4);
  static const textMuted = Color(0xFF6B7B99);

  static const borderSubtle = Color(0x26EAD29F);
  static const borderDefault = Color(0x1FFFFFFF);

  static const success = Color(0xFF2EC285);
  static const error = Color(0xFFE85D6A);
}

abstract final class AppGradients {
  static const goldButton = LinearGradient(
    colors: [
      AppColors.champagneLight,
      AppColors.gold,
      AppColors.roseGold,
    ],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const midnightBackdrop = RadialGradient(
    center: Alignment(0, -0.75),
    radius: 1.15,
    colors: [
      AppColors.midnightGlow,
      AppColors.midnightSurface,
      AppColors.midnightDeep,
    ],
    stops: [0.0, 0.45, 1.0],
  );
}

abstract final class UpsGlamTheme {
  static ThemeData get dark {
    const colorScheme = ColorScheme.dark(
      primary: AppColors.gold,
      onPrimary: AppColors.midnightDeep,
      secondary: AppColors.roseGold,
      onSecondary: AppColors.midnightDeep,
      surface: AppColors.midnightSurface,
      onSurface: AppColors.textPrimary,
      error: AppColors.error,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.midnightDeep,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: AppColors.champagneLight,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        headlineSmall: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          color: AppColors.champagneLight,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        bodyMedium: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 15,
          height: 1.4,
        ),
        bodySmall: TextStyle(
          color: AppColors.textSecondary,
          fontSize: 13,
          height: 1.4,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.midnightElevated,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        labelStyle: const TextStyle(color: AppColors.textSecondary),
        floatingLabelStyle: const TextStyle(
          color: AppColors.champagneLight,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        helperStyle: const TextStyle(color: AppColors.textSecondary),
        prefixIconColor: AppColors.gold,
        suffixIconColor: AppColors.textSecondary,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.borderDefault),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.borderDefault),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: AppColors.champagneLight,
            width: 1.4,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error, width: 1.4),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.champagneLight,
          side: const BorderSide(color: AppColors.borderSubtle, width: 1.2),
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.champagneLight,
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

