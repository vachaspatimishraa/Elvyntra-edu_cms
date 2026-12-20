import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/auth/active_scope_provider.dart';
import '../../core/auth/auth_models.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/theme_provider.dart';
import '../../features/dashboard/widgets/broadcast_dialog.dart';
import 'ui_kit.dart';

class NavDestination {
  final String route;
  final String label;
  final String group;
  final IconData icon;
  final bool Function(UserModel user) visibleFor;

  const NavDestination({
    required this.route,
    required this.label,
    required this.group,
    required this.icon,
    required this.visibleFor,
  });
}

class AppShell extends ConsumerStatefulWidget {
  final Widget child;
  final String currentLocation;

  const AppShell({
    super.key,
    required this.child,
    required this.currentLocation,
  });

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  List<Map<String, dynamic>> _notices = [];
  int _unreadCount = 0;
  bool _loadingNotices = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadNotifications);
  }

  Future<void> _loadNotifications() async {
    final activeOrg = ref.read(authProvider).activeOrg;
    if (activeOrg == null) return;
    if (mounted) setState(() => _loadingNotices = true);
    try {
      final res = await ref.read(apiClientProvider).get('/communications/notices');
      final items = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      final unread = (res['unreadCount'] as num?)?.toInt() ?? 0;
      if (mounted) {
        setState(() {
          _notices = items;
          _unreadCount = unread;
          _loadingNotices = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingNotices = false);
    }
  }

  Future<void> _markNotificationsSeen() async {
    if (mounted) setState(() => _unreadCount = 0);
    try {
      await ref.read(apiClientProvider).post('/communications/notices/mark-seen', data: {});
    } catch (_) {}
  }

  Future<void> _dismissNotice(Map<String, dynamic> n, {bool deleteForEveryone = false}) async {
    final id = '${n['id']}';
    try {
      if (deleteForEveryone) {
        await ref.read(apiClientProvider).delete('/communications/notices/$id');
      } else {
        await ref.read(apiClientProvider).delete('/communications/notices/$id/dismiss');
      }
      if (mounted) {
        setState(() {
          _notices.removeWhere((item) => '${item['id']}' == id);
        });
        showAppSnack(context, deleteForEveryone ? 'Notice deleted for everyone' : 'Notification removed from your inbox');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _clearAllNotifications() async {
    try {
      await ref.read(apiClientProvider).delete('/communications/notices/dismiss-all');
      if (mounted) {
        setState(() {
          _notices = [];
          _unreadCount = 0;
        });
        showAppSnack(context, 'All notifications cleared');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _openNoticeDetail(Map<String, dynamic> n, UserModel user) async {
    final isOwnerOrAdmin = user.isAdmin || n['published_by']?.toString() == user.id;
    final priority = (n['priority']?.toString() ?? 'normal').toLowerCase();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Row(
          children: [
            Icon(priority == 'urgent' ? Icons.priority_high_rounded : Icons.campaign_outlined, size: 22),
            const SizedBox(width: 8),
            Expanded(child: Text('${n['title'] ?? 'Notification'}')),
          ],
        ),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StatusBadge(priority),
                    if (n['audience'] != null)
                      Chip(visualDensity: VisualDensity.compact, label: Text('Audience: ${n['audience']}')),
                    if (n['program_name'] != null)
                      Chip(visualDensity: VisualDensity.compact, label: Text('${n['program_name']}')),
                    if (n['target_cohort_name'] != null)
                      Chip(visualDensity: VisualDensity.compact, label: Text('${n['target_cohort_name']}')),
                  ],
                ),
                const SizedBox(height: 12),
                Text('${n['body'] ?? ''}', style: const TextStyle(fontSize: 14.5, height: 1.45)),
                const SizedBox(height: 14),
                Text(
                  'From: ${n['published_by_name'] ?? 'Administration'}\n'
                  'Posted: ${n['created_at'] ?? '-'}',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (isOwnerOrAdmin)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _dismissNotice(n, deleteForEveryone: true);
              },
              icon: const Icon(Icons.delete_forever_outlined, size: 17),
              label: const Text('Delete for Everyone'),
            ),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _dismissNotice(n, deleteForEveryone: false);
            },
            icon: const Icon(Icons.delete_outline, size: 17),
            label: const Text('Delete for Me'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _openNotificationsPanel(UserModel user) async {
    await _loadNotifications();
    await _markNotificationsSeen();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.76),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 10, 10),
                  child: Row(
                    children: [
                      const Icon(Icons.notifications_outlined, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Notifications (${_notices.length})',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (_notices.isNotEmpty)
                        TextButton.icon(
                          onPressed: () async {
                            await _clearAllNotifications();
                            if (ctx.mounted) setS(() {});
                          },
                          icon: const Icon(Icons.clear_all, size: 17),
                          label: const Text('Clear All'),
                        ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _loadingNotices
                      ? const Center(child: CircularProgressIndicator())
                      : _notices.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('No notifications or notices in your inbox.'),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(14),
                              itemCount: _notices.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final n = _notices[i];
                                final priority = (n['priority']?.toString() ?? 'normal').toLowerCase();
                                return Card(
                                  child: ListTile(
                                    onTap: () async {
                                      Navigator.pop(ctx);
                                      await _openNoticeDetail(n, user);
                                    },
                                    leading: Icon(
                                      priority == 'urgent'
                                          ? Icons.priority_high_rounded
                                          : Icons.campaign_outlined,
                                    ),
                                    title: Text(
                                      '${n['title'] ?? 'Notice'}',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                    ),
                                    subtitle: Text(
                                      '${n['body'] ?? ''}'
                                      '${n['published_by_name'] != null ? '\nBy ${n['published_by_name']}' : ''}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: Wrap(
                                      spacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        StatusBadge(priority),
                                        IconButton(
                                          tooltip: 'Delete Notification',
                                          icon: const Icon(Icons.delete_outline, size: 19),
                                          onPressed: () async {
                                            await _dismissNotice(n, deleteForEveryone: false);
                                            if (ctx.mounted) setS(() {});
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _initialsFor(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  List<NavDestination> _destinations(AuthState auth) => [
        NavDestination(
          route: '/dashboard',
          label: 'Dashboard',
          group: 'Overview',
          icon: Icons.dashboard_outlined,
          visibleFor: (_) => true,
        ),
        NavDestination(
          route: '/leads',
          label: 'Leads CRM',
          group: 'Admissions & CRM',
          icon: Icons.phone_in_talk_outlined,
          visibleFor: (u) => u.canViewLeads,
        ),
        NavDestination(
          route: '/admissions',
          label: 'Admissions',
          group: 'Admissions & CRM',
          icon: Icons.how_to_reg_outlined,
          visibleFor: (u) => u.canViewAdmissions,
        ),
        NavDestination(
          route: '/academics',
          label: 'Academics',
          group: 'Academics & Exams',
          icon: Icons.school_outlined,
          visibleFor: (u) => u.canViewAcademics,
        ),
        NavDestination(
          route: '/exams',
          label: 'Exams & Results',
          group: 'Academics & Exams',
          icon: Icons.assignment_outlined,
          visibleFor: (u) => u.canViewExams,
        ),
        NavDestination(
          route: '/students',
          label: 'Students & Docs',
          group: 'People & Attendance',
          icon: Icons.people_outline,
          visibleFor: (u) => u.canViewStudents,
        ),
        NavDestination(
          route: '/employees',
          label: 'Employees & Docs',
          group: 'People & Attendance',
          icon: Icons.badge_outlined,
          visibleFor: (u) => u.canViewEmployees,
        ),
        NavDestination(
          route: '/attendance',
          label: 'Attendance',
          group: 'People & Attendance',
          icon: Icons.fact_check_outlined,
          visibleFor: (u) => u.canViewAttendance,
        ),
        NavDestination(
          route: '/fees',
          label: 'Fees & Receipts',
          group: 'Finance & HR',
          icon: Icons.payments_outlined,
          visibleFor: (u) => u.canViewFees,
        ),
        NavDestination(
          route: '/hr',
          label: 'Leaves & Payroll',
          group: 'Finance & HR',
          icon: Icons.account_balance_wallet_outlined,
          visibleFor: (u) => u.canAccessHrScreen,
        ),
        NavDestination(
          route: '/users-access',
          label: 'Users & Access',
          group: 'Administration',
          icon: Icons.admin_panel_settings_outlined,
          visibleFor: (u) => u.canManageUsers,
        ),
        NavDestination(
          route: '/integrations',
          label: 'WhatsApp & Geo',
          group: 'Administration',
          icon: Icons.hub_outlined,
          visibleFor: (u) => u.isAdmin,
        ),
        NavDestination(
          route: '/organizations',
          label: 'Org & Branding',
          group: 'Administration',
          icon: Icons.business_outlined,
          visibleFor: (u) => u.canManageOrgs,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) {
        ref.read(activeTeachingScopeProvider.notifier).clear();
        _loadNotifications();
      }
    });

    final auth = ref.watch(authProvider);
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    final activeScope = ref.watch(activeTeachingScopeProvider);
    final user = auth.user;
    if (user == null) return widget.child;

    final navItems = _destinations(auth).where((d) => d.visibleFor(user)).toList();
    final grouped = <String, List<NavDestination>>{};
    for (final item in navItems) {
      grouped.putIfAbsent(item.group, () => []).add(item);
    }

    final size = MediaQuery.sizeOf(context);
    final orientation = MediaQuery.orientationOf(context);
    final isPhone = size.width < 600;
    // Persistent left side navbar on desktop and horizontal/landscape screens
    final showSideNavbar = size.width >= 960 || (orientation == Orientation.landscape && size.width >= 720);
    final sidebarWidth = size.width >= 1200 ? 270.0 : 244.0;
    final cs = Theme.of(context).colorScheme;
    final canBroadcast = auth.activeOrg != null &&
        (user.isAdmin || user.canManageClasswork || user.canManageStudents || auth.teachingScopes.isNotEmpty);

    final classTeacherScopes = auth.teachingScopes.where((s) => s.isClassTeacher || (s.canManageStudents && s.subjectId == null)).toList();
    final subjectScopes = auth.teachingScopes.where((s) => !s.isClassTeacher && !(s.canManageStudents && s.subjectId == null)).toList();

    Widget buildNavContent({required bool inDrawer}) {
      return Material(
        color: cs.surface,
        child: SafeArea(
          right: false,
          child: SizedBox(
            width: inDrawer ? null : sidebarWidth,
            child: Column(
              children: [
                // Brand Header
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BrandedTitleText(
                        auth.effectiveTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      if (auth.activeOrg != null)
                        Text(
                          '${auth.vocab.institutionBadge} • ${auth.activeSessionName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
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
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    children: [
                      // Teacher Class & Subject Filter (no mashup across classes!)
                      if (auth.isClassScoped && auth.teachingScopes.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                          child: Text(
                            'ACTIVE CLASS / SUBJECT',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        ListTile(
                          dense: true,
                          selected: activeScope == null,
                          selectedTileColor: cs.primaryContainer.withValues(alpha: 0.45),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          leading: const Icon(Icons.layers_outlined, size: 18),
                          title: const Text('All Assigned Classes', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          onTap: () {
                            ref.read(activeTeachingScopeProvider.notifier).clear();
                            if (inDrawer) Navigator.pop(context);
                          },
                        ),
                        if (classTeacherScopes.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                            child: Text(
                              'CLASS TEACHER (ADMIN)',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: cs.primary),
                            ),
                          ),
                          ...classTeacherScopes.map((sc) {
                            final isSel = activeScope?.id == sc.id && activeScope != null;
                            return ListTile(
                              dense: true,
                              selected: isSel,
                              selectedTileColor: cs.primaryContainer.withValues(alpha: 0.6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              leading: const Icon(Icons.verified_outlined, size: 18),
                              title: Text(
                                sc.displayLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, fontWeight: isSel ? FontWeight.w800 : FontWeight.w600),
                              ),
                              onTap: () {
                                ref.read(activeTeachingScopeProvider.notifier).select(sc);
                                if (inDrawer) Navigator.pop(context);
                              },
                            );
                          }),
                        ],
                        if (subjectScopes.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                            child: Text(
                              'SUBJECT TEACHING',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant),
                            ),
                          ),
                          ...subjectScopes.map((sc) {
                            final isSel = activeScope?.id == sc.id && activeScope != null;
                            return ListTile(
                              dense: true,
                              selected: isSel,
                              selectedTileColor: cs.primaryContainer.withValues(alpha: 0.6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              leading: const Icon(Icons.menu_book_outlined, size: 17),
                              title: Text(
                                sc.displayLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, fontWeight: isSel ? FontWeight.w800 : FontWeight.w500),
                              ),
                              onTap: () {
                                ref.read(activeTeachingScopeProvider.notifier).select(sc);
                                if (inDrawer) Navigator.pop(context);
                              },
                            );
                          }),
                        ],
                        const Divider(height: 18),
                      ],

                      // Broadcast Button inside Drawer / Side Navbar
                      if (canBroadcast) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            key: const Key('drawer_broadcast_btn'),
                            dense: true,
                            tileColor: cs.primaryContainer.withValues(alpha: 0.35),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            leading: Icon(Icons.campaign_outlined, size: 20, color: cs.onSurface),
                            title: const Text('Broadcast Notice', style: TextStyle(fontWeight: FontWeight.w700)),
                            onTap: () {
                              if (inDrawer) Navigator.pop(context);
                              showBroadcastDialog(context, ref, onSent: _loadNotifications);
                            },
                          ),
                        ),
                      ],

                      for (final entry in grouped.entries) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                          child: Text(
                            entry.key.toUpperCase(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        ...entry.value.map((item) {
                          final selected = widget.currentLocation.startsWith(item.route);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: ListTile(
                              dense: true,
                              selected: selected,
                              selectedTileColor: cs.primaryContainer.withValues(alpha: 0.55),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              leading: Icon(item.icon, size: 20, color: selected ? cs.primary : cs.onSurfaceVariant),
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
                        }),
                      ],
                      const Divider(height: 20),
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        leading: const Icon(Icons.person_outline, size: 20),
                        title: const Text('My Profile & Password', style: TextStyle(fontWeight: FontWeight.w600)),
                        onTap: () {
                          if (inDrawer) Navigator.pop(context);
                          context.push('/profile');
                        },
                      ),
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        leading: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 20),
                        title: Text(isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode'),
                        onTap: () => ref.read(themeModeProvider.notifier).toggle(),
                      ),
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        leading: const Icon(Icons.logout_rounded, size: 20),
                        title: const Text('Logout', style: TextStyle(fontWeight: FontWeight.w600)),
                        onTap: () {
                          if (inDrawer) Navigator.pop(context);
                          ref.read(authProvider.notifier).logout();
                        },
                      ),
                    ],
                  ),
                ),
                if (auth.shouldShowVendorFooter)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
                    ),
                    child: BrandedTitleText(
                      auth.vendor.poweredByText,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      key: _scaffoldKey,
      drawer: showSideNavbar ? null : Drawer(child: buildNavContent(inDrawer: true)),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: showSideNavbar
            ? null
            : IconButton(
                key: const Key('header_hamburger_menu'),
                tooltip: 'Open Navigation Menu',
                icon: const Icon(Icons.menu),
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              ),
        titleSpacing: showSideNavbar ? 16 : 4,
        title: Row(
          children: [
            Flexible(
              child: BrandedTitleText(
                showSideNavbar ? (auth.activeOrg?.name ?? auth.effectiveTitle) : auth.effectiveTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: isPhone ? 15 : 16, fontWeight: FontWeight.w700),
              ),
            ),
            if (activeScope != null && !isPhone) ...[
              const SizedBox(width: 10),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(activeScope.displayLabel, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                onDeleted: () => ref.read(activeTeachingScopeProvider.notifier).clear(),
              ),
            ] else if (!isPhone) ...[
              const SizedBox(width: 10),
              StatusBadge(auth.vocab.institutionBadge),
            ],
          ],
        ),
        actions: [
          if (!isPhone && user.isSuperAdmin && auth.organizations.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: showSideNavbar ? 220 : 160),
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
          IconButton(
            key: const Key('header_notifications_btn'),
            tooltip: 'Notifications',
            onPressed: () => _openNotificationsPanel(user),
            icon: Badge.count(
              count: _unreadCount,
              isLabelVisible: _unreadCount > 0,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 10),
            child: InkWell(
              key: const Key('user_profile_nav_btn'),
              borderRadius: BorderRadius.circular(20),
              onTap: () => context.push('/profile'),
              child: Tooltip(
                message: 'My Profile',
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: cs.primaryContainer,
                  child: Text(
                    _initialsFor(user.fullName),
                    style: TextStyle(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Row(
        children: [
          if (showSideNavbar) ...[
            buildNavContent(inDrawer: false),
            const VerticalDivider(width: 1),
          ],
          Expanded(
            child: SafeArea(
              top: false,
              left: !showSideNavbar,
              child: Padding(
                padding: EdgeInsets.all(showSideNavbar ? 20 : (isPhone ? 12 : 16)),
                child: widget.child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
