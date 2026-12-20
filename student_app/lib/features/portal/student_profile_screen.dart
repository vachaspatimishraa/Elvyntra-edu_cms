import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/student_auth_provider.dart';
import '../../core/theme/student_theme_provider.dart';
import '../../shared/qr_code_widget.dart';
import '../../shared/student_brand_logo.dart';

class StudentProfileScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic> home;

  const StudentProfileScreen({super.key, required this.home});

  @override
  ConsumerState<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends ConsumerState<StudentProfileScreen> {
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
  String? _formErr;
  String? _formSuccess;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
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
      _formErr = null;
      _formSuccess = null;
    });
    if (cErr != null || nErr != null || cfErr != null) return;

    setState(() => _submitting = true);
    try {
      final res = await ref.read(apiClientProvider).post('/auth/change-password', data: {
        'currentPassword': current,
        'newPassword': next,
      });
      await ref.read(studentAuthProvider.notifier).applyTokenUpdate(res['token']?.toString());
      if (!mounted) return;
      _currentCtrl.clear();
      _newCtrl.clear();
      _confirmCtrl.clear();
      setState(() {
        _submitting = false;
        _formSuccess = 'Password updated successfully.';
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password updated successfully')));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _formErr = e.toString().replaceFirst(RegExp(r'^(ApiException|Exception):\s*'), '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(studentAuthProvider);
    final stu = (widget.home['student'] as Map<String, dynamic>?) ?? auth.studentProfile ?? {};
    final themeMode = ref.watch(studentThemeProvider);
    final cs = Theme.of(context).colorScheme;
    final fullName = '${stu['first_name'] ?? ''} ${stu['last_name'] ?? ''}'.trim();
    final admNo = stu['admission_no']?.toString() ?? '-';

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile & Account', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          StudentBrandLogo(networkLogoUrl: auth.studentAppLogoUrl, size: 64, borderRadius: 16),
                          const SizedBox(height: 12),
                          Text(
                            fullName.isEmpty ? (auth.user?['fullName']?.toString() ?? 'Student') : fullName,
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'ID: $admNo  •  ${stu['program_name'] ?? '-'}'
                            '${stu['cohort_name'] != null ? ' (${stu['cohort_name']})' : ''}',
                            style: TextStyle(color: cs.onSurfaceVariant),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),
                          StudentQrBox(data: 'ELVYNTRA-STU:$admNo', size: 120),
                          const SizedBox(height: 10),
                          Text(auth.orgName, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Theme Selector Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Appearance', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          const SizedBox(height: 10),
                          SegmentedButton<ThemeMode>(
                            segments: const [
                              ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.settings_brightness, size: 16), label: Text('System')),
                              ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode, size: 16), label: Text('Light')),
                              ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode, size: 16), label: Text('Dark')),
                            ],
                            selected: {themeMode},
                            onSelectionChanged: (s) => ref.read(studentThemeProvider.notifier).setMode(s.first),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Clean Change Password Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.lock_reset_outlined, size: 22),
                              SizedBox(width: 8),
                              Text('Change Password', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            ],
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            key: const Key('student_profile_current_password'),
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
                            key: const Key('student_profile_new_password'),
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
                            key: const Key('student_profile_confirm_password'),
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
                          if (_formErr != null) ...[
                            const SizedBox(height: 10),
                            Text(_formErr!, style: TextStyle(color: cs.error, fontWeight: FontWeight.w600, fontSize: 13)),
                          ],
                          if (_formSuccess != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _formSuccess!,
                              style: const TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                          ],
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _submitting ? null : _updatePassword,
                            icon: _submitting
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.save_outlined, size: 18),
                            label: Text(_submitting ? 'Updating...' : 'Update Password'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      ref.read(studentAuthProvider.notifier).logout();
                    },
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Log Out'),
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
