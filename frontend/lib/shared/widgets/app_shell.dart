import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/auth/auth_models.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/theme_provider.dart';
import '../../features/auth/widgets/forgot_password_dialog.dart';
import 'ui_kit.dart';

class NavDestination {
  final String route;
  final String label;
  final IconData icon;
  final bool Function(UserModel user) visibleFor;

  const NavDestination({
    required this.route,
    required this.label,
    required this.icon,
    required this.visibleFor,
  });
}

class AppShell extends ConsumerWidget {
  final Widget child;
  final String currentLocation;

  const AppShell({
    super.key,
    required this.child,
    required this.currentLocation,
  });

  static String _initialsFor(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  static Future<void> _showResetPasswordDialog(
    BuildContext context,
    WidgetRef ref,
    UserModel user,
  ) async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool obscureConfirm = true;
    bool submitting = false;
    String? inlineError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Future<void> submit() async {
            final current = currentCtrl.text;
            final next = newCtrl.text;
            final confirm = confirmCtrl.text;
            if (current.length < 4) {
              setS(() => inlineError = 'Enter your current password.');
              return;
            }
            if (next.length < 6) {
              setS(() => inlineError = 'New password must be at least 6 characters.');
              return;
            }
            if (next != confirm) {
              setS(() => inlineError = 'New password and confirmation do not match.');
              return;
            }
            if (next == current) {
              setS(() => inlineError = 'New password must differ from current password.');
              return;
            }
            setS(() {
              submitting = true;
              inlineError = null;
            });
            try {
              final res = await ref.read(apiClientProvider).post('/auth/change-password', data: {
                'currentPassword': current,
                'newPassword': next,
              });
              await ref.read(authProvider.notifier).applyTokenUpdate(res['token']?.toString());
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                showAppSnack(context, 'Password updated successfully');
              }
            } catch (e) {
              if (ctx.mounted) {
                setS(() {
                  submitting = false;
                  inlineError = e.toString().replaceFirst('Exception: ', '');
                });
              }
            }
          }

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Row(
              children: [
                Icon(Icons.lock_reset_outlined, size: 22),
                SizedBox(width: 8),
                Expanded(child: Text('Reset Password')),
              ],
            ),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Account: ${user.email}',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('reset_current_password'),
                    controller: currentCtrl,
                    obscureText: obscureCurrent,
                    enabled: !submitting,
                    decoration: InputDecoration(
                      labelText: 'Current Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        onPressed: () => setS(() => obscureCurrent = !obscureCurrent),
                        icon: Icon(obscureCurrent ? Icons.visibility_off : Icons.visibility),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('reset_new_password'),
                    controller: newCtrl,
                    obscureText: obscureNew,
                    enabled: !submitting,
                    decoration: InputDecoration(
                      labelText: 'New Password',
                      helperText: 'Minimum 6 characters',
                      prefixIcon: const Icon(Icons.password_outlined),
                      suffixIcon: IconButton(
                        onPressed: () => setS(() => obscureNew = !obscureNew),
                        icon: Icon(obscureNew ? Icons.visibility_off : Icons.visibility),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('reset_confirm_password'),
                    controller: confirmCtrl,
                    obscureText: obscureConfirm,
                    enabled: !submitting,
                    onSubmitted: (_) => submitting ? null : submit(),
                    decoration: InputDecoration(
                      labelText: 'Confirm New Password',
                      prefixIcon: const Icon(Icons.verified_user_outlined),
                      suffixIcon: IconButton(
                        onPressed: () => setS(() => obscureConfirm = !obscureConfirm),
                        icon: Icon(obscureConfirm ? Icons.visibility_off : Icons.visibility),
                      ),
                    ),
                  ),
                  if (inlineError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      inlineError!,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.error,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('reset_password_submit'),
                onPressed: submitting ? null : submit,
                child: submitting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Update Password'),
              ),
            ],
          );
        },
      ),
    );
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  List<NavDestination> _destinations(AuthState auth) => [
        NavDestination(route: '/dashboard', label: 'Dashboard', icon: Icons.dashboard_outlined, visibleFor: (_) => true),
        NavDestination(
          route: '/leads',
          label: 'Leads CRM',
          icon: Icons.phone_in_talk_outlined,
          visibleFor: (u) => u.canViewLeads,
        ),
        NavDestination(
          route: '/admissions',
          label: 'Admissions',
          icon: Icons.how_to_reg_outlined,
          visibleFor: (u) => u.canViewAdmissions,
        ),
        NavDestination(
          route: '/academics',
          label: 'Academics',
          icon: Icons.school_outlined,
          visibleFor: (u) => u.canViewAcademics,
        ),
        NavDestination(
          route: '/exams',
          label: 'Exams & Admit Cards',
          icon: Icons.assignment_outlined,
          visibleFor: (u) => u.canViewExams,
        ),
        NavDestination(
          route: '/students',
          label: 'Students & Docs',
          icon: Icons.people_outline,
          visibleFor: (u) => u.canViewStudents,
        ),
        NavDestination(
          route: '/fees',
          label: 'Fees & Receipts',
          icon: Icons.payments_outlined,
          visibleFor: (u) => u.canViewFees,
        ),
        NavDestination(
          route: '/employees',
          label: 'Employees & Docs',
          icon: Icons.badge_outlined,
          visibleFor: (u) => u.canViewEmployees,
        ),
        NavDestination(
          route: '/attendance',
          label: 'Attendance',
          icon: Icons.fact_check_outlined,
          visibleFor: (u) => u.canViewAttendance,
        ),
        NavDestination(
          route: '/hr',
          label: 'Leaves & Payroll',
          icon: Icons.account_balance_wallet_outlined,
          visibleFor: (u) => u.canAccessHrScreen,
        ),
        NavDestination(
          route: '/users-access',
          label: 'Users & Access',
          icon: Icons.admin_panel_settings_outlined,
          visibleFor: (u) => u.canManageUsers,
        ),
        NavDestination(
          route: '/integrations',
          label: 'WhatsApp & Geo',
          icon: Icons.hub_outlined,
          visibleFor: (u) => u.isAdmin,
        ),
        NavDestination(
          route: '/organizations',
          label: 'Org & Branding',
          icon: Icons.business_outlined,
          visibleFor: (u) => u.canManageOrgs,
        ),
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    final user = auth.user;
    if (user == null) return child;

    final navItems = _destinations(auth).where((d) => d.visibleFor(user)).toList();
    final width = MediaQuery.sizeOf(context).width;
    final isPhone = width < 600;
    final isWide = width >= 960;
    final sidebarWidth = width >= 1200 ? 262.0 : 238.0;

    Widget navSidebar({bool inDrawer = false}) {
      return Material(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          right: false,
          child: SizedBox(
            width: inDrawer ? null : sidebarWidth,
            child: Column(
              children: [
                if (auth.activeOrg != null)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BrandedTitleText(
                                auth.effectiveTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${auth.vocab.institutionBadge} • ${auth.activeSessionName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (inDrawer && user.isSuperAdmin && auth.organizations.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    child: DropdownButtonFormField<String>(
                      initialValue: auth.activeOrg?.id,
                      isExpanded: true,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'Active Organization'),
                      items: auth.organizations
                          .map((o) => DropdownMenuItem(
                                value: o.id,
                                child: Text('${o.code} — ${o.crmTitle}', overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          ref.read(authProvider.notifier).switchOrganization(val);
                        }
                      },
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    children: navItems.map((item) {
                      final selected = currentLocation.startsWith(item.route);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: ListTile(
                          dense: true,
                          selected: selected,
                          selectedTileColor: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.55),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          leading: Icon(
                            item.icon,
                            color: selected ? Theme.of(context).colorScheme.primary : null,
                          ),
                          title: Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
                          ),
                          onTap: () {
                            if (inDrawer) Navigator.pop(context);
                            context.go(item.route);
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
                if (auth.shouldShowVendorFooter)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
                    ),
                    child: BrandedTitleText(
                      auth.vendor.poweredByText,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      drawer: isWide ? null : Drawer(child: navSidebar(inDrawer: true)),
      appBar: AppBar(
        automaticallyImplyLeading: !isWide,
        titleSpacing: isWide ? 16 : 4,
        title: Row(
          children: [
            Flexible(
              child: BrandedTitleText(
                isWide ? (auth.activeOrg?.name ?? auth.effectiveTitle) : auth.effectiveTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: isPhone ? 15 : 16, fontWeight: isWide ? FontWeight.w600 : FontWeight.w700),
              ),
            ),
            if (!isPhone) ...[
              const SizedBox(width: 10),
              StatusBadge(auth.vocab.institutionBadge),
            ],
          ],
        ),
        actions: [
          if (!isPhone && user.isSuperAdmin && auth.organizations.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWide ? 240 : 170),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: auth.activeOrg?.id,
                    items: auth.organizations
                        .map((o) => DropdownMenuItem(
                              value: o.id,
                              child: Text('${o.code} — ${o.crmTitle}', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        ref.read(authProvider.notifier).switchOrganization(val);
                      }
                    },
                  ),
                ),
              ),
            ),
          if (isPhone && user.isSuperAdmin && auth.organizations.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Switch Organization',
              icon: const Icon(Icons.apartment_outlined),
              onSelected: (val) => ref.read(authProvider.notifier).switchOrganization(val),
              itemBuilder: (_) => auth.organizations
                  .map((o) => PopupMenuItem(
                        value: o.id,
                        child: Row(
                          children: [
                            if (o.id == auth.activeOrg?.id) const Icon(Icons.check, size: 16) else const SizedBox(width: 16),
                            const SizedBox(width: 8),
                            Expanded(child: Text('${o.code} — ${o.crmTitle}', overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: PopupMenuButton<String>(
              key: const Key('user_avatar_menu'),
              tooltip: 'User Account',
              offset: const Offset(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              onSelected: (val) {
                if (val == 'toggle_theme') {
                  ref.read(themeModeProvider.notifier).toggle();
                } else if (val == 'change_password') {
                  _showResetPasswordDialog(context, ref, user);
                } else if (val == 'forgot_password_otp') {
                  showForgotPasswordOtpDialog(
                    context,
                    ref,
                    initialEmail: user.email,
                    lockEmail: true,
                    logoutOnSuccess: true,
                  );
                } else if (val == 'logout') {
                  ref.read(authProvider.notifier).logout();
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem<String>(
                  enabled: false,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                        child: Text(
                          _initialsFor(user.fullName),
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              user.fullName,
                              style: TextStyle(
                                color: Theme.of(ctx).colorScheme.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${user.role.replaceAll('_', ' ')} • ${user.email}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem<String>(
                  key: const Key('menu_theme_toggle'),
                  value: 'toggle_theme',
                  child: Row(
                    children: [
                      Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 18),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          isDark ? 'Light Mode' : 'Dark Mode',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'change_password',
                  child: Row(
                    children: [
                      Icon(Icons.lock_reset_outlined, size: 18),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Reset Password',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                const PopupMenuItem<String>(
                  key: Key('menu_forgot_password_otp'),
                  value: 'forgot_password_otp',
                  child: Row(
                    children: [
                      Icon(Icons.mark_email_read_outlined, size: 18),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Forgot Password (OTP)',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'logout',
                  child: Row(
                    children: [
                      Icon(Icons.logout, size: 18, color: Theme.of(context).colorScheme.onSurface),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Logout',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              child: CircleAvatar(
                radius: 18,
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                child: Text(
                  _initialsFor(user.fullName),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Row(
        children: [
          if (isWide) ...[
            navSidebar(),
            const VerticalDivider(width: 1),
          ],
          Expanded(
            child: SafeArea(
              top: false,
              left: !isWide,
              child: Padding(
                padding: EdgeInsets.all(isWide ? 22 : (isPhone ? 12 : 16)),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
