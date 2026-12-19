import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/config/app_config.dart';
import '../../shared/widgets/ui_kit.dart';
import 'widgets/integrations_and_geofence.dart';

class OrganizationsScreen extends ConsumerStatefulWidget {
  const OrganizationsScreen({super.key});

  @override
  ConsumerState<OrganizationsScreen> createState() => _OrganizationsScreenState();
}

class _OrganizationsScreenState extends ConsumerState<OrganizationsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;
  List<Map<String, dynamic>> _orgs = [];
  List<Map<String, dynamic>> _branches = [];
  List<Map<String, dynamic>> _sessions = [];

  final _crmTitleCtrl = TextEditingController();
  final _studentAppNameCtrl = TextEditingController();
  final _orgNameCtrl = TextEditingController();
  final _shortNameCtrl = TextEditingController();
  final _primaryHexCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();
  String _instType = 'school';
  bool _showVendor = true;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _crmTitleCtrl.dispose();
    _studentAppNameCtrl.dispose();
    _orgNameCtrl.dispose();
    _shortNameCtrl.dispose();
    _primaryHexCtrl.dispose();
    _footerCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final api = ref.read(apiClientProvider);
    final active = ref.read(authProvider).activeOrg;
    if (active != null) {
      _crmTitleCtrl.text = active.crmTitle;
      _studentAppNameCtrl.text = (active.studentAppName != null && active.studentAppName!.trim().isNotEmpty)
          ? active.studentAppName!
          : 'EDU-CSM';
      _orgNameCtrl.text = active.name;
      _shortNameCtrl.text = active.shortName;
      _primaryHexCtrl.text =
          '#${active.primaryColor.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
      _footerCtrl.text = active.receiptFooter ?? '';
      _instType = active.institutionType;
      _showVendor = active.showVendorBranding;
    }

    try {
      final isSuper = ref.read(authProvider).user?.isSuperAdmin == true;
      final orgsRes = isSuper ? await api.get('/organizations') : const {'items': []};
      Map<String, dynamic> branchesRes = const {'items': []};
      Map<String, dynamic> sessionsRes = const {'items': []};
      if (active != null) {
        final tenantRes = await Future.wait([
          api.get('/organizations/branches'),
          api.get('/organizations/sessions'),
        ]);
        branchesRes = tenantRes[0];
        sessionsRes = tenantRes[1];
      }
      if (mounted) {
        setState(() {
          _orgs = ((orgsRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _branches = ((branchesRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _sessions = ((sessionsRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  Future<void> _saveBranding() async {
    final active = ref.read(authProvider).activeOrg;
    if (active == null) return;
    try {
      await ref.read(apiClientProvider).patch('/organizations/${active.id}', data: {
        'name': _orgNameCtrl.text.trim(),
        'crmTitle': _crmTitleCtrl.text.trim(),
        'studentAppName': _studentAppNameCtrl.text.trim().isEmpty ? 'EDU-CSM' : _studentAppNameCtrl.text.trim(),
        'shortName': _shortNameCtrl.text.trim(),
        'institutionType': _instType,
        'primaryColor': _primaryHexCtrl.text.trim(),
        'receiptFooter': _footerCtrl.text.trim(),
        'showVendorBranding': _showVendor,
      });
      await ref.read(authProvider.notifier).refreshSession();
      await _load();
      if (mounted) showAppSnack(context, 'Organization branding updated');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _uploadLogo() async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (f == null) return;
    final fileLen = await f.length();
    if (fileLen != null && fileLen > 5 * 1024 * 1024) {
      if (mounted) showAppSnack(context, 'Logo file exceeds 5 MB limit', isError: true);
      return;
    }
    try {
      final bytes = await f.readAsBytes();
      await ref.read(apiClientProvider).uploadMultipart(
            '/organizations/logo',
            fields: {},
            fileName: f.name,
            bytes: bytes,
          );
      await ref.read(authProvider.notifier).refreshSession();
      await _load();
      if (mounted) showAppSnack(context, 'Organization logo updated');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _uploadStudentLogo() async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (f == null) return;
    final fileLen = await f.length();
    if (fileLen != null && fileLen > 5 * 1024 * 1024) {
      if (mounted) showAppSnack(context, 'Logo file exceeds 5 MB limit', isError: true);
      return;
    }
    try {
      final bytes = await f.readAsBytes();
      await ref.read(apiClientProvider).uploadMultipart(
            '/organizations/student-logo',
            fields: {},
            fileName: f.name,
            bytes: bytes,
          );
      await ref.read(authProvider.notifier).refreshSession();
      await _load();
      if (mounted) showAppSnack(context, 'Student app logo updated');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _resetStudentLogo() async {
    try {
      await ref.read(apiClientProvider).delete('/organizations/student-logo');
      await ref.read(authProvider.notifier).refreshSession();
      await _load();
      if (mounted) showAppSnack(context, 'Student app logo reset to default');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _createOrgDialog() async {
    final name = TextEditingController();
    final code = TextEditingController();
    final crmTitle = TextEditingController();
    final studentAppName = TextEditingController(text: 'EDU-CSM');
    final adminEmail = TextEditingController();
    final adminPass = TextEditingController(text: 'Pass@1234');
    String type = 'college';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Create School / College Organization'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Official Institution Name')),
                const SizedBox(height: 10),
                TextField(controller: code, decoration: const InputDecoration(labelText: 'Short Code (e.g., UCER)')),
                const SizedBox(height: 10),
                TextField(controller: crmTitle, decoration: const InputDecoration(labelText: 'White-Label CRM Title (e.g., UCER CRM)')),
                const SizedBox(height: 10),
                TextField(controller: studentAppName, decoration: const InputDecoration(labelText: 'Student App Name (default: EDU-CSM)')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Institution Type'),
                  items: const [
                    DropdownMenuItem(value: 'school', child: Text('School (Classes & Sections)')),
                    DropdownMenuItem(value: 'college', child: Text('College (Courses & Semesters)')),
                    DropdownMenuItem(value: 'both', child: Text('Combined School & College')),
                  ],
                  onChanged: (v) => setS(() => type = v ?? type),
                ),
                const SizedBox(height: 10),
                TextField(controller: adminEmail, decoration: const InputDecoration(labelText: 'Org Admin Email (optional)')),
                const SizedBox(height: 10),
                TextField(controller: adminPass, decoration: const InputDecoration(labelText: 'Initial Admin Password')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).post('/organizations', data: {
                    'name': name.text.trim(),
                    'code': code.text.trim(),
                    'crmTitle': crmTitle.text.trim(),
                    if (studentAppName.text.trim().isNotEmpty) 'studentAppName': studentAppName.text.trim(),
                    'institutionType': type,
                    if (adminEmail.text.trim().isNotEmpty) 'adminEmail': adminEmail.text.trim(),
                    if (adminEmail.text.trim().isNotEmpty) 'adminPassword': adminPass.text,
                  });
                  await ref.read(authProvider.notifier).refreshSession();
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, 'Organization created');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    code.dispose();
    crmTitle.dispose();
    studentAppName.dispose();
    adminEmail.dispose();
    adminPass.dispose();
  }

  Future<void> _addBranchDialog() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    bool isMain = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Add Campus / Branch'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Branch Name *')),
                const SizedBox(height: 10),
                TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Branch Code * (e.g., MAIN-2)')),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Phone (optional)')),
                const SizedBox(height: 10),
                TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Email (optional)')),
                const SizedBox(height: 10),
                TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'Address (optional)')),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Set as Main Campus'),
                  value: isMain,
                  onChanged: (v) => setS(() => isMain = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).post('/organizations/branches', data: {
                    'name': nameCtrl.text.trim(),
                    'code': codeCtrl.text.trim(),
                    'isMain': isMain,
                    if (phoneCtrl.text.trim().isNotEmpty) 'phone': phoneCtrl.text.trim(),
                    if (emailCtrl.text.trim().isNotEmpty) 'email': emailCtrl.text.trim(),
                    if (addrCtrl.text.trim().isNotEmpty) 'address': addrCtrl.text.trim(),
                  });
                  await ref.read(authProvider.notifier).refreshSession();
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, 'Branch added');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Save Branch'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    codeCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    addrCtrl.dispose();
  }

  Future<void> _addSessionDialog() async {
    final yr = DateTime.now().year;
    final nameCtrl = TextEditingController(text: '$yr-${yr + 1}');
    final startCtrl = TextEditingController(text: '$yr-04-01');
    final endCtrl = TextEditingController(text: '${yr + 1}-03-31');
    bool isActive = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Add Academic Session'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Session Name * (e.g., 2026-2027)')),
                const SizedBox(height: 10),
                TextField(controller: startCtrl, decoration: const InputDecoration(labelText: 'Start Date (YYYY-MM-DD) *')),
                const SizedBox(height: 10),
                TextField(controller: endCtrl, decoration: const InputDecoration(labelText: 'End Date (YYYY-MM-DD) *')),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Set as Active Session'),
                  value: isActive,
                  onChanged: (v) => setS(() => isActive = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).post('/organizations/sessions', data: {
                    'name': nameCtrl.text.trim(),
                    'startDate': startCtrl.text.trim(),
                    'endDate': endCtrl.text.trim(),
                    'isActive': isActive,
                  });
                  await ref.read(authProvider.notifier).refreshSession();
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, 'Academic session created');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Save Session'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
  }

  Future<void> _activateSession(Map<String, dynamic> session) async {
    try {
      await ref.read(apiClientProvider).patch('/organizations/sessions/${session['id']}/activate');
      await ref.read(authProvider.notifier).refreshSession();
      await _load();
      if (mounted) showAppSnack(context, '${session['name']} is now active');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _toggleOrgStatus(Map<String, dynamic> org) async {
    final currentStatus = org['status']?.toString() ?? 'active';
    final nextStatus = currentStatus == 'active' ? 'suspended' : 'active';
    try {
      await ref.read(apiClientProvider).patch('/organizations/${org['id']}', data: {
        'status': nextStatus,
      });
      await ref.read(authProvider.notifier).refreshSession();
      await _load();
      if (mounted) {
        showAppSnack(
          context,
          nextStatus == 'suspended'
              ? '${org['crmTitle']} suspended (staff logins blocked)'
              : '${org['crmTitle']} reactivated',
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteOrgDialog(Map<String, dynamic> org) async {
    final code = org['code']?.toString() ?? '';
    final confirmCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final matches = confirmCtrl.text.trim().toUpperCase() == code.toUpperCase();
          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: Text('Delete Organization — $code?'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'This will permanently delete "${org['name']}" ($code) along with ALL its staff logins, '
                    'students, guardians, uploaded documents, fee invoices, receipts, attendance, and payroll history.',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  const Text('Tip: If you only want to stop customer access while retaining records, use "Suspend" instead.'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtrl,
                    onChanged: (_) => setS(() {}),
                    decoration: InputDecoration(
                      labelText: 'Type "$code" to confirm permanent deletion',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.onSurface, foregroundColor: Theme.of(context).colorScheme.surface),
                onPressed: matches ? () => Navigator.pop(ctx, true) : null,
                child: const Text('Delete Permanently'),
              ),
            ],
          );
        },
      ),
    );
    confirmCtrl.dispose();
    if (confirmed != true || !mounted) return;

    final deletedId = '${org['id']}';
    final wasCurrent = deletedId == ref.read(authProvider).activeOrg?.id;
    try {
      await ref.read(apiClientProvider).delete('/organizations/$deletedId');
      if (wasCurrent) {
        final remaining = _orgs.where((o) => '${o['id']}' != deletedId).toList();
        if (remaining.isNotEmpty) {
          await ref.read(authProvider.notifier).switchOrganization('${remaining.first['id']}');
        }
      } else {
        await ref.read(authProvider.notifier).refreshSession();
      }
      await _load();
      if (mounted) showAppSnack(context, '${org['crmTitle']} permanently deleted');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load();
    });
    final user = ref.watch(authProvider).user;
    return NestedScrollView(
      headerSliverBuilder: (_, _) => [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: 'Organizations & Branding',
                subtitle: 'White-label institution identity, branches & academic sessions',
                actions: [
                  if (user?.isSuperAdmin == true)
                    FilledButton.icon(
                      onPressed: _createOrgDialog,
                      icon: const Icon(Icons.add_business),
                      label: const Text('New School / College'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: const [
                  Tab(text: 'Branding & Profile'),
                  Tab(text: 'Organizations'),
                  Tab(text: 'Branches & Sessions'),
                  Tab(text: 'WhatsApp & Payments'),
                ],
              ),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabs,
              children: [
                if (ref.watch(authProvider).activeOrg == null)
                  Center(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const EmptyState(
                              icon: Icons.business_outlined,
                              message: 'No organization selected. Create your first school or college first.',
                            ),
                            if (user?.isSuperAdmin == true) ...[
                              const SizedBox(height: 8),
                              FilledButton.icon(
                                onPressed: _createOrgDialog,
                                icon: const Icon(Icons.add_business),
                                label: const Text('New School / College'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SingleChildScrollView(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 620),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 14,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  BrandLogoAvatar(networkLogoUrl: ref.watch(authProvider).activeOrg?.logoUrl, size: 56),
                                  OutlinedButton.icon(
                                    onPressed: _uploadLogo,
                                    icon: const Icon(Icons.image_outlined),
                                    label: const Text('Upload Custom Institution Logo'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              TextField(controller: _orgNameCtrl, decoration: const InputDecoration(labelText: 'Official Institution Name')),
                              const SizedBox(height: 12),
                              TextField(controller: _crmTitleCtrl, decoration: const InputDecoration(labelText: 'White-Label CRM Display Name (e.g., UCER CRM)')),
                              const SizedBox(height: 16),
                              const Divider(),
                              const SizedBox(height: 12),
                              Text(
                                'Student Application Branding (EDU-CSM)',
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Customize the Student App display name while keeping the default Elvyntra logo, or upload a custom student app logo.',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                              const SizedBox(height: 12),
                              Builder(
                                builder: (context) {
                                  final customStudentLogo = ref.watch(authProvider).activeOrg?.studentAppLogoUrl;
                                  final resolvedLogo = customStudentLogo != null && customStudentLogo.isNotEmpty
                                      ? AppConfig.resolveUrl(customStudentLogo)
                                      : '';
                                  return Wrap(
                                    spacing: 12,
                                    runSpacing: 10,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: resolvedLogo.isNotEmpty
                                            ? Image.network(
                                                resolvedLogo,
                                                width: 48,
                                                height: 48,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) => Image.asset(
                                                  'assets/branding/app_icon.png',
                                                  width: 48,
                                                  height: 48,
                                                  fit: BoxFit.cover,
                                                ),
                                              )
                                            : Image.asset(
                                                'assets/branding/app_icon.png',
                                                width: 48,
                                                height: 48,
                                                fit: BoxFit.cover,
                                              ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: _uploadStudentLogo,
                                        icon: const Icon(Icons.image_outlined),
                                        label: const Text('Change Student App Logo'),
                                      ),
                                      if (resolvedLogo.isNotEmpty)
                                        TextButton.icon(
                                          onPressed: _resetStudentLogo,
                                          icon: const Icon(Icons.restart_alt_rounded, size: 18),
                                          label: const Text('Use Default Logo'),
                                        ),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _studentAppNameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Student App Name',
                                  hintText: 'EDU-CSM',
                                ),
                              ),
                              const SizedBox(height: 12),
                              ResponsiveFormRow(
                                minRowWidth: 360,
                                children: [
                                  TextField(controller: _shortNameCtrl, decoration: const InputDecoration(labelText: 'Short Name')),
                                  TextField(controller: _primaryHexCtrl, decoration: const InputDecoration(labelText: 'Primary Color (#RRGGBB)')),
                                ],
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<String>(
                                initialValue: _instType,
                                isExpanded: true,
                                decoration: const InputDecoration(labelText: 'Institution Mode'),
                                items: const [
                                  DropdownMenuItem(value: 'school', child: Text('School (Classes & Sections)')),
                                  DropdownMenuItem(value: 'college', child: Text('College (Courses & Semesters)')),
                                  DropdownMenuItem(value: 'both', child: Text('School & College Combined')),
                                ],
                                onChanged: (v) => setState(() => _instType = v ?? _instType),
                              ),
                              const SizedBox(height: 12),
                              TextField(controller: _footerCtrl, decoration: const InputDecoration(labelText: 'PDF Receipt / Payslip Footer')),
                              const SizedBox(height: 8),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Display "Powered by Elvyntra" attribution'),
                                value: _showVendor,
                                onChanged: (v) => setState(() => _showVendor = v),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(onPressed: _saveBranding, icon: const Icon(Icons.save), label: const Text('Save Branding & Settings')),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_orgs.isEmpty)
                  Center(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const EmptyState(
                              icon: Icons.business_outlined,
                              message: 'No customer organizations added yet.',
                            ),
                            if (user?.isSuperAdmin == true) ...[
                              const SizedBox(height: 8),
                              FilledButton.icon(
                                onPressed: _createOrgDialog,
                                icon: const Icon(Icons.add_business),
                                label: const Text('New School / College'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  ListView.separated(
                  itemCount: _orgs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final o = _orgs[i];
                    final isCurrent = o['id'] == ref.watch(authProvider).activeOrg?.id;
                    final status = o['status']?.toString() ?? 'active';
                    final isSuspended = status == 'suspended';
                    return ResponsiveEntityCard(
                      leading: BrandLogoAvatar(networkLogoUrl: o['logoUrl']?.toString()),
                      title: Text('${o['crmTitle']} (${o['code']})'),
                      subtitle: Text('${o['name']} • Mode: ${o['institutionType']}'),
                      trailingWidgets: [
                        StatusBadge(status),
                        if (user?.isSuperAdmin == true) ...[
                          if (!isCurrent)
                            OutlinedButton(
                              onPressed: () => ref.read(authProvider.notifier).switchOrganization('${o['id']}'),
                              child: const Text('Switch'),
                            ),
                          OutlinedButton(
                            onPressed: () => _toggleOrgStatus(o),
                            child: Text(isSuspended ? 'Activate' : 'Suspend'),
                          ),
                          IconButton(
                            tooltip: 'Delete Organization Account',
                            icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                            onPressed: () => _deleteOrgDialog(o),
                          ),
                        ],
                      ],
                    );
                  },
                ),
                ListView(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Branches / Campuses', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        if (user?.isSuperAdmin == true && ref.watch(authProvider).activeOrg != null)
                          OutlinedButton.icon(
                            onPressed: _addBranchDialog,
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('Add Branch'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_branches.isEmpty)
                      const EmptyState(icon: Icons.apartment_outlined, message: 'No branches yet. Create an organization first.')
                    else
                      ..._branches.map((b) => ResponsiveEntityCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            title: Text('${b['name']} (${b['code']})'),
                            subtitle: Text('${b['address'] ?? '-'} • ${b['phone'] ?? ''}'),
                            trailingWidgets: [
                              if (b['is_main'] == 1) const StatusBadge('active'),
                              if (b['geofence_enabled'] == 1)
                                StatusBadge('GPS ${b['geofence_radius_meters'] ?? 150}m'),
                              OutlinedButton.icon(
                                onPressed: () => openBranchGeofenceDialog(
                                  context: context,
                                  ref: ref,
                                  branch: b,
                                  onSaved: _load,
                                ),
                                icon: const Icon(Icons.location_on_outlined, size: 16),
                                label: const Text('Geofence'),
                              ),
                              if (user?.isSuperAdmin == true && _branches.length > 1)
                                IconButton(
                                  tooltip: 'Delete Branch',
                                  icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                                  onPressed: () async {
                                    final ok = await confirmDeleteDialog(
                                      context,
                                      title: 'Delete Branch?',
                                      message: 'Permanently delete "${b['name']} (${b['code']})"?',
                                    );
                                    if (!ok || !context.mounted) return;
                                    try {
                                      await ref.read(apiClientProvider).delete('/organizations/branches/${b['id']}');
                                      await ref.read(authProvider.notifier).refreshSession();
                                      await _load();
                                      if (context.mounted) showAppSnack(context, 'Branch deleted');
                                    } catch (e) {
                                      if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                                    }
                                  },
                                ),
                            ],
                          )),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Academic Sessions', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        if (user?.isSuperAdmin == true && ref.watch(authProvider).activeOrg != null)
                          OutlinedButton.icon(
                            onPressed: _addSessionDialog,
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('New Session'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_sessions.isEmpty)
                      const EmptyState(icon: Icons.calendar_month_outlined, message: 'No academic sessions yet.')
                    else
                      ..._sessions.map((s) => ResponsiveEntityCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            title: Text('${s['name']}'),
                            subtitle: Text('${s['start_date']} to ${s['end_date']}'),
                            trailingWidgets: [
                              s['is_active'] == 1 ? const StatusBadge('active') : const StatusBadge('pending'),
                              if (user?.isSuperAdmin == true && s['is_active'] != 1) ...[
                                OutlinedButton(
                                  onPressed: () => _activateSession(s),
                                  child: const Text('Activate'),
                                ),
                                IconButton(
                                  tooltip: 'Delete Session',
                                  icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                                  onPressed: () async {
                                    final ok = await confirmDeleteDialog(
                                      context,
                                      title: 'Delete Academic Session?',
                                      message: 'Permanently delete session "${s['name']}"?',
                                    );
                                    if (!ok || !context.mounted) return;
                                    try {
                                      await ref.read(apiClientProvider).delete('/organizations/sessions/${s['id']}');
                                      await ref.read(authProvider.notifier).refreshSession();
                                      await _load();
                                      if (context.mounted) showAppSnack(context, 'Academic session deleted');
                                    } catch (e) {
                                      if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                                    }
                                  },
                                ),
                              ],
                            ],
                          )),
                  ],
                ),
                const OrgIntegrationsTab(),
              ],
            ),
    );
  }
}
