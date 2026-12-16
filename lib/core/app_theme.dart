import 'package:flutter/material.dart';

/// Theme ACAPOS based on React dashboard UI design (purple #4338ca, glass panels, custom scrollbars).
class AppColors {
  static const primary = Color(0xFF4338ca);
  static const primaryLight = Color(0xFFE0E7FF);
  static const secondary = Color(0xFF64748B);
  static const surface = Color(0xFFF8FAFD);
  static const dark = Color(0xFF0F172A);
  static const card = Color(0xFFFFFFFF);
  static const cardHover = Color(0xFFF1F5F9);
  static const border = Color(0xFFCBD5E1);
  static const borderDark = Color(0xFF4A5568);
  static const success = Color(0xFF10B981);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFEF4444);
  static const bgLight = Color(0xFFF8F8F8);
  static const bgDark = Color(0xFF0F172A);
  static const textDark = Color(0xFF0F172A);
  static const textLight = Color(0xFF94A3B8);
  static const inputLight = Color(0xFFFFFFFF);
  static const inputDark = Color(0xFF1E293B);
  static const cardDark = Color(0xFF1E293B);
  static const slate = Color(0xFF64748B);
}

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary, brightness: Brightness.light,
      primary: AppColors.primary, secondary: AppColors.secondary, tertiary: AppColors.primaryLight,
      surface: AppColors.surface, error: AppColors.danger,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: AppColors.bgLight,
      cardColor: AppColors.card,
      dividerColor: AppColors.border,
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary, brightness: Brightness.dark,
      primary: AppColors.primaryLight, secondary: const Color(0xFF94A3B8), tertiary: AppColors.primary,
      surface: AppColors.cardDark, error: AppColors.danger,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: AppColors.bgDark,
      cardColor: AppColors.cardDark,
      dividerColor: AppColors.borderDark,
    );
  }

  static ThemeData _base(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Plus Jakarta Sans',
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: isDark ? AppColors.textLight : AppColors.textDark,
        displayColor: isDark ? Colors.white : AppColors.textDark,
        fontFamily: 'Plus Jakarta Sans',
      ),
      dividerTheme: DividerThemeData(color: isDark ? AppColors.borderDark : AppColors.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: isDark ? AppColors.inputDark : AppColors.inputLight,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.danger)),
        labelStyle: TextStyle(fontSize: 13, color: isDark ? AppColors.textLight : AppColors.secondary),
        hintStyle: TextStyle(fontSize: 13, color: isDark ? AppColors.textLight : const Color(0xFF94A3B8)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
      tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 500)),
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: const WidgetStatePropertyAll(true),
        thickness: const WidgetStatePropertyAll(8),
        radius: const Radius.circular(4),
        thumbColor: WidgetStatePropertyAll((isDark ? Colors.white : AppColors.secondary).withValues(alpha: 0.28)),
      ),
    );
  }
}

/// Warna teks/ikon semantik mengikuti mode terang/gelap.
extension AppSemanticColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get mutedColor => isDark ? const Color(0xFF94A3B8) : AppColors.secondary;
  Color get cardBg => isDark ? AppColors.cardDark : Colors.white;
  Color get cardBorder => isDark ? AppColors.borderDark : AppColors.border;
  Color get inputBg => isDark ? AppColors.inputDark : AppColors.inputLight;
  Color get softBg => isDark ? const Color(0xFF1F2937) : const Color(0xFFF1F5F9);
}
