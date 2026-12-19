import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../network/api_client.dart';

const _kTokenKey = 'elvyntra_student_token';
const _kOrgIdKey = 'elvyntra_student_org_id';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final studentAuthProvider = NotifierProvider<StudentAuthNotifier, StudentAuthState>(StudentAuthNotifier.new);

class StudentAuthState {
  final bool initialized;
  final bool loading;
  final String? token;
  final Map<String, dynamic>? user;
  final Map<String, dynamic>? activeOrg;
  final Map<String, dynamic>? studentProfile;
  final String? error;

  const StudentAuthState({
    this.initialized = false,
    this.loading = false,
    this.token,
    this.user,
    this.activeOrg,
    this.studentProfile,
    this.error,
  });

  bool get isAuthenticated => token != null && token!.isNotEmpty && user != null;
  bool get mustChangePassword => user?['mustChangePassword'] == true;
  String get orgName => activeOrg?['name']?.toString() ?? AppConfig.appName;
  String get crmTitle => activeOrg?['crmTitle']?.toString() ?? activeOrg?['crm_title']?.toString() ?? orgName;
  String get studentAppName {
    final custom = activeOrg?['studentAppName']?.toString().trim() ?? activeOrg?['student_app_name']?.toString().trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return AppConfig.appName;
  }

  String? get studentAppLogoUrl => activeOrg?['studentAppLogoUrl']?.toString();

  Color get primaryColor {
    final hex = activeOrg?['primaryColor']?.toString() ?? '';
    final cleaned = hex.replaceAll('#', '');
    if (cleaned.length == 6) {
      final parsed = int.tryParse('FF$cleaned', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return const Color(0xFF15803D);
  }

  StudentAuthState copyWith({
    bool? initialized,
    bool? loading,
    String? token,
    Map<String, dynamic>? user,
    Map<String, dynamic>? activeOrg,
    Map<String, dynamic>? studentProfile,
    String? error,
    bool clearSession = false,
  }) {
    if (clearSession) {
      return StudentAuthState(
        initialized: initialized ?? this.initialized,
        loading: false,
        activeOrg: activeOrg ?? this.activeOrg,
        error: error,
      );
    }
    return StudentAuthState(
      initialized: initialized ?? this.initialized,
      loading: loading ?? this.loading,
      token: token ?? this.token,
      user: user ?? this.user,
      activeOrg: activeOrg ?? this.activeOrg,
      studentProfile: studentProfile ?? this.studentProfile,
      error: error,
    );
  }
}

class StudentAuthNotifier extends Notifier<StudentAuthState> {
  @override
  StudentAuthState build() {
    Future.microtask(bootstrap);
    return const StudentAuthState();
  }

  ApiClient get _api => ref.read(apiClientProvider);

  Future<void> bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final savedToken = prefs.getString(_kTokenKey);
    final savedOrgId = prefs.getString(_kOrgIdKey);

    try {
      final query = AppConfig.defaultOrgCode.isNotEmpty ? {'orgCode': AppConfig.defaultOrgCode} : null;
      final res = await _api.get('/branding', query: query);
      final tenant = res['tenant'] as Map<String, dynamic>?;
      if (tenant != null) {
        state = state.copyWith(activeOrg: tenant);
      }
    } catch (_) {}

    if (savedToken != null && savedToken.isNotEmpty) {
      _api.setAuth(token: savedToken, organizationId: savedOrgId);
      try {
        await refreshSession();
        return;
      } catch (_) {
        await prefs.remove(_kTokenKey);
        await prefs.remove(_kOrgIdKey);
        _api.setAuth(token: null, organizationId: null);
      }
    }
    state = state.copyWith(initialized: true, loading: false);
  }

  Future<void> login(String identifier, String password, {String? orgCode}) async {
    state = state.copyWith(loading: true, error: null);
    try {
      final res = await _api.post('/auth/login', data: {
        'identifier': identifier.trim(),
        if (orgCode != null && orgCode.trim().isNotEmpty) 'orgCode': orgCode.trim(),
        'password': password,
      });
      final user = res['user'] as Map<String, dynamic>? ?? {};
      if (user['role']?.toString() != 'student') {
        throw ApiException('This app is for Students only. Staff & Admins should use the CRM app.', statusCode: 403);
      }
      final token = res['token']?.toString() ?? '';
      final org = res['activeOrganization'] as Map<String, dynamic>?;
      final stu = res['studentProfile'] as Map<String, dynamic>?;
      _api.setAuth(token: token, organizationId: org?['id']?.toString());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kTokenKey, token);
      if (org?['id'] != null) await prefs.setString(_kOrgIdKey, org!['id'].toString());
      state = StudentAuthState(
        initialized: true,
        loading: false,
        token: token,
        user: user,
        activeOrg: org,
        studentProfile: stu,
      );
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> refreshSession() async {
    final res = await _api.get('/auth/me');
    final user = res['user'] as Map<String, dynamic>? ?? {};
    if (user['role']?.toString() != 'student') {
      await logout();
      return;
    }
    state = state.copyWith(
      initialized: true,
      loading: false,
      token: _api.token,
      user: user,
      activeOrg: res['activeOrganization'] as Map<String, dynamic>? ?? state.activeOrg,
      studentProfile: res['studentProfile'] as Map<String, dynamic>?,
    );
  }

  Future<void> applyTokenUpdate(String? newToken) async {
    if (newToken == null || newToken.isEmpty) return;
    _api.setAuth(token: newToken, organizationId: state.activeOrg?['id']?.toString());
    state = state.copyWith(token: newToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTokenKey, newToken);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kTokenKey);
    await prefs.remove(_kOrgIdKey);
    _api.setAuth(token: null, organizationId: null);
    state = state.copyWith(clearSession: true, initialized: true);
  }
}
