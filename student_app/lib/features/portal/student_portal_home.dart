import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../../core/auth/student_auth_provider.dart';
import '../../core/theme/student_theme_provider.dart';
import '../../shared/qr_code_widget.dart';
import '../../shared/student_brand_logo.dart';

class StudentPortalHome extends ConsumerStatefulWidget {
  const StudentPortalHome({super.key});

  @override
  ConsumerState<StudentPortalHome> createState() => _StudentPortalHomeState();
}

class _StudentPortalHomeState extends ConsumerState<StudentPortalHome> {
  int _tabIndex = 0;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _home = {};
  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _timetable = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _exams = [];
  List<Map<String, dynamic>> _admitCards = [];
  List<Map<String, dynamic>> _classwork = [];
  List<Map<String, dynamic>> _calendar = [];
  List<Map<String, dynamic>> _notices = [];
  String _classworkFilter = 'all';

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadAll);
  }

  String _fmtCurrency(num? amount) =>
      NumberFormat.currency(locale: 'en_IN', symbol: 'Rs ', decimalDigits: 0).format(amount ?? 0);

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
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
        api.get('/student-portal/attendance'),
        api.get('/student-portal/timetable'),
        api.get('/student-portal/fees'),
        api.get('/student-portal/exams'),
        api.get('/student-portal/classwork'),
        api.get('/student-portal/calendar'),
        api.get('/student-portal/notices'),
      ]);
      if (!mounted) return;
      setState(() {
        _home = res[0];
        _attendance = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _timetable = ((res[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _invoices = ((res[3]['invoices'] as List?) ?? []).cast<Map<String, dynamic>>();
        _exams = ((res[4]['exams'] as List?) ?? []).cast<Map<String, dynamic>>();
        _admitCards = ((res[4]['admitCards'] as List?) ?? []).cast<Map<String, dynamic>>();
        _classwork = ((res[5]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _calendar = ((res[6]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  Future<void> _downloadAndShowPdf(String path, String name) async {
    try {
      final bytes = await ref.read(apiClientProvider).downloadBytes(path);
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
    } catch (e) {
      _snack('Failed to open PDF: $e', isError: true);
    }
  }

  Future<void> _toggleHomeworkDone(Map<String, dynamic> item) async {
    final id = '${item['id']}';
    final nextDone = (item['is_completed'] ?? 0) != 1;
    try {
      await ref.read(apiClientProvider).post('/student-portal/classwork/$id/complete', data: {'completed': nextDone});
      setState(() {
        _classwork = _classwork
            .map((c) => '${c['id']}' == id ? {...c, 'is_completed': nextDone ? 1 : 0} : c)
            .toList();
      });
    } catch (e) {
      _snack(e.toString(), isError: true);
    }
  }

  Future<void> _openChangePasswordDialog() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool saving = false;
    String? inlineError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Reset Personal Password'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: currentCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Current / Class Password *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New Password (min 6 chars) *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirm New Password *'),
                ),
                if (inlineError != null) ...[
                  const SizedBox(height: 8),
                  Text(inlineError!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12.5)),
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
                      if (newCtrl.text.length < 6 || newCtrl.text != confirmCtrl.text) {
                        setS(() => inlineError = 'Passwords must match and be at least 6 characters.');
                        return;
                      }
                      setS(() => saving = true);
                      try {
                        final res = await ref.read(apiClientProvider).post('/auth/change-password', data: {
                          'currentPassword': currentCtrl.text,
                          'newPassword': newCtrl.text,
                        });
                        await ref.read(studentAuthProvider.notifier).applyTokenUpdate(res['token']?.toString());
                        await ref.read(studentAuthProvider.notifier).refreshSession();
                        if (ctx.mounted) Navigator.pop(ctx);
                        _snack('Personal password updated!');
                      } catch (e) {
                        if (ctx.mounted) {
                          setS(() {
                            saving = false;
                            inlineError = e.toString();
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

  Future<void> _openProfileDialog(StudentAuthState auth) async {
    final stu = (_home['student'] as Map<String, dynamic>?) ?? auth.studentProfile ?? {};
    final fullName = '${stu['first_name'] ?? auth.user?['fullName'] ?? ''} ${stu['last_name'] ?? ''}'.trim();
    final userId = '${stu['admission_no'] ?? '-'}';
    final email = '${stu['email'] ?? auth.user?['email'] ?? '-'}';
    final phone = '${stu['phone'] ?? '-'}';
    final className = '${stu['program_name'] ?? '-'}${stu['cohort_name'] != null ? ' • ${stu['cohort_name']}' : ''}';
    final rollNo = '${stu['roll_no'] ?? '-'}';

    await showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, dialogRef, _) {
          final mode = dialogRef.watch(studentThemeProvider);
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Row(
              children: [
                CircleAvatar(
                  backgroundColor: cs.primary,
                  foregroundColor: cs.onPrimary,
                  child: Text(fullName.isNotEmpty ? fullName[0].toUpperCase() : 'S',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fullName.isEmpty ? 'Student' : fullName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Text('User ID: $userId', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.email_outlined, size: 18), title: const Text('Email'), subtitle: Text(email)),
                    ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.school_outlined, size: 18), title: const Text('Class & Section'), subtitle: Text(className)),
                    ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.numbers, size: 18), title: const Text('Roll No / Phone'), subtitle: Text('$rollNo • $phone')),
                    const Divider(height: 18),
                    const Text('Appearance', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 8),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto_outlined, size: 16)),
                        ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined, size: 16)),
                        ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined, size: 16)),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) => dialogRef.read(studentThemeProvider.notifier).setMode(s.first),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openChangePasswordDialog();
                      },
                      icon: const Icon(Icons.lock_reset_outlined, size: 18),
                      label: const Text('Reset Password'),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        ref.read(studentAuthProvider.notifier).logout();
                      },
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Log Out'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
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
    final auth = ref.watch(studentAuthProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 880;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 52,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12, top: 8, bottom: 8),
          child: Center(
            child: StudentBrandLogo(
              networkLogoUrl: auth.studentAppLogoUrl,
              size: 34,
              borderRadius: 9,
            ),
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(auth.studentAppName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            Text(
              '${auth.orgName} • ${auth.studentProfile?['admission_no'] ?? auth.user?['fullName'] ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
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
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: InkWell(
              key: const Key('student_profile_button'),
              borderRadius: BorderRadius.circular(999),
              onTap: () => _openProfileDialog(auth),
              child: CircleAvatar(
                radius: 17,
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                child: Text(
                  (auth.user?['fullName']?.toString() ?? 'S').isNotEmpty
                      ? (auth.user?['fullName']?.toString() ?? 'S')[0].toUpperCase()
                      : 'S',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ),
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
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 10),
                            FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : IndexedStack(
                        index: _tabIndex,
                        children: [
                          _buildHomeTab(auth),
                          _buildHomeworkTab(),
                          _buildAttendanceTab(),
                          _buildFeesTab(),
                          _buildExamsTab(),
                          _buildNoticesCalendarTab(),
                        ],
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

  Widget _buildHomeTab(StudentAuthState auth) {
    final stu = (_home['student'] as Map<String, dynamic>?) ?? {};
    final sum = (_home['summary'] as Map<String, dynamic>?) ?? {};
    final nextExam = _home['nextExam'] as Map<String, dynamic>?;
    final qrPayload = _home['qrPayload']?.toString() ?? 'ELVYNTRA-STUDENT';
    final fullName = '${stu['first_name'] ?? auth.user?['fullName'] ?? ''} ${stu['last_name'] ?? ''}'.trim();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (auth.mustChangePassword) ...[
          Card(
            color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.45),
            child: ListTile(
              leading: const Icon(Icons.lock_reset),
              title: const Text('Set your personal password', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('You signed in with a class common password.'),
              trailing: FilledButton(onPressed: _openChangePasswordDialog, child: const Text('Reset')),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 16,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fullName, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('${stu['program_name'] ?? 'Class'}${stu['cohort_name'] != null ? ' • ${stu['cohort_name']}' : ''}'),
                    Text('ID: ${stu['admission_no'] ?? '-'} • Roll: ${stu['roll_no'] ?? '-'}',
                        style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                ),
                StudentQrBox(data: qrPayload, size: 88),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _kpiTile('Attendance', '${sum['attendancePct'] ?? 0}%', Icons.fact_check_outlined),
            _kpiTile('Pending Fees', _fmtCurrency(sum['pendingFeeAmount'] as num?), Icons.payments_outlined),
            _kpiTile('Homework', '${sum['pendingHomeworkCount'] ?? 0} pending', Icons.menu_book_outlined),
            _kpiTile('Next Exam', nextExam != null ? '${nextExam['name']}' : 'None', Icons.assignment_outlined),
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
                    TextButton(onPressed: () => setState(() => _tabIndex = 5), child: const Text('View All')),
                  ],
                ),
                if (_notices.isEmpty)
                  const Padding(padding: EdgeInsets.only(top: 6), child: Text('No notifications yet.'))
                else
                  ..._notices.take(3).map((n) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.notifications_active_outlined, size: 20),
                        title: Text('${n['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${n['body']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                      )),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _kpiTile(String title, String value, IconData icon) {
    return SizedBox(
      width: 175,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 6),
              Text(title, style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 2),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ],
          ),
        ),
      ),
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
          const Card(child: Padding(padding: EdgeInsets.all(24), child: Text('No homework, notes, or results posted yet.')))
        else
          ...filtered.map((item) {
            final done = (item['is_completed'] ?? 0) == 1;
            final hasAttachment = (item['attachment_url']?.toString() ?? '').isNotEmpty;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('${item['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  '${item['resource_type']} ${item['subject_name'] != null ? '• ${item['subject_name']}' : ''}'
                  '${(item['description']?.toString() ?? '').isNotEmpty ? '\n${item['description']}' : ''}',
                ),
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    if (hasAttachment)
                      IconButton(
                        tooltip: 'Open PDF / Attachment',
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        onPressed: () => _downloadAndShowPdf('${item['attachment_url']}', '${item['attachment_name'] ?? 'document.pdf'}'),
                      ),
                    if (item['resource_type'] == 'homework' || item['resource_type'] == 'assignment')
                      Checkbox(value: done, onChanged: (_) => _toggleHomeworkDone(item)),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildAttendanceTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Timetable', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (_timetable.isEmpty)
          const Text('No timetable slots scheduled.')
        else
          ..._timetable.map((t) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Text('${t['day_of_week']} • ${t['start_time']} - ${t['end_time']}'),
                  subtitle: Text('${t['subject_name'] ?? ''} ${t['room_no'] != null ? '• Room ${t['room_no']}' : ''}'),
                ),
              )),
        const SizedBox(height: 16),
        const Text('Attendance History', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (_attendance.isEmpty)
          const Text('No attendance records yet.')
        else
          ..._attendance.map((a) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Text('${a['attendance_date']}'),
                  trailing: Chip(label: Text('${a['status']}')),
                ),
              )),
      ],
    );
  }

  Widget _buildFeesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Fee Invoices & Receipts', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (_invoices.isEmpty)
          const Text('No fee invoices found.')
        else
          ..._invoices.map((inv) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('${inv['invoice_no']} (${inv['status']})'),
                  subtitle: Text('Total: ${_fmtCurrency(inv['total_amount'] as num?)} • Paid: ${_fmtCurrency(inv['paid_amount'] as num?)}'),
                  trailing: IconButton(
                    tooltip: 'Download Invoice/Receipt',
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    onPressed: () => _downloadAndShowPdf('/fees/invoices/${inv['id']}/pdf', '${inv['invoice_no']}.pdf'),
                  ),
                ),
              )),
      ],
    );
  }

  Widget _buildExamsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Exams & Admit Cards', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        if (_admitCards.isNotEmpty) ...[
          ..._admitCards.map((ac) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('Admit Card: ${ac['exam_name'] ?? 'Exam'}'),
                  subtitle: Text('Roll: ${ac['roll_no'] ?? '-'} • Card: ${ac['card_no'] ?? '-'}'),
                  trailing: FilledButton.tonalIcon(
                    onPressed: () => _downloadAndShowPdf('/exams/admit-cards/${ac['id']}/pdf', 'Admit_Card.pdf'),
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: const Text('PDF'),
                  ),
                ),
              )),
        ],
        if (_exams.isEmpty)
          const Text('No exams scheduled yet.')
        else
          ..._exams.map((ex) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('${ex['name']}'),
                  subtitle: Text('${ex['exam_type']} • ${ex['start_date'] ?? '-'}'),
                ),
              )),
      ],
    );
  }

  Widget _buildNoticesCalendarTab() {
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
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text('${n['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${n['body']}\n${n['published_by_name'] != null ? 'From: ${n['published_by_name']} • ' : ''}${n['created_at']}'),
                  trailing: Chip(label: Text('${n['priority'] ?? 'normal'}')),
                ),
              )),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(child: Text('Academic Calendar', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            FilledButton.icon(
              onPressed: () => _downloadAndShowPdf('/student-portal/calendar/pdf', 'Academic_Calendar.pdf'),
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
                ),
              )),
      ],
    );
  }
}
