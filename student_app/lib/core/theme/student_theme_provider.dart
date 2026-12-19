import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kStudentThemeKey = 'elvyntra_student_theme_mode';
const kSignalLime = Color(0xFFA3E635);
const kCarbonBlack = Color(0xFF111827);
const kCyberSlate = Color(0xFF1E293B);
const kOffWhite = Color(0xFFF8FAFC);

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

ThemeData buildStudentLightTheme() {
  const scheme = ColorScheme.light(
    primary: kSignalLime,
    onPrimary: kCarbonBlack,
    primaryContainer: kSignalLime,
    onPrimaryContainer: kCarbonBlack,
    secondary: kCarbonBlack,
    onSecondary: Colors.white,
    surface: Colors.white,
    onSurface: kCarbonBlack,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: kOffWhite,
    surfaceContainer: Color(0xFFF1F5F9),
    surfaceContainerHigh: Color(0xFFE2E8F0),
    onSurfaceVariant: Color(0xFF334155),
    outline: Color(0xFFCBD5E1),
    error: Color(0xFFDC2626),
    onError: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kOffWhite,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: kCarbonBlack,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kSignalLime,
        foregroundColor: kCarbonBlack,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

ThemeData buildStudentDarkTheme() {
  const scheme = ColorScheme.dark(
    primary: kSignalLime,
    onPrimary: kCarbonBlack,
    primaryContainer: kSignalLime,
    onPrimaryContainer: kCarbonBlack,
    secondary: Colors.white,
    onSecondary: kCarbonBlack,
    surface: kCyberSlate,
    onSurface: Colors.white,
    surfaceContainerLowest: kCarbonBlack,
    surfaceContainerLow: kCarbonBlack,
    surfaceContainer: kCyberSlate,
    surfaceContainerHigh: Color(0xFF273449),
    onSurfaceVariant: Color(0xFFCBD5E1),
    outline: Color(0xFF334155),
    error: Color(0xFFEF4444),
    onError: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kCarbonBlack,
    appBarTheme: const AppBarTheme(
      backgroundColor: kCarbonBlack,
      foregroundColor: Colors.white,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: kCyberSlate,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF334155)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kSignalLime,
        foregroundColor: kCarbonBlack,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
  );
}
