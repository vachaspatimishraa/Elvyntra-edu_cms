import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kStudentThemeKey = 'elvyntra_student_theme_mode';

// Same palette as Admin & Employee App (AppTheme):
// Carbon Black (#111827), Signal Lime (#A3E635), Cyber Slate (#1E293B), Off-White (#F8FAFC).
const kCarbonBlack = Color(0xFF111827);
const kSignalLime = Color(0xFFA3E635);
const kCyberSlate = Color(0xFF1E293B);
const kOffWhite = Color(0xFFF8FAFC);
const kLightCardWhite = Color(0xFFFFFFFF);
const kLightTintedWhite = Color(0xFFF1F5F9);
const kDarkElevatedBlack = Color(0xFF273549);
const kDarkSecondaryLime = Color(0xFFBEF264);

final studentThemeProvider = NotifierProvider<StudentThemeNotifier, ThemeMode>(StudentThemeNotifier.new);

class StudentThemeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    Future.microtask(_load);
    return ThemeMode.system;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kStudentThemeKey);
      if (saved == 'light') state = ThemeMode.light;
      if (saved == 'dark') state = ThemeMode.dark;
      if (saved == 'system') state = ThemeMode.system;
    } catch (_) {}
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kStudentThemeKey, mode.name);
    } catch (_) {}
  }
}

ThemeData _buildStudentTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final effectivePrimary = isDark ? kSignalLime : kCarbonBlack;

  const lightBorder = Color(0x14111827);
  const darkBorder = Color(0x1FF8FAFC);
  final borderColor = isDark ? darkBorder : lightBorder;
  final inputBorderColor = isDark ? const Color(0x26FFFFFF) : const Color(0x1F000000);

  final scheme = isDark
      ? const ColorScheme.dark(
          primary: kSignalLime,
          onPrimary: kCarbonBlack,
          primaryContainer: kCyberSlate,
          onPrimaryContainer: kOffWhite,
          secondary: kDarkSecondaryLime,
          onSecondary: kCarbonBlack,
          secondaryContainer: kDarkElevatedBlack,
          onSecondaryContainer: kOffWhite,
          surface: kCyberSlate,
          onSurface: kOffWhite,
          onSurfaceVariant: Color(0xFFCBD5E1),
          surfaceContainerLowest: kCarbonBlack,
          surfaceContainerLow: kCyberSlate,
          surfaceContainer: kDarkElevatedBlack,
          surfaceContainerHigh: Color(0xFF2B3B52),
          surfaceContainerHighest: Color(0xFF334155),
          outline: Color(0x2BF8FAFC),
          outlineVariant: darkBorder,
          error: Color(0xFFEF4444),
          onError: Colors.white,
        )
      : const ColorScheme.light(
          primary: kCarbonBlack,
          onPrimary: kOffWhite,
          primaryContainer: kSignalLime,
          onPrimaryContainer: kCarbonBlack,
          secondary: kSignalLime,
          onSecondary: kCarbonBlack,
          secondaryContainer: kLightTintedWhite,
          onSecondaryContainer: kCarbonBlack,
          surface: kLightCardWhite,
          onSurface: kCarbonBlack,
          onSurfaceVariant: Color(0xFF475569),
          surfaceContainerLowest: kLightCardWhite,
          surfaceContainerLow: kOffWhite,
          surfaceContainer: kLightTintedWhite,
          surfaceContainerHigh: Color(0xFFE2E8F0),
          surfaceContainerHighest: Color(0xFFCBD5E1),
          outline: Color(0x24111827),
          outlineVariant: lightBorder,
          error: Color(0xFFDC2626),
          onError: Colors.white,
        );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: isDark ? kCarbonBlack : kOffWhite,
    appBarTheme: AppBarTheme(
      backgroundColor: isDark ? kCyberSlate : kLightCardWhite,
      foregroundColor: isDark ? kOffWhite : kCarbonBlack,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: isDark ? kCyberSlate : kLightCardWhite,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: isDark ? kCyberSlate : kLightCardWhite,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      margin: EdgeInsets.zero,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: isDark ? kCyberSlate : kLightCardWhite,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark ? kDarkElevatedBlack : kLightTintedWhite,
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
        foregroundColor: isDark ? kCarbonBlack : kOffWhite,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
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
      backgroundColor: isDark ? kDarkElevatedBlack : kLightTintedWhite,
      selectedColor: isDark ? kCyberSlate : const Color(0xFFECFCCB),
      side: BorderSide(color: borderColor),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    dividerTheme: DividerThemeData(
      color: borderColor,
      thickness: 1,
    ),
  );
}

ThemeData buildStudentLightTheme() => _buildStudentTheme(Brightness.light);

ThemeData buildStudentDarkTheme() => _buildStudentTheme(Brightness.dark);
