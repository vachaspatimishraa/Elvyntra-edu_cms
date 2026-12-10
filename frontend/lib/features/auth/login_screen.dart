import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/auth/auth_provider.dart';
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

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_emailCtrl.text.trim().isEmpty || _passCtrl.text.isEmpty) {
      showAppSnack(context, 'Enter both email and password', isError: true);
      return;
    }
    try {
      await ref.read(authProvider.notifier).login(_emailCtrl.text, _passCtrl.text);
      if (mounted) context.go('/dashboard');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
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
                  Image.asset(BrandConfig.loginBannerAsset, fit: BoxFit.cover),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          const Color(0xFF040A06).withValues(alpha: 0.88),
                          const Color(0xFF0E3A1E).withValues(alpha: 0.82),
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
                            Row(
                              children: [
                                BrandLogoAvatar(networkLogoUrl: auth.activeOrg?.logoUrl, size: 52),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        auth.effectiveTitle,
                                        style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                                      ),
                                      Text(
                                        auth.activeOrg?.name ?? BrandConfig.tagline,
                                        style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
                                      ),
                                    ],
                                  ),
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
                              Text(
                                auth.vendor.poweredByText,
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
                            if (!isWide) ...[
                              Center(child: BrandLogoAvatar(networkLogoUrl: auth.activeOrg?.logoUrl, size: 56)),
                              const SizedBox(height: 12),
                            ],
                            Text(
                              auth.effectiveTitle,
                              textAlign: isWide ? TextAlign.start : TextAlign.center,
                              style: (isNarrowPhone
                                      ? Theme.of(context).textTheme.headlineSmall
                                      : Theme.of(context).textTheme.headlineMedium)
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Sign in to your institution staff workspace',
                              textAlign: isWide ? TextAlign.start : TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 22),
                            TextField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Work Email',
                                prefixIcon: Icon(Icons.email_outlined),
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
                              Text(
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
