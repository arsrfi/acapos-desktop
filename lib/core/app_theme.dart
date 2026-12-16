import 'package:flutter/material.dart';

/// Palet & tema ACAPOS: Navy Blue, Slate, Accent Blue; Light & Dark Mode.
class AppColors {
  static const navy = Color(0xFF0F2748);
  static const navyDark = Color(0xFF0A1B33);
  static const navyLight = Color(0xFF1B3A63);
  static const slate = Color(0xFF64748B);
  static const accent = Color(0xFF2563EB);
  static const accentLight = Color(0xFF60A5FA);
  static const bgLight = Color(0xFFF3F5F9);
  static const cardLight = Colors.white;
  static const border = Color(0xFFE2E8F0);
  static const success = Color(0xFF16A34A);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFDC2626);
  static const orange = Color(0xFFF97316);
  static const bgDark = Color(0xFF0B1220);
  static const cardDark = Color(0xFF131C2E);
  static const borderDark = Color(0xFF243044);
}

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.navy, brightness: Brightness.light,
      primary: AppColors.navy, secondary: AppColors.slate, tertiary: AppColors.accent,
      surface: Colors.white, error: AppColors.danger,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: AppColors.bgLight,
      cardColor: AppColors.cardLight,
      dividerColor: AppColors.border,
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.navy, brightness: Brightness.dark,
      primary: AppColors.accentLight, secondary: const Color(0xFF94A3B8), tertiary: AppColors.accent,
      surface: AppColors.cardDark, error: const Color(0xFFF87171),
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
      fontFamily: 'Segoe UI',
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A),
        displayColor: isDark ? Colors.white : const Color(0xFF0F172A),
        fontFamily: 'Segoe UI',
      ),
      dividerTheme: DividerThemeData(color: isDark ? AppColors.borderDark : AppColors.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: isDark ? const Color(0xFF0F1A2E) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.danger)),
        labelStyle: TextStyle(fontSize: 13, color: isDark ? const Color(0xFF94A3B8) : AppColors.slate),
        hintStyle: TextStyle(fontSize: 13, color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFamily: 'Segoe UI'),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFamily: 'Segoe UI'),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFamily: 'Segoe UI')),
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
        thumbColor: WidgetStatePropertyAll((isDark ? Colors.white : AppColors.slate).withValues(alpha: 0.28)),
      ),
    );
  }
}

/// Warna teks/ikon semantik mengikuti mode terang/gelap.
extension AppSemanticColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get mutedColor => isDark ? const Color(0xFF94A3B8) : AppColors.slate;
  Color get cardBg => isDark ? AppColors.cardDark : Colors.white;
  Color get cardBorder => isDark ? AppColors.borderDark : AppColors.border;
  Color get inputBg => isDark ? const Color(0xFF0F1A2E) : Colors.white;
  Color get softBg => isDark ? const Color(0xFF1A2538) : const Color(0xFFF1F5F9);
}
