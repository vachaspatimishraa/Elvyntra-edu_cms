import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/student_auth_provider.dart';
import '../../shared/student_brand_logo.dart';

class StudentLoginScreen extends ConsumerStatefulWidget {
  const StudentLoginScreen({super.key});

  @override
  ConsumerState<StudentLoginScreen> createState() => _StudentLoginScreenState();
}

class _StudentLoginScreenState extends ConsumerState<StudentLoginScreen> {
  final _idCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _idCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final id = _idCtrl.text.trim();
    final pass = _passCtrl.text;
    if (id.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Enter your Student ID and Password.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(studentAuthProvider.notifier).login(id, pass);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _openForgotPasswordDialog() async {
    final emailCtrl = TextEditingController(text: _idCtrl.text.contains('@') ? _idCtrl.text.trim() : '');
    final otpCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    bool otpSent = false;
    bool busy = false;
    String? inlineError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Reset Student Password'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailCtrl,
                  enabled: !otpSent && !busy,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Registered Email *', border: OutlineInputBorder()),
                ),
                if (otpSent) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: otpCtrl,
                    enabled: !busy,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '6-Digit OTP *', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newPassCtrl,
                    enabled: !busy,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'New Password (min 6 chars) *', border: OutlineInputBorder()),
                  ),
                ],
                if (inlineError != null) ...[
                  const SizedBox(height: 8),
                  Text(inlineError!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12.5)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final api = ref.read(apiClientProvider);
                      setS(() {
                        busy = true;
                        inlineError = null;
                      });
                      try {
                        if (!otpSent) {
                          await api.post('/auth/forgot-password', data: {'email': emailCtrl.text.trim()});
                          if (ctx.mounted) {
                            setS(() {
                              otpSent = true;
                              busy = false;
                            });
                          }
                        } else {
                          await api.post('/auth/reset-password', data: {
                            'email': emailCtrl.text.trim(),
                            'otp': otpCtrl.text.trim(),
                            'newPassword': newPassCtrl.text,
                          });
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Password reset successful! Sign in with your new password.')),
                            );
                          }
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setS(() {
                            busy = false;
                            inlineError = e.toString().replaceFirst('Exception: ', '');
                          });
                        }
                      }
                    },
              child: Text(otpSent ? 'Reset Password' : 'Send OTP'),
            ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
    otpCtrl.dispose();
    newPassCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(studentAuthProvider);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: StudentBrandLogo(
                        networkLogoUrl: auth.studentAppLogoUrl,
                        size: 64,
                        borderRadius: 16,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      auth.studentAppName,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Sign in with your Student ID (e.g. lps20260001) and password',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      key: const Key('student_login_id'),
                      controller: _idCtrl,
                      enabled: !_submitting,
                      decoration: const InputDecoration(
                        labelText: 'Student ID or Email *',
                        hintText: 'e.g. lps20260001',
                        prefixIcon: Icon(Icons.badge_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('student_login_password'),
                      controller: _passCtrl,
                      obscureText: _obscure,
                      enabled: !_submitting,
                      onSubmitted: (_) => _submitting ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password *',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: TextStyle(color: cs.error, fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ],
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      key: const Key('student_login_submit'),
                      onPressed: _submitting ? null : _submit,
                      icon: _submitting
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.login_rounded),
                      label: Text(_submitting ? 'Signing In...' : 'Sign In to Student App'),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: const Key('student_forgot_password'),
                      onPressed: _submitting ? null : _openForgotPasswordDialog,
                      icon: const Icon(Icons.lock_reset_outlined, size: 18),
                      label: const Text('Forgot / Reset Password?'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Powered by Elvyntra',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
