import 'package:flutter/material.dart';

/// Design tokens for the chat UI.
///
/// Brand accents are static. Surface / text tokens live on a [ThemeExtension]
/// so widgets that read [AppColors.of] rebuild when light/dark switches.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brightness,
    required this.background,
    required this.sidebarBg,
    required this.surface,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.inputFill,
    required this.hover,
    required this.codeBlockBg,
    required this.codeBlockHeader,
    required this.summaryTint,
    required this.summaryPreviewFill,
    required this.errorFill,
    required this.errorBorder,
    required this.searchHighlight,
    required this.searchHighlightActive,
  });

  final Brightness brightness;

  // —— Brand (same in light / dark) ——
  static const Color primary = Color(0xFF4D6BFE);
  static const Color deepThink = Color(0xFF4D6BFE);
  static const Color webSearch = Color(0xFF00A86B);
  static const Color readUrl = Color(0xFF0D9488);

  // —— Surfaces ——
  final Color background;
  final Color sidebarBg;
  final Color surface;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color inputFill;
  final Color hover;
  final Color codeBlockBg;
  final Color codeBlockHeader;
  final Color summaryTint;
  final Color summaryPreviewFill;
  final Color errorFill;
  final Color errorBorder;

  /// In-message find highlight (inactive / active occurrence).
  final Color searchHighlight;
  final Color searchHighlightActive;

  bool get isDark => brightness == Brightness.dark;

  static const AppColors light = AppColors(
    brightness: Brightness.light,
    background: Color(0xFFFFFFFF),
    sidebarBg: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFE5E7EB),
    textPrimary: Color(0xFF1F2329),
    textSecondary: Color(0xFF8A8F98),
    inputFill: Color(0xFFF3F4F6),
    hover: Color(0xFFEEF0F4),
    codeBlockBg: Color(0xFFF6F8FA),
    codeBlockHeader: Color(0xFFEEF1F4),
    summaryTint: Color(0xFFF0F4FF),
    summaryPreviewFill: Color(0xB3FFFFFF),
    errorFill: Color(0xFFFFF1F0),
    errorBorder: Color(0xFFFFCCC7),
    searchHighlight: Color(0xFFFFF1A8),
    searchHighlightActive: Color(0xFFFFC53D),
  );

  static const AppColors dark = AppColors(
    brightness: Brightness.dark,
    background: Color(0xFF111318),
    sidebarBg: Color(0xFF16181D),
    surface: Color(0xFF1A1D24),
    border: Color(0xFF2A2E37),
    textPrimary: Color(0xFFE8EAED),
    textSecondary: Color(0xFF9AA0A6),
    inputFill: Color(0xFF22252D),
    hover: Color(0xFF252830),
    codeBlockBg: Color(0xFF1C1F26),
    codeBlockHeader: Color(0xFF252830),
    summaryTint: Color(0xFF1A2238),
    summaryPreviewFill: Color(0xFF22262F),
    errorFill: Color(0xFF2A1515),
    errorBorder: Color(0xFF5C2B2B),
    searchHighlight: Color(0xFF5C4B14),
    searchHighlightActive: Color(0xFFB8860B),
  );

  /// Theme-dependent tokens; registers a [Theme] dependency so the widget rebuilds.
  static AppColors of(BuildContext context) {
    return Theme.of(context).extension<AppColors>() ??
        (Theme.of(context).brightness == Brightness.dark ? dark : light);
  }

  @override
  AppColors copyWith({
    Brightness? brightness,
    Color? background,
    Color? sidebarBg,
    Color? surface,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? inputFill,
    Color? hover,
    Color? codeBlockBg,
    Color? codeBlockHeader,
    Color? summaryTint,
    Color? summaryPreviewFill,
    Color? errorFill,
    Color? errorBorder,
    Color? searchHighlight,
    Color? searchHighlightActive,
  }) {
    return AppColors(
      brightness: brightness ?? this.brightness,
      background: background ?? this.background,
      sidebarBg: sidebarBg ?? this.sidebarBg,
      surface: surface ?? this.surface,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      inputFill: inputFill ?? this.inputFill,
      hover: hover ?? this.hover,
      codeBlockBg: codeBlockBg ?? this.codeBlockBg,
      codeBlockHeader: codeBlockHeader ?? this.codeBlockHeader,
      summaryTint: summaryTint ?? this.summaryTint,
      summaryPreviewFill: summaryPreviewFill ?? this.summaryPreviewFill,
      errorFill: errorFill ?? this.errorFill,
      errorBorder: errorBorder ?? this.errorBorder,
      searchHighlight: searchHighlight ?? this.searchHighlight,
      searchHighlightActive: searchHighlightActive ?? this.searchHighlightActive,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    if (t < 0.5) return this;
    return other;
  }
}

abstract final class AppTheme {
  static ThemeData get light => _build(AppColors.light);

  static ThemeData get dark => _build(AppColors.dark);

  static ThemeData _build(AppColors colors) {
    final isDark = colors.isDark;
    final base = ThemeData(
      useMaterial3: true,
      brightness: colors.brightness,
      extensions: <ThemeExtension<dynamic>>[colors],
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: colors.brightness,
        surface: colors.background,
      ),
      scaffoldBackgroundColor: colors.background,
      dividerColor: colors.border,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: colors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: colors.sidebarBg,
        shape: const RoundedRectangleBorder(),
      ),
      dialogTheme: DialogThemeData(backgroundColor: colors.surface),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: colors.surface),
      popupMenuTheme: PopupMenuThemeData(color: colors.surface),
      snackBarTheme: SnackBarThemeData(
        backgroundColor:
            isDark ? const Color(0xFF2A2E37) : const Color(0xFF32363F),
        contentTextStyle: const TextStyle(color: Colors.white),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return isDark ? const Color(0xFFB0B4BA) : null;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.primary;
          }
          return isDark ? const Color(0xFF3A3F4A) : null;
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: isDark,
        fillColor: isDark ? colors.inputFill : null,
      ),
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: colors.textPrimary,
        displayColor: colors.textPrimary,
      ),
    );
  }
}
