import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../network/api_client.dart';
import 'auth_models.dart';

const _kTokenKey = 'elvyntra_auth_token';
const _kOrgIdKey = 'elvyntra_active_org_id';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

class AuthNotifier extends Notifier<AuthState> {
  bool _handlingUnauthorized = false;

  @override
  AuthState build() {
    _api.onUnauthorized = () {
      if (!_handlingUnauthorized && state.token != null) {
        _handlingUnauthorized = true;
        Future.microtask(() async {
          await logout();
          _handlingUnauthorized = false;
        });
      }
    };
    Future.microtask(bootstrap);
    return AuthState(vendor: VendorBranding.defaults());
  }

  ApiClient get _api => ref.read(apiClientProvider);

  Future<void> bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final savedToken = prefs.getString(_kTokenKey);
    final savedOrgId = prefs.getString(_kOrgIdKey);

    await fetchPreLoginBranding(orgCode: AppConfig.defaultOrgCode);

    if (savedToken != null && savedToken.isNotEmpty) {
      _api.setAuth(token: savedToken, organizationId: savedOrgId);
      try {
        await refreshSession();
        return;
      } catch (e) {
        final status = e is ApiException ? e.statusCode : null;
        if (status == 401 || status == 403) {
          await prefs.remove(_kTokenKey);
          await prefs.remove(_kOrgIdKey);
          _api.setAuth(token: null, organizationId: null);
        } else {
          // Preserve cached session token across transient network/server errors.
          state = state.copyWith(
            initialized: true,
            loading: false,
            error: e.toString(),
            hasCachedSession: true,
          );
          return;
        }
      }
    }

    state = state.copyWith(initialized: true, loading: false, hasCachedSession: false);
  }

  Future<void> retrySavedSession() async {
    state = state.copyWith(loading: true, error: null);
    await bootstrap();
  }

  Future<void> fetchPreLoginBranding({String? orgCode}) async {
    try {
      final query = <String, dynamic>{};
      if (orgCode != null && orgCode.trim().isNotEmpty) {
        query['orgCode'] = orgCode.trim();
      }
      final res = await _api.get('/branding', query: query.isEmpty ? null : query);
      final vendor = VendorBranding.fromJson(res['vendor'] as Map<String, dynamic>?);
      final tenantJson = res['tenant'] as Map<String, dynamic>?;
      state = state.copyWith(
        vendor: vendor,
        activeOrg: tenantJson != null ? TenantBranding.fromJson(tenantJson) : state.activeOrg,
      );
    } catch (_) {
      // Fallback safely to BrandConfig defaults when offline during login render
    }
  }

  Future<void> login(String identifier, String password, {String? orgCode}) async {
    state = state.copyWith(loading: true, error: null);
    try {
      final res = await _api.post('/auth/login', data: {
        'identifier': identifier.trim(),
        if (orgCode != null && orgCode.trim().isNotEmpty) 'orgCode': orgCode.trim(),
        'password': password,
      });

      final token = res['token']?.toString() ?? '';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kTokenKey, token);

      _applyContextResponse(res, token: token);
      if (state.activeOrg != null) {
        await prefs.setString(_kOrgIdKey, state.activeOrg!.id);
      }
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> refreshSession() async {
    final res = await _api.get('/auth/me');
    _applyContextResponse(res, token: _api.token);
  }

  Future<void> applyTokenUpdate(String? newToken) async {
    if (newToken == null || newToken.isEmpty) return;
    _api.setAuth(token: newToken, organizationId: state.activeOrg?.id);
    state = state.copyWith(token: newToken);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kTokenKey, newToken);
    } catch (_) {
      // Ignore storage failures in ephemeral tests.
    }
  }

  Future<void> switchOrganization(String orgId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kOrgIdKey, orgId);
    _api.setAuth(token: state.token, organizationId: orgId);
    await refreshSession();
  }

  void _applyContextResponse(Map<String, dynamic> res, {String? token}) {
    final user = UserModel.fromJson(res['user'] as Map<String, dynamic>);
    final brandingMap = res['branding'] as Map<String, dynamic>?;
    final vendor = VendorBranding.fromJson(brandingMap?['vendor'] as Map<String, dynamic>?);
    final activeOrgMap = res['activeOrganization'] as Map<String, dynamic>?;
    final activeOrg = activeOrgMap != null ? TenantBranding.fromJson(activeOrgMap) : null;
    final orgs = ((res['organizations'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .map(TenantBranding.fromJson)
        .toList();
    final branches = ((res['branches'] as List?) ?? []).cast<Map<String, dynamic>>();
    final sessions = ((res['sessions'] as List?) ?? []).cast<Map<String, dynamic>>();
    final studentProfile = res['studentProfile'] as Map<String, dynamic>?;
    final employeeProfile = res['employeeProfile'] as Map<String, dynamic>?;
    final isClassScoped = res['isClassScoped'] == true || user.isClassScoped;
    final teachingScopes = res['teachingScopes'] != null
        ? ((res['teachingScopes'] as List?) ?? [])
            .whereType<Map<String, dynamic>>()
            .map(TeachingScopeModel.fromJson)
            .toList()
        : user.teachingScopes;

    _api.setAuth(token: token, organizationId: activeOrg?.id);

    state = AuthState(
      initialized: true,
      loading: false,
      token: token,
      user: user,
      activeOrg: activeOrg,
      vendor: vendor,
      organizations: orgs,
      branches: branches,
      sessions: sessions,
      studentProfile: studentProfile,
      employeeProfile: employeeProfile,
      isClassScoped: isClassScoped,
      teachingScopes: teachingScopes,
    );
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kTokenKey);
    await prefs.remove(_kOrgIdKey);
    _api.setAuth(token: null, organizationId: null);
    state = state.copyWith(clearSession: true, initialized: true);
    await fetchPreLoginBranding(orgCode: AppConfig.defaultOrgCode);
  }
}
