import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/auth/auth_models.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/theme_provider.dart';
import '../../shared/widgets/qr_code_box.dart';
import '../../shared/widgets/ui_kit.dart';

class StudentPortalShell extends ConsumerStatefulWidget {
  const StudentPortalShell({super.key});

  @override
  ConsumerState<StudentPortalShell> createState() => _StudentPortalShellState();
}

class _StudentPortalShellState extends ConsumerState<StudentPortalShell> {
  int _tabIndex = 0;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _home = {};
  Map<String, dynamic> _attendance = {};
  List<Map<String, dynamic>> _timetable = [];
  Map<String, dynamic> _fees = {};
  Map<String, dynamic> _exams = {};
  List<Map<String, dynamic>> _calendar = [];
  List<Map<String, dynamic>> _classwork = [];
  List<Map<String, dynamic>> _notices = [];

  String _classworkFilter = 'all';
  int _attTimetableSegment = 0; // 0 = Attendance, 1 = Timetable
  String _attMonth =
      '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = ref.read(apiClientProvider);
    try {
      final res = await Future.wait([
        api.get('/student-portal/me'),
        api.get('/student-portal/attendance', query: {'month': _attMonth}),
        api.get('/student-portal/timetable'),
        api.get('/student-portal/fees'),
        api.get('/student-portal/exams'),
        api.get('/student-portal/calendar'),
        api.get('/student-portal/classwork'),
        api.get('/student-portal/notices'),
      ]);
      if (!mounted) return;
      setState(() {
        _home = res[0];
        _attendance = res[1];
        _timetable = ((res[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _fees = res[3];
        _exams = res[4];
        _calendar = ((res[5]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _classwork = ((res[6]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _notices = ((res[7]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadAttendanceForMonth(String month) async {
    setState(() => _attMonth = month);
    try {
      final res = await ref.read(apiClientProvider).get('/student-portal/attendance', query: {'month': month});
      if (mounted) setState(() => _attendance = res);
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _toggleHomeworkDone(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    final nextDone = (item['is_completed'] ?? 0) == 0;
    try {
      await ref.read(apiClientProvider).post('/student-portal/classwork/$id/complete', data: {
        'completed': nextDone,
      });
      if (!mounted) return;
      setState(() {
        _classwork = _classwork
            .map((e) => e['id'] == id ? {...e, 'is_completed': nextDone ? 1 : 0} : e)
            .toList();
      });
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _openCalendarPdf() async {
    try {
      final bytes = await ref.read(apiClientProvider).downloadBytes('/student-portal/calendar/pdf');
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (e) {
      if (mounted) showAppSnack(context, 'Could not load Calendar PDF: $e', isError: true);
    }
  }

  Future<void> _openAttachment(Map<String, dynamic> item) async {
    final url = item['attachment_url']?.toString() ?? '';
    if (url.isEmpty) return;
    if (url.startsWith('/api/v1/')) {
      final relPath = url.replaceFirst('/api/v1', '');
      try {
        final bytes = await ref.read(apiClientProvider).downloadBytes(relPath);
        final name = item['attachment_name']?.toString() ?? 'attachment.pdf';
        if (name.toLowerCase().endsWith('.pdf')) {
          await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
        } else {
          await Printing.sharePdf(bytes: bytes, filename: name);
        }
        return;
      } catch (e) {
        if (mounted) showAppSnack(context, e.toString(), isError: true);
        return;
      }
    }
    final uri = Uri.tryParse(AppConfig.resolveUrl(url));
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _launchUpiPay(Map<String, dynamic> payLink) async {
    final upiUrl = payLink['upiIntentUrl']?.toString();
    final upiId = payLink['upiId']?.toString() ?? '';
    if (upiUrl != null && upiUrl.isNotEmpty) {
      final uri = Uri.tryParse(upiUrl);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('UPI Fee Payment Details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Invoice: ${payLink['invoiceNumber'] ?? '-'}'),
            const SizedBox(height: 6),
            Text('Payee: ${payLink['payeeName'] ?? '-'}'),
            const SizedBox(height: 6),
            SelectableText('UPI ID: ${upiId.isEmpty ? 'Not configured by institution' : upiId}'),
            const SizedBox(height: 6),
            Text('Amount Due: ${formatCurrency(payLink['amountDue'] as num?)}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  static const _destinations = [
    NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
    NavigationDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: 'Homework'),
    NavigationDestination(icon: Icon(Icons.calendar_view_week_outlined), selectedIcon: Icon(Icons.calendar_view_week), label: 'Attendance'),
    NavigationDestination(icon: Icon(Icons.payments_outlined), selectedIcon: Icon(Icons.payments), label: 'Fees'),
    NavigationDestination(icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment), label: 'Exams'),
    NavigationDestination(icon: Icon(Icons.notifications_outlined), selectedIcon: Icon(Icons.notifications), label: 'Notices'),
  ];

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 880;
    final orgName = auth.activeOrg?.name ?? auth.effectiveTitle;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            BrandLogoAvatar(
              networkLogoUrl: auth.activeOrg?.logoUrl,
              size: 32,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(orgName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Text('Student App • ${auth.studentProfile?['admission_number'] ?? auth.user?.fullName ?? ''}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications & Broadcasts',
            onPressed: () => setState(() => _tabIndex = 5),
            icon: Badge.count(
              count: _notices.length,
              isLabelVisible: _notices.isNotEmpty,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(tooltip: 'Reset Password', onPressed: _openChangePasswordDialog, icon: const Icon(Icons.lock_reset)),
          IconButton(tooltip: 'Refresh', onPressed: _loadAll, icon: const Icon(Icons.refresh)),
          const ThemeToggleButton(),
          IconButton(
            tooltip: 'Sign Out',
            onPressed: () => ref.read(authProvider.notifier).logout(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Row(
        children: [
          if (isWide)
            NavigationRail(
              selectedIndex: _tabIndex,
              onDestinationSelected: (i) => setState(() => _tabIndex = i),
              labelType: NavigationRailLabelType.all,
              destinations: _destinations
                  .map((d) => NavigationRailDestination(icon: d.icon, selectedIcon: d.selectedIcon, label: Text(d.label)))
                  .toList(),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadAll,
                        child: IndexedStack(
                          index: _tabIndex,
                          children: [
                            _buildHomeTab(auth),
                            _buildHomeworkTab(),
                            _buildAttendanceTimetableTab(),
                            _buildFeesTab(),
                            _buildExamsTab(),
                            _buildCalendarNoticesTab(),
                          ],
                        ),
                      ),
          ),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (i) => setState(() => _tabIndex = i),
              destinations: _destinations,
            ),
    );
  }

  Future<void> _openChangePasswordDialog() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool saving = false;
    String? inlineError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Reset Personal Password'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: currentCtrl,
                  obscureText: obscureCurrent,
                  decoration: InputDecoration(
                    labelText: 'Current Password',
                    suffixIcon: IconButton(
                      onPressed: () => setS(() => obscureCurrent = !obscureCurrent),
                      icon: Icon(obscureCurrent ? Icons.visibility_off : Icons.visibility),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: obscureNew,
                  decoration: InputDecoration(
                    labelText: 'New Password (min 6 chars)',
                    suffixIcon: IconButton(
                      onPressed: () => setS(() => obscureNew = !obscureNew),
                      icon: Icon(obscureNew ? Icons.visibility_off : Icons.visibility),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: obscureNew,
                  decoration: const InputDecoration(labelText: 'Confirm New Password'),
                ),
                if (inlineError != null) ...[
                  const SizedBox(height: 8),
                  Text(inlineError!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (currentCtrl.text.length < 4) {
                        setS(() => inlineError = 'Enter your current password.');
                        return;
                      }
                      if (newCtrl.text.length < 6) {
                        setS(() => inlineError = 'New password must be at least 6 characters.');
                        return;
                      }
                      if (newCtrl.text != confirmCtrl.text) {
                        setS(() => inlineError = 'Passwords do not match.');
                        return;
                      }
                      setS(() {
                        saving = true;
                        inlineError = null;
                      });
                      try {
                        final res = await ref.read(apiClientProvider).post('/auth/change-password', data: {
                          'currentPassword': currentCtrl.text,
                          'newPassword': newCtrl.text,
                        });
                        await ref.read(authProvider.notifier).applyTokenUpdate(res['token']?.toString());
                        await ref.read(authProvider.notifier).refreshSession();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) showAppSnack(context, 'Personal password updated!');
                      } catch (e) {
                        if (ctx.mounted) {
                          setS(() {
                            saving = false;
                            inlineError = e.toString().replaceFirst('Exception: ', '');
                          });
                        }
                      }
                    },
              child: const Text('Save Password'),
            ),
          ],
        ),
      ),
    );
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  Widget _buildHomeTab(AuthState auth) {
    final stu = (_home['student'] as Map<String, dynamic>?) ?? {};
    final sum = (_home['summary'] as Map<String, dynamic>?) ?? {};
    final events = ((_home['upcomingEvents'] as List?) ?? []).cast<Map<String, dynamic>>();
    final nextExam = _home['nextExam'] as Map<String, dynamic>?;
    final qrPayload = _home['qrPayload']?.toString() ?? 'ELVYNTRA-STUDENT';
    final fullName = '${stu['first_name'] ?? auth.user?.fullName ?? ''} ${stu['last_name'] ?? ''}'.trim();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (auth.user?.mustChangePassword == true) ...[
          Card(
            color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.45),
            child: ListTile(
              leading: const Icon(Icons.lock_reset),
              title: const Text('You signed in with a class common password', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Set your own personal password to secure your Student App account.'),
              trailing: FilledButton(onPressed: _openChangePasswordDialog, child: const Text('Reset Password')),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 16,
              runSpacing: 16,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fullName, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('${stu['program_name'] ?? 'Class'} ${stu['cohort_name'] != null ? '• ${stu['cohort_name']}' : ''}'),
                    const SizedBox(height: 4),
                    Text('Admission No: ${stu['admission_no'] ?? '-'}  •  Roll No: ${stu['roll_no'] ?? '-'}',
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      StatusBadge(stu['session_name']?.toString() ?? auth.activeSessionName),
                      if (stu['branch_name'] != null) StatusBadge('${stu['branch_name']}'),
                    ]),
                  ],
                ),
                Column(
                  children: [
                    QrCodeBox(data: qrPayload, size: 96),
                    const SizedBox(height: 4),
                    const Text('Digital Student ID', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ResponsiveKpiGrid(
          minTileWidth: 165,
          maxColumns: 4,
          children: [
            KpiCard(
              title: 'Attendance',
              value: '${sum['attendancePct'] ?? 0}%',
              subtitle: '${sum['presentDays'] ?? 0}/${sum['totalMarkedDays'] ?? 0} days',
              icon: Icons.fact_check_outlined,
              color: const Color(0xFF16A34A),
            ),
            KpiCard(
              title: 'Pending Fees',
              value: formatCurrency(sum['pendingFeeAmount'] as num?),
              subtitle: sum['nextFeeDueDate'] != null ? 'Due ${sum['nextFeeDueDate']}' : 'All cleared',
              icon: Icons.payments_outlined,
              color: (sum['pendingFeeAmount'] ?? 0) > 0 ? const Color(0xFFD97706) : const Color(0xFF16A34A),
            ),
            KpiCard(
              title: 'Pending Homework',
              value: '${sum['pendingHomeworkCount'] ?? 0}',
              subtitle: 'Tap Homework tab',
              icon: Icons.menu_book_outlined,
            ),
            KpiCard(
              title: 'Next Exam',
              value: nextExam != null ? '${nextExam['name']}' : 'None scheduled',
              subtitle: nextExam != null ? '${nextExam['start_date']}' : 'Check Exams tab',
              icon: Icons.assignment_outlined,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.campaign_outlined, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Broadcasts & Notifications', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _tabIndex = 5),
                      child: const Text('View All'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_notices.isEmpty)
                  const Text('No notifications or broadcasts yet.')
                else
                  ..._notices.take(3).map((n) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          n['priority'] == 'urgent' ? Icons.priority_high_rounded : Icons.notifications_active_outlined,
                          color: n['priority'] == 'urgent' ? Colors.redAccent : null,
                        ),
                        title: Text('${n['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${n['body']}'
                          '${n['published_by_name'] != null ? '\nFrom: ${n['published_by_name']}' : ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: StatusBadge('${n['priority'] ?? 'normal'}'),
                      )),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: Text('Upcoming Academic Events', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                    TextButton.icon(onPressed: _openCalendarPdf, icon: const Icon(Icons.picture_as_pdf_outlined, size: 18), label: const Text('Calendar PDF')),
                  ],
                ),
                const Divider(),
                if (events.isEmpty)
                  const Padding(padding: EdgeInsets.all(12), child: Text('No upcoming events on the academic calendar.'))
                else
                  ...events.map((e) => ListTile(
                        dense: true,
                        leading: Icon(e['is_holiday'] == 1 ? Icons.beach_access_outlined : Icons.event_outlined),
                        title: Text('${e['title']}'),
                        subtitle: Text('${e['start_date']}${e['end_date'] != e['start_date'] ? ' to ${e['end_date']}' : ''}'),
                        trailing: StatusBadge('${e['event_type']}'),
                      )),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHomeworkTab() {
    final filtered = _classworkFilter == 'all'
        ? _classwork
        : _classwork.where((c) => c['resource_type'] == _classworkFilter).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in ['all', 'homework', 'classwork', 'notes', 'assignment', 'material', 'result'])
              ChoiceChip(
                label: Text(t[0].toUpperCase() + t.substring(1)),
                selected: _classworkFilter == t,
                onSelected: (_) => setState(() => _classworkFilter = t),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const EmptyState(icon: Icons.menu_book_outlined, message: 'No homework or study notes posted yet.')
        else
          ...filtered.map((item) {
            final done = (item['is_completed'] ?? 0) == 1;
            final hasAttachment = (item['attachment_url']?.toString() ?? '').isNotEmpty;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        StatusBadge('${item['resource_type']}'),
                        const SizedBox(width: 8),
                        if (item['subject_name'] != null)
                          Chip(label: Text('${item['subject_name']}'), visualDensity: VisualDensity.compact),
                        const Spacer(),
                        if (item['resource_type'] == 'homework' || item['resource_type'] == 'assignment')
                          CheckboxListTile(
                            value: done,
                            onChanged: (_) => _toggleHomeworkDone(item),
                            title: Text(done ? 'Done' : 'Mark Done', style: const TextStyle(fontSize: 12)),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                          ).let((w) => SizedBox(width: 125, child: w)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('${item['title']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    if ((item['description']?.toString() ?? '').isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('${item['description']}'),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (item['posted_by_name'] != null) Text('By ${item['posted_by_name']}', style: const TextStyle(fontSize: 12)),
                        if (item['due_date'] != null) Text('Due: ${item['due_date']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        if (hasAttachment)
                          OutlinedButton.icon(
                            onPressed: () => _openAttachment(item),
                            icon: const Icon(Icons.attach_file, size: 16),
                            label: Text(item['attachment_name']?.toString() ?? 'Open Attachment'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildAttendanceTimetableTab() {
    final sum = (_attendance['summary'] as Map<String, dynamic>?) ?? {};
    final attItems = ((_attendance['items'] as List?) ?? []).cast<Map<String, dynamic>>();
    final days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('My Attendance'), icon: Icon(Icons.fact_check_outlined)),
            ButtonSegment(value: 1, label: Text('Class Timetable'), icon: Icon(Icons.schedule_outlined)),
          ],
          selected: {_attTimetableSegment},
          onSelectionChanged: (s) => setState(() => _attTimetableSegment = s.first),
        ),
        const SizedBox(height: 14),
        if (_attTimetableSegment == 0) ...[
          Row(
            children: [
              const Text('Month:', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final parts = _attMonth.split('-');
                  final dt = DateTime(int.parse(parts[0]), int.parse(parts[1]));
                  final prev = DateTime(dt.year, dt.month - 1);
                  await _loadAttendanceForMonth('${prev.year}-${prev.month.toString().padLeft(2, '0')}');
                },
                icon: const Icon(Icons.chevron_left),
                label: Text(_attMonth),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: () async {
                  final parts = _attMonth.split('-');
                  final dt = DateTime(int.parse(parts[0]), int.parse(parts[1]));
                  final next = DateTime(dt.year, dt.month + 1);
                  await _loadAttendanceForMonth('${next.year}-${next.month.toString().padLeft(2, '0')}');
                },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(label: Text('Attendance: ${sum['percentage'] ?? 0}%')),
              Chip(label: Text('Present: ${sum['present'] ?? 0}')),
              Chip(label: Text('Absent: ${sum['absent'] ?? 0}')),
              Chip(label: Text('Leave: ${sum['leave'] ?? 0}')),
            ],
          ),
          const SizedBox(height: 10),
          if (attItems.isEmpty)
            const EmptyState(icon: Icons.event_available_outlined, message: 'No attendance records for this month.')
          else
            ...attItems.map((row) => Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text('${row['attendance_date']}'),
                    subtitle: row['remarks'] != null ? Text('${row['remarks']}') : null,
                    trailing: StatusBadge('${row['status']}'),
                  ),
                )),
        ] else ...[
          if (_timetable.isEmpty)
            const EmptyState(icon: Icons.schedule_outlined, message: 'No timetable published for your class yet.')
          else
            ...List.generate(6, (idx) {
              final daySlots = _timetable.where((t) => '${t['day_of_week']}' == '${idx + 1}').toList();
              if (daySlots.isEmpty) return const SizedBox.shrink();
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(days[idx], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      const Divider(),
                      ...daySlots.map((slot) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Text('${slot['start_time']} - ${slot['end_time']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            title: Text('${slot['subject_name'] ?? 'Subject'}'),
                            subtitle: Text('${slot['teacher_name'] ?? ''} ${slot['room_no'] != null ? '• Room ${slot['room_no']}' : ''}'),
                          )),
                    ],
                  ),
                ),
              );
            }),
        ],
      ],
    );
  }

  Widget _buildFeesTab() {
    final invoices = ((_fees['invoices'] as List?) ?? []).cast<Map<String, dynamic>>();
    final payments = ((_fees['payments'] as List?) ?? []).cast<Map<String, dynamic>>();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Fee Invoices', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (invoices.isEmpty)
          const EmptyState(icon: Icons.receipt_long_outlined, message: 'No fee invoices assigned yet.')
        else
          ...invoices.map((inv) {
            final balance = (inv['balance'] as num?)?.toDouble() ?? 0;
            final payLink = inv['paymentLink'] as Map<String, dynamic>?;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('${inv['title']} (${inv['invoice_no']})', style: const TextStyle(fontWeight: FontWeight.w700))),
                        StatusBadge('${inv['status']}'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('Due Date: ${inv['due_date']}  •  Total: ${formatCurrency(inv['total_amount'] as num?)}  •  Paid: ${formatCurrency(inv['paid_amount'] as num?)}'),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text('Balance: ${formatCurrency(balance)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        const Spacer(),
                        if (balance > 0 && payLink != null)
                          FilledButton.icon(
                            onPressed: () => _launchUpiPay(payLink),
                            icon: const Icon(Icons.qr_code_2, size: 18),
                            label: const Text('Pay via UPI'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 16),
        const Text('Payment Receipts', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (payments.isEmpty)
          const Text('No payments recorded yet.')
        else
          ...payments.map((p) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.verified_outlined, color: Color(0xFF16A34A)),
                  title: Text('Receipt ${p['receipt_no']} • ${formatCurrency(p['amount'] as num?)}'),
                  subtitle: Text('Invoice ${p['invoice_no']} • ${p['payment_mode']} • ${p['paid_at']}'),
                ),
              )),
      ],
    );
  }

  Widget _buildExamsTab() {
    final examsList = ((_exams['exams'] as List?) ?? []).cast<Map<String, dynamic>>();
    final admitCards = ((_exams['admitCards'] as List?) ?? []).cast<Map<String, dynamic>>();
    final marks = ((_exams['marks'] as List?) ?? []).cast<Map<String, dynamic>>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Admit Cards', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (admitCards.isEmpty)
          const Text('No admit cards issued yet.')
        else
          ...admitCards.map((ac) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text('${ac['exam_name']} • Roll: ${ac['roll_number'] ?? '-'}'),
                  subtitle: Text('${ac['start_date']} to ${ac['end_date']} • Room: ${ac['exam_center'] ?? '-'}'),
                  trailing: StatusBadge('${ac['status']}'),
                ),
              )),
        const SizedBox(height: 16),
        const Text('Exam Timetable', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (examsList.isEmpty)
          const Text('No exams scheduled for your class yet.')
        else
          ...examsList.map((ex) {
            final slots = ((ex['slots'] as List?) ?? []).cast<Map<String, dynamic>>();
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('${ex['name']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                        StatusBadge('${ex['exam_type']}'),
                      ],
                    ),
                    const Divider(),
                    if (slots.isEmpty)
                      const Text('Exam dates pending.')
                    else
                      ...slots.map((s) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${s['subject_name']}'),
                            subtitle: Text('${s['exam_date']} • ${s['start_time']} - ${s['end_time']}'),
                            trailing: Text('Max ${s['max_marks']}'),
                          )),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 16),
        const Text('Exam Results & Marks', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (marks.isEmpty)
          const Text('No published exam marks yet.')
        else
          ...marks.map((m) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Text('${m['exam_name']} — ${m['subject_name']}'),
                  subtitle: m['remarks'] != null ? Text('${m['remarks']}') : null,
                  trailing: Text(
                    m['is_absent'] == 1 ? 'ABSENT' : '${m['marks_obtained'] ?? '-'} / ${m['max_marks']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              )),
      ],
    );
  }

  Widget _buildCalendarNoticesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Notifications & Broadcasts', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (_notices.isEmpty)
          const Text('No notifications or broadcasts available.')
        else
          ..._notices.map((n) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    n['priority'] == 'urgent' ? Icons.campaign : Icons.notifications_outlined,
                    color: n['priority'] == 'urgent' ? Colors.redAccent : null,
                  ),
                  title: Text('${n['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${n['body']}\n'
                    '${n['published_by_name'] != null ? 'From: ${n['published_by_name']} • ' : ''}'
                    '${n['created_at']}',
                  ),
                  trailing: StatusBadge('${n['priority'] ?? 'normal'}'),
                ),
              )),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(child: Text('Academic Calendar', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            FilledButton.icon(
              onPressed: _openCalendarPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Download PDF'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_calendar.isEmpty)
          const Text('No academic calendar events posted yet.')
        else
          ..._calendar.map((e) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Icon(e['is_holiday'] == 1 ? Icons.beach_access_outlined : Icons.event_outlined),
                  title: Text('${e['title']}'),
                  subtitle: Text('${e['start_date']}${e['end_date'] != e['start_date'] ? ' to ${e['end_date']}' : ''}'),
                  trailing: StatusBadge('${e['event_type']}'),
                ),
              )),
      ],
    );
  }
}

extension _WidgetLet on Widget {
  T let<T>(T Function(Widget w) fn) => fn(this);
}
