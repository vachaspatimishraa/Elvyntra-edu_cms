import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/config/app_config.dart';
import '../../core/config/brand_config.g.dart';
import '../../core/theme/theme_provider.dart';
import '../../shared/widgets/ui_kit.dart';
import 'widgets/forgot_password_dialog.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  String? _localError;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_emailCtrl.text.trim().isEmpty || _passCtrl.text.isEmpty) {
      setState(() => _localError = 'Enter both Email / Student ID and password');
      showAppSnack(context, 'Enter both Email / Student ID and password', isError: true);
      return;
    }
    setState(() => _localError = null);
    try {
      await ref.read(authProvider.notifier).login(
            _emailCtrl.text,
            _passCtrl.text,
          );
      final user = ref.read(authProvider).user;
      if (AppConfig.isStudentAppMode && user != null && !user.isStudent) {
        await ref.read(authProvider.notifier).logout();
        if (mounted) {
          setState(() => _localError = 'Please sign in with a Student ID account in Student App mode.');
        }
        return;
      }
      if (mounted) {
        context.go(user?.isStudent == true ? '/student-home' : '/dashboard');
      }
    } catch (e) {
      final msg = e.toString().replaceFirst(RegExp(r'^(ApiException|Exception):\s*'), '').trim();
      if (mounted) {
        setState(() => _localError = msg.isEmpty ? 'Sign in failed' : msg);
        showAppSnack(context, msg, isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 900;
    final isNarrowPhone = size.width < 420;

    return Scaffold(
      body: Row(
        children: [
          if (isWide)
            Expanded(
              flex: 5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF111827), // Carbon Black
                          Color(0xFF1E293B), // Cyber Slate
                        ],
                      ),
                    ),
                  ),
                  LayoutBuilder(
                    builder: (_, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.all(36),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: constraints.maxHeight - 72),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                BrandedTitleText(
                                  auth.effectiveTitle,
                                  forceDarkSurface: true,
                                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  auth.activeOrg?.name ?? BrandConfig.tagline,
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Complete Campus Operations.\nLeads, Admissions, Students, Fees & HR.',
                                    style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, height: 1.25),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Adaptive workflows tailored for Schools and Colleges — white-labeled cleanly per organization.',
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 15),
                                  ),
                                ],
                              ),
                            ),
                            if (auth.shouldShowVendorFooter)
                              BrandedTitleText(
                                auth.vendor.poweredByText,
                                forceDarkSurface: true,
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w600),
                              )
                            else
                              const SizedBox.shrink(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            flex: 4,
            child: SafeArea(
              child: Stack(
                children: [
                  Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(isNarrowPhone ? 18 : 28),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: isWide ? Alignment.centerLeft : Alignment.center,
                              child: BrandedTitleText(
                                auth.effectiveTitle,
                                style: (isNarrowPhone
                                        ? Theme.of(context).textTheme.headlineSmall
                                        : Theme.of(context).textTheme.headlineMedium)
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              AppConfig.isStudentAppMode
                                  ? 'Sign in with your Student ID to view attendance, homework & fees'
                                  : 'Sign in with Work Email or Student ID',
                              textAlign: isWide ? TextAlign.start : TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 22),
                            TextField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              decoration: InputDecoration(
                                labelText: AppConfig.isStudentAppMode
                                    ? 'Student Login ID (e.g. lps20260001)'
                                    : 'Work Email or Student ID (e.g. lps20260001)',
                                prefixIcon: const Icon(Icons.badge_outlined),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _passCtrl,
                              obscureText: _obscure,
                              onSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(() => _obscure = !_obscure),
                                  icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                key: const Key('login_forgot_password_btn'),
                                onPressed: auth.loading
                                    ? null
                                    : () => showForgotPasswordOtpDialog(
                                          context,
                                          ref,
                                          initialEmail: _emailCtrl.text.trim(),
                                        ),
                                child: const Text('Forgot Password?'),
                              ),
                            ),
                            const SizedBox(height: 8),
                            if ((_localError ?? auth.error) != null && (_localError ?? auth.error)!.isNotEmpty) ...[
                              Container(
                                key: const Key('login_error_banner'),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.5)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        (_localError ?? auth.error)!.replaceFirst(RegExp(r'^(ApiException|Exception):\s*'), ''),
                                        style: const TextStyle(
                                          color: Color(0xFFDC2626),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (auth.hasCachedSession) ...[
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.wifi_off_rounded, size: 18),
                                    const SizedBox(width: 8),
                                    const Expanded(
                                      child: Text(
                                        'Saved session could not be verified offline.',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: auth.loading
                                          ? null
                                          : () => ref.read(authProvider.notifier).retrySavedSession(),
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            FilledButton(
                              onPressed: auth.loading ? null : _submit,
                              child: auth.loading
                                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Text('Sign In'),
                            ),
                            if (auth.shouldShowVendorFooter) ...[
                              const SizedBox(height: 16),
                              BrandedTitleText(
                                auth.vendor.poweredByText,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    top: 8,
                    right: 12,
                    child: ThemeToggleButton(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
