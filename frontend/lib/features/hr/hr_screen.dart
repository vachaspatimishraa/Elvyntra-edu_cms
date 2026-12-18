import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/auth/edu_permissions.dart';
import '../../shared/widgets/date_time_picker_fields.dart';
import '../../shared/widgets/pdf_generators.dart';
import '../../shared/widgets/ui_kit.dart';

class HrScreen extends ConsumerStatefulWidget {
  const HrScreen({super.key});

  @override
  ConsumerState<HrScreen> createState() => _HrScreenState();
}

class _HrScreenState extends ConsumerState<HrScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;
  List<Map<String, dynamic>> _leaves = [];
  List<Map<String, dynamic>> _leaveTypes = [];
  List<Map<String, dynamic>> _leaveBalances = [];
  List<Map<String, dynamic>> _runs = [];
  List<Map<String, dynamic>> _salaryStructures = [];
  List<Map<String, dynamic>> _employees = [];

  final _searchCtrl = TextEditingController();
  String _leaveStatusFilter = 'all';
  int _balanceYear = DateTime.now().year;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final api = ref.read(apiClientProvider);
    final user = ref.read(authProvider).user;
    final canViewLeaves = user?.canViewLeaves == true;
    final canApprove = user?.hasPermission(EduPermissions.leavesApprove) == true;
    final canViewPayroll = user?.canViewPayroll == true;
    final canManageSalary = user?.hasPermission(EduPermissions.payrollSalaryManage) == true;

    try {
      List<Map<String, dynamic>> leaves = [];
      List<Map<String, dynamic>> leaveTypes = [];
      List<Map<String, dynamic>> leaveBalances = [];
      List<Map<String, dynamic>> runs = [];
      List<Map<String, dynamic>> salaries = [];
      List<Map<String, dynamic>> emps = [];

      if (canViewLeaves) {
        final leaveResults = await Future.wait([
          api.get('/hr/leaves'),
          api.get('/hr/leave-types'),
          api.get('/hr/leave-balances', query: {'year': '$_balanceYear'}),
        ]);
        leaves = ((leaveResults[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        leaveTypes = ((leaveResults[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        leaveBalances = ((leaveResults[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      }
      if (canViewPayroll) {
        final runRes = await api.get('/hr/payroll/runs');
        runs = ((runRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      }
      if (canViewPayroll || canManageSalary) {
        final salRes = await api.get('/hr/salary-structures');
        salaries = ((salRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      }
      if (canApprove) {
        final empRes = await api.get('/employees', query: {'limit': 500});
        emps = ((empRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      }

      if (mounted) {
        setState(() {
          _leaves = leaves;
          _leaveTypes = leaveTypes;
          _leaveBalances = leaveBalances;
          _runs = runs;
          _salaryStructures = salaries;
          _employees = emps;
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

  List<Map<String, dynamic>> _filteredLeaves() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _leaves.where((l) {
      if (_leaveStatusFilter != 'all' && '${l['status']}' != _leaveStatusFilter) return false;
      if (q.isEmpty) return true;
      final hay = '${l['employee_name']} ${l['employee_code'] ?? ''} ${l['leave_type_name']} ${l['reason']}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _filteredSalaries() {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return _salaryStructures;
    return _salaryStructures.where((s) {
      final hay = '${s['employee_name']} ${s['employee_code']} ${s['department']} ${s['designation']}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _filteredBalances() {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return _leaveBalances;
    return _leaveBalances.where((b) {
      final hay = '${b['employee_name']} ${b['employee_code']} ${b['department']}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _applyLeaveDialog() async {
    if (_leaveTypes.isEmpty) {
      showAppSnack(context, 'Create a leave type first', isError: true);
      return;
    }
    String ltId = '${_leaveTypes.first['id']}';
    String? empId = _employees.isNotEmpty ? '${_employees.first['id']}' : null;
    final startCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final endCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final daysCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController();

    void recalcDays() {
      final s = DateTime.tryParse(startCtrl.text.trim());
      final e = DateTime.tryParse(endCtrl.text.trim());
      if (s != null && e != null && !e.isBefore(s)) {
        daysCtrl.text = '${e.difference(s).inDays + 1}';
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Submit Leave Request'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_employees.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: empId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Employee'),
                    items: _employees
                        .map((e) => DropdownMenuItem(
                              value: '${e['id']}',
                              child: Text('${e['first_name']} ${e['last_name']} (${e['employee_code']})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) => setS(() => empId = v),
                  ),
                if (_employees.isNotEmpty) const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: ltId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Leave Type'),
                  items: _leaveTypes
                      .map((t) => DropdownMenuItem(
                            value: '${t['id']}',
                            child: Text('${t['name']} (${t['is_paid'] == 1 ? 'Paid' : 'Unpaid'})', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) => setS(() => ltId = v ?? ltId),
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  minRowWidth: 340,
                  children: [
                    DatePickerField(
                      controller: startCtrl,
                      labelText: 'Start Date',
                      allowClear: false,
                      onChanged: (_) => recalcDays(),
                    ),
                    DatePickerField(
                      controller: endCtrl,
                      labelText: 'End Date',
                      allowClear: false,
                      onChanged: (_) => recalcDays(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: daysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Total Days')),
                const SizedBox(height: 10),
                TextField(controller: reasonCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason *')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (reasonCtrl.text.trim().length < 2) {
                  showAppSnack(context, 'Enter a reason (min 2 chars)', isError: true);
                  return;
                }
                try {
                  await ref.read(apiClientProvider).post('/hr/leaves', data: {
                    'employeeId': ?empId,
                    'leaveTypeId': ltId,
                    'startDate': startCtrl.text.trim(),
                    'endDate': endCtrl.text.trim(),
                    'daysCount': num.tryParse(daysCtrl.text.trim()) ?? 1,
                    'reason': reasonCtrl.text.trim(),
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, 'Leave request submitted');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _decisionDialog(Map<String, dynamic> leave, String decision) async {
    final notesCtrl = TextEditingController();
    final isApprove = decision == 'approved';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Text('${isApprove ? 'Approve' : 'Reject'} Leave — ${leave['employee_name']}'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${leave['leave_type_name']} • ${leave['start_date']} to ${leave['end_date']} (${leave['days_count']} days)'),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Review Notes (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: isApprove ? null : FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.onSurface, foregroundColor: Theme.of(context).colorScheme.surface),
            onPressed: () async {
              try {
                await ref.read(apiClientProvider).patch('/hr/leaves/${leave['id']}/decision', data: {
                  'decision': decision,
                  if (notesCtrl.text.trim().isNotEmpty) 'reviewNotes': notesCtrl.text.trim(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                if (mounted) showAppSnack(context, isApprove ? 'Leave approved & attendance synced' : 'Leave rejected');
              } catch (e) {
                if (mounted) showAppSnack(context, e.toString(), isError: true);
              }
            },
            child: Text(isApprove ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
  }

  Future<void> _addLeaveTypeDialog() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final quotaCtrl = TextEditingController(text: '12');
    bool isPaid = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('New Leave Type'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Leave Name *', hintText: 'e.g. Earned Leave')),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  minRowWidth: 300,
                  children: [
                    TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Code *', hintText: 'EL')),
                    TextField(controller: quotaCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Annual Quota (days)')),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Paid Leave'),
                  subtitle: const Text('Unpaid leave triggers payroll LOP deduction'),
                  value: isPaid,
                  onChanged: (v) => setS(() => isPaid = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().length < 2 || codeCtrl.text.trim().isEmpty) {
                  showAppSnack(context, 'Enter valid leave name and code', isError: true);
                  return;
                }
                try {
                  await ref.read(apiClientProvider).post('/hr/leave-types', data: {
                    'name': nameCtrl.text.trim(),
                    'code': codeCtrl.text.trim(),
                    'annualQuota': int.tryParse(quotaCtrl.text.trim()) ?? 0,
                    'isPaid': isPaid,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, 'Leave type created');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editSalaryStructureDialog(Map<String, dynamic> emp) async {
    final basicCtrl = TextEditingController(text: '${emp['basic_salary'] ?? 0}');
    final hraCtrl = TextEditingController(text: '${emp['hra'] ?? 0}');
    final allowCtrl = TextEditingController(text: '${emp['allowances'] ?? 0}');
    final pfCtrl = TextEditingController(text: '${emp['pf_deduction'] ?? 0}');
    final taxCtrl = TextEditingController(text: '${emp['tax_deduction'] ?? 0}');
    final otherCtrl = TextEditingController(text: '${emp['other_deductions'] ?? 0}');
    final effCtrl = TextEditingController(
      text: emp['effective_from']?.toString() ?? DateTime.now().toIso8601String().substring(0, 10),
    );

    num parseNum(TextEditingController c) => num.tryParse(c.text.trim()) ?? 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final gross = parseNum(basicCtrl) + parseNum(hraCtrl) + parseNum(allowCtrl);
          final deductions = parseNum(pfCtrl) + parseNum(taxCtrl) + parseNum(otherCtrl);
          final net = (gross - deductions) < 0 ? 0 : (gross - deductions);

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: Text('Salary Structure — ${emp['employee_name']}'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 500,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${emp['employee_code']} • ${emp['designation']} (${emp['department']})'),
                  const SizedBox(height: 12),
                  Text('Earnings (INR)', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ResponsiveFormRow(
                    children: [
                      TextField(
                        controller: basicCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'Basic Salary'),
                      ),
                      TextField(
                        controller: hraCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'HRA'),
                      ),
                      TextField(
                        controller: allowCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'Allowances'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Statutory & Deductions (INR)', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ResponsiveFormRow(
                    children: [
                      TextField(
                        controller: pfCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'PF Deduction'),
                      ),
                      TextField(
                        controller: taxCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'Tax / TDS'),
                      ),
                      TextField(
                        controller: otherCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'Other Ded.'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DatePickerField(controller: effCtrl, labelText: 'Effective From', allowClear: false),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF22C55E).withValues(alpha: 0.16)
                          : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF22C55E)
                            : const Color(0xFF86EFAC),
                      ),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text('Gross: ${formatCurrency(gross)}  •  Deductions: ${formatCurrency(deductions)}'),
                        Text('Net Base: ${formatCurrency(net)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  try {
                    await ref.read(apiClientProvider).put('/hr/salary-structures/${emp['employee_id']}', data: {
                      'basicSalary': parseNum(basicCtrl),
                      'hra': parseNum(hraCtrl),
                      'allowances': parseNum(allowCtrl),
                      'pfDeduction': parseNum(pfCtrl),
                      'taxDeduction': parseNum(taxCtrl),
                      'otherDeductions': parseNum(otherCtrl),
                      'effectiveFrom': effCtrl.text.trim(),
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _load();
                    if (mounted) showAppSnack(context, 'Salary structure updated');
                  } catch (e) {
                    if (mounted) showAppSnack(context, e.toString(), isError: true);
                  }
                },
                child: const Text('Save Salary'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _runPayrollDialog() async {
    final now = DateTime.now();
    final monthCtrl = TextEditingController(text: '${now.month}');
    final yearCtrl = TextEditingController(text: '${now.year}');
    final workingDaysCtrl = TextEditingController(text: '26');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: const Text('Generate Monthly Payroll Run'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 420,
          child: ResponsiveFormRow(
            minRowWidth: 340,
            children: [
              TextField(controller: monthCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Month (1-12)')),
              TextField(controller: yearCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Year')),
              TextField(controller: workingDaysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Working Days')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(apiClientProvider).post('/hr/payroll/runs', data: {
                  'month': int.parse(monthCtrl.text.trim()),
                  'year': int.parse(yearCtrl.text.trim()),
                  'workingDays': int.tryParse(workingDaysCtrl.text.trim()) ?? 26,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                if (mounted) showAppSnack(context, 'Payroll generated with attendance LOP sync');
              } catch (e) {
                if (mounted) showAppSnack(context, e.toString(), isError: true);
              }
            },
            child: const Text('Generate Payroll'),
          ),
        ],
      ),
    );
  }

  Future<void> _markPaidDialog(Map<String, dynamic> run) async {
    final refCtrl = TextEditingController(text: 'PAY-${run['year']}-${run['month']}');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Text('Mark Payroll Paid — ${run['month']}/${run['year']}'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 380,
          child: TextField(
            controller: refCtrl,
            decoration: const InputDecoration(labelText: 'Batch Payment Reference (optional)'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(apiClientProvider).post('/hr/payroll/runs/${run['id']}/mark-paid', data: {
                  if (refCtrl.text.trim().isNotEmpty) 'paymentRef': refCtrl.text.trim(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                if (mounted) showAppSnack(context, 'Payroll marked as paid');
              } catch (e) {
                if (mounted) showAppSnack(context, e.toString(), isError: true);
              }
            },
            child: const Text('Confirm Paid'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPayslipBreakdown(Map<String, dynamic> run, Map<String, dynamic> item) async {
    final auth = ref.read(authProvider);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Text('Payslip ${run['month']}/${run['year']} — ${item['employee_name']}'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Employee'), subtitle: Text('${item['employee_code']} • ${item['designation'] ?? ''} (${item['department'] ?? ''})')),
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Attendance & LOP'), subtitle: Text('Working: ${item['working_days']}d • Present: ${item['present_days']}d • Paid Leave: ${item['paid_leave_days']}d • LOP: ${item['lop_days']}d')),
              const Divider(),
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Basic + HRA + Allowances'), subtitle: Text('${formatCurrency(item['basic_salary'] as num?)} + ${formatCurrency(item['hra'] as num?)} + ${formatCurrency(item['allowances'] as num?)}')),
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Gross Pay'), trailing: Text(formatCurrency(item['gross_pay'] as num?), style: const TextStyle(fontWeight: FontWeight.w600))),
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Statutory Deductions'), trailing: Text('- ${formatCurrency(item['statutory_deductions'] as num?)}')),
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('LOP Deduction'), trailing: Text('- ${formatCurrency(item['lop_deduction'] as num?)}')),
              const Divider(),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Net Payable Salary', style: TextStyle(fontWeight: FontWeight.w700)),
                trailing: Text(formatCurrency(item['net_pay'] as num?), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          FilledButton.icon(
            onPressed: () => PdfGenerators.printPayslip(
              brand: auth.pdfHeader,
              month: (run['month'] as num).toInt(),
              year: (run['year'] as num).toInt(),
              item: item,
            ),
            icon: const Icon(Icons.download, size: 17),
            label: const Text('Download Payslip PDF'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load();
    });
    final auth = ref.watch(authProvider);
    final user = auth.user;
    final canViewLeaves = user?.canViewLeaves == true;
    final canApplyLeaves = user?.hasPermission(EduPermissions.leavesApply) == true ||
        user?.hasPermission(EduPermissions.leavesApprove) == true;
    final canApproveLeaves = user?.hasPermission(EduPermissions.leavesApprove) == true;
    final canRunPayroll = user?.hasPermission(EduPermissions.payrollRun) == true;
    final canManageSalary = user?.hasPermission(EduPermissions.payrollSalaryManage) == true;
    final canViewPayroll = user?.canViewPayroll == true;

    final filteredLeaves = _filteredLeaves();
    final filteredSalaries = _filteredSalaries();
    final filteredBalances = _filteredBalances();

    final pendingLeavesCount = _leaves.where((l) => l['status'] == 'pending').length;
    final approvedLeavesCount = _leaves.where((l) => l['status'] == 'approved').length;
    final configuredSalaries = _salaryStructures.where((s) => s['is_configured'] == 1).length;
    final latestNet = _runs.isNotEmpty ? (_runs.first['total_net'] as num?) ?? 0 : 0;

    return NestedScrollView(
      headerSliverBuilder: (_, _) => [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: 'Leaves & Monthly Payroll',
                subtitle: 'Leave requests, quota balances, salary structures, LOP calculation & PDF salary payslips',
                actions: [
                  if (canApplyLeaves)
                    OutlinedButton.icon(onPressed: _applyLeaveDialog, icon: const Icon(Icons.event_busy), label: const Text('Apply Leave')),
                  if (canApproveLeaves)
                    OutlinedButton.icon(onPressed: _addLeaveTypeDialog, icon: const Icon(Icons.category_outlined), label: const Text('Leave Type')),
                  if (canRunPayroll)
                    FilledButton.icon(onPressed: _runPayrollDialog, icon: const Icon(Icons.calculate_outlined), label: const Text('Run Monthly Payroll')),
                ],
              ),
              const SizedBox(height: 12),
              if (!_loading)
                ResponsiveKpiGrid(
                  minTileWidth: 185,
                  maxColumns: 4,
                  children: [
                    if (canViewLeaves)
                      KpiCard(title: 'Pending Leaves', value: '$pendingLeavesCount', icon: Icons.pending_actions_outlined, color: const Color(0xFF16A34A)),
                    if (canViewLeaves)
                      KpiCard(title: 'Approved Leaves', value: '$approvedLeavesCount', icon: Icons.event_available_outlined, color: const Color(0xFF15803D)),
                    if (canViewPayroll || canManageSalary)
                      KpiCard(title: 'Salary Structures', value: '$configuredSalaries / ${_salaryStructures.length}', icon: Icons.payments_outlined),
                    if (canViewPayroll)
                      KpiCard(title: 'Latest Payroll Net', value: formatCurrency(latestNet), icon: Icons.account_balance_wallet_outlined, color: const Color(0xFF166534)),
                  ],
                ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (_, constraints) => SizedBox(
                  width: AppResponsive.filterFieldWidth(constraints.maxWidth, preferred: 340, isSearch: true),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search employee, leave type, reason...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      isDense: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Leave Requests (${filteredLeaves.length})'),
                  Tab(text: 'Payroll Runs (${_runs.length})'),
                  Tab(text: 'Salary Structures (${filteredSalaries.length})'),
                  Tab(text: 'Leave Balances & Types (${_leaveTypes.length})'),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabs,
              children: [
                // Tab 1: Leave Requests
                !canViewLeaves
                    ? const EmptyState(icon: Icons.lock_outline, message: 'Leave management requires leaves.view or leaves.apply permission.')
                    : ListView(
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: ['all', 'pending', 'approved', 'rejected', 'cancelled'].map((st) {
                        return ChoiceChip(
                          label: Text(st.toUpperCase()),
                          selected: _leaveStatusFilter == st,
                          onSelected: (_) => setState(() => _leaveStatusFilter = st),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    if (filteredLeaves.isEmpty)
                      const EmptyState(icon: Icons.event_available, message: 'No leave requests match this filter.')
                    else
                      ...filteredLeaves.map((l) {
                        final status = '${l['status']}';
                        final reviewNotes = l['review_notes']?.toString() ?? '';
                        return ResponsiveEntityCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          title: Text('${l['employee_name']} • ${l['leave_type_name']} (${l['days_count']}d)'),
                          subtitle: Text(
                            '${l['start_date']} to ${l['end_date']} • ${l['is_paid'] == 1 ? 'Paid' : 'Unpaid (LOP)'}\n'
                            'Reason: ${l['reason']}'
                            '${reviewNotes.isNotEmpty ? ' • Review: $reviewNotes' : ''}',
                          ),
                          trailingWidgets: [
                            StatusBadge(status),
                            if (status == 'pending')
                              IconButton(
                                tooltip: 'Cancel Request',
                                icon: const Icon(Icons.undo, size: 19),
                                onPressed: () async {
                                  await ref.read(apiClientProvider).patch('/hr/leaves/${l['id']}/cancel');
                                  await _load();
                                  if (context.mounted) showAppSnack(context, 'Leave request cancelled');
                                },
                              ),
                            if (canApproveLeaves && status == 'pending') ...[
                              IconButton(
                                tooltip: 'Approve',
                                icon: const Icon(Icons.check_circle_outline, color: Color(0xFF15803D)),
                                onPressed: () => _decisionDialog(l, 'approved'),
                              ),
                              IconButton(
                                tooltip: 'Reject',
                                icon: Icon(Icons.cancel_outlined, color: Theme.of(context).colorScheme.onSurface),
                                onPressed: () => _decisionDialog(l, 'rejected'),
                              ),
                            ],
                          ],
                        );
                      }),
                  ],
                ),
                // Tab 2: Payroll Runs & Payslips
                !canViewPayroll
                    ? const EmptyState(icon: Icons.lock_outline, message: 'Payroll access requires payroll.view or payroll.run permission.')
                    : _runs.isEmpty
                        ? const EmptyState(icon: Icons.account_balance_wallet_outlined, message: 'No payroll runs generated yet.')
                        : ListView.builder(
                            itemCount: _runs.length,
                            itemBuilder: (_, i) {
                              final r = _runs[i];
                              final items = ((r['items'] as List?) ?? []).cast<Map<String, dynamic>>();
                              return Card(
                                margin: const EdgeInsets.only(bottom: 12),
                                child: ExpansionTile(
                                  title: Text('Payroll ${r['month']}/${r['year']} • Net: ${formatCurrency(r['total_net'] as num?)} (${items.length} staff)'),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Gross: ${formatCurrency(r['total_gross'] as num?)} • Deductions: ${formatCurrency(r['total_deductions'] as num?)}'),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          StatusBadge('${r['status']}'),
                                          if (canRunPayroll && r['status'] != 'paid') ...[
                                            FilledButton.tonal(
                                              onPressed: () => _markPaidDialog(r),
                                              child: const Text('Mark Paid'),
                                            ),
                                            IconButton(
                                              tooltip: 'Delete Unpaid Payroll Run',
                                              icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                                              onPressed: () async {
                                                final ok = await confirmDeleteDialog(
                                                  context,
                                                  title: 'Delete Payroll Run?',
                                                  message: 'Permanently delete unpaid payroll run for "${r['month_label']}"?',
                                                );
                                                if (!ok || !context.mounted) return;
                                                try {
                                                  await ref.read(apiClientProvider).delete('/hr/payroll/runs/${r['id']}');
                                                  await _load();
                                                  if (context.mounted) showAppSnack(context, 'Payroll run deleted');
                                                } catch (e) {
                                                  if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                                                }
                                              },
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                  children: items
                                      .map((item) => ResponsiveEntityCard(
                                            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                                            onTap: () => _showPayslipBreakdown(r, item),
                                            title: Text('${item['employee_name']} (${item['employee_code']})'),
                                            subtitle: Text(
                                              'Present: ${item['present_days']}d • Paid Leave: ${item['paid_leave_days']}d • '
                                              'LOP: ${item['lop_days']}d (-${formatCurrency(item['lop_deduction'] as num?)}) • '
                                              'Stat. Ded: -${formatCurrency(item['statutory_deductions'] as num?)}',
                                            ),
                                            trailingWidgets: [
                                              Text(formatCurrency(item['net_pay'] as num?), style: const TextStyle(fontWeight: FontWeight.w700)),
                                              OutlinedButton.icon(
                                                onPressed: () => PdfGenerators.printPayslip(
                                                  brand: auth.pdfHeader,
                                                  month: (r['month'] as num).toInt(),
                                                  year: (r['year'] as num).toInt(),
                                                  item: item,
                                                ),
                                                icon: const Icon(Icons.picture_as_pdf, size: 16),
                                                label: const Text('Payslip'),
                                              ),
                                            ],
                                          ))
                                      .toList(),
                                ),
                              );
                            },
                          ),
                // Tab 3: Salary Structures
                !(canViewPayroll || canManageSalary)
                    ? const EmptyState(icon: Icons.lock_outline, message: 'Salary structures require payroll access.')
                    : filteredSalaries.isEmpty
                        ? const EmptyState(icon: Icons.payments_outlined, message: 'No active employees found.')
                        : ListView.separated(
                            itemCount: filteredSalaries.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final s = filteredSalaries[i];
                              final isConfigured = s['is_configured'] == 1;
                              final gross = ((s['basic_salary'] as num?) ?? 0) + ((s['hra'] as num?) ?? 0) + ((s['allowances'] as num?) ?? 0);
                              final ded = ((s['pf_deduction'] as num?) ?? 0) + ((s['tax_deduction'] as num?) ?? 0) + ((s['other_deductions'] as num?) ?? 0);
                              final net = (gross - ded) < 0 ? 0 : (gross - ded);
                              return ResponsiveEntityCard(
                                onTap: canManageSalary ? () => _editSalaryStructureDialog(s) : null,
                                title: Text('${s['employee_name']} (${s['employee_code']})'),
                                subtitle: Text(
                                  '${s['designation']} • ${s['department']}\n'
                                  'Basic: ${formatCurrency(s['basic_salary'] as num?)} • HRA: ${formatCurrency(s['hra'] as num?)} • Allow: ${formatCurrency(s['allowances'] as num?)} | '
                                  'PF+Tax+Other: ${formatCurrency(ded)}',
                                ),
                                trailingWidgets: [
                                  if (!isConfigured)
                                    const StatusBadge('unconfigured')
                                  else
                                    Text('Net ${formatCurrency(net)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  if (canManageSalary)
                                    OutlinedButton.icon(
                                      onPressed: () => _editSalaryStructureDialog(s),
                                      icon: const Icon(Icons.edit_outlined, size: 16),
                                      label: Text(isConfigured ? 'Edit' : 'Configure'),
                                    ),
                                ],
                              );
                            },
                          ),
                // Tab 4: Leave Balances & Leave Types
                !canViewLeaves
                    ? const EmptyState(icon: Icons.lock_outline, message: 'Leave balances require leaves.view or leaves.apply permission.')
                    : ListView(
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Text('Configured Leave Types', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        SizedBox(
                          width: 120,
                          child: DropdownButtonFormField<int>(
                            initialValue: _balanceYear,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Year'),
                            items: [2025, 2026, 2027, 2028].map((y) => DropdownMenuItem(value: y, child: Text('$y'))).toList(),
                            onChanged: (v) async {
                              if (v == null) return;
                              setState(() => _balanceYear = v);
                              await _load();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _leaveTypes.map((lt) {
                        return Chip(
                          label: Text('${lt['name']} (${lt['code']}) • ${lt['annual_quota']}d • ${lt['is_paid'] == 1 ? 'Paid' : 'Unpaid'}'),
                          onDeleted: canApproveLeaves
                              ? () async {
                                  await ref.read(apiClientProvider).delete('/hr/leave-types/${lt['id']}');
                                  await _load();
                                }
                              : null,
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text('Employee Leave Balances ($_balanceYear)', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    if (filteredBalances.isEmpty)
                      const EmptyState(icon: Icons.event_note_outlined, message: 'No leave balance records found.')
                    else
                      ...filteredBalances.map((emp) {
                        final bals = ((emp['balances'] as List?) ?? []).cast<Map<String, dynamic>>();
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${emp['employee_name']} (${emp['employee_code']}) — ${emp['department']}',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: bals
                                      .map((b) => Chip(
                                            label: Text('${b['code']}: ${b['remaining_days']} / ${b['allocated_days']} left'),
                                          ))
                                      .toList(),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ],
            ),
    );
  }
}
