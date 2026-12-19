import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/date_time_picker_fields.dart';
import '../../shared/widgets/pdf_generators.dart';
import '../../shared/widgets/ui_kit.dart';

class FeesScreen extends ConsumerStatefulWidget {
  const FeesScreen({super.key});

  @override
  ConsumerState<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends ConsumerState<FeesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _defaulters = [];
  List<Map<String, dynamic>> _structures = [];
  List<Map<String, dynamic>> _heads = [];
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _cohorts = [];

  final _searchCtrl = TextEditingController();
  String _invoiceStatusFilter = 'all';
  String _paymentModeFilter = 'all';
  String? _filterProgramId;
  String? _filterCohortId;

  int _stuPage = 1;
  int _stuTotal = 0;
  int _stuTotalPages = 1;
  int _invPage = 1;
  int _invTotal = 0;
  int _invTotalPages = 1;
  int _payPage = 1;
  int _payTotal = 0;
  int _payTotalPages = 1;
  int _defPage = 1;
  int _defTotal = 0;
  int _defTotalPages = 1;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({
    bool resetPages = false,
    int? stuPage,
    int? invPage,
    int? payPage,
    int? defPage,
  }) async {
    if (resetPages) {
      _stuPage = 1;
      _invPage = 1;
      _payPage = 1;
      _defPage = 1;
    } else {
      if (stuPage != null) _stuPage = stuPage;
      if (invPage != null) _invPage = invPage;
      if (payPage != null) _payPage = payPage;
      if (defPage != null) _defPage = defPage;
    }
    setState(() => _loading = true);
    final api = ref.read(apiClientProvider);
    final qText = _searchCtrl.text.trim();
    try {
      final invQuery = <String, dynamic>{
        'page': _invPage,
        'limit': 100,
        if (_invoiceStatusFilter != 'all') 'status': _invoiceStatusFilter,
      };
      final stuQuery = <String, dynamic>{
        'page': _stuPage,
        'limit': 100,
        if (qText.isNotEmpty) 'search': qText,
        'programId': ?_filterProgramId,
        'cohortId': ?_filterCohortId,
      };
      final res = await Future.wait([
        api.get('/fees/summary'),
        api.get('/fees/invoices', query: invQuery),
        api.get('/fees/payments', query: {'page': _payPage, 'limit': 100}),
        api.get('/fees/defaulters', query: {'page': _defPage, 'limit': 100}),
        api.get('/fees/structures'),
        api.get('/fees/heads'),
        api.get('/students', query: stuQuery),
        api.get('/academics/programs'),
        api.get('/academics/cohorts'),
      ]);
      if (mounted) {
        setState(() {
          _summary = res[0];
          _invoices = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _invTotal = (res[1]['total'] as int?) ?? _invoices.length;
          _invTotalPages = (res[1]['totalPages'] as int?) ?? 1;
          _payments = ((res[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _payTotal = (res[2]['total'] as int?) ?? _payments.length;
          _payTotalPages = (res[2]['totalPages'] as int?) ?? 1;
          _defaulters = ((res[3]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _defTotal = (res[3]['total'] as int?) ?? _defaulters.length;
          _defTotalPages = (res[3]['totalPages'] as int?) ?? 1;
          _structures = ((res[4]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _heads = ((res[5]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _students = ((res[6]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _stuTotal = (res[6]['total'] as int?) ?? _students.length;
          _stuTotalPages = (res[6]['totalPages'] as int?) ?? 1;
          _programs = ((res[7]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _cohorts = ((res[8]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  bool _matchesAcademicFilter(Map<String, dynamic> row) {
    if (_filterProgramId != null && '${row['program_id']}' != _filterProgramId) {
      return false;
    }
    if (_filterCohortId != null && '${row['cohort_id']}' != _filterCohortId) {
      return false;
    }
    return true;
  }

  List<Map<String, dynamic>> _filteredStudents() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _students.where((s) {
      if (!_matchesAcademicFilter(s)) return false;
      if (q.isEmpty) return true;
      final hay = '${s['first_name']} ${s['last_name']} ${s['admission_no']} ${s['roll_no'] ?? ''} ${s['phone'] ?? ''} ${s['program_name'] ?? ''} ${s['cohort_name'] ?? ''}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _filteredInvoices() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _invoices.where((inv) {
      if (!_matchesAcademicFilter(inv)) return false;
      if (_invoiceStatusFilter != 'all' && '${inv['status']}' != _invoiceStatusFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = '${inv['invoice_no']} ${inv['student_name']} ${inv['admission_no']} ${inv['title']}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _filteredPayments() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _payments.where((p) {
      if (!_matchesAcademicFilter(p)) return false;
      if (_paymentModeFilter != 'all' && '${p['payment_mode']}' != _paymentModeFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = '${p['receipt_no']} ${p['invoice_no']} ${p['student_name']} ${p['admission_no']} ${p['transaction_ref'] ?? ''}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _filteredDefaulters() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _defaulters.where((d) {
      if (!_matchesAcademicFilter(d)) return false;
      if (q.isEmpty) return true;
      final hay = '${d['invoice_no']} ${d['student_name']} ${d['admission_no']} ${d['student_phone'] ?? ''}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<bool> _collectPaymentDialog(Map<String, dynamic> inv) async {
    final balance = (inv['balance_amount'] as num?) ?? 0;
    final amtCtrl = TextEditingController(text: '$balance');
    final refCtrl = TextEditingController();
    final remarksCtrl = TextEditingController();
    String mode = 'upi';
    bool collected = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text('Collect Payment — ${inv['invoice_no']}'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${inv['student_name']} • Balance: ${formatCurrency(balance)}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                TextField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Amount (INR) *'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: mode,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Payment Mode'),
                  items: ['cash', 'upi', 'bank_transfer', 'card', 'cheque']
                      .map((m) => DropdownMenuItem(value: m, child: Text(m.replaceAll('_', ' ').toUpperCase())))
                      .toList(),
                  onChanged: (v) => setS(() => mode = v ?? mode),
                ),
                const SizedBox(height: 10),
                TextField(controller: refCtrl, decoration: const InputDecoration(labelText: 'Transaction / Cheque Ref (optional)')),
                const SizedBox(height: 10),
                TextField(controller: remarksCtrl, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final amt = num.tryParse(amtCtrl.text.trim()) ?? 0;
                if (amt <= 0) {
                  showAppSnack(context, 'Enter a valid amount', isError: true);
                  return;
                }
                try {
                  final payRes = await ref.read(apiClientProvider).post('/fees/payments', data: {
                    'invoiceId': inv['id'],
                    'amount': amt,
                    'paymentMode': mode,
                    if (refCtrl.text.trim().isNotEmpty) 'transactionRef': refCtrl.text.trim(),
                    if (remarksCtrl.text.trim().isNotEmpty) 'remarks': remarksCtrl.text.trim(),
                  });
                  collected = true;
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) {
                    showAppSnack(context, 'Payment recorded: ${payRes['payment']['receipt_no']}');
                  }
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Record Payment'),
            ),
          ],
        ),
      ),
    );
    return collected;
  }

  Future<void> _createInvoiceDialog({String? initialStudentId}) async {
    if (_students.isEmpty) {
      showAppSnack(context, 'Add a student first before creating an invoice', isError: true);
      return;
    }
    String studentId = initialStudentId ?? '${_students.first['id']}';
    if (!_students.any((s) => '${s['id']}' == studentId)) {
      studentId = '${_students.first['id']}';
    }
    String? structureId;
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final discountCtrl = TextEditingController(text: '0');
    final reasonCtrl = TextEditingController();
    final dueCtrl = TextEditingController(
      text: DateTime.now().add(const Duration(days: 14)).toIso8601String().substring(0, 10),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Create Student Invoice'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: studentId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Student *'),
                  items: _students
                      .map((s) => DropdownMenuItem(
                            value: '${s['id']}',
                            child: Text('${s['first_name']} ${s['last_name']} (${s['admission_no']})', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) => setS(() => studentId = v ?? studentId),
                ),
                const SizedBox(height: 10),
                if (_structures.isNotEmpty)
                  DropdownButtonFormField<String?>(
                    initialValue: structureId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Fee Structure Template (optional)'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Custom Invoice')),
                      ..._structures.map((st) => DropdownMenuItem<String?>(
                            value: '${st['id']}',
                            child: Text('${st['name']} (${formatCurrency(st['total_amount'] as num?)})', overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) => setS(() {
                      structureId = v;
                      if (v != null) {
                        final st = _structures.firstWhere((e) => '${e['id']}' == v);
                        titleCtrl.text = '${st['name']}';
                        amountCtrl.text = '${st['total_amount']}';
                      }
                    }),
                  ),
                if (_structures.isNotEmpty) const SizedBox(height: 10),
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Invoice Title *', hintText: 'e.g. Term 1 Tuition Fee')),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  minRowWidth: 340,
                  children: [
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Total Amount (INR) *'),
                    ),
                    DatePickerField(controller: dueCtrl, labelText: 'Due Date', allowClear: false),
                  ],
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  minRowWidth: 360,
                  flexes: const [1, 2],
                  children: [
                    TextField(
                      controller: discountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Discount (INR)'),
                    ),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(labelText: 'Discount / Scholarship Reason'),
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
                final amt = num.tryParse(amountCtrl.text.trim()) ?? 0;
                final disc = num.tryParse(discountCtrl.text.trim()) ?? 0;
                if (titleCtrl.text.trim().length < 2 || amt <= 0) {
                  showAppSnack(context, 'Enter valid invoice title and positive amount', isError: true);
                  return;
                }
                try {
                  await ref.read(apiClientProvider).post('/fees/invoices', data: {
                    'studentId': studentId,
                    'structureId': ?structureId,
                    'title': titleCtrl.text.trim(),
                    'dueDate': dueCtrl.text.trim(),
                    'totalAmount': amt,
                    if (disc > 0) 'discountAmount': disc,
                    if (reasonCtrl.text.trim().isNotEmpty) 'discountReason': reasonCtrl.text.trim(),
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, 'Invoice created');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Create Invoice'),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _adjustInvoiceDialog(Map<String, dynamic> inv) async {
    final discCtrl = TextEditingController(text: '${inv['discount_amount'] ?? 0}');
    final reasonCtrl = TextEditingController(text: inv['discount_reason']?.toString() ?? '');
    final fineCtrl = TextEditingController(text: '${inv['fine_amount'] ?? 0}');
    final dueCtrl = TextEditingController(text: '${inv['due_date'] ?? ''}');
    bool updated = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Text('Adjust Invoice — ${inv['invoice_no']}'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ResponsiveFormRow(
                minRowWidth: 320,
                children: [
                  TextField(
                    controller: discCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Discount (INR)'),
                  ),
                  TextField(
                    controller: fineCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Late Fine (INR)'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Discount / Adjustment Reason')),
              const SizedBox(height: 10),
              DatePickerField(controller: dueCtrl, labelText: 'Due Date', allowClear: false),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final disc = num.tryParse(discCtrl.text.trim()) ?? 0;
              final fine = num.tryParse(fineCtrl.text.trim()) ?? 0;
              try {
                await ref.read(apiClientProvider).patch('/fees/invoices/${inv['id']}', data: {
                  'discountAmount': disc,
                  'fineAmount': fine,
                  if (reasonCtrl.text.trim().isNotEmpty) 'discountReason': reasonCtrl.text.trim(),
                  if (dueCtrl.text.trim().isNotEmpty) 'dueDate': dueCtrl.text.trim(),
                });
                updated = true;
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                if (mounted) showAppSnack(context, 'Invoice updated');
              } catch (e) {
                if (mounted) showAppSnack(context, e.toString(), isError: true);
              }
            },
            child: const Text('Save Adjustment'),
          ),
        ],
      ),
    );
    return updated;
  }

  Future<void> _openInvoiceDetail(String invoiceId) async {
    try {
      final user = ref.read(authProvider).user;
      final canManageInv = user?.canManageInvoices == true;
      final canCollect = user?.canCollectFees == true;
      final res = await ref.read(apiClientProvider).get('/fees/invoices/$invoiceId');
      if (!mounted) return;
      final inv = res['item'] as Map<String, dynamic>;
      final items = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      final payments = ((res['payments'] as List?) ?? []).cast<Map<String, dynamic>>();
      final bal = (inv['balance_amount'] as num?) ?? 0;
      final paid = (inv['paid_amount'] as num?) ?? 0;
      final isWaived = inv['status'] == 'waived';

      bool reopen = false;

      await showDialog<void>(
        context: context,
        builder: (ctx) => ResponsiveDialogShell(
          maxWidth: 700,
          maxHeight: 620,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.receipt_long_outlined),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${inv['invoice_no']} — ${inv['title']}',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                              Text(
                                '${inv['student_name']} (${inv['admission_no']}) • ${inv['program_name'] ?? '-'} • ${inv['cohort_name'] ?? '-'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    StatusBadge('${inv['status']}'),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _miniStat('Gross Total', formatCurrency(inv['total_amount'] as num?)),
                        _miniStat('Discount', '- ${formatCurrency(inv['discount_amount'] as num?)}'),
                        _miniStat('Late Fine', '+ ${formatCurrency(inv['fine_amount'] as num?)}'),
                        _miniStat('Paid', formatCurrency(paid)),
                        _miniStat('Balance Due', formatCurrency(bal), highlight: bal > 0 && !isWaived),
                        _miniStat('Due Date', '${inv['due_date']}'),
                      ],
                    ),
                    if (inv['discount_reason'] != null && inv['discount_reason'].toString().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('Adjustment Note: ${inv['discount_reason']}', style: Theme.of(context).textTheme.bodySmall),
                    ],
                    const SizedBox(height: 16),
                    Text('Fee Breakdown', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    if (items.isEmpty)
                      ListTile(dense: true, title: Text('${inv['title']}'), trailing: Text(formatCurrency(inv['total_amount'] as num?)))
                    else
                      ...items.map((it) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${it['label']}'),
                            trailing: Text(formatCurrency(it['amount'] as num?), style: const TextStyle(fontWeight: FontWeight.w600)),
                          )),
                    const Divider(),
                    Text('Recorded Payments (${payments.length})', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    if (payments.isEmpty)
                      const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No payments recorded yet.'))
                    else
                      ...payments.map((p) => ResponsiveEntityCard(
                            margin: const EdgeInsets.only(bottom: 6),
                            title: Text('${p['receipt_no']} • ${formatCurrency(p['amount'] as num?)}'),
                            subtitle: Text('${p['payment_mode'].toString().toUpperCase()} • ${p['paid_at'].toString().split('T').first} ${p['transaction_ref'] != null ? '• Ref: ${p['transaction_ref']}' : ''}'),
                            trailingWidgets: [
                              OutlinedButton.icon(
                                onPressed: () => _printReceipt('${p['id']}'),
                                icon: const Icon(Icons.picture_as_pdf, size: 15),
                                label: const Text('PDF'),
                              ),
                            ],
                          )),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      if (canManageInv && !isWaived)
                        OutlinedButton.icon(
                          onPressed: () async {
                            final changed = await _adjustInvoiceDialog(inv);
                            if (changed && ctx.mounted) {
                              reopen = true;
                              Navigator.pop(ctx);
                            }
                          },
                          icon: const Icon(Icons.tune, size: 17),
                          label: const Text('Discount / Fine'),
                        ),
                      if (canManageInv && paid == 0 && !isWaived)
                        OutlinedButton.icon(
                          onPressed: () async {
                            try {
                              await ref.read(apiClientProvider).patch('/fees/invoices/${inv['id']}', data: {'waive': true});
                              reopen = true;
                              if (ctx.mounted) Navigator.pop(ctx);
                              await _load();
                              if (mounted) showAppSnack(context, 'Invoice waived');
                            } catch (e) {
                              if (mounted) showAppSnack(context, e.toString(), isError: true);
                            }
                          },
                          icon: const Icon(Icons.block, size: 17),
                          label: const Text('Waive'),
                        ),
                      if (canManageInv && paid == 0)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                          onPressed: () async {
                            try {
                              await ref.read(apiClientProvider).delete('/fees/invoices/${inv['id']}');
                              if (ctx.mounted) Navigator.pop(ctx);
                              await _load();
                              if (mounted) showAppSnack(context, 'Invoice deleted');
                            } catch (e) {
                              if (mounted) showAppSnack(context, e.toString(), isError: true);
                            }
                          },
                          icon: const Icon(Icons.delete_outline, size: 17),
                          label: const Text('Delete'),
                        ),
                      if (canCollect && bal > 0 && !isWaived)
                        FilledButton.icon(
                          onPressed: () async {
                            final ok = await _collectPaymentDialog(inv);
                            if (ok && ctx.mounted) {
                              reopen = true;
                              Navigator.pop(ctx);
                            }
                          },
                          icon: const Icon(Icons.payments_outlined, size: 17),
                          label: Text('Collect ${formatCurrency(bal)}'),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (reopen && mounted) {
        await _openInvoiceDetail(invoiceId);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Widget _miniStat(String label, String value, {bool highlight = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: highlight
            ? (isDark ? const Color(0xFFEF4444).withValues(alpha: 0.18) : const Color(0xFFFEF2F2))
            : Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          Text(value,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: highlight ? Theme.of(context).colorScheme.onSurface : null,
              )),
        ],
      ),
    );
  }

  Future<void> _openReceiptPreview(String paymentId) async {
    try {
      final res = await ref.read(apiClientProvider).get('/fees/payments/$paymentId/receipt');
      if (!mounted) return;
      final r = res['receipt'] as Map<String, dynamic>;
      final total = (r['total_amount'] as num?) ?? 0;
      final disc = (r['discount_amount'] as num?) ?? 0;
      final fine = (r['fine_amount'] as num?) ?? 0;
      final paid = (r['paid_amount'] as num?) ?? 0;
      final balance = total - disc + fine - paid;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text('Receipt ${r['receipt_no']}'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Student'), subtitle: Text('${r['student_name']} (${r['admission_no']})')),
                ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Program & Batch'), subtitle: Text('${r['program_name'] ?? '-'} • ${r['cohort_name'] ?? '-'}')),
                ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Invoice'), subtitle: Text('${r['invoice_no']} — ${r['invoice_title']}')),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Amount Paid'),
                  subtitle: Text('${formatCurrency(r['amount'] as num?)} via ${r['payment_mode'].toString().toUpperCase()}'),
                ),
                if (r['transaction_ref'] != null && r['transaction_ref'].toString().isNotEmpty)
                  ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Transaction Ref'), subtitle: Text('${r['transaction_ref']}')),
                if (r['remarks'] != null && r['remarks'].toString().isNotEmpty)
                  ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Remarks'), subtitle: Text('${r['remarks']}')),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remaining Invoice Balance'),
                  subtitle: Text(formatCurrency(balance < 0 ? 0 : balance)),
                ),
                ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Collected By'), subtitle: Text('${r['collected_by_name'] ?? '-'}')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            OutlinedButton.icon(
              onPressed: () => _printReceipt(paymentId, usePrintDialog: true),
              icon: const Icon(Icons.print_outlined, size: 17),
              label: const Text('Print'),
            ),
            FilledButton.icon(
              onPressed: () => _printReceipt(paymentId),
              icon: const Icon(Icons.download, size: 17),
              label: const Text('Download PDF'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _printReceipt(String paymentId, {bool usePrintDialog = false}) async {
    try {
      final res = await ref.read(apiClientProvider).get('/fees/payments/$paymentId/receipt');
      final auth = ref.read(authProvider);
      await PdfGenerators.printFeeReceipt(
        brand: auth.pdfHeader,
        receipt: res['receipt'] as Map<String, dynamic>,
        usePrintDialog: usePrintDialog,
      );
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _addFeeHeadDialog() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: const Text('New Fee Head'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Fee Head Name *', hintText: 'e.g. Tuition Fee, Lab Fee')),
              const SizedBox(height: 10),
              TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Code *', hintText: 'e.g. TUI, LAB')),
              const SizedBox(height: 10),
              TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Description (optional)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().length < 2 || codeCtrl.text.trim().length < 2) {
                showAppSnack(context, 'Enter valid name and code', isError: true);
                return;
              }
              try {
                await ref.read(apiClientProvider).post('/fees/heads', data: {
                  'name': nameCtrl.text.trim(),
                  'code': codeCtrl.text.trim(),
                  if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                if (mounted) showAppSnack(context, 'Fee head created');
              } catch (e) {
                if (mounted) showAppSnack(context, e.toString(), isError: true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _addStructureDialog() async {
    final sessions = ref.read(authProvider).sessions;
    if (sessions.isEmpty || _programs.isEmpty || _heads.isEmpty) {
      showAppSnack(context, 'Need at least one Session, Program/Class, and Fee Head', isError: true);
      return;
    }
    String sessionId = '${sessions.first['id']}';
    String programId = '${_programs.first['id']}';
    String? cohortId;
    String frequency = 'semester';
    final nameCtrl = TextEditingController();
    final Map<String, TextEditingController> headAmts = {
      for (final h in _heads) '${h['id']}': TextEditingController(text: '0'),
    };

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final matchingCohorts = _cohorts.where((c) => '${c['program_id']}' == programId).toList();
          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('New Fee Structure'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 500,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Structure Name *', hintText: 'e.g. BCA Sem 1 Fee Plan')),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: sessionId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Academic Session'),
                        items: sessions
                            .map((s) => DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}', overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: (v) => setS(() => sessionId = v ?? sessionId),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: frequency,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Frequency'),
                        items: ['one_time', 'monthly', 'quarterly', 'semester', 'annual']
                            .map((f) => DropdownMenuItem(value: f, child: Text(f.replaceAll('_', ' ').toUpperCase())))
                            .toList(),
                        onChanged: (v) => setS(() => frequency = v ?? frequency),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: programId,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: ref.read(authProvider).vocab.programLabel),
                        items: _programs
                            .map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}', overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: (v) => setS(() {
                          programId = v ?? programId;
                          cohortId = null;
                        }),
                      ),
                      DropdownButtonFormField<String?>(
                        initialValue: cohortId,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: '${ref.read(authProvider).vocab.cohortLabel} (optional)'),
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('All')),
                          ...matchingCohorts.map((c) => DropdownMenuItem<String?>(
                                value: '${c['id']}',
                                child: Text('${c['name']}', overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (v) => setS(() => cohortId = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Fee Heads & Amounts (INR)', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ..._heads.map((h) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(flex: 2, child: Text('${h['name']} (${h['code']})')),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: headAmts['${h['id']}'],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Amount', isDense: true),
                              ),
                            ),
                          ],
                        ),
                      )),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final items = <Map<String, dynamic>>[];
                  for (final entry in headAmts.entries) {
                    final amt = num.tryParse(entry.value.text.trim()) ?? 0;
                    if (amt > 0) {
                      items.add({'feeHeadId': entry.key, 'amount': amt});
                    }
                  }
                  if (nameCtrl.text.trim().length < 2 || items.isEmpty) {
                    showAppSnack(context, 'Enter a name and at least one fee head amount > 0', isError: true);
                    return;
                  }
                  try {
                    await ref.read(apiClientProvider).post('/fees/structures', data: {
                      'sessionId': sessionId,
                      'programId': programId,
                      'cohortId': ?cohortId,
                      'name': nameCtrl.text.trim(),
                      'frequency': frequency,
                      'items': items,
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _load();
                    if (mounted) showAppSnack(context, 'Fee structure created');
                  } catch (e) {
                    if (mounted) showAppSnack(context, e.toString(), isError: true);
                  }
                },
                child: const Text('Save Structure'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openStudentFeeLedger(Map<String, dynamic> student) async {
    final user = ref.read(authProvider).user;
    final canManageInv = user?.canManageInvoices == true;
    final canCollect = user?.canCollectFees == true;
    final stuId = '${student['id']}';
    final stuInvoices = _invoices.where((i) => '${i['student_id']}' == stuId).toList();
    final stuPayments = _payments.where((p) => '${p['student_id']}' == stuId).toList();
    final balance = (student['pending_fee_balance'] as num?) ?? 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialogShell(
        maxWidth: 720,
        maxHeight: 620,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(child: Text(safeInitial(student['first_name'], fallback: 'S'))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${student['first_name']} ${student['last_name']} (${student['admission_no']})',
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            Text(
                              '${student['program_name'] ?? '-'} • ${student['cohort_name'] ?? '-'}'
                              '${student['academic_year'] != null && student['academic_year'].toString().isNotEmpty ? ' • ${student['academic_year']}' : ''}'
                              '${student['semester'] != null && student['semester'].toString().isNotEmpty ? ' • ${student['semester']}' : ''}',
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
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        balance > 0 ? 'Due ${formatCurrency(balance)}' : 'Settled',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: balance > 0 ? Theme.of(context).colorScheme.onSurface : const Color(0xFF15803D),
                        ),
                      ),
                      if (canManageInv)
                        FilledButton.icon(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _createInvoiceDialog(initialStudentId: stuId);
                          },
                          icon: const Icon(Icons.add, size: 17),
                          label: const Text('New Invoice'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('Invoices (${stuInvoices.length})', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (stuInvoices.isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No invoices assigned yet.'))
                  else
                    ...stuInvoices.map((inv) {
                      final bal = (inv['balance_amount'] as num?) ?? 0;
                      return ResponsiveEntityCard(
                        margin: const EdgeInsets.only(bottom: 8),
                        onTap: () {
                          Navigator.pop(ctx);
                          _openInvoiceDetail('${inv['id']}');
                        },
                        title: Text('${inv['invoice_no']} — ${inv['title']}'),
                        subtitle: Text('Total: ${formatCurrency(inv['total_amount'] as num?)} • Paid: ${formatCurrency(inv['paid_amount'] as num?)} • Due: ${inv['due_date']}'),
                        trailingWidgets: [
                          StatusBadge('${inv['status']}'),
                          if (canCollect && bal > 0 && inv['status'] != 'waived')
                            FilledButton.tonal(
                              onPressed: () async {
                                Navigator.pop(ctx);
                                await _collectPaymentDialog(inv);
                              },
                              child: Text('Pay ${formatCurrency(bal)}'),
                            ),
                        ],
                      );
                    }),
                  const SizedBox(height: 14),
                  Text('Receipts (${stuPayments.length})', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (stuPayments.isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No payments recorded yet.'))
                  else
                    ...stuPayments.map((p) => ResponsiveEntityCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          onTap: () => _openReceiptPreview('${p['id']}'),
                          title: Text('${p['receipt_no']} • ${formatCurrency(p['amount'] as num?)}'),
                          subtitle: Text('${p['invoice_no']} • ${p['payment_mode'].toString().toUpperCase()} • ${p['paid_at'].toString().split('T').first}'),
                          trailingWidgets: [
                            OutlinedButton.icon(
                              onPressed: () => _printReceipt('${p['id']}'),
                              icon: const Icon(Icons.picture_as_pdf, size: 15),
                              label: const Text('PDF'),
                            ),
                          ],
                        )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load(resetPages: true);
    });
    final auth = ref.watch(authProvider);
    final user = auth.user;
    final canManageInv = user?.canManageInvoices == true;
    final canCollect = user?.canCollectFees == true;
    final canManageStruct = user?.canManageFeeStructures == true;
    final canRemind = user?.canSendFeeReminders == true;
    final students = _filteredStudents();
    final invoices = _filteredInvoices();
    final payments = _filteredPayments();
    final defaulters = _filteredDefaulters();
    final cohortFilterOptions = _filterProgramId == null
        ? _cohorts
        : _cohorts.where((c) => '${c['program_id']}' == _filterProgramId).toList();

    return NestedScrollView(
      headerSliverBuilder: (_, _) => [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: 'Fees, Invoices & Receipts',
                subtitle: 'Billing, discounts & fines, partial/full collection, defaulters, fee structures & PDF receipts',
                actions: [
                  if (canRemind)
                    OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final res = await ref.read(apiClientProvider).post('/communications/fee-reminders', data: {
                            'channel': 'whatsapp',
                          });
                          if (!context.mounted) return;
                          showAppSnack(
                            context,
                            'Fee Reminders -> Logged: ${res['remindersLogged'] ?? 0}, WhatsApp Sent: ${res['whatsappSent'] ?? 0}',
                          );
                        } catch (e) {
                          if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                        }
                      },
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: const Text('WhatsApp Reminders'),
                    ),
                  if (canManageInv)
                    FilledButton.icon(
                      onPressed: _createInvoiceDialog,
                      icon: const Icon(Icons.add),
                      label: const Text('New Invoice'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (!_loading)
                ResponsiveKpiGrid(
                  minTileWidth: 195,
                  maxColumns: 4,
                  children: [
                    KpiCard(
                      title: 'Total Billed',
                      value: formatCurrency(_summary['totalBilled'] as num?),
                      icon: Icons.account_balance_wallet_outlined,
                    ),
                    KpiCard(
                      title: 'Total Collected',
                      value: formatCurrency(_summary['totalCollected'] as num?),
                      icon: Icons.check_circle_outline,
                      color: const Color(0xFF15803D),
                    ),
                    KpiCard(
                      title: 'Pending Balance',
                      value: formatCurrency(_summary['totalPending'] as num?),
                      icon: Icons.pending_actions_outlined,
                      color: const Color(0xFF16A34A),
                    ),
                    KpiCard(
                      title: 'Overdue (${_summary['overdueCount'] ?? 0})',
                      value: formatCurrency(_summary['overdueAmount'] as num?),
                      icon: Icons.warning_amber_rounded,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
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
                      if (_programs.isNotEmpty)
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 190),
                          child: DropdownButtonFormField<String?>(
                            initialValue: _filterProgramId,
                            isExpanded: true,
                            isDense: true,
                            decoration: InputDecoration(labelText: auth.vocab.programLabel),
                            items: [
                              const DropdownMenuItem<String?>(value: null, child: Text('All')),
                              ..._programs.map((p) => DropdownMenuItem<String?>(
                                    value: '${p['id']}',
                                    child: Text('${p['name']}', overflow: TextOverflow.ellipsis),
                                  )),
                            ],
                            onChanged: (v) => setState(() {
                              _filterProgramId = v;
                              if (v != null &&
                                  _filterCohortId != null &&
                                  !_cohorts.any((c) => '${c['id']}' == _filterCohortId && '${c['program_id']}' == v)) {
                                _filterCohortId = null;
                              }
                            }),
                          ),
                        ),
                      if (cohortFilterOptions.isNotEmpty)
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 190),
                          child: DropdownButtonFormField<String?>(
                            initialValue: cohortFilterOptions.any((c) => '${c['id']}' == _filterCohortId) ? _filterCohortId : null,
                            isExpanded: true,
                            isDense: true,
                            decoration: InputDecoration(labelText: auth.vocab.cohortLabel),
                            items: [
                              const DropdownMenuItem<String?>(value: null, child: Text('All')),
                              ...cohortFilterOptions.map((c) => DropdownMenuItem<String?>(
                                    value: '${c['id']}',
                                    child: Text('${c['name']}', overflow: TextOverflow.ellipsis),
                                  )),
                            ],
                            onChanged: (v) => setState(() => _filterCohortId = v),
                          ),
                        ),
                      SizedBox(
                        width: AppResponsive.filterFieldWidth(w, preferred: 320, isSearch: true),
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _load(stuPage: 1),
                          decoration: InputDecoration(
                            hintText: 'Search student, admission no., invoice, receipt...',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      _load(stuPage: 1);
                                    },
                                  )
                                : null,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Students (${students.length})'),
                  Tab(text: 'Invoices (${invoices.length})'),
                  Tab(text: 'Payments & Receipts (${payments.length})'),
                  Tab(text: 'Defaulters (${defaulters.length})'),
                  Tab(text: 'Fee Structures (${_structures.length})'),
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
                // Tab 1: Students & Fee Balances
                students.isEmpty
                    ? const EmptyState(icon: Icons.people_outline, message: 'No students match the selected filter.')
                    : ListView.builder(
                        itemCount: students.length + (_stuTotalPages > 1 ? 1 : 0),
                        itemBuilder: (_, i) {
                          if (i >= students.length) {
                            return PaginationBar(
                              page: _stuPage,
                              totalPages: _stuTotalPages,
                              total: _stuTotal,
                              onPageChanged: (p) => _load(stuPage: p),
                            );
                          }
                          final s = students[i];
                          final bal = (s['pending_fee_balance'] as num?) ?? 0;
                          return ResponsiveEntityCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            onTap: () => _openStudentFeeLedger(s),
                            leading: CircleAvatar(child: Text(safeInitial(s['first_name'], fallback: 'S'))),
                            title: Text('${s['first_name']} ${s['last_name']} (${s['admission_no']})'),
                            subtitle: Text(
                              '${s['program_name'] ?? '-'} • ${s['cohort_name'] ?? '-'}'
                              '${s['academic_year'] != null && s['academic_year'].toString().isNotEmpty ? ' • ${s['academic_year']}' : ''}'
                              '${s['semester'] != null && s['semester'].toString().isNotEmpty ? ' • ${s['semester']}' : ''}'
                              '${s['phone'] != null && s['phone'].toString().isNotEmpty ? ' • ${s['phone']}' : ''}',
                            ),
                            trailingWidgets: [
                              Text(
                                bal > 0 ? 'Due ${formatCurrency(bal)}' : 'Settled',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: bal > 0 ? Theme.of(context).colorScheme.onSurface : const Color(0xFF15803D),
                                ),
                              ),
                              if (canManageInv)
                                OutlinedButton.icon(
                                  onPressed: () => _createInvoiceDialog(initialStudentId: '${s['id']}'),
                                  icon: const Icon(Icons.add, size: 16),
                                  label: const Text('Invoice'),
                                ),
                              const Icon(Icons.chevron_right),
                            ],
                          );
                        },
                      ),
                // Tab 2: Invoices
                ListView(
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: ['all', 'unpaid', 'partial', 'overdue', 'paid', 'waived'].map((st) {
                        return ChoiceChip(
                          label: Text(st.toUpperCase()),
                          selected: _invoiceStatusFilter == st,
                          onSelected: (_) {
                            setState(() => _invoiceStatusFilter = st);
                            _load(invPage: 1);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    if (invoices.isEmpty)
                      const EmptyState(icon: Icons.receipt_long_outlined, message: 'No invoices match this filter.')
                    else
                      ...invoices.map((inv) {
                        final bal = (inv['balance_amount'] as num?) ?? 0;
                        final isWaived = inv['status'] == 'waived';
                        return ResponsiveEntityCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          onTap: () => _openInvoiceDetail('${inv['id']}'),
                          title: Text('${inv['invoice_no']} — ${inv['student_name']} (${inv['admission_no']})'),
                          subtitle: Text(
                            '${inv['title']} • ${inv['program_name'] ?? '-'} • ${inv['cohort_name'] ?? '-'}\n'
                            'Total: ${formatCurrency(inv['total_amount'] as num?)}'
                            '${((inv['discount_amount'] as num?) ?? 0) > 0 ? ' • Disc: ${formatCurrency(inv['discount_amount'] as num?)}' : ''}'
                            '${((inv['fine_amount'] as num?) ?? 0) > 0 ? ' • Fine: ${formatCurrency(inv['fine_amount'] as num?)}' : ''}'
                            ' • Paid: ${formatCurrency(inv['paid_amount'] as num?)} • Due: ${inv['due_date']}',
                          ),
                          trailingWidgets: [
                            StatusBadge('${inv['status']}'),
                            if (canCollect && bal > 0 && !isWaived)
                              FilledButton.tonal(
                                onPressed: () => _collectPaymentDialog(inv),
                                child: Text('Pay ${formatCurrency(bal)}'),
                              ),
                            const Icon(Icons.chevron_right),
                          ],
                        );
                      }),
                    if (_invTotalPages > 1)
                      PaginationBar(
                        page: _invPage,
                        totalPages: _invTotalPages,
                        total: _invTotal,
                        onPageChanged: (p) => _load(invPage: p),
                      ),
                  ],
                ),
                // Tab 3: Payments & Receipts
                ListView(
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: ['all', 'cash', 'upi', 'bank_transfer', 'card', 'cheque'].map((m) {
                        return ChoiceChip(
                          label: Text(m.replaceAll('_', ' ').toUpperCase()),
                          selected: _paymentModeFilter == m,
                          onSelected: (_) => setState(() => _paymentModeFilter = m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    if (payments.isEmpty)
                      const EmptyState(icon: Icons.payments_outlined, message: 'No payments recorded yet.')
                    else
                      ...payments.map((p) => ResponsiveEntityCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            onTap: () => _openReceiptPreview('${p['id']}'),
                            leading: const Icon(Icons.check_circle_outline, color: Color(0xFF15803D)),
                            title: Text('${p['receipt_no']} • ${p['student_name']} (${p['admission_no']})'),
                            subtitle: Text(
                              '${p['invoice_no']} • ${p['payment_mode'].toString().replaceAll('_', ' ').toUpperCase()} • ${p['paid_at'].toString().split('T').first}'
                              '${p['transaction_ref'] != null && p['transaction_ref'].toString().isNotEmpty ? ' • Ref: ${p['transaction_ref']}' : ''}',
                            ),
                            trailingWidgets: [
                              Text(formatCurrency(p['amount'] as num?), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                              OutlinedButton.icon(
                                onPressed: () => _printReceipt('${p['id']}'),
                                icon: const Icon(Icons.picture_as_pdf, size: 16),
                                label: const Text('PDF Receipt'),
                              ),
                            ],
                          )),
                    if (_payTotalPages > 1)
                      PaginationBar(
                        page: _payPage,
                        totalPages: _payTotalPages,
                        total: _payTotal,
                        onPageChanged: (p) => _load(payPage: p),
                      ),
                  ],
                ),
                // Tab 4: Defaulters
                defaulters.isEmpty
                    ? const EmptyState(icon: Icons.verified, message: 'No overdue fee defaulters.')
                    : ListView.builder(
                        itemCount: defaulters.length + (_defTotalPages > 1 ? 1 : 0),
                        itemBuilder: (_, i) {
                          if (i >= defaulters.length) {
                            return PaginationBar(
                              page: _defPage,
                              totalPages: _defTotalPages,
                              total: _defTotal,
                              onPageChanged: (p) => _load(defPage: p),
                            );
                          }
                          final d = defaulters[i];
                          return ResponsiveEntityCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            onTap: () => _openInvoiceDetail('${d['id']}'),
                            leading: Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.onSurface),
                            title: Text('${d['student_name']} (${d['admission_no']})'),
                            subtitle: Text(
                              '${d['invoice_no']} • ${d['program_name'] ?? '-'} • ${d['cohort_name'] ?? '-'} • Due: ${d['due_date']} • Phone: ${d['student_phone'] ?? '-'}',
                            ),
                            trailingWidgets: [
                              if (canCollect)
                                FilledButton.tonal(
                                  onPressed: () => _collectPaymentDialog(d),
                                  child: Text('Collect ${formatCurrency(d['balance_amount'] as num?)}'),
                                ),
                            ],
                          );
                        },
                      ),
                // Tab 5: Fee Structures & Heads
                ListView(
                  children: [
                    if (canManageStruct)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _addFeeHeadDialog,
                            icon: const Icon(Icons.add),
                            label: Text('New Fee Head (${_heads.length})'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _addStructureDialog,
                            icon: const Icon(Icons.add_card),
                            label: const Text('New Fee Structure'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (_structures.isEmpty)
                      const EmptyState(icon: Icons.layers_outlined, message: 'No fee structures created yet.')
                    else
                      ..._structures.map((s) {
                        final sItems = ((s['items'] as List?) ?? []).cast<Map<String, dynamic>>();
                        final breakdown = sItems.map((it) => '${it['head_name']}: ${formatCurrency(it['amount'] as num?)}').join(' • ');
                        return ResponsiveEntityCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          title: Text('${s['name']} (${s['frequency']})'),
                          subtitle: Text(
                            '${s['program_name']}${s['cohort_name'] != null ? ' • ${s['cohort_name']}' : ''} • Session ${s['session_name']}'
                            '${breakdown.isNotEmpty ? '\n$breakdown' : ''}',
                          ),
                          trailingWidgets: [
                            Text(formatCurrency(s['total_amount'] as num?), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            if (canManageStruct)
                              IconButton(
                                tooltip: 'Delete Fee Structure',
                                icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                                onPressed: () async {
                                  final ok = await confirmDeleteDialog(
                                    context,
                                    title: 'Delete Fee Structure?',
                                    message: 'Permanently delete fee structure for "${s['program_name']}"?',
                                  );
                                  if (!ok || !context.mounted) return;
                                  try {
                                    await ref.read(apiClientProvider).delete('/fees/structures/${s['id']}');
                                    await _load();
                                    if (context.mounted) showAppSnack(context, 'Fee structure deleted');
                                  } catch (e) {
                                    if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                                  }
                                },
                              ),
                          ],
                        );
                      }),
                  ],
                ),
              ],
            ),
    );
  }
}
