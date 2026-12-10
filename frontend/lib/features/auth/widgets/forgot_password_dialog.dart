import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/ui_kit.dart';

const int kOtpResendCooldownSeconds = 150;

String _formatCooldown(int totalSeconds) {
  final mins = totalSeconds ~/ 60;
  final secs = totalSeconds % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}

Future<void> showForgotPasswordOtpDialog(
  BuildContext context,
  WidgetRef ref, {
  String? initialEmail,
  bool lockEmail = false,
  bool logoutOnSuccess = false,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _ForgotPasswordOtpDialog(
      initialEmail: initialEmail,
      lockEmail: lockEmail,
      logoutOnSuccess: logoutOnSuccess,
    ),
  );
}

class _ForgotPasswordOtpDialog extends ConsumerStatefulWidget {
  final String? initialEmail;
  final bool lockEmail;
  final bool logoutOnSuccess;

  const _ForgotPasswordOtpDialog({
    this.initialEmail,
    required this.lockEmail,
    required this.logoutOnSuccess,
  });

  @override
  ConsumerState<_ForgotPasswordOtpDialog> createState() => _ForgotPasswordOtpDialogState();
}

class _ForgotPasswordOtpDialogState extends ConsumerState<_ForgotPasswordOtpDialog> {
  late final TextEditingController _emailCtrl;
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _newPassCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();

  int _step = 1;
  bool _loading = false;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _localError;
  String? _infoMessage;
  int _resendSeconds = 0;
  Timer? _resendTimer;
  String? _lastSentEmail;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.initialEmail?.trim() ?? '');
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _startResendCooldown(int seconds) {
    _resendTimer?.cancel();
    _resendSeconds = seconds > 0 ? seconds : kOtpResendCooldownSeconds;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  Future<void> _sendOtp({bool moveToStep2 = true}) async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _localError = 'Please enter a valid email address');
      return;
    }
    if (_lastSentEmail == email.toLowerCase() && _resendSeconds > 0) {
      setState(() {
        _localError = null;
        if (moveToStep2) _step = 2;
        _infoMessage = 'Please wait ${_formatCooldown(_resendSeconds)} before resending OTP.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _localError = null;
      _infoMessage = null;
    });

    try {
      final res = await ref.read(apiClientProvider).post('/auth/forgot-password', data: {
        'email': email,
      });
      if (!mounted) return;
      final cooldown = (res['resendCooldownSeconds'] as num?)?.toInt() ?? kOtpResendCooldownSeconds;
      _lastSentEmail = email.toLowerCase();
      setState(() {
        _loading = false;
        if (moveToStep2) _step = 2;
        _infoMessage = res['message']?.toString() ?? 'A 6-digit OTP has been sent to your email.';
        _startResendCooldown(cooldown);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _localError = e.toString();
      });
    }
  }

  Future<void> _resetWithOtp() async {
    final email = _emailCtrl.text.trim();
    final otp = _otpCtrl.text.trim();
    final nextPass = _newPassCtrl.text;
    final confirm = _confirmCtrl.text;

    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _localError = 'Enter the 6-digit numeric OTP from your email');
      return;
    }
    if (nextPass.length < 6) {
      setState(() => _localError = 'New password must be at least 6 characters');
      return;
    }
    if (nextPass != confirm) {
      setState(() => _localError = 'New password and confirmation do not match');
      return;
    }

    setState(() {
      _loading = true;
      _localError = null;
    });

    try {
      final res = await ref.read(apiClientProvider).post('/auth/reset-password-otp', data: {
        'email': email,
        'otp': otp,
        'newPassword': nextPass,
      });
      if (!mounted) return;
      final nav = Navigator.of(context);
      final messengerContext = nav.context;
      nav.pop();
      if (messengerContext.mounted) {
        showAppSnack(
          messengerContext,
          res['message']?.toString() ?? 'Password reset successfully. Please sign in.',
        );
      }
      if (widget.logoutOnSuccess) {
        await ref.read(authProvider.notifier).logout();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _localError = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_loading,
      child: AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(context),
        title: Row(
          children: [
            const Icon(Icons.mark_email_read_outlined, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_step == 1 ? 'Forgot Password (Email OTP)' : 'Enter 6-Digit OTP'),
            ),
          ],
        ),
        content: AppResponsive.alertContent(
          context,
          maxWidth: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _step == 1
                    ? 'We will send a 6-digit verification code via SMTP email to reset your password.'
                    : 'Check your inbox for a 6-digit OTP sent to ${_emailCtrl.text.trim()}.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailCtrl,
                readOnly: widget.lockEmail || _step == 2,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Account Email *',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              if (_step == 2) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _otpCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: '6-Digit OTP *',
                    prefixIcon: Icon(Icons.pin_outlined),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _newPassCtrl,
                  obscureText: _obscureNew,
                  decoration: InputDecoration(
                    labelText: 'New Password (min 6 chars) *',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscureNew = !_obscureNew),
                      icon: Icon(_obscureNew ? Icons.visibility_off : Icons.visibility),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _confirmCtrl,
                  obscureText: _obscureConfirm,
                  onSubmitted: (_) {
                    if (!_loading) _resetWithOtp();
                  },
                  decoration: InputDecoration(
                    labelText: 'Confirm New Password *',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                      icon: Icon(_obscureConfirm ? Icons.visibility_off : Icons.visibility),
                    ),
                  ),
                ),
              ],
              if (_infoMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _infoMessage!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (_localError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _localError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (_step == 2)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('forgot_resend_otp_btn'),
                    onPressed: (_loading || _resendSeconds > 0) ? null : () => _sendOtp(moveToStep2: false),
                    child: Text(
                      _resendSeconds > 0
                          ? 'Resend 6-digit OTP in ${_formatCooldown(_resendSeconds)}'
                          : 'Resend 6-digit OTP',
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          if (_step == 2 && !widget.lockEmail)
            TextButton(
              onPressed: _loading
                  ? null
                  : () => setState(() {
                        _localError = null;
                        _step = 1;
                      }),
              child: const Text('Back'),
            ),
          TextButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: Key(_step == 1 ? 'forgot_send_otp_btn' : 'forgot_reset_submit_btn'),
            onPressed: _loading ? null : (_step == 1 ? () => _sendOtp() : _resetWithOtp),
            child: _loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_step == 1 ? 'Send 6-Digit OTP' : 'Reset Password'),
          ),
        ],
      ),
    );
  }
}
