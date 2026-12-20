import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/active_scope_provider.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/ui_kit.dart';

class MonthlyStudentRegisterTab extends ConsumerStatefulWidget {
  final bool canMark;

  const MonthlyStudentRegisterTab({
    super.key,
    required this.canMark,
  });

  @override
  ConsumerState<MonthlyStudentRegisterTab> createState() => _MonthlyStudentRegisterTabState();
}

class _MonthlyStudentRegisterTabState extends ConsumerState<MonthlyStudentRegisterTab> {
  int _month = DateTime.now().month;
  int _year = DateTime.now().year;
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _cohorts = [];
  String? _programId;
  String? _cohortId;
  bool _loading = false;
  bool _busyBulk = false;
  bool _showQuickMark = true;
  String? _lastSavedBanner;
  final Set<String> _savingKeys = {};
  Map<String, dynamic> _register = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadFilters);
  }

  Future<void> _loadFilters() async {
    final api = ref.read(apiClientProvider);
    try {
      final res = await Future.wait([api.get('/academics/programs'), api.get('/academics/cohorts')]);
      if (!mounted) return;
      final progs = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      final cohorts = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      setState(() {
        _programs = progs;
        _cohorts = cohorts;
        if (_programId == null && progs.isNotEmpty) {
          _programId = progs.first['id']?.toString();
        }
        if (_cohortId == null && _programId != null) {
          final auth = ref.read(authProvider);
          final progCohorts = cohorts.where((c) => '${c['program_id']}' == _programId).toList();
          if (auth.isClassScoped && progCohorts.isNotEmpty) {
            _cohortId = progCohorts.first['id']?.toString();
          }
        }
      });
      if (_programId != null) await _loadRegister();
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _loadRegister() async {
    if (_programId == null) return;
    setState(() => _loading = true);
    try {
      final res = await ref.read(apiClientProvider).get('/attendance/students/monthly-register', query: {
        'month': _month,
        'year': _year,
        'programId': _programId,
        if (_cohortId != null) 'cohortId': _cohortId,
      });
      if (mounted) setState(() { _register = res; _loading = false; });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<String?> _promptAdjustmentReason(String studentName, String dateStr, String status, {required bool isFuture}) async {
    final reasonCtrl = TextEditingController();
    String? err;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Row(
            children: [
              Icon(isFuture ? Icons.event_outlined : Icons.history_outlined, size: 22),
              const SizedBox(width: 8),
              Expanded(child: Text(isFuture ? 'Confirm Future Attendance' : 'Confirm Back-Dated Attendance')),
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
                  'You are marking "$studentName" as ${status.toUpperCase()} for $dateStr (${isFuture ? 'future date' : 'past date'}). Please confirm and enter a reason.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Reason *',
                    hintText: isFuture ? 'e.g. Pre-approved leave notice' : 'e.g. Medical certificate / correction',
                    errorText: err,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final text = reasonCtrl.text.trim();
                if (text.length < 3) {
                  setS(() => err = 'Enter a reason (at least 3 characters).');
                  return;
                }
                Navigator.pop(ctx, text);
              },
              child: const Text('Confirm & Save'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    return res;
  }

  Future<void> _setCell(String studentId, String dateStr, String status) async {
    final dayNum = dateStr.split('-').last.replaceFirst(RegExp(r'^0'), '');
    final cellKey = '$studentId:$dateStr';
    final students = ((_register['students'] as List?) ?? []).cast<Map<String, dynamic>>();
    Map<String, dynamic>? targetStu;
    for (final s in students) {
      if ('${s['id']}' == studentId) {
        targetStu = s;
        break;
      }
    }
    final todayStr = _register['today']?.toString() ??
        '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';

    String? adjustmentReason;
    if (status != 'clear' && dateStr != todayStr) {
      final isFuture = dateStr.compareTo(todayStr) > 0;
      adjustmentReason = await _promptAdjustmentReason(
        '${targetStu?['fullName'] ?? 'Student'}',
        dateStr,
        status,
        isFuture: isFuture,
      );
      if (adjustmentReason == null) return;
    }

    final daysMap = (targetStu?['days'] as Map<String, dynamic>?);
    final prevVal = daysMap?[dayNum];

    // Optimistic instant update for low-friction rapid marking
    if (daysMap != null) {
      setState(() {
        _savingKeys.add(cellKey);
        if (status == 'clear') {
          daysMap.remove(dayNum);
        } else {
          daysMap[dayNum] = status;
        }
      });
    }

    try {
      await ref.read(apiClientProvider).post('/attendance/students/cell', data: {
        'studentId': studentId,
        'date': dateStr,
        'status': status,
        if (adjustmentReason != null) 'reason': adjustmentReason,
      });
      if (mounted) {
        setState(() {
          _savingKeys.remove(cellKey);
          _lastSavedBanner = adjustmentReason != null
              ? 'Saved ${status.toUpperCase()} ($dateStr • Reason recorded)'
              : 'Saved ${status.toUpperCase()} ($dateStr)';
        });
      }
    } catch (e) {
      // Revert on failure
      if (daysMap != null) {
        setState(() {
          _savingKeys.remove(cellKey);
          if (prevVal == null) {
            daysMap.remove(dayNum);
          } else {
            daysMap[dayNum] = prevVal;
          }
        });
      }
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _markTodayAllPresent() async {
    final students = ((_register['students'] as List?) ?? []).cast<Map<String, dynamic>>();
    if (students.isEmpty) return;
    final today = _register['today']?.toString() ??
        '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    setState(() => _busyBulk = true);
    try {
      for (final s in students) {
        await ref.read(apiClientProvider).post('/attendance/students/cell', data: {
          'studentId': '${s['id']}',
          'date': today,
          'status': 'present',
        });
      }
      if (mounted) showAppSnack(context, 'Marked all students Present for $today');
      await _loadRegister();
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyBulk = false);
    }
  }

  Future<void> _sendAbsenteeAlerts() async {
    final today = _register['today']?.toString() ??
        '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    setState(() => _busyBulk = true);
    try {
      final res = await ref.read(apiClientProvider).post('/attendance/students/absentee-alerts', data: {
        'date': today,
        'programId': _programId,
        if (_cohortId != null) 'cohortId': _cohortId,
      });
      if (!mounted) return;
      if (res['skippedHoliday'] != null) {
        showAppSnack(context, 'Skipped alerts: Today is holiday (${res['skippedHoliday']})');
      } else {
        showAppSnack(
          context,
          'Absentee Alerts -> Sent: ${res['sentCount'] ?? 0}, Skipped: ${res['skippedCount'] ?? 0}',
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyBulk = false);
    }
  }

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  (String code, Color bg, Color fg) _cellVisual(String? status) {
    switch (status) {
      case 'present':
        return ('P', const Color(0xFFDCFCE7), const Color(0xFF166534));
      case 'absent':
        return ('A', const Color(0xFFFEE2E2), const Color(0xFF991B1B));
      case 'leave':
        return ('L', const Color(0xFFFEF3C7), const Color(0xFF92400E));
      case 'half_day':
        return ('H', const Color(0xFFE0F2FE), const Color(0xFF075985));
      case 'late':
        return ('Lt', const Color(0xFFEDE9FE), const Color(0xFF5B21B6));
      default:
        return ('·', Colors.transparent, Colors.grey);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeTeachingScopeProvider, (prev, next) {
      if (prev?.id != next?.id && next != null) {
        setState(() {
          _programId = next.programId;
          _cohortId = next.cohortId;
        });
        _loadRegister();
      }
    });
    final days = ((_register['days'] as List?) ?? []).cast<Map<String, dynamic>>();
    final students = ((_register['students'] as List?) ?? []).cast<Map<String, dynamic>>();
    final monthSummary = (_register['monthSummary'] as Map<String, dynamic>?) ?? {};
    final todayStr = _register['today']?.toString() ?? '';
    final authState = ref.watch(authProvider);
    final isSectionScoped = authState.isClassScoped && authState.teachingScopes.any((s) => s.cohortId != null);
    final cohortOptions = _programId == null
        ? const <Map<String, dynamic>>[]
        : _cohorts.where((c) => '${c['program_id']}' == _programId).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String?>(
                    initialValue: _programId,
                    isExpanded: true,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Class / Program'),
                    items: _programs
                        .map((p) => DropdownMenuItem<String?>(value: '${p['id']}', child: Text('${p['name']}')))
                        .toList(),
                    onChanged: (v) {
                      setState(() {
                        _programId = v;
                        _cohortId = null;
                      });
                      _loadRegister();
                    },
                  ),
                ),
                if (cohortOptions.isNotEmpty)
                  SizedBox(
                    width: 165,
                    child: DropdownButtonFormField<String?>(
                      initialValue: cohortOptions.any((c) => '${c['id']}' == _cohortId) ? _cohortId : null,
                      isExpanded: true,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'Section / Batch'),
                      items: [
                        if (!isSectionScoped)
                          const DropdownMenuItem<String?>(value: null, child: Text('All Sections')),
                        ...cohortOptions.map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                      ],
                      onChanged: (v) {
                        setState(() => _cohortId = v);
                        _loadRegister();
                      },
                    ),
                  ),
                SizedBox(
                  width: 145,
                  child: DropdownButtonFormField<int>(
                    initialValue: _month,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Month'),
                    items: List.generate(12, (i) => DropdownMenuItem(value: i + 1, child: Text(_months[i]))),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _month = v);
                        _loadRegister();
                      }
                    },
                  ),
                ),
                SizedBox(
                  width: 105,
                  child: DropdownButtonFormField<int>(
                    initialValue: _year,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Year'),
                    items: [for (int y = 2024; y <= 2028; y++) DropdownMenuItem(value: y, child: Text('$y'))],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _year = v);
                        _loadRegister();
                      }
                    },
                  ),
                ),
                if (widget.canMark) ...[
                  FilterChip(
                    selected: _showQuickMark,
                    avatar: const Icon(Icons.flash_on_outlined, size: 16),
                    label: const Text('Today Quick-Mark'),
                    onSelected: (v) => setState(() => _showQuickMark = v),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _busyBulk ? null : _markTodayAllPresent,
                    icon: const Icon(Icons.done_all, size: 18),
                    label: const Text('Mark Today All Present'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busyBulk ? null : _sendAbsenteeAlerts,
                    icon: const Icon(Icons.chat_outlined, size: 18),
                    label: const Text('Send Absentee WhatsApp'),
                  ),
                ],
                if (_lastSavedBanner != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.check_circle_outline, size: 15, color: Color(0xFF16A34A)),
                    label: Text(_lastSavedBanner!, style: const TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (!_loading && _register.isNotEmpty) ...[
          ResponsiveKpiGrid(
            minTileWidth: 165,
            maxColumns: 4,
            children: [
              KpiCard(
                title: 'Total Students',
                value: '${monthSummary['totalStudents'] ?? students.length}',
                icon: Icons.groups_outlined,
              ),
              KpiCard(
                title: 'Class Days Conducted',
                value: '${monthSummary['workingDaysCount'] ?? 0} / ${monthSummary['scheduledWorkingDays'] ?? 0}',
                icon: Icons.calendar_today_outlined,
              ),
              KpiCard(
                title: 'Today (P / A / L)',
                value: '${monthSummary['todayPresent'] ?? 0} / ${monthSummary['todayAbsent'] ?? 0} / ${monthSummary['todayLeave'] ?? 0}',
                icon: Icons.today_outlined,
                color: const Color(0xFF15803D),
              ),
              KpiCard(
                title: 'Month Attendance %',
                value: '${monthSummary['averageAttendancePercentage'] ?? 0}%',
                icon: Icons.percent_rounded,
                color: const Color(0xFF16A34A),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (_loading)
          const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
        else if (students.isEmpty)
          const EmptyState(icon: Icons.grid_on_outlined, message: 'No active students found in this class.')
        else ...[
          if (widget.canMark && _showQuickMark && todayStr.isNotEmpty) ...[
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.flash_on_outlined, size: 18),
                        const SizedBox(width: 6),
                        Text('Fast Today Register — $todayStr', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                        const Spacer(),
                        if (_savingKeys.isNotEmpty)
                          const Text('Saving...', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...students.map((s) {
                      final dayKey = todayStr.split('-').last.replaceFirst(RegExp(r'^0'), '');
                      final dayMap = (s['days'] as Map<String, dynamic>?) ?? {};
                      final cur = dayMap[dayKey]?.toString() ?? '';
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          border: Border(top: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.35))),
                        ),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 160, maxWidth: 260),
                              child: Text(
                                '${s['fullName']} (${s['rollNumber'] ?? s['admissionNumber']})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                            ),
                            Wrap(
                              spacing: 6,
                              children: [
                                for (final opt in const [
                                  ('present', 'P', Color(0xFF166534), Color(0xFFDCFCE7)),
                                  ('absent', 'A', Color(0xFF991B1B), Color(0xFFFEE2E2)),
                                  ('leave', 'L', Color(0xFF92400E), Color(0xFFFEF3C7)),
                                  ('late', 'Lt', Color(0xFF5B21B6), Color(0xFFEDE9FE)),
                                ])
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => _setCell('${s['id']}', todayStr, opt.$1),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: cur == opt.$1 ? opt.$4 : Theme.of(context).colorScheme.surfaceContainer,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: cur == opt.$1 ? opt.$3 : Theme.of(context).dividerColor,
                                          width: cur == opt.$1 ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Text(
                                        opt.$2,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                          color: cur == opt.$1 ? opt.$3 : Theme.of(context).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Sticky Student Name Column
                  SizedBox(
                    width: 185,
                    child: Column(
                      children: [
                        Container(
                          height: 46,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
                          ),
                          child: const Text('Student / Roll No', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        ),
                        ...students.map((s) {
                          final sum = (s['summary'] as Map<String, dynamic>?) ?? {};
                          return Container(
                            height: 44,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.4))),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${s['fullName']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                                Text('Roll: ${s['rollNumber'] ?? s['admissionNumber']} • P:${sum['present'] ?? 0} A:${sum['absent'] ?? 0} • ${sum['percentage'] ?? 0}%',
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  // Scrollable Date Columns 1..31 + Totals
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ...days.map((d) {
                                final isToday = d['date'] == todayStr;
                                final isHoliday = d['isHoliday'] == true || d['isSunday'] == true;
                                return Tooltip(
                                  message: d['holidayTitle']?.toString() ?? (d['isSunday'] == true ? 'Sunday' : '${d['date']}'),
                                  child: Container(
                                    width: 40,
                                    height: 46,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isToday
                                          ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.22)
                                          : isHoliday
                                              ? Colors.amber.withValues(alpha: 0.12)
                                              : null,
                                      border: Border(
                                        left: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.3)),
                                        bottom: BorderSide(color: Theme.of(context).dividerColor),
                                      ),
                                    ),
                                    child: Text(
                                      '${d['day']}\n${d['weekday']}',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10,
                                        height: 1.15,
                                        fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                );
                              }),
                              Container(
                                width: 72,
                                height: 46,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  border: Border(
                                    left: BorderSide(color: Theme.of(context).dividerColor),
                                    bottom: BorderSide(color: Theme.of(context).dividerColor),
                                  ),
                                ),
                                child: const Text('P / A', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
                              ),
                            ],
                          ),
                          ...students.map((s) {
                            final dayMap = (s['days'] as Map<String, dynamic>?) ?? {};
                            final sum = (s['summary'] as Map<String, dynamic>?) ?? {};
                            return Row(
                              children: [
                                ...days.map((d) {
                                  final dayKey = '${d['day']}';
                                  final dateStr = '${d['date']}';
                                  final st = dayMap[dayKey]?.toString();
                                  final vis = _cellVisual(st);
                                  final isToday = dateStr == todayStr;
                                  final isHoliday = d['isHoliday'] == true || d['isSunday'] == true;

                                  return Container(
                                    width: 40,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: isToday
                                          ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.08)
                                          : isHoliday && st == null
                                              ? Colors.amber.withValues(alpha: 0.08)
                                              : null,
                                      border: Border(
                                        left: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.25)),
                                        bottom: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
                                      ),
                                    ),
                                    child: widget.canMark
                                        ? PopupMenuButton<String>(
                                            tooltip: '${s['fullName']} • $dateStr',
                                            padding: EdgeInsets.zero,
                                            onSelected: (choice) => _setCell('${s['id']}', dateStr, choice),
                                            itemBuilder: (_) => const [
                                              PopupMenuItem(value: 'present', child: Text('Present (P)')),
                                              PopupMenuItem(value: 'absent', child: Text('Absent (A)')),
                                              PopupMenuItem(value: 'leave', child: Text('Leave (L)')),
                                              PopupMenuItem(value: 'half_day', child: Text('Half Day (H)')),
                                              PopupMenuItem(value: 'late', child: Text('Late (Lt)')),
                                              PopupMenuItem(value: 'clear', child: Text('Clear')),
                                            ],
                                            child: Center(
                                              child: Container(
                                                width: 28,
                                                height: 28,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: vis.$2,
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(vis.$1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: vis.$3)),
                                              ),
                                            ),
                                          )
                                        : Center(
                                            child: Container(
                                              width: 28,
                                              height: 28,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: vis.$2,
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(vis.$1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: vis.$3)),
                                            ),
                                          ),
                                  );
                                }),
                                Container(
                                  width: 72,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    border: Border(
                                      left: BorderSide(color: Theme.of(context).dividerColor),
                                      bottom: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
                                    ),
                                  ),
                                  child: Text('${sum['present'] ?? 0} / ${sum['absent'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
