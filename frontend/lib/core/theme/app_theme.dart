import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  // Attached Color Palette:
  // Carbon Black (#111827), Signal Lime (#A3E635), Cyber Slate (#1E293B), Off-White (#F8FAFC).
  static const Color carbonBlack = Color(0xFF111827);
  static const Color signalLime = Color(0xFFA3E635);
  static const Color cyberSlate = Color(0xFF1E293B);
  static const Color offWhite = Color(0xFFF8FAFC);

  static const Color lightPrimaryGreen = carbonBlack;
  static const Color lightSecondaryGreen = signalLime;
  static const Color lightDeepGreen = cyberSlate;
  static const Color lightScaffoldWhite = offWhite;
  static const Color lightCardWhite = Color(0xFFFFFFFF);
  static const Color lightTintedWhite = Color(0xFFF1F5F9);
  static const Color lightBorder = Color(0x14111827); // ~8% Carbon Black hairline
  static const Color lightBlackInk = carbonBlack;

  static const Color darkPrimaryGreen = signalLime;
  static const Color darkSecondaryGreen = Color(0xFFBEF264);
  static const Color darkDeepGreen = cyberSlate;
  static const Color darkScaffoldBlack = carbonBlack;
  static const Color darkCardBlack = cyberSlate;
  static const Color darkElevatedBlack = Color(0xFF273549);
  static const Color darkBorder = Color(0x1FF8FAFC); // ~12% Off-White hairline
  static const Color darkWhiteInk = offWhite;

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
        ? const Color(0xFFCBD5E1)
        : const Color(0xFF475569);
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
            onPrimary: carbonBlack,
            primaryContainer: cyberSlate,
            onPrimaryContainer: offWhite,
            secondary: effectiveSecondary,
            onSecondary: carbonBlack,
            secondaryContainer: darkElevatedBlack,
            onSecondaryContainer: offWhite,
            surface: darkCardBlack,
            onSurface: darkWhiteInk,
            onSurfaceVariant: const Color(0xFFCBD5E1),
            surfaceContainerLowest: darkScaffoldBlack,
            surfaceContainerLow: darkCardBlack,
            surfaceContainer: darkElevatedBlack,
            surfaceContainerHigh: const Color(0xFF2B3B52),
            surfaceContainerHighest: const Color(0xFF334155),
            outline: const Color(0x2BF8FAFC),
            outlineVariant: darkBorder,
            error: darkWhiteInk,
            onError: darkScaffoldBlack,
            errorContainer: darkElevatedBlack,
            onErrorContainer: darkWhiteInk,
          )
        : ColorScheme.light(
            primary: effectivePrimary,
            onPrimary: offWhite,
            primaryContainer: const Color(0xFFECFCCB),
            onPrimaryContainer: carbonBlack,
            secondary: effectiveSecondary,
            onSecondary: carbonBlack,
            secondaryContainer: const Color(0xFFF1F5F9),
            onSecondaryContainer: carbonBlack,
            surface: lightCardWhite,
            onSurface: lightBlackInk,
            onSurfaceVariant: const Color(0xFF475569),
            surfaceContainerLowest: lightCardWhite,
            surfaceContainerLow: lightScaffoldWhite,
            surfaceContainer: lightTintedWhite,
            surfaceContainerHigh: const Color(0xFFE2E8F0),
            surfaceContainerHighest: const Color(0xFFCBD5E1),
            outline: const Color(0x24111827),
            outlineVariant: lightBorder,
            error: lightBlackInk,
            onError: offWhite,
            errorContainer: lightTintedWhite,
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
          foregroundColor: isDark ? carbonBlack : offWhite,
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
        unselectedLabelColor: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
        indicatorColor: effectivePrimary,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? darkElevatedBlack : lightTintedWhite,
        selectedColor: isDark ? cyberSlate : const Color(0xFFECFCCB),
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
        return isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    }
  }
}
