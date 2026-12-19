class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://localhost:4000/api/v1',
  );

  static const String defaultOrgCode = String.fromEnvironment(
    'DEFAULT_ORG_CODE',
    defaultValue: '',
  );

  static const String appName = String.fromEnvironment(
    'APP_TITLE',
    defaultValue: 'Student Portal',
  );

  static String originFor(String baseUrl) {
    final trimmed = baseUrl.trim();
    if (trimmed.startsWith('/')) return '';
    final idx = trimmed.indexOf('/api/');
    return idx > 0 ? trimmed.substring(0, idx) : trimmed;
  }

  static String resolveUrl(String? maybeRelative) {
    if (maybeRelative == null || maybeRelative.isEmpty) return '';
    if (maybeRelative.startsWith('http://') || maybeRelative.startsWith('https://')) {
      return maybeRelative;
    }
    final origin = originFor(apiBaseUrl);
    final normalizedPath = maybeRelative.startsWith('/') ? maybeRelative : '/$maybeRelative';
    if (origin.isEmpty) return normalizedPath;
    final cleanOrigin = origin.endsWith('/') ? origin.substring(0, origin.length - 1) : origin;
    return '$cleanOrigin$normalizedPath';
  }
}
