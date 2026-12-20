import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/auth/edu_permissions.dart';
import '../../shared/widgets/ui_kit.dart';

class UsersAndAccessScreen extends ConsumerWidget {
  const UsersAndAccessScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUser = ref.watch(authProvider).user;
    if (currentUser == null || !currentUser.canManageUsers) {
      return const EmptyState(
        icon: Icons.gpp_bad_outlined,
        message: 'Access Restricted: Only Administrators can manage Users & Module Access.',
      );
    }
    return const _UsersAndAccessBody();
  }
}

class _UsersAndAccessBody extends ConsumerStatefulWidget {
  const _UsersAndAccessBody();

  @override
  ConsumerState<_UsersAndAccessBody> createState() => _UsersAndAccessBodyState();
}

class _UsersAndAccessBodyState extends ConsumerState<_UsersAndAccessBody> {
  bool _loading = true;
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _cohorts = [];
  List<Map<String, dynamic>> _subjects = [];
  int _page = 1;
  int _total = 0;
  int _totalPages = 1;
  String? _roleFilter;
  String? _statusFilter;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static String _initialsFor(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _load({int? page}) async {
    if (ref.read(authProvider).activeOrg == null) {
      if (mounted) {
        setState(() {
          _users = [];
          _total = 0;
          _totalPages = 1;
          _loading = false;
        });
      }
      return;
    }

    final nextPage = page ?? _page;
    setState(() {
      _page = nextPage;
      _loading = true;
    });
    try {
      final query = <String, dynamic>{
        'page': nextPage,
        'limit': 100,
        if (_searchCtrl.text.trim().isNotEmpty) 'search': _searchCtrl.text.trim(),
        if (_roleFilter != null) 'role': _roleFilter,
        if (_statusFilter != null) 'status': _statusFilter,
      };
      final api = ref.read(apiClientProvider);
      final results = await Future.wait([
        api.get('/organizations/users', query: query),
        api.get('/academics/programs').catchError((_) => <String, dynamic>{'items': const []}),
        api.get('/academics/cohorts').catchError((_) => <String, dynamic>{'items': const []}),
        api.get('/academics/subjects').catchError((_) => <String, dynamic>{'items': const []}),
      ]);
      final res = results[0];
      if (mounted) {
        final rawUsers = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        final staffOnly = rawUsers.where((u) => u['role']?.toString() != 'student').toList();
        setState(() {
          _users = staffOnly;
          _programs = ((results[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _cohorts = ((results[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _subjects = ((results[3]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _total = ((res['total'] as int?) ?? staffOnly.length).clamp(0, 999999);
          _totalPages = (res['totalPages'] as int?) ?? 1;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  void _syncModuleMembership(EduModule mod, Set<String> selectedModules, Set<String> selectedPermissions) {
    final hasAny = EduPermissions.permissionsFor(mod).any((p) => selectedPermissions.contains(p.id));
    if (hasAny) {
      selectedModules.add(mod.id);
    } else {
      selectedModules.remove(mod.id);
    }
  }

  void _grantPermissionWithDeps(
    EduPermissionDef perm,
    Set<String> selectedModules,
    Set<String> selectedPermissions,
  ) {
    selectedModules.add(perm.module.id);
    selectedPermissions.add(perm.id);
    for (final reqId in EduPermissions.impliedRequirements(perm.id)) {
      selectedPermissions.add(reqId);
      final reqMod = EduPermissions.moduleFor(reqId);
      if (reqMod != null) selectedModules.add(reqMod.id);
    }
  }

  void _revokePermissionWithDeps(
    EduPermissionDef perm,
    Set<String> selectedModules,
    Set<String> selectedPermissions,
  ) {
    selectedPermissions.remove(perm.id);
    for (final depId in EduPermissions.dependentsOf(perm.id)) {
      selectedPermissions.remove(depId);
    }
    _syncModuleMembership(perm.module, selectedModules, selectedPermissions);
  }

  Future<void> _openRoleMatrixDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialogShell(
        maxWidth: 860,
        maxHeight: 680,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
              child: Row(
                children: [
                  const Icon(Icons.table_chart_outlined, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Role Preset & Module Permission Matrix',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'Compare built-in staff roles before assigning or customizing module permissions',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: kRolePresets.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, idx) {
                  final preset = kRolePresets[idx];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(preset.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                              ),
                              StatusBadge(preset.roleId),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (preset.modules.isEmpty)
                            Text(
                              'Starts with 0 permissions — hand-pick exact modules & capabilities per staff member.',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: EduModule.values.where((m) => preset.modules.contains(m.id)).map((mod) {
                                final modPerms = EduPermissions.permissionsFor(mod);
                                final granted = modPerms.where((p) => preset.permissions.contains(p.id)).toList();
                                return Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text('${mod.title}: ${granted.length}/${modPerms.length}', style: const TextStyle(fontSize: 11.5)),
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openUserAccessEditor({
    Map<String, dynamic>? existing,
    Map<String, dynamic>? cloneFrom,
  }) async {
    final isEdit = existing != null;
    final templateSource = existing ?? cloneFrom;
    final authState = ref.read(authProvider);
    final isSelfEdit = isEdit && '${existing['id']}' == '${authState.user?.id}';
    final branches = authState.branches;

    final nameCtrl = TextEditingController(text: existing?['full_name']?.toString() ?? '');
    final emailCtrl = TextEditingController(text: existing?['email']?.toString() ?? '');
    final phoneCtrl = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final passwordCtrl = TextEditingController();
    final permSearchCtrl = TextEditingController();

    String? selectedBranchId = templateSource?['branch_id']?.toString();
    if (selectedBranchId != null && !branches.any((b) => '${b['id']}' == selectedBranchId)) {
      selectedBranchId = null;
    }

    String selectedRole = templateSource?['role']?.toString() ?? 'hr_manager';
    if (!kRolePresets.any((p) => p.roleId == selectedRole)) {
      selectedRole = 'staff';
    }

    final initialPreset = kRolePresets.firstWhere((p) => p.roleId == selectedRole);
    final Set<String> selectedModules = templateSource != null
        ? ((templateSource['modules'] as List?) ?? []).map((e) => e.toString()).toSet()
        : {...initialPreset.modules};
    final Set<String> selectedPermissions = templateSource != null
        ? ((templateSource['permissions'] as List?) ?? []).map((e) => e.toString()).toSet()
        : {...initialPreset.permissions};
    final List<Map<String, dynamic>> draftScopes = [];
    for (final s in ((templateSource?['teaching_scopes'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
      final pId = s['program_id']?.toString() ?? '';
      final cId = s['cohort_id']?.toString();
      final subId = s['subject_id']?.toString();
      final existingGroup = draftScopes.where((g) => g['programId'] == pId && g['cohortId'] == cId).firstOrNull;
      if (existingGroup != null) {
        if (subId != null && subId.isNotEmpty) {
          (existingGroup['subjectIds'] as Set<String>).add(subId);
        }
        if (s['can_manage_students'] == 1 || s['can_manage_students'] == true) {
          existingGroup['canManageStudents'] = true;
        }
        if (s['can_mark_attendance'] == 1 || s['can_mark_attendance'] == true) {
          existingGroup['canMarkAttendance'] = true;
        }
        if (s['can_post_notes'] == 1 || s['can_post_notes'] == true) {
          existingGroup['canPostNotes'] = true;
        }
        if (s['is_class_teacher'] == 1 || s['is_class_teacher'] == true) {
          existingGroup['isClassTeacher'] = true;
        }
      } else {
        final isCT = s['is_class_teacher'] == 1 || s['is_class_teacher'] == true;
        draftScopes.add(<String, dynamic>{
          'programId': pId,
          'cohortId': cId,
          'subjectIds': subId != null && subId.isNotEmpty ? <String>{subId} : <String>{},
          'canManageStudents': isCT || s['can_manage_students'] == 1 || s['can_manage_students'] == true,
          'canMarkAttendance': isCT || s['can_mark_attendance'] == 1 || s['can_mark_attendance'] == true,
          'canPostNotes': isCT || s['can_post_notes'] == 1 || s['can_post_notes'] == true,
          'isClassTeacher': isCT,
        });
      }
    }

    bool obscurePass = true;
    bool createEmployeeProfile = !isEdit;
    bool submitting = false;
    String? inlineError;

    void applyPreset(String roleId) {
      final preset = kRolePresets.firstWhere((p) => p.roleId == roleId);
      selectedRole = roleId;
      selectedModules
        ..clear()
        ..addAll(preset.modules);
      selectedPermissions
        ..clear()
        ..addAll(preset.permissions);
      if ((roleId == 'class_teacher' || roleId == 'subject_teacher') &&
          draftScopes.isEmpty &&
          _programs.isNotEmpty) {
        draftScopes.add({
          'programId': _programs.first['id']?.toString() ?? '',
          'cohortId': null,
          'subjectIds': <String>{},
          'canManageStudents': roleId == 'class_teacher',
          'canMarkAttendance': true,
          'canPostNotes': true,
          'isClassTeacher': roleId == 'class_teacher',
        });
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isFullAdmin = selectedRole == 'org_admin';
          final permQuery = permSearchCtrl.text.trim().toLowerCase();
          final actorIsAdmin = authState.user?.isAdmin == true;
          final availablePresets = isSelfEdit
              ? kRolePresets.where((p) => p.roleId == selectedRole).toList()
              : (actorIsAdmin
                  ? kRolePresets
                  : kRolePresets.where((p) => p.roleId != 'org_admin').toList());

          final visibleModules = EduModule.values.where((mod) {
            if (permQuery.isEmpty) return true;
            if (mod.title.toLowerCase().contains(permQuery) || mod.subtitle.toLowerCase().contains(permQuery)) {
              return true;
            }
            return EduPermissions.permissionsFor(mod).any((p) => p.label.toLowerCase().contains(permQuery));
          }).toList();

          Future<void> save() async {
            final fullName = nameCtrl.text.trim();
            final email = emailCtrl.text.trim();
            if (fullName.length < 2) {
              setS(() => inlineError = 'Full name must be at least 2 characters.');
              return;
            }
            if (!isEdit && (!email.contains('@') || email.length < 5)) {
              setS(() => inlineError = 'Enter a valid work email address.');
              return;
            }
            if (!isEdit && passwordCtrl.text.length < 6) {
              setS(() => inlineError = 'Initial password must be at least 6 characters.');
              return;
            }
            setS(() {
              submitting = true;
              inlineError = null;
            });
            final apiRole = (selectedRole == 'class_teacher' || selectedRole == 'subject_teacher')
                ? 'staff'
                : selectedRole;
            final List<Map<String, dynamic>> teachingScopesPayload = [];
            if (!isFullAdmin) {
              for (final s in draftScopes) {
                final pId = s['programId']?.toString() ?? '';
                if (pId.isEmpty) continue;
                final cId = s['cohortId']?.toString();
                final subIds = (s['subjectIds'] as Set<String>?) ?? const <String>{};
                if (subIds.isEmpty) {
                  final isCT = s['isClassTeacher'] == true;
                  teachingScopesPayload.add({
                    'programId': pId,
                    if (cId != null && cId.isNotEmpty) 'cohortId': cId,
                    'canManageStudents': isCT || s['canManageStudents'] == true,
                    'canMarkAttendance': isCT || s['canMarkAttendance'] == true,
                    'canPostNotes': isCT || s['canPostNotes'] == true,
                    'isClassTeacher': isCT,
                  });
                } else {
                  final isCT = s['isClassTeacher'] == true;
                  for (final subId in subIds) {
                    teachingScopesPayload.add({
                      'programId': pId,
                      if (cId != null && cId.isNotEmpty) 'cohortId': cId,
                      'subjectId': subId,
                      'canManageStudents': isCT || s['canManageStudents'] == true,
                      'canMarkAttendance': isCT || s['canMarkAttendance'] == true,
                      'canPostNotes': isCT || s['canPostNotes'] == true,
                      'isClassTeacher': isCT,
                    });
                  }
                }
              }
            }
            try {
              final api = ref.read(apiClientProvider);
              if (isEdit) {
                await api.patch('/organizations/users/${existing['id']}', data: {
                  'fullName': fullName,
                  'role': apiRole,
                  'branchId': selectedBranchId,
                  'modules': selectedModules.toList(),
                  'permissions': selectedPermissions.toList(),
                  'phone': phoneCtrl.text.trim(),
                  'teachingScopes': teachingScopesPayload,
                });
              } else {
                await api.post('/organizations/users', data: {
                  'fullName': fullName,
                  'email': email,
                  'password': passwordCtrl.text,
                  'role': apiRole,
                  'branchId': ?selectedBranchId,
                  'modules': selectedModules.toList(),
                  'permissions': selectedPermissions.toList(),
                  if (phoneCtrl.text.trim().isNotEmpty) 'phone': phoneCtrl.text.trim(),
                  'createEmployeeProfile': createEmployeeProfile,
                  'teachingScopes': teachingScopesPayload,
                });
              }
              if (ctx.mounted) Navigator.pop(ctx);
              await _load();
              if (mounted) {
                showAppSnack(
                  context,
                  isEdit ? 'User access updated' : 'User account created',
                );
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

          return ResponsiveDialogShell(
            maxWidth: 860,
            maxHeight: 740,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
                  child: Row(
                    children: [
                      const Icon(Icons.admin_panel_settings_outlined, size: 24),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEdit
                                  ? 'Edit User & Module Access'
                                  : (cloneFrom != null
                                      ? 'Create User (Copied from ${cloneFrom['full_name']})'
                                      : 'Create User & Assign Permissions'),
                              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Assign role preset, campus branch, and granular view/manage permissions',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      IconButton(onPressed: submitting ? null : () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ResponsiveFormRow(
                          children: [
                            TextField(
                              controller: nameCtrl,
                              enabled: !submitting,
                              decoration: const InputDecoration(labelText: 'Full Name *'),
                            ),
                            TextField(
                              controller: emailCtrl,
                              enabled: !isEdit && !submitting,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(labelText: 'Work Email *'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ResponsiveFormRow(
                          children: [
                            if (!isEdit)
                              TextField(
                                controller: passwordCtrl,
                                obscureText: obscurePass,
                                enabled: !submitting,
                                decoration: InputDecoration(
                                  labelText: 'Initial Password (min 6 chars) *',
                                  suffixIcon: IconButton(
                                    onPressed: () => setS(() => obscurePass = !obscurePass),
                                    icon: Icon(obscurePass ? Icons.visibility_off : Icons.visibility),
                                  ),
                                ),
                              ),
                            TextField(
                              controller: phoneCtrl,
                              enabled: !submitting,
                              decoration: const InputDecoration(labelText: 'Phone (optional)'),
                            ),
                            if (branches.isNotEmpty)
                              DropdownButtonFormField<String?>(
                                initialValue: selectedBranchId,
                                isExpanded: true,
                                decoration: const InputDecoration(labelText: 'Assigned Campus / Branch'),
                                items: [
                                  const DropdownMenuItem<String?>(value: null, child: Text('All / Unassigned')),
                                  ...branches.map((b) => DropdownMenuItem<String?>(
                                        value: '${b['id']}',
                                        child: Text('${b['name']} (${b['code']})', overflow: TextOverflow.ellipsis),
                                      )),
                                ],
                                onChanged: submitting ? null : (v) => setS(() => selectedBranchId = v),
                              ),
                          ],
                        ),
                        if (!isEdit)
                          CheckboxListTile(
                            value: createEmployeeProfile,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('Also create linked Employee profile (enables GPS Check-In & Personal Dashboard)'),
                            onChanged: submitting ? null : (v) => setS(() => createEmployeeProfile = v ?? false),
                          ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          initialValue: availablePresets.any((p) => p.roleId == selectedRole)
                              ? selectedRole
                              : availablePresets.first.roleId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Access Template / Role Preset',
                            helperText: isSelfEdit
                                ? 'Own account role stays Full Organization Admin to prevent admin lockout'
                                : 'Choose a role preset or hand-pick exact modules and permissions below',
                          ),
                          items: availablePresets
                              .map((p) => DropdownMenuItem(
                                    value: p.roleId,
                                    child: Text(p.label, overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: submitting || isSelfEdit
                              ? null
                              : (val) {
                                  if (val != null) {
                                    setS(() => applyPreset(val));
                                  }
                                },
                        ),
                        const SizedBox(height: 18),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            Text(
                              'Module & Feature Permissions',
                              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            if (!isFullAdmin)
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${selectedModules.length} modules • ${selectedPermissions.length} permissions',
                                    style: Theme.of(ctx).textTheme.labelMedium,
                                  ),
                                  OutlinedButton(
                                    onPressed: submitting
                                        ? null
                                        : () {
                                            setS(() {
                                              selectedModules.clear();
                                              selectedPermissions.clear();
                                              for (final mod in EduModule.values) {
                                                selectedModules.add(mod.id);
                                                for (final p in EduPermissions.readOnlyFor(mod)) {
                                                  _grantPermissionWithDeps(p, selectedModules, selectedPermissions);
                                                }
                                              }
                                            });
                                          },
                                    child: const Text('All View-Only'),
                                  ),
                                  TextButton(
                                    onPressed: submitting
                                        ? null
                                        : () {
                                            setS(() {
                                              selectedModules.clear();
                                              selectedPermissions.clear();
                                            });
                                          },
                                    child: const Text('Clear All'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (isFullAdmin)
                          Card(
                            color: Theme.of(ctx).colorScheme.primaryContainer.withValues(alpha: 0.4),
                            child: const Padding(
                              padding: EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Icon(Icons.verified_user_outlined),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Full Organization Admin has unrestricted access to every CRM module, including Users & Access.',
                                      style: TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else ...[
                          TextField(
                            controller: permSearchCtrl,
                            onChanged: (_) => setS(() {}),
                            decoration: InputDecoration(
                              hintText: 'Filter modules or permissions (e.g. fees, payroll, docs)...',
                              prefixIcon: const Icon(Icons.filter_list, size: 19),
                              suffixIcon: permSearchCtrl.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 18),
                                      onPressed: () => setS(() => permSearchCtrl.clear()),
                                    )
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ...visibleModules.map((mod) {
                            final allModPerms = EduPermissions.permissionsFor(mod);
                            final shownModPerms = permQuery.isEmpty ||
                                    mod.title.toLowerCase().contains(permQuery)
                                ? allModPerms
                                : allModPerms.where((p) => p.label.toLowerCase().contains(permQuery)).toList();
                            final modEnabled = selectedModules.contains(mod.id);
                            final selectedInMod = allModPerms.where((p) => selectedPermissions.contains(p.id)).length;

                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Checkbox(
                                          value: modEnabled,
                                          onChanged: submitting
                                              ? null
                                              : (checked) {
                                                  setS(() {
                                                    if (checked == true) {
                                                      selectedModules.add(mod.id);
                                                      if (selectedInMod == 0) {
                                                        for (final p in EduPermissions.readOnlyFor(mod)) {
                                                          _grantPermissionWithDeps(p, selectedModules, selectedPermissions);
                                                        }
                                                      }
                                                    } else {
                                                      selectedModules.remove(mod.id);
                                                      for (final p in allModPerms) {
                                                        _revokePermissionWithDeps(p, selectedModules, selectedPermissions);
                                                      }
                                                    }
                                                  });
                                                },
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Wrap(
                                                spacing: 8,
                                                crossAxisAlignment: WrapCrossAlignment.center,
                                                children: [
                                                  Text(mod.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                                  Text(
                                                    '$selectedInMod/${allModPerms.length}',
                                                    style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                                                          color: selectedInMod > 0
                                                              ? Theme.of(ctx).colorScheme.primary
                                                              : Theme.of(ctx).colorScheme.onSurfaceVariant,
                                                          fontWeight: FontWeight.w700,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                              Text(mod.subtitle, style: Theme.of(ctx).textTheme.bodySmall),
                                            ],
                                          ),
                                        ),
                                        Wrap(
                                          spacing: 4,
                                          children: [
                                            TextButton(
                                              onPressed: submitting
                                                  ? null
                                                  : () {
                                                      setS(() {
                                                        for (final p in allModPerms) {
                                                          selectedPermissions.remove(p.id);
                                                        }
                                                        for (final p in EduPermissions.readOnlyFor(mod)) {
                                                          _grantPermissionWithDeps(p, selectedModules, selectedPermissions);
                                                        }
                                                        _syncModuleMembership(mod, selectedModules, selectedPermissions);
                                                      });
                                                    },
                                              child: const Text('View Only'),
                                            ),
                                            TextButton(
                                              onPressed: submitting
                                                  ? null
                                                  : () {
                                                      setS(() {
                                                        final allSelected = selectedInMod == allModPerms.length;
                                                        if (allSelected) {
                                                          selectedModules.remove(mod.id);
                                                          for (final p in allModPerms) {
                                                            _revokePermissionWithDeps(p, selectedModules, selectedPermissions);
                                                          }
                                                        } else {
                                                          selectedModules.add(mod.id);
                                                          for (final p in allModPerms) {
                                                            _grantPermissionWithDeps(p, selectedModules, selectedPermissions);
                                                          }
                                                        }
                                                      });
                                                    },
                                              child: Text(selectedInMod == allModPerms.length ? 'Clear' : 'Full'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    if (shownModPerms.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: shownModPerms.map((p) {
                                          final checked = selectedPermissions.contains(p.id);
                                          return FilterChip(
                                            label: Text(p.label, style: const TextStyle(fontSize: 12)),
                                            selected: checked,
                                            onSelected: submitting
                                                ? null
                                                : (val) {
                                                    setS(() {
                                                      if (val) {
                                                        _grantPermissionWithDeps(p, selectedModules, selectedPermissions);
                                                      } else {
                                                        _revokePermissionWithDeps(p, selectedModules, selectedPermissions);
                                                      }
                                                    });
                                                  },
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                        if (!isFullAdmin) ...[
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Class Teacher & Teaching Subjects Assignment',
                                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    'Assign which class/section they are Class Teacher (Class Admin) of, plus any additional classes & subjects they teach.',
                                    style: Theme.of(ctx).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                              FilledButton.tonalIcon(
                                onPressed: submitting || _programs.isEmpty
                                    ? null
                                    : () => setS(() {
                                          draftScopes.add({
                                            'programId': _programs.first['id']?.toString() ?? '',
                                            'cohortId': null,
                                            'subjectIds': <String>{},
                                            'canManageStudents': true,
                                            'canMarkAttendance': true,
                                            'canPostNotes': true,
                                            'isClassTeacher': true,
                                          });
                                        }),
                                icon: const Icon(Icons.verified_outlined, size: 17),
                                label: const Text('Assign Class Teacher'),
                              ),
                              OutlinedButton.icon(
                                onPressed: submitting || _programs.isEmpty
                                    ? null
                                    : () => setS(() {
                                          draftScopes.add({
                                            'programId': _programs.first['id']?.toString() ?? '',
                                            'cohortId': null,
                                            'subjectIds': <String>{},
                                            'canManageStudents': false,
                                            'canMarkAttendance': false,
                                            'canPostNotes': true,
                                            'isClassTeacher': false,
                                          });
                                        }),
                                icon: const Icon(Icons.menu_book_outlined, size: 17),
                                label: const Text('Add Teaching Subject'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (draftScopes.isEmpty)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  _programs.isEmpty
                                      ? 'No classes/programs created yet. Add classes in Academics first to scope teachers.'
                                      : 'Unrestricted (all classes). Click "Add Class Scope" to restrict to Class 12, Class 9 English, etc.',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ),
                            )
                          else
                            ...draftScopes.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final scope = entry.value;
                              final progId = scope['programId']?.toString() ?? '';
                              final progCohorts = _cohorts.where((c) => c['program_id']?.toString() == progId).toList();
                              final progSubjects = _subjects.where((s) =>
                                  s['program_id']?.toString() == progId &&
                                  (scope['cohortId'] == null ||
                                      s['cohort_id'] == null ||
                                      s['cohort_id']?.toString() == scope['cohortId']?.toString())).toList();
                              final selectedSubIds = (scope['subjectIds'] as Set<String>?) ?? <String>{};
                              scope['subjectIds'] = selectedSubIds;
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: DropdownButtonFormField<String>(
                                              initialValue: _programs.any((p) => p['id']?.toString() == progId) ? progId : null,
                                              decoration: const InputDecoration(labelText: 'Class / Program *', isDense: true),
                                              items: _programs
                                                  .map((p) => DropdownMenuItem(
                                                        value: p['id']?.toString() ?? '',
                                                        child: Text(p['display_name']?.toString() ?? p['name']?.toString() ?? ''),
                                                      ))
                                                  .toList(),
                                              onChanged: submitting
                                                  ? null
                                                  : (val) => setS(() {
                                                        scope['programId'] = val ?? '';
                                                        scope['cohortId'] = null;
                                                        selectedSubIds.clear();
                                                      }),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: DropdownButtonFormField<String?>(
                                              initialValue: progCohorts.any((c) => c['id']?.toString() == scope['cohortId'])
                                                  ? scope['cohortId']?.toString()
                                                  : null,
                                              decoration: const InputDecoration(labelText: 'Section (Optional)', isDense: true),
                                              items: [
                                                const DropdownMenuItem<String?>(value: null, child: Text('All Sections')),
                                                ...progCohorts.map((c) => DropdownMenuItem<String?>(
                                                      value: c['id']?.toString(),
                                                      child: Text(c['name']?.toString() ?? ''),
                                                    )),
                                              ],
                                              onChanged: submitting
                                                  ? null
                                                  : (val) => setS(() {
                                                        scope['cohortId'] = val;
                                                      }),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Remove scope',
                                            onPressed: submitting ? null : () => setS(() => draftScopes.removeAt(idx)),
                                            icon: const Icon(Icons.delete_outline, size: 20),
                                          ),
                                        ],
                                      ),
                                      if (progSubjects.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text('Allowed Subjects (All or pick specific subjects):',
                                            style: Theme.of(ctx).textTheme.labelSmall),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            FilterChip(
                                              label: const Text('All Subjects', style: TextStyle(fontSize: 12)),
                                              selected: selectedSubIds.isEmpty,
                                              onSelected: submitting
                                                  ? null
                                                  : (v) => setS(() {
                                                        if (v) selectedSubIds.clear();
                                                      }),
                                            ),
                                            ...progSubjects.map((sub) {
                                              final sid = sub['id']?.toString() ?? '';
                                              final isSel = selectedSubIds.contains(sid);
                                              return FilterChip(
                                                label: Text(sub['name']?.toString() ?? '', style: const TextStyle(fontSize: 12)),
                                                selected: isSel,
                                                onSelected: submitting
                                                    ? null
                                                    : (v) => setS(() {
                                                          if (v) {
                                                            selectedSubIds.add(sid);
                                                          } else {
                                                            selectedSubIds.remove(sid);
                                                          }
                                                        }),
                                              );
                                            }),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          FilterChip(
                                            avatar: const Icon(Icons.verified_outlined, size: 15),
                                            label: const Text('Class Teacher (Full Class Admin)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                            selected: scope['isClassTeacher'] == true,
                                            onSelected: submitting
                                                ? null
                                                : (v) => setS(() {
                                                      scope['isClassTeacher'] = v;
                                                      if (v) {
                                                        scope['canManageStudents'] = true;
                                                        scope['canMarkAttendance'] = true;
                                                        scope['canPostNotes'] = true;
                                                      }
                                                    }),
                                          ),
                                          FilterChip(
                                            label: const Text('Manage Students', style: TextStyle(fontSize: 12)),
                                            selected: scope['canManageStudents'] == true,
                                            onSelected: submitting ? null : (v) => setS(() => scope['canManageStudents'] = v),
                                          ),
                                          FilterChip(
                                            label: const Text('Mark Attendance', style: TextStyle(fontSize: 12)),
                                            selected: scope['canMarkAttendance'] == true,
                                            onSelected: submitting ? null : (v) => setS(() => scope['canMarkAttendance'] = v),
                                          ),
                                          FilterChip(
                                            label: const Text('Post Notes / PDFs', style: TextStyle(fontSize: 12)),
                                            selected: scope['canPostNotes'] == true,
                                            onSelected: submitting ? null : (v) => setS(() => scope['canPostNotes'] = v),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                        ],
                        if (inlineError != null) ...[
                          const SizedBox(height: 10),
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
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        TextButton(onPressed: submitting ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
                        FilledButton.icon(
                          icon: submitting
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.save),
                          label: Text(isEdit ? 'Save Access' : 'Create User'),
                          onPressed: submitting ? null : save,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    passwordCtrl.dispose();
    permSearchCtrl.dispose();
  }

  Future<void> _resetPasswordDialog(Map<String, dynamic> userRow) async {
    final currentUserId = ref.read(authProvider).user?.id;
    final isSelf = '${userRow['id']}' == '$currentUserId';
    final currentCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool obscureCurr = true;
    bool obscureNew = true;
    bool obscureConfirm = true;
    bool submitting = false;
    String? inlineError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Future<void> submit() async {
            if (isSelf && currentCtrl.text.length < 4) {
              setS(() => inlineError = 'Current password is required to reset your own admin password.');
              return;
            }
            if (passCtrl.text.length < 6) {
              setS(() => inlineError = 'New password must be at least 6 characters.');
              return;
            }
            if (passCtrl.text != confirmCtrl.text) {
              setS(() => inlineError = 'New password and confirmation do not match.');
              return;
            }
            setS(() {
              submitting = true;
              inlineError = null;
            });
            try {
              final res = await ref.read(apiClientProvider).post(
                '/organizations/users/${userRow['id']}/reset-password',
                data: {
                  'newPassword': passCtrl.text,
                  if (isSelf) 'currentPassword': currentCtrl.text,
                },
              );
              if (isSelf) {
                await ref.read(authProvider.notifier).applyTokenUpdate(res['token']?.toString());
              }
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) showAppSnack(context, 'Password reset successfully');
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
            title: Text(isSelf ? 'Reset Your Admin Password' : 'Reset Password — ${userRow['full_name']}'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isSelf
                        ? 'Security policy requires your current password to change your own admin password (${userRow['email']}).'
                        : 'Admin override for ${userRow['email']}: current user password is not required.',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 12),
                  if (isSelf) ...[
                    TextField(
                      key: const Key('admin_self_current_password'),
                      controller: currentCtrl,
                      obscureText: obscureCurr,
                      enabled: !submitting,
                      decoration: InputDecoration(
                        labelText: 'Current Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () => setS(() => obscureCurr = !obscureCurr),
                          icon: Icon(obscureCurr ? Icons.visibility_off : Icons.visibility),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    key: const Key('admin_target_new_password'),
                    controller: passCtrl,
                    obscureText: obscureNew,
                    enabled: !submitting,
                    decoration: InputDecoration(
                      labelText: 'New Password (min 6 characters)',
                      prefixIcon: const Icon(Icons.password_outlined),
                      suffixIcon: IconButton(
                        onPressed: () => setS(() => obscureNew = !obscureNew),
                        icon: Icon(obscureNew ? Icons.visibility_off : Icons.visibility),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('admin_target_confirm_password'),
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
                    const SizedBox(height: 10),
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
              TextButton(onPressed: submitting ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                key: const Key('admin_reset_password_submit'),
                onPressed: submitting ? null : submit,
                child: submitting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Reset Password'),
              ),
            ],
          );
        },
      ),
    );
    currentCtrl.dispose();
    passCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _toggleActive(Map<String, dynamic> userRow) async {
    final currentlyActive = userRow['is_active'] == 1;
    try {
      await ref.read(apiClientProvider).patch('/organizations/users/${userRow['id']}', data: {
        'isActive': !currentlyActive,
      });
      await _load();
      if (mounted) {
        showAppSnack(context, currentlyActive ? 'User deactivated' : 'User activated');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteUserDialog(Map<String, dynamic> userRow) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Text('Delete User — ${userRow['full_name']}?'),
        content: Text(
          'Permanently delete login account "${userRow['email']}"? '
          'Historical receipts, attendance, and employee records will remain intact.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.onSurface, foregroundColor: Theme.of(context).colorScheme.surface),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete User'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(apiClientProvider).delete('/organizations/users/${userRow['id']}');
      await _load();
      if (mounted) showAppSnack(context, 'User account deleted');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Widget _buildUserCard(BuildContext context, Map<String, dynamic> u, String? currentUserId, bool actorIsAdmin) {
    final modules = ((u['modules'] as List?) ?? []).map((e) => e.toString()).toSet();
    final perms = ((u['permissions'] as List?) ?? []).map((e) => e.toString()).toSet();
    final isActive = u['is_active'] == 1;
    final isSelf = '${u['id']}' == '$currentUserId';
    final isSuperTarget = '${u['role']}' == 'super_admin';
    final isOrgAdminTarget = '${u['role']}' == 'org_admin';
    final canTouchTarget = !isSuperTarget && (actorIsAdmin || !isOrgAdminTarget);
    final branchName = u['branch_name']?.toString();
    final teachingScopes = ((u['teaching_scopes'] as List?) ?? []).whereType<Map<String, dynamic>>().toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(child: Text(_initialsFor('${u['full_name'] ?? ''}'))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('${u['full_name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          if (isSelf)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'YOU',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        '${u['email']}'
                        '${u['phone'] != null && u['phone'].toString().isNotEmpty ? ' • ${u['phone']}' : ''}'
                        '${branchName != null && branchName.isNotEmpty ? ' • $branchName' : ''}'
                        ' • ${perms.length} permissions',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                StatusBadge('${u['role']}'),
                StatusBadge(isActive ? 'active' : 'suspended'),
                ...teachingScopes.map((sc) {
                  final prog = sc['program_name']?.toString() ?? 'Class';
                  final sec = sc['cohort_name']?.toString();
                  final sub = sc['subject_name']?.toString();
                  final isCT = sc['is_class_teacher'] == 1 || sc['is_class_teacher'] == true;
                  final parts = [
                    if (isCT) 'CT',
                    prog,
                    if (sec != null && sec.isNotEmpty) sec,
                    if (sub != null && sub.isNotEmpty) sub,
                  ];
                  return Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(isCT ? Icons.verified_outlined : Icons.class_outlined, size: 14),
                    label: Text(parts.join(' • '), style: const TextStyle(fontSize: 11.5)),
                  );
                }),
                ...EduModule.values.where((m) => modules.contains(m.id)).map((mod) {
                  final modPerms = EduPermissions.permissionsFor(mod);
                  final count = modPerms.where((p) => perms.contains(p.id)).length;
                  final grantedLabels = modPerms.where((p) => perms.contains(p.id)).map((p) => p.label).join('\n');
                  return Tooltip(
                    message: grantedLabels.isEmpty ? 'No permissions' : grantedLabels,
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${mod.title} ($count/${modPerms.length})', style: const TextStyle(fontSize: 11)),
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (canTouchTarget)
                  OutlinedButton.icon(
                    onPressed: () => _openUserAccessEditor(existing: u),
                    icon: const Icon(Icons.tune, size: 16),
                    label: const Text('Edit Access & Permissions'),
                  ),
                if (canTouchTarget || actorIsAdmin)
                  OutlinedButton.icon(
                    onPressed: () => _openUserAccessEditor(cloneFrom: u),
                    icon: const Icon(Icons.copy_outlined, size: 16),
                    label: const Text('Clone Access'),
                  ),
                if (canTouchTarget)
                  OutlinedButton.icon(
                    onPressed: () => _resetPasswordDialog(u),
                    icon: const Icon(Icons.key_outlined, size: 16),
                    label: const Text('Reset Password'),
                  ),
                if (!isSelf && canTouchTarget)
                  TextButton.icon(
                    onPressed: () => _toggleActive(u),
                    icon: Icon(isActive ? Icons.block : Icons.check_circle_outline, size: 16),
                    label: Text(isActive ? 'Deactivate' : 'Activate'),
                  ),
                if (!isSelf && canTouchTarget)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                    onPressed: () => _deleteUserDialog(u),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('Delete'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load(page: 1);
    });
    final auth = ref.watch(authProvider);
    final actorIsAdmin = auth.user?.isAdmin == true;
    if (auth.activeOrg == null) {
      return const EmptyState(
        icon: Icons.business_outlined,
        message: 'Create or select an organization first before managing staff users and module permissions.',
      );
    }

    final currentUserId = auth.user?.id;
    final activeCount = _users.where((u) => u['is_active'] == 1).length;
    final suspendedCount = _users.where((u) => u['is_active'] != 1).length;
    final adminCount = _users.where((u) => u['role'] == 'org_admin').length;

    return RefreshIndicator(
      onRefresh: () => _load(),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (_, constraints) {
                    final w = constraints.maxWidth;
                    return SectionHeader(
                      title: 'Users & Access',
                      subtitle: 'Employees & staff accounts only — manage roles, branches & permissions (students live in Students & Docs)',
                      actions: [
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 220, isSearch: true),
                          child: TextField(
                            controller: _searchCtrl,
                            onSubmitted: (_) => _load(page: 1),
                            decoration: InputDecoration(
                              hintText: 'Search users...',
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.search),
                                onPressed: () => _load(page: 1),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 185),
                          child: DropdownButtonFormField<String?>(
                            initialValue: _roleFilter,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Role Filter'),
                            items: [
                              const DropdownMenuItem<String?>(value: null, child: Text('All Staff Roles')),
                              ...kRolePresets
                                  .where((p) => p.roleId != 'student')
                                  .map((p) => DropdownMenuItem<String?>(
                                        value: p.roleId,
                                        child: Text(p.roleId.replaceAll('_', ' '), overflow: TextOverflow.ellipsis),
                                      )),
                            ],
                            onChanged: (v) {
                              setState(() => _roleFilter = v);
                              _load(page: 1);
                            },
                          ),
                        ),
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 155),
                          child: DropdownButtonFormField<String?>(
                            initialValue: _statusFilter,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Status'),
                            items: const [
                              DropdownMenuItem<String?>(value: null, child: Text('All')),
                              DropdownMenuItem<String?>(value: 'active', child: Text('Active')),
                              DropdownMenuItem<String?>(value: 'suspended', child: Text('Suspended')),
                            ],
                            onChanged: (v) {
                              setState(() => _statusFilter = v);
                              _load(page: 1);
                            },
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _openRoleMatrixDialog,
                          icon: const Icon(Icons.table_chart_outlined, size: 18),
                          label: const Text('Role Matrix'),
                        ),
                        FilledButton.icon(
                          onPressed: () => _openUserAccessEditor(),
                          icon: const Icon(Icons.person_add),
                          label: const Text('Create User'),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    Chip(avatar: const Icon(Icons.group_outlined, size: 17), label: Text('Total: $_total')),
                    Chip(avatar: const Icon(Icons.check_circle_outline, size: 17), label: Text('Active: $activeCount')),
                    if (suspendedCount > 0)
                      Chip(avatar: const Icon(Icons.block_outlined, size: 17), label: Text('Suspended: $suspendedCount')),
                    Chip(avatar: const Icon(Icons.admin_panel_settings_outlined, size: 17), label: Text('Admins: $adminCount')),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          if (_loading)
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
          else if (_users.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(icon: Icons.manage_accounts_outlined, message: 'No matching users found.'),
            )
          else
            SliverList.separated(
              itemCount: _users.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _buildUserCard(context, _users[i], currentUserId, actorIsAdmin),
            ),
          if (!_loading && _totalPages > 1)
            SliverToBoxAdapter(
              child: PaginationBar(
                page: _page,
                totalPages: _totalPages,
                total: _total,
                onPageChanged: (p) => _load(page: p),
              ),
            ),
        ],
      ),
    );
  }
}
