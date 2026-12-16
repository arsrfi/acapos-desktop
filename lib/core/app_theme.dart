import 'package:flutter/material.dart';

/// Design system ACAPOS — Premium Modern Desktop POS & ERP.
/// Primary identity: navy blue #263B80 with elegant blue accent.
class AppColors {
  // Primary
  static const primary = Color(0xFF263B80);
  static const primaryLight = Color(0xFFEAF0FF);
  static const primaryDark = Color(0xFF1A2A5C);
  static const primarySoft = Color(0xFF3B55A5);
  static const accent = Color(0xFF3985D6);

  // Neutral
  static const secondary = Color(0xFF64748B);
  static const slate = Color(0xFF64748B);
  static const surface = Color(0xFFFFFFFF);
  static const background = Color(0xFFF5F7FB);
  static const card = Color(0xFFFFFFFF);
  static const cardHover = Color(0xFFF1F5F9);
  static const border = Color(0xFFE5E9F0);
  static const borderDark = Color(0xFF2A3550);

  // Sidebar
  static const sidebar = Color(0xFF1B2A5B);
  static const sidebarDark = Color(0xFF0B1220);
  static const sidebarText = Color(0xFFB6C2D4);
  static const sidebarMuted = Color(0xFF7C8DA6);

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

  // Inputs & dark surfaces
  static const inputLight = Color(0xFFFFFFFF);
  static const inputDark = Color(0xFF182233);
  static const cardDark = Color(0xFF141D2C);
  static const surfaceDark = Color(0xFF111827);
  static const bgLight = Color(0xFFF5F7FB);
  static const bgDark = Color(0xFF0B1220);
  static const softBgLight = Color(0xFFF1F5F9);
  static const softBgDark = Color(0xFF1F2937);
}

/// Spacing, radius and elevation tokens used across every screen.
class AppSpacing {
  static const xxs = 4.0;
  static const xs = 6.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const page = 24.0;
}

class AppRadius {
  static const sm = 8.0;
  static const md = 10.0;
  static const lg = 12.0;
  static const xl = 14.0;
  static const xxl = 16.0;
  static BorderRadius get card => BorderRadius.circular(lg);
  static BorderRadius get input => BorderRadius.circular(sm);
  static BorderRadius get dialog => BorderRadius.circular(xl);
}

class AppShadows {
  /// Very soft elevation used on cards and floating panels.
  static List<BoxShadow> get soft => const [
        BoxShadow(color: Color(0x0A172033), blurRadius: 14, offset: Offset(0, 4)),
      ];
  static List<BoxShadow> get raised => const [
        BoxShadow(color: Color(0x14172033), blurRadius: 24, offset: Offset(0, 10)),
      ];
}

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.light,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      secondary: AppColors.secondary,
      tertiary: AppColors.primaryLight,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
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
      primary: const Color(0xFF7F9BFF),
      onPrimary: const Color(0xFF0B1220),
      primaryContainer: AppColors.primaryDark,
      secondary: const Color(0xFF94A3B8),
      tertiary: AppColors.primary,
      surface: AppColors.surfaceDark,
      onSurface: const Color(0xFFE2E8F0),
      error: AppColors.danger,
    );
    return _base(scheme, true).copyWith(
      scaffoldBackgroundColor: AppColors.bgDark,
      cardColor: AppColors.cardDark,
      dividerColor: AppColors.borderDark,
    );
  }

  static ThemeData _base(ColorScheme scheme, bool isDark) {
    final textPrimary = isDark ? const Color(0xFFF1F5F9) : AppColors.textPrimary;
    final textMuted = isDark ? const Color(0xFF94A3B8) : AppColors.textSecondary;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Plus Jakarta Sans',
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
        fontFamily: 'Plus Jakarta Sans',
      ).copyWith(
        headlineLarge: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: -0.5, height: 1.15),
        headlineMedium: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: -0.3, height: 1.2),
        headlineSmall: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: -0.2, height: 1.2),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: textPrimary, letterSpacing: -0.1),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: textPrimary),
        titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: textPrimary),
        bodyLarge: TextStyle(fontSize: 14, height: 1.45, color: textPrimary),
        bodyMedium: TextStyle(fontSize: 13.5, height: 1.45, color: textPrimary),
        bodySmall: TextStyle(fontSize: 12.5, height: 1.4, color: textMuted),
        labelLarge: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: textPrimary),
        labelMedium: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textMuted),
        labelSmall: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: textMuted),
      ),
      dividerTheme: DividerThemeData(color: isDark ? AppColors.borderDark : AppColors.border, thickness: 1, space: 1),
      iconTheme: IconThemeData(color: isDark ? const Color(0xFFCBD5E1) : AppColors.textSecondary, size: 20),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: isDark ? AppColors.inputDark : AppColors.inputLight,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: AppRadius.input, borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: AppRadius.input, borderSide: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: AppRadius.input, borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        errorBorder: OutlineInputBorder(borderRadius: AppRadius.input, borderSide: const BorderSide(color: AppColors.danger)),
        labelStyle: TextStyle(fontSize: 13, color: textMuted),
        hintStyle: TextStyle(fontSize: 13, color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border),
          foregroundColor: textPrimary,
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        selectedColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
      ),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 350),
        decoration: BoxDecoration(color: Color(0xFF172033), borderRadius: BorderRadius.all(Radius.circular(7))),
        textStyle: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500),
        padding: EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: const WidgetStatePropertyAll(true),
        thickness: const WidgetStatePropertyAll(7),
        radius: const Radius.circular(4),
        thumbColor: WidgetStatePropertyAll((isDark ? Colors.white : AppColors.secondary).withValues(alpha: 0.24)),
      ),
      cardTheme: CardThemeData(
        color: isDark ? AppColors.cardDark : AppColors.card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.card, side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? AppColors.cardDark : AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.dialog),
        elevation: 16,
      ),
      dialogBackgroundColor: isDark ? AppColors.cardDark : AppColors.card,
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? AppColors.cardDark : AppColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11), side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border)),
        textStyle: TextStyle(fontSize: 13, color: textPrimary),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(isDark ? AppColors.cardDark : AppColors.card),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: isDark ? AppColors.borderDark : AppColors.border))),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF1F2937) : const Color(0xFF172033),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        elevation: 6,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: isDark ? AppColors.borderDark : AppColors.border,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: BorderSide(color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? Colors.white : null),
        trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? scheme.primary : null),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: textMuted,
        dividerColor: isDark ? AppColors.borderDark : AppColors.border,
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// Warna teks/ikon semantik mengikuti mode terang/gelap.
extension AppSemanticColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get mutedColor => isDark ? const Color(0xFF94A3B8) : AppColors.textSecondary;
  Color get cardBg => isDark ? AppColors.cardDark : AppColors.card;
  Color get cardBorder => isDark ? AppColors.borderDark : AppColors.border;
  Color get inputBg => isDark ? AppColors.inputDark : AppColors.inputLight;
  Color get softBg => isDark ? AppColors.softBgDark : AppColors.softBgLight;
  Color get textPrimary => isDark ? const Color(0xFFF1F5F9) : AppColors.textPrimary;
}
