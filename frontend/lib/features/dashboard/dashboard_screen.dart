import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/ui_kit.dart';
import 'widgets/broadcast_dialog.dart';
import 'widgets/employee_workspace_card.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _loading = true;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (ref.read(authProvider).activeOrg == null) {
      if (mounted) setState(() { _data = {}; _loading = false; });
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await ref.read(apiClientProvider).get('/dashboard/summary', query: {
        'tzOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      });
      if (mounted) setState(() { _data = res; _loading = false; });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load();
    });
    final auth = ref.watch(authProvider);
    final user = auth.user;
    final hasOrg = auth.activeOrg != null;
    final vis = (_data['visibility'] as Map<String, dynamic>?) ?? {};
    final kpis = (_data['kpis'] as Map<String, dynamic>?) ?? {};
    final funnel = ((_data['admissionFunnel'] as List?) ?? []).cast<Map<String, dynamic>>();
    final stuAtt = (kpis['studentAttendanceToday'] as Map<String, dynamic>?) ?? {};
    final empAtt = (kpis['employeeAttendanceToday'] as Map<String, dynamic>?) ?? {};
    final myWorkspace = _data['myWorkspace'] as Map<String, dynamic>?;
    final employeeOnly = _data['employeeOnlyDashboard'] == true || (user != null && !user.isAdmin);
    final showStudents = !employeeOnly && (vis['students'] == true || user?.canViewStudents == true);
    final showEmployees = !employeeOnly && (vis['employees'] == true || user?.canViewEmployees == true || user?.canViewLeaves == true);
    final showFees = !employeeOnly && (vis['fees'] == true || user?.canViewFees == true);
    final showDocs = !employeeOnly && (vis['documents'] == true || user?.canViewDocsDashboard == true);
    final showAdmissions = !employeeOnly && (vis['admissions'] == true || user?.canViewAdmissions == true || user?.canViewLeads == true);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        children: [
          SectionHeader(
            title: '${auth.effectiveTitle} Overview',
            subtitle: hasOrg
                ? '${auth.activeOrg?.name ?? ''} • ${auth.vocab.institutionBadge} Mode • Session ${auth.activeSessionName}'
                : 'Platform ready • Create your first organization to get started',
            actions: [
              OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 18), label: const Text('Refresh')),
              if (hasOrg &&
                  (auth.user?.isAdmin == true ||
                      auth.user?.canManageClasswork == true ||
                      auth.user?.canManageStudents == true ||
                      auth.teachingScopes.isNotEmpty))
                FilledButton.tonalIcon(
                  onPressed: () => showBroadcastDialog(context, ref, onSent: _load),
                  icon: const Icon(Icons.campaign_outlined, size: 18),
                  label: const Text('Broadcast'),
                ),
              if (hasOrg && auth.user?.canManageStudents == true)
                FilledButton.icon(
                  onPressed: () => context.go('/students'),
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Students'),
                ),
              if (!hasOrg && auth.user?.isSuperAdmin == true)
                FilledButton.icon(
                  onPressed: () => context.go('/organizations'),
                  icon: const Icon(Icons.add_business, size: 18),
                  label: const Text('Create Organization'),
                ),
            ],
          ),
          const SizedBox(height: 18),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
          else if (!hasOrg)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const EmptyState(
                      icon: Icons.business_outlined,
                      message: 'No school or college organization created yet.',
                    ),
                    if (auth.user?.isSuperAdmin == true) ...[
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: () => context.go('/organizations'),
                        icon: const Icon(Icons.add_business),
                        label: const Text('Set Up First Organization'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else ...[
            if (myWorkspace != null) ...[
              EmployeeWorkspaceCard(
                workspace: myWorkspace,
                onRefresh: _load,
                showExpandedAttendance: employeeOnly,
              ),
              const SizedBox(height: 16),
            ] else if (employeeOnly) ...[
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: EmptyState(
                    icon: Icons.badge_outlined,
                    message: 'Your login is not linked to an employee profile yet. Ask your administrator to link your account for self check-in and personal attendance tracking.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (showStudents || showEmployees || showFees || showDocs)
              ResponsiveKpiGrid(
                minTileWidth: 220,
                maxColumns: 4,
                spacing: 12,
                children: [
                  if (showStudents && kpis['activeStudents'] != null)
                    KpiCard(
                      title: 'Active Students',
                      value: '${kpis['activeStudents'] ?? 0}',
                      subtitle: showAdmissions ? '${kpis['openInquiries'] ?? 0} open inquiries' : null,
                      icon: Icons.school_outlined,
                    ),
                  if (showEmployees && kpis['activeEmployees'] != null)
                    KpiCard(
                      title: 'Active Staff & ${auth.vocab.teachersPlural}',
                      value: '${kpis['activeEmployees'] ?? 0}',
                      subtitle: '${kpis['pendingLeaves'] ?? 0} pending leaves',
                      icon: Icons.badge_outlined,
                      color: const Color(0xFF16A34A),
                    ),
                  if (showFees && kpis['feeCollected'] != null)
                    KpiCard(
                      title: 'Fees Collected',
                      value: formatCurrency(kpis['feeCollected'] as num?),
                      subtitle: 'Pending: ${formatCurrency(kpis['feePending'] as num?)}',
                      icon: Icons.payments_outlined,
                      color: const Color(0xFF15803D),
                    ),
                  if (showDocs && kpis['pendingDocuments'] != null)
                    KpiCard(
                      title: 'Pending Doc Verifications',
                      value: '${kpis['pendingDocuments'] ?? 0}',
                      subtitle: (stuAtt.isNotEmpty || empAtt.isNotEmpty)
                          ? 'Today Att: ${stuAtt['present'] ?? 0}/${stuAtt['marked'] ?? 0} Stu • ${empAtt['present'] ?? 0}/${empAtt['marked'] ?? 0} Staff'
                          : null,
                      icon: Icons.folder_copy_outlined,
                      color: const Color(0xFF166534),
                    ),
                ],
              )
            else
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: EmptyState(
                    icon: Icons.lock_outline,
                    message: 'No module KPIs enabled for this account. Use the navigation menu to open assigned workspaces.',
                  ),
                ),
              ),
            if (showAdmissions) ...[
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Admissions Funnel',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          TextButton(onPressed: () => context.go('/admissions'), child: const Text('Open CRM')),
                        ],
                      ),
                      const Divider(),
                      if (funnel.isEmpty)
                        const Padding(padding: EdgeInsets.all(16), child: Text('No admission inquiries yet.'))
                      else
                        ...funnel.map(
                          (f) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Align(alignment: Alignment.centerLeft, child: StatusBadge('${f['stage']}')),
                            trailing: Text('${f['cnt']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
