import 'package:flutter/material.dart';

/// Design system ACAPOS — Premium Modern Desktop POS & ERP.
/// Primary identity: navy blue #263B80 with elegant blue accent.
class AppColors {
  // Primary
  static const primary = Color(0xFF263B80);
  static const primaryLight = Color(0xFFEAF0FF);
  static const primaryDark = Color(0xFF1A2A5C);

  // Neutral
  static const secondary = Color(0xFF64748B);
  static const slate = Color(0xFF64748B);
  static const surface = Color(0xFFFFFFFF);
  static const background = Color(0xFFF5F7FB);
  static const card = Color(0xFFFFFFFF);
  static const cardHover = Color(0xFFF1F5F9);
  static const border = Color(0xFFE5E9F0);
  static const borderDark = Color(0xFF2A3550);

  // Text
  static const textPrimary = Color(0xFF172033);
  static const textSecondary = Color(0xFF68758A);
  static const textDark = Color(0xFF172033);
  static const textLight = Color(0xFF94A3B8);
  static const dark = Color(0xFF172033);

  // Status
  static const success = Color(0xFF16A37A);
  static const warning = Color(0xFFE99A26);
  static const danger = Color(0xFFE05252);
  static const info = Color(0xFF3985D6);

  // Inputs
  static const inputLight = Color(0xFFFFFFFF);
  static const inputDark = Color(0xFF1E293B);
  static const cardDark = Color(0xFF1E293B);
  static const bgLight = Color(0xFFF5F7FB);
  static const bgDark = Color(0xFF0F172A);
  static const softBgLight = Color(0xFFF1F5F9);
  static const softBgDark = Color(0xFF1F2937);
}

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.light,
      primary: AppColors.primary,
      secondary: AppColors.secondary,
      tertiary: AppColors.primaryLight,
      surface: AppColors.surface,
      error: AppColors.danger,
    );
    return _base(scheme, false).copyWith(
      scaffoldBackgroundColor: AppColors.background,
      cardColor: AppColors.card,
      dividerColor: AppColors.border,
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.dark,
      primary: AppColors.primaryLight,
      secondary: const Color(0xFF94A3B8),
      tertiary: AppColors.primary,
      surface: AppColors.cardDark,
      error: AppColors.danger,
    );
    return _base(scheme, true).copyWith(
      scaffoldBackgroundColor: AppColors.bgDark,
      cardColor: AppColors.cardDark,
      dividerColor: AppColors.borderDark,
    );
  }

  static ThemeData _base(ColorScheme scheme, bool isDark) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Plus Jakarta Sans',
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: isDark ? AppColors.textLight : AppColors.textPrimary,
        displayColor: isDark ? Colors.white : AppColors.textPrimary,
        fontFamily: 'Plus Jakarta Sans',
      ).copyWith(
        headlineLarge: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: isDark ? Colors.white : AppColors.textPrimary, letterSpacing: -0.3),
        headlineMedium: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: isDark ? Colors.white : AppColors.textPrimary, letterSpacing: -0.2),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: isDark ? Colors.white : AppColors.textPrimary),
        titleMedium: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: isDark ? Colors.white : AppColors.textPrimary),
        titleSmall: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isDark ? Colors.white : AppColors.textPrimary),
        bodyLarge: TextStyle(fontSize: 14, color: isDark ? AppColors.textLight : AppColors.textPrimary),
        bodyMedium: TextStyle(fontSize: 13, color: isDark ? AppColors.textLight : AppColors.textPrimary),
        bodySmall: TextStyle(fontSize: 12, color: isDark ? AppColors.textLight : AppColors.textSecondary),
        labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: isDark ? Colors.white : AppColors.textPrimary),
        labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isDark ? AppColors.textLight : AppColors.textSecondary),
        labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: isDark ? AppColors.textLight : AppColors.textSecondary),
      ),
      dividerTheme: DividerThemeData(color: isDark ? AppColors.borderDark : AppColors.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: isDark ? AppColors.inputDark : AppColors.inputLight,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.danger)),
        labelStyle: TextStyle(fontSize: 13, color: isDark ? AppColors.textLight : AppColors.secondary),
        hintStyle: TextStyle(fontSize: 13, color: isDark ? AppColors.textLight : const Color(0xFF94A3B8)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
      ),
      tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 400)),
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: const WidgetStatePropertyAll(true),
        thickness: const WidgetStatePropertyAll(8),
        radius: const Radius.circular(4),
        thumbColor: WidgetStatePropertyAll((isDark ? Colors.white : AppColors.secondary).withValues(alpha: 0.28)),
      ),
      cardTheme: CardThemeData(
        color: isDark ? AppColors.cardDark : AppColors.card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 8,
      ),
    );
  }
}

/// Warna teks/ikon semantik mengikuti mode terang/gelap.
extension AppSemanticColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get mutedColor => isDark ? const Color(0xFF94A3B8) : AppColors.textSecondary;
  Color get cardBg => isDark ? AppColors.cardDark : Colors.white;
  Color get cardBorder => isDark ? AppColors.borderDark : AppColors.border;
  Color get inputBg => isDark ? AppColors.inputDark : AppColors.inputLight;
  Color get softBg => isDark ? AppColors.softBgDark : AppColors.softBgLight;
  Color get textPrimary => isDark ? Colors.white : AppColors.textPrimary;
}
