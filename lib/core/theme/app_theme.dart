import 'package:flutter/material.dart';

/// Visual tokens aligned with a clean DeepSeek-like chat UI.
abstract final class AppColors {
  static const Color primary = Color(0xFF4D6BFE);
  static const Color deepThink = Color(0xFF4D6BFE);
  static const Color webSearch = Color(0xFF00A86B);
  static const Color readUrl = Color(0xFF0D9488);
  static const Color background = Color(0xFFFFFFFF);
  static const Color sidebarBg = Color(0xFFF7F8FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5E7EB);
  static const Color textPrimary = Color(0xFF1F2329);
  static const Color textSecondary = Color(0xFF8A8F98);
  static const Color inputFill = Color(0xFFF3F4F6);
  static const Color hover = Color(0xFFEEF0F4);
}

abstract final class AppTheme {
  static ThemeData get light {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.light,
        surface: AppColors.background,
      ),
      scaffoldBackgroundColor: AppColors.background,
      dividerColor: AppColors.border,
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      drawerTheme: const DrawerThemeData(
        backgroundColor: AppColors.sidebarBg,
        shape: RoundedRectangleBorder(),
      ),
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
    );
  }
}
