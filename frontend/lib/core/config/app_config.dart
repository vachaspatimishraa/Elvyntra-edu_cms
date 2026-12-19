import 'brand_config.g.dart';

class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://localhost:4000/api/v1',
  );

  static const String defaultOrgCode = String.fromEnvironment(
    'DEFAULT_ORG_CODE',
    defaultValue: BrandConfig.defaultOrgCode,
  );

  static const String overrideAppTitle = String.fromEnvironment(
    'APP_TITLE',
    defaultValue: '',
  );

  static const String appMode = String.fromEnvironment(
    'APP_MODE',
    defaultValue: 'all',
  );

  static bool get isStudentAppMode => appMode.trim().toLowerCase() == 'student';

  static String get baseAppName =>
      overrideAppTitle.isNotEmpty ? overrideAppTitle : BrandConfig.appName;

  static String originFor(String baseUrl) {
    final trimmed = baseUrl.trim();
    if (trimmed.startsWith('/')) return '';
    final idx = trimmed.indexOf('/api/');
    return idx > 0 ? trimmed.substring(0, idx) : trimmed;
  }

  static String get apiOrigin => originFor(apiBaseUrl);

  static String resolveWithBase(String baseUrl, String? maybeRelative) {
    if (maybeRelative == null || maybeRelative.isEmpty) return '';
    if (maybeRelative.startsWith('http://') || maybeRelative.startsWith('https://')) {
      return maybeRelative;
    }
    final origin = originFor(baseUrl);
    final normalizedPath = maybeRelative.startsWith('/') ? maybeRelative : '/$maybeRelative';
    if (origin.isEmpty) return normalizedPath;
    final cleanOrigin = origin.endsWith('/') ? origin.substring(0, origin.length - 1) : origin;
    return '$cleanOrigin$normalizedPath';
  }

  static String resolveUrl(String? maybeRelative) => resolveWithBase(apiBaseUrl, maybeRelative);
}
