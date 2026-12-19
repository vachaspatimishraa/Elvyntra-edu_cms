import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/date_time_picker_fields.dart';
import '../../shared/widgets/ui_kit.dart';
import 'widgets/monthly_student_register_tab.dart';

class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  late String _date;
  int _month = DateTime.now().month;
  int _year = DateTime.now().year;

  List<Map<String, dynamic>> _empRoster = [];
  Map<String, String> _empStatus = {};
  Map<String, String> _empCheckIn = {};
  Map<String, String> _empCheckOut = {};
  Map<String, String> _empRemarks = {};
  Map<String, String> _empAdjType = {};
  Map<String, String> _empAdjReason = {};
  bool _loadingEmp = false;

  List<Map<String, dynamic>> _summaryRows = [];
  bool _loadingSummary = false;

  List<Map<String, dynamic>> _cohorts = [];
  List<Map<String, dynamic>> _subjects = [];
  String? _selectedCohortId;
  String? _selectedSubjectId;
  List<Map<String, dynamic>> _stuRoster = [];
  Map<String, String> _stuStatus = {};
  List<Map<String, dynamic>> _stuSummaryRows = [];
  bool _loadingStu = false;

  final _searchCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  String? _filterDept;
  String? _filterType;

  static String _formatLocalDate(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String get _today => _formatLocalDate(DateTime.now());
  bool get _isBackdated => _date.compareTo(_today) < 0;
  bool get _isAdvance => _date.compareTo(_today) > 0;

  @override
  void initState() {
    super.initState();
    _date = _today;
    final user = ref.read(authProvider).user;
    final canViewEmp = user?.canViewEmployeeAttendance == true;
    final canViewStu = user?.canViewStudentAttendance == true;
    final tabCount = (canViewEmp && canViewStu) ? 5 : (canViewEmp ? 2 : 3);
    _tabs = TabController(length: tabCount, vsync: this, initialIndex: 0);
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    final user = ref.read(authProvider).user;
    final futures = <Future<void>>[];
    if (user?.canViewEmployeeAttendance == true) {
      futures.add(_loadEmployeeRoster());
      futures.add(_loadMonthlySummary());
    }
    if (user?.canViewStudentAttendance == true) {
      futures.add(_loadStudentFiltersAndRoster());
    }
    await Future.wait(futures);
  }

  Future<void> _loadStudentFiltersAndRoster() async {
    setState(() => _loadingStu = true);
    final api = ref.read(apiClientProvider);
    try {
      final res = await Future.wait([
        api.get('/academics/cohorts'),
        api.get('/academics/subjects'),
      ]);
      final cohorts = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      final subjects = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      String? cohortId = _selectedCohortId;
      if (cohortId == null || !cohorts.any((c) => '${c['id']}' == cohortId)) {
        cohortId = cohorts.isNotEmpty ? '${cohorts.first['id']}' : null;
      }
      if (mounted) {
        setState(() {
          _cohorts = cohorts;
          _subjects = subjects;
          _selectedCohortId = cohortId;
        });
      }
      await _loadStudentAttendance();
    } catch (e) {
      if (mounted) {
        setState(() => _loadingStu = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _loadStudentAttendance() async {
    if (_selectedCohortId == null) {
      if (mounted) setState(() { _stuRoster = []; _stuSummaryRows = []; _loadingStu = false; });
      return;
    }
    setState(() => _loadingStu = true);
    final api = ref.read(apiClientProvider);
    try {
      final res = await Future.wait([
        api.get('/attendance/students', query: {
          'cohortId': _selectedCohortId,
          'date': _date,
          if (_selectedSubjectId != null) 'subjectId': _selectedSubjectId,
        }),
        api.get('/attendance/students/summary', query: {'cohortId': _selectedCohortId}),
      ]);
      final items = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      final stMap = <String, String>{};
      for (final s in items) {
        stMap['${s['student_id']}'] = s['status']?.toString() ?? 'present';
      }
      if (mounted) {
        setState(() {
          _stuRoster = items;
          _stuStatus = stMap;
          _stuSummaryRows = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _loadingStu = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingStu = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _saveStudentAttendance() async {
    if (_selectedCohortId == null || _stuRoster.isEmpty) return;
    try {
      await ref.read(apiClientProvider).post('/attendance/students/bulk', data: {
        'cohortId': _selectedCohortId,
        'date': _date,
        'subjectId': _selectedSubjectId,
        'records': _stuRoster
            .map((s) => {
                  'studentId': '${s['student_id']}',
                  'status': _stuStatus['${s['student_id']}'] ?? 'present',
                })
            .toList(),
      });
      await _loadStudentAttendance();
      if (mounted) showAppSnack(context, 'Student attendance saved for $_date');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _loadEmployeeRoster() async {
    setState(() => _loadingEmp = true);
    try {
      final res = await ref.read(apiClientProvider).get('/attendance/employees', query: {'date': _date});
      final items = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      final statusMap = <String, String>{};
      final inMap = <String, String>{};
      final outMap = <String, String>{};
      final remarksMap = <String, String>{};
      final adjTypeMap = <String, String>{};
      final adjReasonMap = <String, String>{};
      String firstSavedReason = '';

      for (final item in items) {
        final id = '${item['employee_id']}';
        statusMap[id] = item['status']?.toString() ?? 'present';
        inMap[id] = item['check_in_time']?.toString() ?? '';
        outMap[id] = item['check_out_time']?.toString() ?? '';
        remarksMap[id] = item['remarks']?.toString() ?? '';
        adjTypeMap[id] = item['adjustment_type']?.toString() ?? 'regular';
        final r = item['adjustment_reason']?.toString() ?? '';
        adjReasonMap[id] = r;
        if (firstSavedReason.isEmpty && r.isNotEmpty) {
          firstSavedReason = r;
        }
      }
      if (mounted) {
        setState(() {
          _empRoster = items;
          _empStatus = statusMap;
          _empCheckIn = inMap;
          _empCheckOut = outMap;
          _empRemarks = remarksMap;
          _empAdjType = adjTypeMap;
          _empAdjReason = adjReasonMap;
          _reasonCtrl.text = firstSavedReason;
          _loadingEmp = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingEmp = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _loadMonthlySummary() async {
    setState(() => _loadingSummary = true);
    try {
      final res = await ref.read(apiClientProvider).get('/attendance/employees/summary', query: {
        'month': '$_month',
        'year': '$_year',
      });
      if (mounted) {
        setState(() {
          _summaryRows = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _loadingSummary = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingSummary = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _saveEmployeeAttendance() async {
    if (_empRoster.isEmpty) return;

    String reason = _reasonCtrl.text.trim();
    if ((_isBackdated || _isAdvance) && reason.isEmpty) {
      final promptCtrl = TextEditingController();
      final entered = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text(_isBackdated ? 'Reason for Previous-Day Attendance' : 'Reason for Advance Attendance'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isBackdated
                      ? 'You are marking attendance for a past date ($_date). Please enter why this previous-day attendance is being added:'
                      : 'You are marking advance attendance for a future date ($_date). Please enter why this advance attendance is being added:',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: promptCtrl,
                  maxLines: 2,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: _isBackdated ? 'Backdated Reason *' : 'Advance Reason *',
                    hintText: _isBackdated ? 'e.g. Biometric offline / Missed yesterday' : 'e.g. Pre-approved holiday / Duty roster',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, promptCtrl.text.trim()),
              child: const Text('Save with Reason'),
            ),
          ],
        ),
      );
      promptCtrl.dispose();
      if (entered == null || entered.isEmpty) {
        if (mounted) {
          showAppSnack(context, 'A reason is required for ${_isBackdated ? 'previous-day' : 'advance'} attendance', isError: true);
        }
        return;
      }
      reason = entered;
      _reasonCtrl.text = entered;
    }

    try {
      await ref.read(apiClientProvider).post('/attendance/employees/bulk', data: {
        'date': _date,
        if (reason.isNotEmpty) 'adjustmentReason': reason,
        'records': _empRoster.map((e) {
          final id = '${e['employee_id']}';
          final inTime = _empCheckIn[id]?.trim() ?? '';
          final outTime = _empCheckOut[id]?.trim() ?? '';
          final rem = _empRemarks[id]?.trim() ?? '';
          final perReason = _empAdjReason[id]?.trim() ?? '';
          return {
            'employeeId': id,
            'status': _empStatus[id] ?? 'present',
            if (inTime.isNotEmpty) 'checkInTime': inTime,
            if (outTime.isNotEmpty) 'checkOutTime': outTime,
            if (rem.isNotEmpty) 'remarks': rem,
            if (perReason.isNotEmpty) 'adjustmentReason': perReason,
          };
        }).toList(),
      });
      await _loadAll();
      if (mounted) {
        showAppSnack(
          context,
          _isBackdated
              ? 'Backdated attendance saved for $_date'
              : _isAdvance
                  ? 'Advance attendance saved for $_date'
                  : 'Employee attendance saved for $_date',
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_date) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      setState(() => _date = _formatLocalDate(picked));
      final user = ref.read(authProvider).user;
      if (user?.canViewEmployeeAttendance == true) await _loadEmployeeRoster();
      if (user?.canViewStudentAttendance == true) await _loadStudentAttendance();
    }
  }

  Future<void> _editTimingAndRemarks(Map<String, dynamic> emp) async {
    final id = '${emp['employee_id']}';
    final inCtrl = TextEditingController(text: _empCheckIn[id] ?? '');
    final outCtrl = TextEditingController(text: _empCheckOut[id] ?? '');
    final remCtrl = TextEditingController(text: _empRemarks[id] ?? '');
    final adjReasonCtrl = TextEditingController(text: _empAdjReason[id] ?? '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Text('${emp['employee_name']} — $_date'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ResponsiveFormRow(
                minRowWidth: 320,
                children: [
                  TimePickerField(controller: inCtrl, labelText: 'Check-In (HH:MM)'),
                  TimePickerField(controller: outCtrl, labelText: 'Check-Out (HH:MM)'),
                ],
              ),
              const SizedBox(height: 10),
              TextField(controller: remCtrl, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
              if (_isBackdated || _isAdvance) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: adjReasonCtrl,
                  decoration: InputDecoration(
                    labelText: _isBackdated ? 'Backdated Reason (override)' : 'Advance Reason (override)',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              setState(() {
                _empCheckIn[id] = inCtrl.text.trim();
                _empCheckOut[id] = outCtrl.text.trim();
                _empRemarks[id] = remCtrl.text.trim();
                if (_isBackdated || _isAdvance) {
                  _empAdjReason[id] = adjReasonCtrl.text.trim();
                }
              });
              Navigator.pop(ctx);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    inCtrl.dispose();
    outCtrl.dispose();
    remCtrl.dispose();
    adjReasonCtrl.dispose();
  }

  Future<void> _quickCheckInOut({required String action, String? employeeId}) async {
    try {
      await ref.read(apiClientProvider).post('/attendance/employees/check-in-out', data: {
        'action': action,
        'date': _date,
        'employeeId': ?employeeId,
      });
      await _loadAll();
      if (mounted) {
        showAppSnack(context, action == 'check_in' ? 'Checked in for $_date' : 'Checked out for $_date');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  List<Map<String, dynamic>> _filteredRows(List<Map<String, dynamic>> source) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return source.where((r) {
      if (_filterDept != null && '${r['department']}' != _filterDept) return false;
      if (_filterType != null && '${r['employee_type']}' != _filterType) return false;
      if (q.isEmpty) return true;
      final hay = '${r['employee_name']} ${r['employee_code']} ${r['department']} ${r['designation']}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _openEmployeeHistory(Map<String, dynamic> empRow) async {
    final empId = '${empRow['employee_id']}';
    bool loading = true;
    String? error;
    Map<String, dynamic> employee = empRow;
    List<Map<String, dynamic>> records = [];
    String filter = 'all';
    bool started = false;

    Future<void> fetchHistory(StateSetter setS) async {
      try {
        final res = await ref.read(apiClientProvider).get('/attendance/employees/$empId/history');
        employee = (res['employee'] as Map<String, dynamic>?) ?? empRow;
        records = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        loading = false;
      } catch (e) {
        error = e.toString();
        loading = false;
      }
      if (mounted) setS(() {});
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          if (!started) {
            started = true;
            fetchHistory(setS);
          }

          final filtered = records.where((r) {
            final st = '${r['status']}';
            final adj = '${r['adjustment_type'] ?? 'regular'}';
            switch (filter) {
              case 'absent':
                return st == 'absent';
              case 'backdated':
                return adj == 'backdated';
              case 'advance':
                return adj == 'advance';
              case 'late_half':
                return st == 'late' || st == 'half_day';
              case 'on_leave':
                return st == 'on_leave';
              default:
                return true;
            }
          }).toList();

          final presentCnt = records.where((r) => r['status'] == 'present').length;
          final absentCnt = records.where((r) => r['status'] == 'absent').length;
          final backCnt = records.where((r) => r['adjustment_type'] == 'backdated').length;
          final advCnt = records.where((r) => r['adjustment_type'] == 'advance').length;

          return ResponsiveDialogShell(
            maxWidth: 780,
            maxHeight: 650,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                  child: Row(
                    children: [
                      const CircleAvatar(radius: 20, child: Icon(Icons.person_outline)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${employee['employee_name']} (${employee['employee_code']})',
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            Text('${employee['designation'] ?? '-'} • ${employee['department'] ?? '-'}',
                                style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                    ],
                  ),
                ),
                if (!loading && error == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(label: Text('Total: ${records.length}')),
                        Chip(label: Text('Present: $presentCnt')),
                        Chip(label: Text('Absent: $absentCnt')),
                        if (backCnt > 0)
                          Chip(
                            backgroundColor: Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF22C55E).withValues(alpha: 0.16)
                                : const Color(0xFFDCFCE7),
                            side: const BorderSide(color: Color(0xFF16A34A)),
                            label: Text(
                              'Backdated: $backCnt',
                              style: TextStyle(
                                color: Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFF4ADE80)
                                    : const Color(0xFF166534),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (advCnt > 0)
                          Chip(
                            backgroundColor: Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF22C55E).withValues(alpha: 0.12)
                                : const Color(0xFFF1F8F3),
                            side: const BorderSide(color: Color(0xFF15803D)),
                            label: Text(
                              'Advance: $advCnt',
                              style: TextStyle(
                                color: Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFF86EFAC)
                                    : const Color(0xFF15803D),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(label: const Text('All Dates'), selected: filter == 'all', onSelected: (_) => setS(() => filter = 'all')),
                      ChoiceChip(label: const Text('Absent'), selected: filter == 'absent', onSelected: (_) => setS(() => filter = 'absent')),
                      ChoiceChip(label: const Text('Backdated'), selected: filter == 'backdated', onSelected: (_) => setS(() => filter = 'backdated')),
                      ChoiceChip(label: const Text('Advance'), selected: filter == 'advance', onSelected: (_) => setS(() => filter = 'advance')),
                      ChoiceChip(label: const Text('Late / Half Day'), selected: filter == 'late_half', onSelected: (_) => setS(() => filter = 'late_half')),
                      ChoiceChip(label: const Text('On Leave'), selected: filter == 'on_leave', onSelected: (_) => setS(() => filter = 'on_leave')),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : error != null
                          ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(error!)))
                          : filtered.isEmpty
                              ? const EmptyState(icon: Icons.event_note_outlined, message: 'No attendance records match this filter.')
                              : ListView.separated(
                                  padding: const EdgeInsets.all(14),
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                                  itemBuilder: (_, i) {
                                    final r = filtered[i];
                                    final adjType = '${r['adjustment_type'] ?? 'regular'}';
                                    final adjReason = r['adjustment_reason']?.toString() ?? '';
                                    final rem = r['remarks']?.toString() ?? '';
                                    final geoStatus = r['geofence_status']?.toString() ?? '';
                                    final geoDist = r['check_in_distance_meters'];
                                    final isAdj = adjType == 'backdated' || adjType == 'advance';
                                    final isDark = Theme.of(context).brightness == Brightness.dark;
                                    return ResponsiveEntityCard(
                                      color: adjType == 'backdated'
                                          ? (isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.14) : const Color(0xFFFFFBEB))
                                          : adjType == 'advance'
                                              ? (isDark ? const Color(0xFF6366F1).withValues(alpha: 0.14) : const Color(0xFFEEF2FF))
                                              : null,
                                      shape: isAdj
                                          ? RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              side: BorderSide(
                                                color: adjType == 'backdated' ? const Color(0xFFF59E0B) : const Color(0xFF6366F1),
                                                width: 1.2,
                                              ),
                                            )
                                          : null,
                                      title: Wrap(
                                        spacing: 8,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text('${r['attendance_date']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                          if (geoStatus == 'verified' || geoStatus == 'exempt' || geoStatus == 'outside_rejected')
                                            _geoBadge(geoStatus, geoDist),
                                          if (isAdj) _adjBadge(adjType),
                                        ],
                                      ),
                                      subtitle: Text(
                                        'In: ${r['check_in_time'] ?? '-'} • Out: ${r['check_out_time'] ?? '-'}'
                                        '${rem.isNotEmpty ? '\nRemarks: $rem' : ''}'
                                        '${adjReason.isNotEmpty ? '\nReason (${adjType == 'backdated' ? 'Backdated' : 'Advance'}): $adjReason' : ''}',
                                      ),
                                      trailingWidgets: [StatusBadge('${r['status']}')],
                                    );
                                  },
                                ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _geoBadge(String geoStatus, dynamic distanceMeters) {
    final isVerified = geoStatus == 'verified';
    final isExempt = geoStatus == 'exempt';
    final label = isVerified
        ? 'GPS Verified${distanceMeters != null ? ' (${distanceMeters}m)' : ''}'
        : isExempt
            ? 'Geofence Exempt'
            : geoStatus;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isVerified
            ? const Color(0xFFDCFCE7)
            : isExempt
                ? const Color(0xFFE0F2FE)
                : const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isVerified ? Icons.gps_fixed : Icons.location_off_outlined,
            size: 12,
            color: isVerified
                ? const Color(0xFF166534)
                : isExempt
                    ? const Color(0xFF075985)
                    : const Color(0xFF991B1B),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: isVerified
                  ? const Color(0xFF166534)
                  : isExempt
                      ? const Color(0xFF075985)
                      : const Color(0xFF991B1B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _adjBadge(String adjType) {
    final isBack = adjType == 'backdated';
    final color = isBack ? const Color(0xFFD97706) : const Color(0xFF4F46E5);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        isBack ? 'BACKDATED' : 'ADVANCE',
        style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w800),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _loadAll();
    });
    final user = ref.watch(authProvider).user;
    final canViewEmp = user?.canViewEmployeeAttendance == true;
    final canManageEmp = user?.canManageEmployeeAttendance == true;
    final canViewStu = user?.canViewStudentAttendance == true;
    final canMarkStu = user?.canMarkStudentAttendance == true;
    final filteredDaily = _filteredRows(_empRoster);
    final filteredSummary = _filteredRows(_summaryRows);
    final departments = _empRoster.map((e) => '${e['department']}').toSet().toList()..sort();

    final presentCount = _empRoster.where((e) => _empStatus['${e['employee_id']}'] == 'present').length;
    final absentCount = _empRoster.where((e) => _empStatus['${e['employee_id']}'] == 'absent').length;
    final lateHalfCount = _empRoster.where((e) {
      final st = _empStatus['${e['employee_id']}'];
      return st == 'late' || st == 'half_day';
    }).length;
    final leaveHolidayCount = _empRoster.where((e) {
      final st = _empStatus['${e['employee_id']}'];
      return st == 'on_leave' || st == 'holiday';
    }).length;

    return NestedScrollView(
      headerSliverBuilder: (_, _) => [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: canViewEmp ? 'Employee Attendance Register' : 'Student Attendance Register',
                subtitle: canViewEmp
                    ? 'Date: $_date • Daily register, backdated/advance adjustments with audit reason & monthly summary'
                    : 'Date: $_date • Excel-style monthly register, daily roll call & student summary',
                actions: [
                  if (_date != _today)
                    OutlinedButton.icon(
                      onPressed: () async {
                        setState(() => _date = _today);
                        if (canViewEmp) await _loadEmployeeRoster();
                        if (canViewStu) await _loadStudentAttendance();
                      },
                      icon: const Icon(Icons.today, size: 17),
                      label: const Text('Today'),
                    ),
                  OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.calendar_today, size: 17), label: Text(_date)),
                  if (canViewEmp) ...[
                    OutlinedButton.icon(
                      onPressed: () => _quickCheckInOut(action: 'check_in'),
                      icon: const Icon(Icons.login, size: 17),
                      label: const Text('My Check-In'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _quickCheckInOut(action: 'check_out'),
                      icon: const Icon(Icons.logout, size: 17),
                      label: const Text('My Check-Out'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              if (_isBackdated || _isAdvance) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF22C55E).withValues(alpha: 0.14)
                        : const Color(0xFFF1F8F3),
                    border: Border.all(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF22C55E) : const Color(0xFF15803D)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _isBackdated ? Icons.history : Icons.upcoming_outlined,
                            color: Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFF15803D),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _isBackdated
                                  ? 'Previous-Day (Backdated) Attendance Mode — $_date. Provide a reason why you are adding/editing past attendance.'
                                  : 'Future (Advance) Attendance Mode — $_date. Provide a reason why you are adding advance attendance.',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (canManageEmp) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _reasonCtrl,
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            labelText: _isBackdated ? 'Reason for Previous-Day Attendance *' : 'Reason for Advance Attendance *',
                            hintText: _isBackdated
                                ? 'e.g. Biometric system offline / Field duty verification'
                                : 'e.g. Pre-approved holiday / Upcoming official tour',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (canViewEmp && !_loadingEmp)
                ResponsiveKpiGrid(
                  minTileWidth: 165,
                  maxColumns: 5,
                  children: [
                    KpiCard(title: 'Total Staff', value: '${_empRoster.length}', icon: Icons.badge_outlined),
                    KpiCard(title: 'Present', value: '$presentCount', icon: Icons.check_circle_outline, color: const Color(0xFF15803D)),
                    KpiCard(title: 'Absent', value: '$absentCount', icon: Icons.cancel_outlined, color: Theme.of(context).colorScheme.onSurface),
                    KpiCard(title: 'Late / Half Day', value: '$lateHalfCount', icon: Icons.schedule_outlined, color: const Color(0xFF16A34A)),
                    KpiCard(title: 'Leave / Holiday', value: '$leaveHolidayCount', icon: Icons.event_busy_outlined, color: const Color(0xFF166534)),
                  ],
                ),
              if (canViewEmp) ...[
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
                            decoration: InputDecoration(
                              hintText: 'Search employee, code, dept...',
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
                        if (departments.isNotEmpty)
                          SizedBox(
                            width: AppResponsive.filterFieldWidth(w, preferred: 185),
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
                      ],
                    );
                  },
                ),
              ],
              const SizedBox(height: 8),
              TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  if (canViewEmp) ...const [
                    Tab(text: 'Employee Daily'),
                    Tab(text: 'Employee Summary'),
                  ],
                  if (!canViewEmp && canViewStu) ...const [
                    Tab(text: 'Monthly Register (Excel)'),
                    Tab(text: 'Student Roll Call'),
                    Tab(text: 'Student Summary'),
                  ] else if (canViewStu) ...const [
                    Tab(text: 'Student Roll Call'),
                    Tab(text: 'Student Summary'),
                    Tab(text: 'Monthly Grid'),
                  ],
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
      body: TabBarView(
        controller: _tabs,
        children: [
          if (canViewEmp) ...[
          // Tab 1: Daily Employee Register
          !canViewEmp
              ? const EmptyState(icon: Icons.lock_outline, message: 'Employee attendance requires attendance.employees.view permission.')
              : ListView(
            children: [
              if (canManageEmp) ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: () => setState(() {
                          for (final e in filteredDaily) {
                            _empStatus['${e['employee_id']}'] = 'present';
                          }
                        }),
                        child: const Text('Mark All Present'),
                      ),
                      OutlinedButton(
                        onPressed: () => setState(() {
                          for (final e in filteredDaily) {
                            _empStatus['${e['employee_id']}'] = 'holiday';
                          }
                        }),
                        child: const Text('Mark Holiday'),
                      ),
                      FilledButton.icon(
                        onPressed: _saveEmployeeAttendance,
                        icon: const Icon(Icons.save),
                        label: const Text('Save Attendance'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_loadingEmp)
                const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
              else if (filteredDaily.isEmpty)
                const EmptyState(icon: Icons.badge_outlined, message: 'No employees found.')
              else
                ...filteredDaily.map((e) {
                  final id = '${e['employee_id']}';
                  final cur = _empStatus[id] ?? 'present';
                  final checkIn = _empCheckIn[id] ?? '';
                  final checkOut = _empCheckOut[id] ?? '';
                  final rem = _empRemarks[id] ?? '';
                  final adjType = _empAdjType[id] ?? 'regular';
                  final adjReason = _empAdjReason[id] ?? '';
                  final isAdjusted = adjType == 'backdated' || adjType == 'advance';

                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  return ResponsiveEntityCard(
                    margin: const EdgeInsets.only(bottom: 8),
                    color: adjType == 'backdated'
                        ? (isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.14) : const Color(0xFFFFFBEB))
                        : adjType == 'advance'
                            ? (isDark ? const Color(0xFF6366F1).withValues(alpha: 0.14) : const Color(0xFFEEF2FF))
                            : null,
                    shape: isAdjusted
                        ? RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: adjType == 'backdated' ? const Color(0xFFF59E0B) : const Color(0xFF6366F1),
                              width: 1.3,
                            ),
                          )
                        : null,
                    onTap: () => _openEmployeeHistory(e),
                    title: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('${e['employee_name']} (${e['employee_code']})'),
                        if (e['geofence_status'] == 'verified' || e['geofence_status'] == 'exempt')
                          _geoBadge('${e['geofence_status']}', e['check_in_distance_meters']),
                        if (isAdjusted) _adjBadge(adjType),
                      ],
                    ),
                    subtitle: Text(
                      '${e['designation']} • ${e['department']}\n'
                      'In: ${checkIn.isEmpty ? '-' : checkIn} • Out: ${checkOut.isEmpty ? '-' : checkOut}'
                      '${rem.isNotEmpty ? ' • $rem' : ''}'
                      '${adjReason.isNotEmpty ? '\nReason: $adjReason' : ''}',
                    ),
                    trailingWidgets: canManageEmp
                        ? [
                            IconButton(
                              tooltip: 'Edit In/Out Time & Reason',
                              icon: const Icon(Icons.access_time, size: 19),
                              onPressed: () => _editTimingAndRemarks(e),
                            ),
                            if (checkIn.isEmpty)
                              OutlinedButton(
                                onPressed: () => _quickCheckInOut(action: 'check_in', employeeId: id),
                                child: const Text('In'),
                              )
                            else if (checkOut.isEmpty)
                              OutlinedButton(
                                onPressed: () => _quickCheckInOut(action: 'check_out', employeeId: id),
                                child: const Text('Out'),
                              ),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: SegmentedButton<String>(
                                showSelectedIcon: false,
                                style: const ButtonStyle(
                                  visualDensity: VisualDensity.compact,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                segments: const [
                                  ButtonSegment(value: 'present', label: Text('P')),
                                  ButtonSegment(value: 'absent', label: Text('A')),
                                  ButtonSegment(value: 'late', label: Text('L')),
                                  ButtonSegment(value: 'half_day', label: Text('HD')),
                                  ButtonSegment(value: 'on_leave', label: Text('LV')),
                                  ButtonSegment(value: 'holiday', label: Text('H')),
                                ],
                                selected: {cur},
                                onSelectionChanged: (v) => setState(() => _empStatus[id] = v.first),
                              ),
                            ),
                          ]
                        : [StatusBadge(cur)],
                  );
                }),
            ],
          ),
          // Tab 2: Monthly Summary
          !canViewEmp
              ? const EmptyState(icon: Icons.lock_outline, message: 'Employee summary requires attendance.employees.view permission.')
              : ListView(
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 140,
                    child: DropdownButtonFormField<int>(
                      initialValue: _month,
                      isExpanded: true,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'Month'),
                      items: List.generate(12, (idx) => DropdownMenuItem(value: idx + 1, child: Text('Month ${idx + 1}'))),
                      onChanged: (v) async {
                        if (v == null) return;
                        setState(() => _month = v);
                        await _loadMonthlySummary();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: DropdownButtonFormField<int>(
                      initialValue: _year,
                      isExpanded: true,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'Year'),
                      items: [2025, 2026, 2027, 2028].map((y) => DropdownMenuItem(value: y, child: Text('$y'))).toList(),
                      onChanged: (v) async {
                        if (v == null) return;
                        setState(() => _year = v);
                        await _loadMonthlySummary();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_loadingSummary)
                const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
              else if (filteredSummary.isEmpty)
                const EmptyState(icon: Icons.bar_chart_outlined, message: 'No employee attendance records for this month.')
              else
                ...filteredSummary.map((r) {
                  final backDays = (r['backdated_days'] as num?)?.toInt() ?? 0;
                  final advDays = (r['advance_days'] as num?)?.toInt() ?? 0;
                  return ResponsiveEntityCard(
                    margin: const EdgeInsets.only(bottom: 8),
                    onTap: () => _openEmployeeHistory(r),
                    title: Text('${r['employee_name']} (${r['employee_code']})'),
                    subtitle: Text(
                      '${r['department']} • Marked: ${r['total_marked']} | '
                      'P: ${r['present_days']} • L: ${r['late_days']} • HD: ${r['half_days']} • '
                      'A: ${r['absent_days']} • LV: ${r['leave_days']} • H: ${r['holiday_days']}',
                    ),
                    trailingWidgets: [
                      if (backDays > 0)
                        Chip(
                          backgroundColor: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF22C55E).withValues(alpha: 0.16)
                              : const Color(0xFFDCFCE7),
                          side: const BorderSide(color: Color(0xFF16A34A)),
                          label: Text('Backdated: $backDays',
                              style: TextStyle(
                                color: Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFF4ADE80)
                                    : const Color(0xFF166534),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              )),
                        ),
                      if (advDays > 0)
                        Chip(
                          backgroundColor: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF22C55E).withValues(alpha: 0.12)
                              : const Color(0xFFF1F8F3),
                          side: const BorderSide(color: Color(0xFF15803D)),
                          label: Text('Advance: $advDays',
                              style: TextStyle(
                                color: Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFF86EFAC)
                                    : const Color(0xFF15803D),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              )),
                        ),
                      Chip(
                        label: Text('${r['attendance_percentage']}%', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  );
                }),
            ],
          ),
          ],
          if (!canViewEmp && canViewStu) ...[
            MonthlyStudentRegisterTab(canMark: canMarkStu),
          ],
          if (canViewStu) ...[
          // Tab 3: Student Roll Call
          !canViewStu
              ? const EmptyState(icon: Icons.lock_outline, message: 'Student attendance requires attendance.students.view permission.')
              : ListView(
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 240,
                          child: DropdownButtonFormField<String?>(
                            initialValue: _selectedCohortId,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Class / Cohort'),
                            items: _cohorts
                                .map((c) => DropdownMenuItem<String?>(
                                      value: '${c['id']}',
                                      child: Text('${c['program_name'] ?? ''} — ${c['name']}', overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) async {
                              setState(() {
                                _selectedCohortId = v;
                                _selectedSubjectId = null;
                              });
                              await _loadStudentAttendance();
                            },
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: DropdownButtonFormField<String?>(
                            initialValue: _selectedSubjectId,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Subject (optional)'),
                            items: [
                              const DropdownMenuItem<String?>(value: null, child: Text('Daily General Roll Call')),
                              ..._subjects
                                  .where((s) => _selectedCohortId == null || s['cohort_id'] == null || '${s['cohort_id']}' == _selectedCohortId)
                                  .map((s) => DropdownMenuItem<String?>(
                                        value: '${s['id']}',
                                        child: Text('${s['name']} (${s['code']})', overflow: TextOverflow.ellipsis),
                                      )),
                            ],
                            onChanged: (v) async {
                              setState(() => _selectedSubjectId = v);
                              await _loadStudentAttendance();
                            },
                          ),
                        ),
                        if (canMarkStu && _stuRoster.isNotEmpty) ...[
                          OutlinedButton(
                            onPressed: () => setState(() {
                              for (final s in _stuRoster) {
                                _stuStatus['${s['student_id']}'] = 'present';
                              }
                            }),
                            child: const Text('Mark All Present'),
                          ),
                          FilledButton.icon(
                            onPressed: _saveStudentAttendance,
                            icon: const Icon(Icons.save),
                            label: const Text('Save Student Attendance'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_loadingStu)
                      const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
                    else if (_stuRoster.isEmpty)
                      const EmptyState(icon: Icons.school_outlined, message: 'No active students found in selected cohort.')
                    else
                      ..._stuRoster.map((s) {
                        final id = '${s['student_id']}';
                        final cur = _stuStatus[id] ?? 'present';
                        return ResponsiveEntityCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          title: Text('${s['student_name']} (${s['admission_no']})'),
                          subtitle: Text('Roll No: ${s['roll_no'] ?? '-'} • Date: $_date'),
                          trailingWidgets: canMarkStu
                              ? [
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: SegmentedButton<String>(
                                      showSelectedIcon: false,
                                      style: const ButtonStyle(
                                        visualDensity: VisualDensity.compact,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      segments: const [
                                        ButtonSegment(value: 'present', label: Text('P')),
                                        ButtonSegment(value: 'absent', label: Text('A')),
                                        ButtonSegment(value: 'late', label: Text('L')),
                                        ButtonSegment(value: 'half_day', label: Text('HD')),
                                        ButtonSegment(value: 'excused', label: Text('E')),
                                      ],
                                      selected: {cur},
                                      onSelectionChanged: (v) => setState(() => _stuStatus[id] = v.first),
                                    ),
                                  ),
                                ]
                              : [StatusBadge(cur)],
                        );
                      }),
                  ],
                ),
          // Tab 4: Student Attendance Summary
          !canViewStu
              ? const EmptyState(icon: Icons.lock_outline, message: 'Student summary requires attendance.students.view permission.')
              : _loadingStu
                  ? const Center(child: CircularProgressIndicator())
                  : _stuSummaryRows.isEmpty
                      ? const EmptyState(icon: Icons.bar_chart_outlined, message: 'No student attendance summary available.')
                      : ListView.separated(
                          itemCount: _stuSummaryRows.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final r = _stuSummaryRows[i];
                            return ResponsiveEntityCard(
                              title: Text('${r['student_name']} (${r['admission_no']})'),
                              subtitle: Text(
                                'Sessions: ${r['total_sessions']} • Present: ${r['present_sessions']} • Absent: ${r['absent_sessions']}',
                              ),
                              trailingWidgets: [
                                Chip(label: Text('${r['attendance_percentage']}%', style: const TextStyle(fontWeight: FontWeight.w700))),
                              ],
                            );
                          },
                        ),
          // Tab 5: Monthly Student Attendance Grid (1..31 with weekday & holiday flags)
          if (canViewEmp)
            MonthlyStudentRegisterTab(canMark: canMarkStu),
          ],
        ],
      ),
    );
  }
}
