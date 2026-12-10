import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  // Core Two-Color Palette: Green shades + White shades (~5% Black) for Light;
  // Black shades + Green shades (~5% White) for Dark.
  static const Color lightPrimaryGreen = Color(0xFF15803D);
  static const Color lightSecondaryGreen = Color(0xFF16A34A);
  static const Color lightDeepGreen = Color(0xFF166534);
  static const Color lightScaffoldWhite = Color(0xFFF9FCF9);
  static const Color lightCardWhite = Color(0xFFFFFFFF);
  static const Color lightTintedWhite = Color(0xFFF1F8F3);
  static const Color lightBorder = Color(0x14000000); // ~8% black hairline
  static const Color lightBlackInk = Color(0xFF0A0F0B); // 5% black text accent

  static const Color darkPrimaryGreen = Color(0xFF22C55E);
  static const Color darkSecondaryGreen = Color(0xFF4ADE80);
  static const Color darkDeepGreen = Color(0xFF14532D);
  static const Color darkScaffoldBlack = Color(0xFF050706);
  static const Color darkCardBlack = Color(0xFF0C120E);
  static const Color darkElevatedBlack = Color(0xFF121B15);
  static const Color darkBorder = Color(0x17FFFFFF); // ~9% white hairline
  static const Color darkWhiteInk = Color(0xFFF5FAF6); // 5% white text accent

  static Color parseHex(String? hex, {Color fallback = lightPrimaryGreen}) {
    if (hex == null || hex.isEmpty) return fallback;
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    } else if (clean.length == 8) {
      final val = int.tryParse(clean, radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  static Color contrastInk(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? darkWhiteInk : lightBlackInk;
  }

  static Color mutedInk(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFA7C0AE)
        : const Color(0xFF3E5243);
  }

  static ThemeData build({
    required Color primary,
    required Color accent,
    Brightness brightness = Brightness.light,
  }) {
    final isDark = brightness == Brightness.dark;
    final effectivePrimary = isDark ? darkPrimaryGreen : lightPrimaryGreen;
    final effectiveSecondary = isDark ? darkSecondaryGreen : lightSecondaryGreen;

    final scheme = isDark
        ? ColorScheme.dark(
            primary: effectivePrimary,
            onPrimary: const Color(0xFF031409),
            primaryContainer: darkDeepGreen,
            onPrimaryContainer: const Color(0xFFDCFCE7),
            secondary: effectiveSecondary,
            onSecondary: const Color(0xFF041A0B),
            secondaryContainer: const Color(0xFF0D2E19),
            onSecondaryContainer: const Color(0xFFBBF7D0),
            surface: darkCardBlack,
            onSurface: darkWhiteInk,
            onSurfaceVariant: const Color(0xFFA7C0AE),
            surfaceContainerLowest: darkScaffoldBlack,
            surfaceContainerLow: darkCardBlack,
            surfaceContainer: darkElevatedBlack,
            surfaceContainerHigh: const Color(0xFF17221B),
            surfaceContainerHighest: const Color(0xFF1E2B22),
            outline: const Color(0x26FFFFFF),
            outlineVariant: darkBorder,
            error: darkWhiteInk,
            onError: darkScaffoldBlack,
            errorContainer: const Color(0xFF1C241E),
            onErrorContainer: darkWhiteInk,
          )
        : ColorScheme.light(
            primary: effectivePrimary,
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFFDCFCE7),
            onPrimaryContainer: const Color(0xFF072B13),
            secondary: effectiveSecondary,
            onSecondary: Colors.white,
            secondaryContainer: const Color(0xFFE9F8ED),
            onSecondaryContainer: const Color(0xFF0B381B),
            surface: lightCardWhite,
            onSurface: lightBlackInk,
            onSurfaceVariant: const Color(0xFF3E5243),
            surfaceContainerLowest: lightCardWhite,
            surfaceContainerLow: lightScaffoldWhite,
            surfaceContainer: lightTintedWhite,
            surfaceContainerHigh: const Color(0xFFE7F3EA),
            surfaceContainerHighest: const Color(0xFFDCEDE0),
            outline: const Color(0x24000000),
            outlineVariant: lightBorder,
            error: lightBlackInk,
            onError: Colors.white,
            errorContainer: const Color(0xFFEBF0EC),
            onErrorContainer: lightBlackInk,
          );

    final borderColor = isDark ? darkBorder : lightBorder;
    final inputBorderColor = isDark ? const Color(0x26FFFFFF) : const Color(0x1F000000);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? darkScaffoldBlack : lightScaffoldWhite,
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? darkCardBlack : lightCardWhite,
        foregroundColor: isDark ? darkWhiteInk : lightBlackInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: isDark ? darkCardBlack : lightCardWhite,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? darkCardBlack : lightCardWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor),
        ),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? darkCardBlack : lightCardWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderColor),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? darkElevatedBlack : lightTintedWhite,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: inputBorderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: inputBorderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: effectivePrimary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        isDense: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: effectivePrimary,
          foregroundColor: isDark ? const Color(0xFF031409) : Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: effectivePrimary,
          side: BorderSide(color: effectivePrimary.withValues(alpha: 0.45)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: effectivePrimary),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: effectivePrimary,
        unselectedLabelColor: isDark ? const Color(0xFFA7C0AE) : const Color(0xFF3E5243),
        indicatorColor: effectivePrimary,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? darkElevatedBlack : lightTintedWhite,
        selectedColor: isDark ? darkDeepGreen : const Color(0xFFDCFCE7),
        side: BorderSide(color: borderColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
      ),
    );
  }

  static Color statusColor(String status, {Brightness brightness = Brightness.light}) {
    final isDark = brightness == Brightness.dark;
    switch (status.toLowerCase()) {
      case 'active':
      case 'paid':
      case 'verified':
      case 'present':
      case 'approved':
      case 'enrolled':
      case 'pass':
      case 'finalized':
      case 'issued':
      case 'scheduled':
        return isDark ? darkPrimaryGreen : lightPrimaryGreen;
      case 'partial':
      case 'pending':
      case 'late':
      case 'half_day':
      case 'counseling_scheduled':
      case 'applied':
      case 'contacted':
      case 'important':
      case 'draft':
      case 'on_leave':
      case 'excused':
      case 'new':
      case 'alumni':
        return isDark ? darkSecondaryGreen : lightDeepGreen;
      case 'overdue':
      case 'rejected':
      case 'absent':
      case 'lost':
      case 'suspended':
      case 'terminated':
      case 'urgent':
      case 'unpaid':
      case 'revoked':
        return isDark ? darkWhiteInk : lightBlackInk;
      default:
        return isDark ? const Color(0xFFA7C0AE) : const Color(0xFF3E5243);
    }
  }
}
