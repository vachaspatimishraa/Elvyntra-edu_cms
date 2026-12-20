import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/theme_provider.dart';
import '../../shared/widgets/ui_kit.dart';
import '../auth/widgets/forgot_password_dialog.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _submitting = false;
  String? _currentErr;
  String? _newErr;
  String? _confirmErr;
  String? _formError;
  String? _formSuccess;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  static String _initialsFor(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _updatePassword() async {
    final current = _currentCtrl.text;
    final next = _newCtrl.text;
    final confirm = _confirmCtrl.text;

    String? cErr;
    String? nErr;
    String? cfErr;
    if (current.length < 4) cErr = 'Enter your current password.';
    if (next.length < 6) nErr = 'New password must be at least 6 characters.';
    if (next == current && next.isNotEmpty) nErr = 'New password must differ from current password.';
    if (confirm != next) cfErr = 'Passwords do not match.';

    setState(() {
      _currentErr = cErr;
      _newErr = nErr;
      _confirmErr = cfErr;
      _formError = null;
      _formSuccess = null;
    });
    if (cErr != null || nErr != null || cfErr != null) return;

    setState(() => _submitting = true);
    try {
      final res = await ref.read(apiClientProvider).post('/auth/change-password', data: {
        'currentPassword': current,
        'newPassword': next,
      });
      await ref.read(authProvider.notifier).applyTokenUpdate(res['token']?.toString());
      if (!mounted) return;
      _currentCtrl.clear();
      _newCtrl.clear();
      _confirmCtrl.clear();
      setState(() {
        _submitting = false;
        _formSuccess = 'Password updated successfully.';
      });
      showAppSnack(context, 'Password updated successfully');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _formError = e.toString().replaceFirst(RegExp(r'^(ApiException|Exception):\s*'), '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final user = auth.user;
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;
    final cs = Theme.of(context).colorScheme;

    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/dashboard');
            }
          },
        ),
        title: const Text('My Profile & Account', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Account Overview Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 14,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          CircleAvatar(
                            radius: 34,
                            backgroundColor: cs.primaryContainer,
                            child: Text(
                              _initialsFor(user.fullName),
                              style: TextStyle(
                                color: cs.onPrimaryContainer,
                                fontWeight: FontWeight.w800,
                                fontSize: 22,
                              ),
                            ),
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 220, maxWidth: 480),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user.fullName,
                                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  user.email,
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    StatusBadge(user.role.replaceAll('_', ' ')),
                                    if (auth.activeOrg != null)
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const Icon(Icons.business_outlined, size: 15),
                                        label: Text(auth.activeOrg!.name, style: const TextStyle(fontSize: 12)),
                                      ),
                                    if (auth.activeSessionName.isNotEmpty)
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const Icon(Icons.calendar_today_outlined, size: 14),
                                        label: Text(auth.activeSessionName, style: const TextStyle(fontSize: 12)),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Teaching / Access Scope Info
                  if (auth.isClassScoped && auth.teachingScopes.isNotEmpty) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Assigned Classes & Subjects',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: auth.teachingScopes.map((sc) {
                                final parts = [
                                  sc.programName ?? 'Class',
                                  if (sc.cohortName != null && sc.cohortName!.isNotEmpty) sc.cohortName!,
                                  if (sc.subjectName != null && sc.subjectName!.isNotEmpty) sc.subjectName!,
                                ];
                                return Chip(
                                  avatar: const Icon(Icons.class_outlined, size: 15),
                                  label: Text(parts.join(' • ')),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Appearance Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          Icon(isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Appearance', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                Text(
                                  isDark ? 'Dark Mode (Carbon Black / Signal Lime)' : 'Light Mode (Off-White / Carbon Black)',
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: isDark,
                            onChanged: (_) => ref.read(themeModeProvider.notifier).toggle(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Change Password Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.lock_reset_outlined, size: 22),
                              const SizedBox(width: 8),
                              Text(
                                'Change Password',
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Update your account password securely. Use at least 6 characters.',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            key: const Key('profile_current_password'),
                            controller: _currentCtrl,
                            obscureText: _obscureCurrent,
                            enabled: !_submitting,
                            decoration: InputDecoration(
                              labelText: 'Current Password',
                              errorText: _currentErr,
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                tooltip: _obscureCurrent ? 'Show password' : 'Hide password',
                                onPressed: () => setState(() => _obscureCurrent = !_obscureCurrent),
                                icon: Icon(_obscureCurrent ? Icons.visibility_off : Icons.visibility),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('profile_new_password'),
                            controller: _newCtrl,
                            obscureText: _obscureNew,
                            enabled: !_submitting,
                            decoration: InputDecoration(
                              labelText: 'New Password',
                              helperText: 'Minimum 6 characters',
                              errorText: _newErr,
                              prefixIcon: const Icon(Icons.password_outlined),
                              suffixIcon: IconButton(
                                tooltip: _obscureNew ? 'Show password' : 'Hide password',
                                onPressed: () => setState(() => _obscureNew = !_obscureNew),
                                icon: Icon(_obscureNew ? Icons.visibility_off : Icons.visibility),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('profile_confirm_password'),
                            controller: _confirmCtrl,
                            obscureText: _obscureConfirm,
                            enabled: !_submitting,
                            onSubmitted: (_) => _submitting ? null : _updatePassword(),
                            decoration: InputDecoration(
                              labelText: 'Confirm New Password',
                              errorText: _confirmErr,
                              prefixIcon: const Icon(Icons.verified_user_outlined),
                              suffixIcon: IconButton(
                                tooltip: _obscureConfirm ? 'Show password' : 'Hide password',
                                onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                                icon: Icon(_obscureConfirm ? Icons.visibility_off : Icons.visibility),
                              ),
                            ),
                          ),
                          if (_formError != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.error_outline, color: Color(0xFFDC2626), size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _formError!,
                                      style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (_formSuccess != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.check_circle_outline, color: Color(0xFF16A34A), size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _formSuccess!,
                                      style: const TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w600, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              FilledButton.icon(
                                key: const Key('profile_password_submit'),
                                onPressed: _submitting ? null : _updatePassword,
                                icon: _submitting
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.save_outlined, size: 18),
                                label: Text(_submitting ? 'Updating...' : 'Update Password'),
                              ),
                              TextButton.icon(
                                onPressed: () => showForgotPasswordOtpDialog(
                                  context,
                                  ref,
                                  initialEmail: user.email,
                                  lockEmail: true,
                                  logoutOnSuccess: true,
                                ),
                                icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                                label: const Text('Reset via Email OTP'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Session Actions Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          const Icon(Icons.logout_rounded),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Sign Out', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                Text('End your current session on this device.', style: TextStyle(fontSize: 12.5)),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('profile_logout_btn'),
                            onPressed: () => ref.read(authProvider.notifier).logout(),
                            icon: const Icon(Icons.logout_rounded, size: 18),
                            label: const Text('Logout'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
