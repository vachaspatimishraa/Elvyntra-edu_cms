import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/date_time_picker_fields.dart';
import '../../shared/widgets/document_manager_widget.dart';
import '../../shared/widgets/pdf_generators.dart';
import '../../shared/widgets/ui_kit.dart';

class EmployeesScreen extends ConsumerStatefulWidget {
  const EmployeesScreen({super.key});

  @override
  ConsumerState<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends ConsumerState<EmployeesScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _employees = [];
  int _page = 1;
  int _total = 0;
  int _totalPages = 1;
  final _searchCtrl = TextEditingController();
  String? _filterDept;
  String? _filterType;
  String? _filterStatus;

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

  Future<void> _load({int? page}) async {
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
        if (_filterDept != null) 'department': _filterDept,
        if (_filterType != null) 'employeeType': _filterType,
      };
      final res = await ref.read(apiClientProvider).get('/employees', query: query);
      if (mounted) {
        setState(() {
          _employees = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _total = (res['total'] as int?) ?? _employees.length;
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

  List<Map<String, dynamic>> _filteredEmployees() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _employees.where((e) {
      if (_filterDept != null && '${e['department']}' != _filterDept) return false;
      if (_filterType != null && '${e['employee_type']}' != _filterType) return false;
      if (_filterStatus != null && '${e['employment_status']}' != _filterStatus) return false;
      if (q.isEmpty) return true;
      final hay = '${e['first_name']} ${e['last_name']} ${e['employee_code']} ${e['department']} ${e['designation']} ${e['phone'] ?? ''}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<bool> _openEmployeeFormDialog({Map<String, dynamic>? existing, Map<String, dynamic>? salary}) async {
    final isEdit = existing != null;
    final first = TextEditingController(text: existing?['first_name']?.toString() ?? '');
    final last = TextEditingController(text: existing?['last_name']?.toString() ?? '');
    final code = TextEditingController(text: existing?['employee_code']?.toString() ?? '');
    final email = TextEditingController(text: existing?['email']?.toString() ?? '');
    final phone = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final dob = TextEditingController(text: existing?['dob']?.toString() ?? '');
    final address = TextEditingController(text: existing?['address']?.toString() ?? '');
    final dept = TextEditingController(text: existing?['department']?.toString() ?? '');
    final desig = TextEditingController(text: existing?['designation']?.toString() ?? '');
    final joiningDate = TextEditingController(
      text: existing?['joining_date']?.toString() ?? DateTime.now().toIso8601String().substring(0, 10),
    );
    final qualification = TextEditingController(text: existing?['qualification']?.toString() ?? '');
    final specialization = TextEditingController(text: existing?['specialization']?.toString() ?? '');
    final bankName = TextEditingController(text: existing?['bank_name']?.toString() ?? '');
    final accountNo = TextEditingController(text: existing?['account_number_masked']?.toString() ?? '');
    final ifsc = TextEditingController(text: existing?['ifsc_or_routing']?.toString() ?? '');
    final taxId = TextEditingController(text: existing?['tax_id']?.toString() ?? '');

    final basic = TextEditingController(
      text: '${salary?['basic_salary'] ?? existing?['basic_salary'] ?? 35000}',
    );
    final hra = TextEditingController(
      text: '${salary?['hra'] ?? existing?['hra'] ?? 0}',
    );
    final allowances = TextEditingController(
      text: '${salary?['allowances'] ?? existing?['allowances'] ?? 0}',
    );

    String empType = existing?['employee_type']?.toString() ?? 'teaching';
    if (!['teaching', 'non_teaching'].contains(empType)) empType = 'teaching';
    String empStatus = existing?['employment_status']?.toString() ?? 'active';
    if (!['active', 'on_leave', 'resigned', 'terminated'].contains(empStatus)) empStatus = 'active';
    String gender = existing?['gender']?.toString() ?? 'Male';
    if (!['Male', 'Female', 'Other'].contains(gender)) gender = 'Male';

    bool saved = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text(isEdit ? 'Edit Employee — ${existing['employee_code']}' : 'Add Employee / Staff'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 580,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Personal & Contact Details', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                ResponsiveFormRow(
                  children: [
                    TextField(controller: first, decoration: const InputDecoration(labelText: 'First Name *')),
                    TextField(controller: last, decoration: const InputDecoration(labelText: 'Last Name *')),
                    TextField(
                      controller: code,
                      decoration: const InputDecoration(labelText: 'Employee Code', hintText: 'Auto if empty'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  children: [
                    TextField(controller: phone, decoration: const InputDecoration(labelText: 'Phone *')),
                    TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
                  ],
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  children: [
                    DatePickerField(
                      controller: dob,
                      labelText: 'Date of Birth',
                      firstDate: DateTime(1945),
                      lastDate: DateTime.now(),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: gender,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Gender'),
                      items: const [
                        DropdownMenuItem(value: 'Male', child: Text('Male')),
                        DropdownMenuItem(value: 'Female', child: Text('Female')),
                        DropdownMenuItem(value: 'Other', child: Text('Other')),
                      ],
                      onChanged: (v) => setS(() => gender = v ?? gender),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: address, maxLines: 2, decoration: const InputDecoration(labelText: 'Address')),
                const SizedBox(height: 14),
                Text('Role, Department & Qualification', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                ResponsiveFormRow(
                  children: [
                    TextField(controller: dept, decoration: const InputDecoration(labelText: 'Department *')),
                    TextField(controller: desig, decoration: const InputDecoration(labelText: 'Designation *')),
                  ],
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: empType,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Staff Category'),
                      items: const [
                        DropdownMenuItem(value: 'teaching', child: Text('Teaching / Faculty')),
                        DropdownMenuItem(value: 'non_teaching', child: Text('Non-Teaching / Admin')),
                      ],
                      onChanged: (v) => setS(() => empType = v ?? empType),
                    ),
                    DatePickerField(
                      controller: joiningDate,
                      labelText: 'Joining Date *',
                      allowClear: false,
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: empStatus,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(value: 'active', child: Text('Active')),
                        DropdownMenuItem(value: 'on_leave', child: Text('On Leave')),
                        DropdownMenuItem(value: 'resigned', child: Text('Resigned')),
                        DropdownMenuItem(value: 'terminated', child: Text('Terminated')),
                      ],
                      onChanged: (v) => setS(() => empStatus = v ?? empStatus),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  children: [
                    TextField(controller: qualification, decoration: const InputDecoration(labelText: 'Qualification (e.g. M.Tech, B.Ed)')),
                    TextField(controller: specialization, decoration: const InputDecoration(labelText: 'Specialization / Subject')),
                  ],
                ),
                const SizedBox(height: 14),
                Text('Bank, Tax & Salary Structure', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                ResponsiveFormRow(
                  children: [
                    TextField(controller: bankName, decoration: const InputDecoration(labelText: 'Bank Name')),
                    TextField(controller: accountNo, decoration: const InputDecoration(labelText: 'Account No. (Masked)')),
                  ],
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  children: [
                    TextField(controller: ifsc, decoration: const InputDecoration(labelText: 'IFSC / Routing Code')),
                    TextField(controller: taxId, decoration: const InputDecoration(labelText: 'PAN / Tax ID')),
                  ],
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  children: [
                    TextField(
                      controller: basic,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Basic Salary (INR)'),
                    ),
                    TextField(
                      controller: hra,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'HRA (INR)'),
                    ),
                    TextField(
                      controller: allowances,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Allowances (INR)'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (first.text.trim().isEmpty ||
                    last.text.trim().isEmpty ||
                    phone.text.trim().length < 6 ||
                    dept.text.trim().length < 2 ||
                    desig.text.trim().length < 2) {
                  showAppSnack(context, 'Enter valid Name, Phone, Department, and Designation', isError: true);
                  return;
                }
                final payload = <String, dynamic>{
                  'firstName': first.text.trim(),
                  'lastName': last.text.trim(),
                  if (code.text.trim().isNotEmpty) 'employeeCode': code.text.trim(),
                  'phone': phone.text.trim(),
                  'email': email.text.trim(),
                  'dob': dob.text.trim(),
                  'gender': gender,
                  'address': address.text.trim(),
                  'department': dept.text.trim(),
                  'designation': desig.text.trim(),
                  'employeeType': empType,
                  'employmentStatus': empStatus,
                  'joiningDate': joiningDate.text.trim(),
                  'qualification': qualification.text.trim(),
                  'specialization': specialization.text.trim(),
                  'bankName': bankName.text.trim(),
                  'accountNumberMasked': accountNo.text.trim(),
                  'ifscOrRouting': ifsc.text.trim(),
                  'taxId': taxId.text.trim(),
                  'basicSalary': num.tryParse(basic.text.trim()) ?? 0,
                  'hra': num.tryParse(hra.text.trim()) ?? 0,
                  'allowances': num.tryParse(allowances.text.trim()) ?? 0,
                };
                try {
                  final api = ref.read(apiClientProvider);
                  if (isEdit) {
                    await api.patch('/employees/${existing['id']}', data: payload);
                  } else {
                    await api.post('/employees', data: payload);
                  }
                  saved = true;
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, isEdit ? 'Employee updated' : 'Employee created');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: Text(isEdit ? 'Save Changes' : 'Save Employee'),
            ),
          ],
        ),
      ),
    );
    return saved;
  }

  Future<bool> _updateEmployeeStatus(Map<String, dynamic> emp, String newStatus) async {
    if ('${emp['employment_status']}' == newStatus) return false;
    try {
      await ref.read(apiClientProvider).patch('/employees/${emp['id']}', data: {'employmentStatus': newStatus});
      await _load();
      if (mounted) {
        showAppSnack(context, 'Status updated to ${newStatus.replaceAll('_', ' ').toUpperCase()}');
      }
      return true;
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
      return false;
    }
  }

  Widget _buildStatusChip(Map<String, dynamic> emp, bool canManage, {VoidCallback? onUpdated}) {
    final status = '${emp['employment_status']}';
    if (!canManage) return StatusBadge(status);
    return PopupMenuButton<String>(
      tooltip: 'Change Employment Status',
      initialValue: status,
      onSelected: (val) async {
        final ok = await _updateEmployeeStatus(emp, val);
        if (ok) onUpdated?.call();
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'active', child: Text('Active')),
        PopupMenuItem(value: 'on_leave', child: Text('On Leave')),
        PopupMenuItem(value: 'resigned', child: Text('Resigned')),
        PopupMenuItem(value: 'terminated', child: Text('Terminated')),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusBadge(status),
          const SizedBox(width: 2),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
  }

  Future<bool> _confirmAndDeleteEmployee(Map<String, dynamic> emp) async {
    final fullName = '${emp['first_name'] ?? ''} ${emp['last_name'] ?? ''}'.trim();
    final code = emp['employee_code']?.toString() ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: const Text('Delete Employee?'),
        content: Text(
          'Are you sure you want to permanently delete $fullName${code.isNotEmpty ? ' ($code)' : ''}? '
          'This will also remove their documents, salary setup, attendance, and leave records.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.onSurface, foregroundColor: Theme.of(context).colorScheme.surface),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    try {
      await ref.read(apiClientProvider).delete('/employees/${emp['id']}');
      await _load();
      if (mounted) showAppSnack(context, 'Employee deleted');
      return true;
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
      return false;
    }
  }

  Future<void> _openEmployeeDetail(String employeeId) async {
    late Map<String, dynamic> res;
    try {
      res = await ref.read(apiClientProvider).get('/employees/$employeeId');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
      return;
    }
    if (!mounted) return;
    final auth = ref.read(authProvider);
    final canManage = auth.user?.canManageEmployees == true;
    final canViewSalary = auth.user?.canViewPayroll == true;
    final emp = res['employee'] as Map<String, dynamic>;
    final salary = res['salaryStructure'] as Map<String, dynamic>?;
    final attendance = ((res['attendance'] as List?) ?? []).cast<Map<String, dynamic>>();
    final leaves = ((res['leaves'] as List?) ?? []).cast<Map<String, dynamic>>();
    final payslips = ((res['payslips'] as List?) ?? []).cast<Map<String, dynamic>>();

    bool reopenAfterEdit = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialogShell(
        maxWidth: 860,
        maxHeight: 700,
        child: DefaultTabController(
          length: 4,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const CircleAvatar(radius: 20, child: Icon(Icons.badge_outlined)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${emp['first_name']} ${emp['last_name']}',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                              Text(
                                '${emp['employee_code']} • ${emp['designation']} (${emp['department']})',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildStatusChip(
                          emp,
                          canManage,
                          onUpdated: () {
                            if (ctx.mounted) {
                              reopenAfterEdit = true;
                              Navigator.pop(ctx);
                            }
                          },
                        ),
                        if (canManage) ...[
                          OutlinedButton.icon(
                            onPressed: () async {
                              final changed = await _openEmployeeFormDialog(existing: emp, salary: salary);
                              if (changed && ctx.mounted) {
                                reopenAfterEdit = true;
                                Navigator.pop(ctx);
                              }
                            },
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: const Text('Edit'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                            onPressed: () async {
                              final deleted = await _confirmAndDeleteEmployee(emp);
                              if (deleted && ctx.mounted) Navigator.pop(ctx);
                            },
                            icon: const Icon(Icons.delete_outline, size: 17),
                            label: const Text('Delete'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Profile & Bank'),
                  Tab(text: 'Documents'),
                  Tab(text: 'Attendance & Leaves'),
                  Tab(text: 'Salary & Payslips'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        ListTile(title: const Text('Email'), subtitle: Text('${emp['email'] ?? '-'}')),
                        ListTile(title: const Text('Phone'), subtitle: Text('${emp['phone'] ?? '-'}')),
                        ListTile(
                          title: const Text('Personal Details'),
                          subtitle: Text('DOB: ${emp['dob'] ?? '-'} • Gender: ${emp['gender'] ?? '-'} • Address: ${emp['address'] ?? '-'}'),
                        ),
                        ListTile(
                          title: const Text('Qualification & Specialization'),
                          subtitle: Text('${emp['qualification'] ?? '-'} • ${emp['specialization'] ?? '-'}'),
                        ),
                        ListTile(
                          title: const Text('Joining Date & Category'),
                          subtitle: Text('Joined: ${emp['joining_date']} • ${emp['employee_type']}'),
                        ),
                        const Divider(),
                        if (canManage || canViewSalary)
                          ListTile(
                            title: const Text('Bank Account & Tax ID'),
                            subtitle: Text(
                              '${emp['bank_name'] ?? '-'} • ${emp['account_number_masked'] ?? '-'} • '
                              'IFSC: ${emp['ifsc_or_routing'] ?? '-'} • Tax/PAN: ${emp['tax_id'] ?? '-'}',
                            ),
                          ),
                      ],
                    ),
                    SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: DocumentManagerWidget(
                        entityType: 'employee',
                        entityId: employeeId,
                        canUpload: auth.user?.canManageEmployeeDocs == true,
                        canVerify: auth.user?.canVerifyEmployeeDocs == true,
                      ),
                    ),
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text('Recent Attendance (${attendance.length})', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        if (attendance.isEmpty)
                          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No attendance records yet.'))
                        else
                          ...attendance.map((a) => ResponsiveEntityCard(
                                margin: const EdgeInsets.only(bottom: 6),
                                title: Text('${a['attendance_date']}'),
                                subtitle: Text('In: ${a['check_in_time'] ?? '-'} • Out: ${a['check_out_time'] ?? '-'}'),
                                trailingWidgets: [StatusBadge('${a['status']}')],
                              )),
                        const Divider(),
                        Text('Leave Requests (${leaves.length})', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        if (leaves.isEmpty)
                          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No leave requests yet.'))
                        else
                          ...leaves.map((l) => ResponsiveEntityCard(
                                margin: const EdgeInsets.only(bottom: 6),
                                title: Text('${l['leave_type_name']} (${l['days_count']} days)'),
                                subtitle: Text('${l['start_date']} to ${l['end_date']} • ${l['reason'] ?? ''}'),
                                trailingWidgets: [StatusBadge('${l['status']}')],
                              )),
                      ],
                    ),
                    !canViewSalary
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: EmptyState(
                                icon: Icons.lock_outline,
                                message: 'Salary structures and payslips require Payroll view permission.',
                              ),
                            ),
                          )
                        : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (salary != null)
                          Card(
                            child: ListTile(
                              title: const Text('Configured Salary Structure'),
                              subtitle: Text(
                                  'Basic: ${formatCurrency(salary['basic_salary'] as num?)} • HRA: ${formatCurrency(salary['hra'] as num?)} • Allowances: ${formatCurrency(salary['allowances'] as num?)}'),
                            ),
                          ),
                        const SizedBox(height: 12),
                        Text('Generated Payslips (${payslips.length})', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        if (payslips.isEmpty)
                          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No payslips generated yet.'))
                        else
                          ...payslips.map((p) => ResponsiveEntityCard(
                                margin: const EdgeInsets.only(bottom: 8),
                                title: Text('Month ${p['month']}/${p['year']}'),
                                subtitle: Text('Gross: ${formatCurrency(p['gross_pay'] as num?)} • LOP: ${p['lop_days']} days'),
                                trailingWidgets: [
                                  Text(formatCurrency(p['net_pay'] as num?), style: const TextStyle(fontWeight: FontWeight.w700)),
                                  OutlinedButton.icon(
                                    onPressed: () => PdfGenerators.printPayslip(
                                      brand: auth.pdfHeader,
                                      month: (p['month'] as num).toInt(),
                                      year: (p['year'] as num).toInt(),
                                      item: {
                                        ...p,
                                        'employee_name': '${emp['first_name']} ${emp['last_name']}',
                                        'employee_code': emp['employee_code'],
                                        'department': emp['department'],
                                        'designation': emp['designation'],
                                      },
                                    ),
                                    icon: const Icon(Icons.picture_as_pdf, size: 15),
                                    label: const Text('PDF'),
                                  ),
                                ],
                              )),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await _load();
    if (reopenAfterEdit && mounted) {
      await _openEmployeeDetail(employeeId);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load(page: 1);
    });
    final canManage = ref.watch(authProvider).user?.canManageEmployees == true;
    final filtered = _filteredEmployees();
    final departments = _employees.map((e) => '${e['department']}').toSet().toList()..sort();
    final teachingCount = _employees.where((e) => e['employee_type'] == 'teaching').length;
    final nonTeachingCount = _employees.where((e) => e['employee_type'] == 'non_teaching').length;
    final verifiedDocsTotal = _employees.fold<int>(0, (sum, e) => sum + ((e['verified_docs_count'] as num?)?.toInt() ?? 0));
    final allDocsTotal = _employees.fold<int>(0, (sum, e) => sum + ((e['total_docs_count'] as num?)?.toInt() ?? 0));

    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  title: 'Employees & Documents',
                  subtitle: 'Staff directory, documents verification, bank/tax details, attendance, leaves & salary setup',
                  actions: [
                    if (canManage)
                      FilledButton.icon(
                        onPressed: () => _openEmployeeFormDialog(),
                        icon: const Icon(Icons.person_add),
                        label: const Text('Add Employee'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!_loading)
                  ResponsiveKpiGrid(
                    minTileWidth: 185,
                    maxColumns: 4,
                    children: [
                      KpiCard(title: 'Total Staff', value: '${_employees.length}', icon: Icons.badge_outlined),
                      KpiCard(title: 'Teaching / Faculty', value: '$teachingCount', icon: Icons.school_outlined, color: const Color(0xFF16A34A)),
                      KpiCard(title: 'Non-Teaching', value: '$nonTeachingCount', icon: Icons.work_outline, color: const Color(0xFF166534)),
                      KpiCard(title: 'Docs Verified', value: '$verifiedDocsTotal / $allDocsTotal', icon: Icons.verified_outlined, color: const Color(0xFF15803D)),
                    ],
                  ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (_, constraints) {
                    final w = constraints.maxWidth;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 250, isSearch: true),
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) => _load(page: 1),
                            decoration: InputDecoration(
                              hintText: 'Search staff name, code, dept...',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _searchCtrl.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        _load(page: 1);
                                      },
                                    )
                                  : null,
                              isDense: true,
                            ),
                          ),
                        ),
                        if (departments.isNotEmpty)
                          SizedBox(
                            width: AppResponsive.filterFieldWidth(w, preferred: 180),
                            child: DropdownButtonFormField<String?>(
                              initialValue: departments.contains(_filterDept) ? _filterDept : null,
                              isExpanded: true,
                              isDense: true,
                              decoration: const InputDecoration(labelText: 'Department'),
                              items: [
                                const DropdownMenuItem<String?>(value: null, child: Text('All')),
                                ...departments.map((d) => DropdownMenuItem<String?>(
                                      value: d,
                                      child: Text(d, overflow: TextOverflow.ellipsis),
                                    )),
                              ],
                              onChanged: (v) => setState(() => _filterDept = v),
                            ),
                          ),
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 180),
                          child: DropdownButtonFormField<String?>(
                            initialValue: _filterType,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Category'),
                            items: const [
                              DropdownMenuItem<String?>(value: null, child: Text('All')),
                              DropdownMenuItem<String?>(value: 'teaching', child: Text('Teaching')),
                              DropdownMenuItem<String?>(value: 'non_teaching', child: Text('Non-Teaching')),
                            ],
                            onChanged: (v) => setState(() => _filterType = v),
                          ),
                        ),
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 165),
                          child: DropdownButtonFormField<String?>(
                            initialValue: _filterStatus,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Status'),
                            items: const [
                              DropdownMenuItem<String?>(value: null, child: Text('All')),
                              DropdownMenuItem<String?>(value: 'active', child: Text('Active')),
                              DropdownMenuItem<String?>(value: 'on_leave', child: Text('On Leave')),
                              DropdownMenuItem<String?>(value: 'resigned', child: Text('Resigned')),
                              DropdownMenuItem<String?>(value: 'terminated', child: Text('Terminated')),
                            ],
                            onChanged: (v) => setState(() => _filterStatus = v),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
          if (_loading)
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
          else if (filtered.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(icon: Icons.badge_outlined, message: 'No employees found.'),
            )
          else
            SliverList.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final e = filtered[i];
                return ResponsiveEntityCard(
                  onTap: () => _openEmployeeDetail('${e['id']}'),
                  leading: CircleAvatar(child: Text(safeInitial(e['first_name'], fallback: 'E'))),
                  title: Text('${e['first_name']} ${e['last_name']} (${e['employee_code']})'),
                  subtitle: Text(
                    '${e['designation']} • ${e['department']}'
                    '${e['total_docs_count'] != null ? ' • Docs: ${e['verified_docs_count']}/${e['total_docs_count']} verified' : ''}'
                    '${e['basic_salary'] != null ? ' • Basic: ${formatCurrency(e['basic_salary'] as num?)}' : ''}',
                  ),
                  trailingWidgets: [
                    StatusBadge('${e['employee_type']}'),
                    _buildStatusChip(e, canManage),
                    if (canManage) ...[
                      IconButton(
                        tooltip: 'Edit Employee',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _openEmployeeFormDialog(existing: e),
                      ),
                      IconButton(
                        tooltip: 'Delete Employee',
                        icon: Icon(Icons.delete_outline, size: 19, color: Theme.of(context).colorScheme.onSurface),
                        onPressed: () => _confirmAndDeleteEmployee(e),
                      ),
                    ],
                    const Icon(Icons.chevron_right),
                  ],
                );
              },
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
