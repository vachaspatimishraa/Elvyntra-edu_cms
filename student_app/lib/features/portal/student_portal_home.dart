import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../shared/pdf_opener.dart';
import '../../core/auth/student_auth_provider.dart';
import '../../core/theme/student_theme_provider.dart';
import '../../shared/qr_code_widget.dart';
import '../../shared/student_brand_logo.dart';
import 'student_profile_screen.dart';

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
  List<Map<String, dynamic>> _marks = [];
  List<Map<String, dynamic>> _classwork = [];
  List<Map<String, dynamic>> _calendar = [];
  List<Map<String, dynamic>> _notices = [];
  int _unreadCount = 0;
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
        _marks = ((res[4]['marks'] as List?) ?? []).cast<Map<String, dynamic>>();
        _classwork = ((res[5]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _calendar = ((res[6]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _notices = ((res[7]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _unreadCount = (res[7]['unreadCount'] as num?)?.toInt() ?? 0;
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
      await openPdfBytes(bytes, name);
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final orientation = MediaQuery.orientationOf(context);
    final isWide = size.width >= 960 || (orientation == Orientation.landscape && size.width >= 720);
    return Scaffold(
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
                ),
                child: Row(
                  children: [
                    StudentBrandLogo(networkLogoUrl: auth.studentAppLogoUrl, size: 42, borderRadius: 11),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(auth.studentAppName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          Text(auth.orgName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: Text('PORTAL', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: cs.onSurfaceVariant)),
                    ),
                    for (int i = 0; i < _destinations.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: ListTile(
                          dense: true,
                          selected: _tabIndex == i,
                          selectedTileColor: cs.primaryContainer.withValues(alpha: 0.55),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          leading: _tabIndex == i ? _destinations[i].selectedIcon : _destinations[i].icon,
                          title: Text(_destinations[i].label, style: TextStyle(fontWeight: _tabIndex == i ? FontWeight.w700 : FontWeight.w500)),
                          onTap: () {
                            Navigator.pop(context);
                            setState(() => _tabIndex = i);
                          },
                        ),
                      ),
                    const Divider(height: 20),
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      leading: const Icon(Icons.person_outline),
                      title: const Text('My Profile & Password', style: TextStyle(fontWeight: FontWeight.w600)),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => StudentProfileScreen(home: _home)),
                        );
                      },
                    ),
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      leading: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                      title: Text(isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode'),
                      onTap: () => ref.read(studentThemeProvider.notifier).setMode(isDark ? ThemeMode.light : ThemeMode.dark),
                    ),
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      leading: const Icon(Icons.logout_rounded),
                      title: const Text('Log Out', style: TextStyle(fontWeight: FontWeight.w600)),
                      onTap: () {
                        Navigator.pop(context);
                        ref.read(studentAuthProvider.notifier).logout();
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(auth.studentAppName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            Text(
              '${auth.orgName} • ${auth.studentProfile?['admission_no'] ?? auth.user?['fullName'] ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications & Broadcasts',
            onPressed: () async {
              setState(() {
                _tabIndex = 5;
                _unreadCount = 0;
              });
              try {
                await ref.read(apiClientProvider).post('/student-portal/notices/mark-seen', data: {});
              } catch (_) {}
            },
            icon: Badge.count(
              count: _unreadCount,
              isLabelVisible: _unreadCount > 0,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 10),
            child: InkWell(
              key: const Key('student_profile_button'),
              borderRadius: BorderRadius.circular(999),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => StudentProfileScreen(home: _home)),
              ),
              child: Tooltip(
                message: 'My Profile',
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: cs.primary,
                  foregroundColor: cs.onPrimary,
                  child: Text(
                    (auth.user?['fullName']?.toString() ?? 'S').isNotEmpty
                        ? (auth.user?['fullName']?.toString() ?? 'S')[0].toUpperCase()
                        : 'S',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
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
    );
  }

  Future<void> _deleteClassworkItem(Map<String, dynamic> item) async {
    final id = '${item['id']}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from My List?'),
        content: Text(
          'Remove "${item['title'] ?? 'this item'}" from your Homework/Notes view?\n\n'
          'This only hides it from your Student ID — other students and teachers will not be affected.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiClientProvider).delete('/student-portal/classwork/$id');
      if (mounted) {
        setState(() => _classwork.removeWhere((c) => '${c['id']}' == id));
        _snack('Removed from your ID only');
      }
    } catch (e) {
      _snack('Failed to remove: $e', isError: true);
    }
  }

  Future<void> _clearAllClasswork() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Homework & Notes?'),
        content: const Text(
          'Remove all currently posted homework, notes, and materials from your Student ID?\n\n'
          'Other students and your teachers will still keep everything.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear My List')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiClientProvider).delete('/student-portal/classwork');
      if (mounted) {
        setState(() => _classwork = []);
        _snack('Cleared all homework & notes from your ID only');
      }
    } catch (e) {
      _snack('Failed to clear: $e', isError: true);
    }
  }

  Future<void> _openStudentNoticeDetail(Map<String, dynamic> n) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${n['title'] ?? 'Notification'}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  Chip(visualDensity: VisualDensity.compact, label: Text('${n['priority'] ?? 'normal'}')),
                  if (n['program_name'] != null)
                    Chip(visualDensity: VisualDensity.compact, label: Text('${n['program_name']}')),
                  if (n['target_cohort_name'] != null)
                    Chip(visualDensity: VisualDensity.compact, label: Text('${n['target_cohort_name']}')),
                ],
              ),
              const SizedBox(height: 12),
              Text('${n['body'] ?? ''}', style: const TextStyle(fontSize: 14.5, height: 1.45)),
              const SizedBox(height: 14),
              Text(
                'From: ${n['published_by_name'] ?? 'School'}\nPosted: ${n['created_at'] ?? '-'}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await _dismissStudentNotice('${n['id']}');
            },
            icon: const Icon(Icons.delete_outline, size: 17),
            label: const Text('Delete'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _dismissStudentNotice(String id) async {
    try {
      await ref.read(apiClientProvider).delete('/student-portal/notices/$id/dismiss');
      if (mounted) {
        setState(() => _notices.removeWhere((n) => '${n['id']}' == id));
        _snack('Notification deleted from your inbox');
      }
    } catch (e) {
      _snack('Failed to delete notification: $e', isError: true);
    }
  }

  Future<void> _clearAllStudentNotices() async {
    try {
      await ref.read(apiClientProvider).delete('/student-portal/notices/dismiss-all');
      if (mounted) {
        setState(() {
          _notices = [];
          _unreadCount = 0;
        });
        _snack('All notifications cleared');
      }
    } catch (e) {
      _snack('Failed to clear notifications: $e', isError: true);
    }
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
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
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
            if (_classwork.isNotEmpty)
              TextButton.icon(
                onPressed: _clearAllClasswork,
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Clear All'),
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
                    IconButton(
                      tooltip: 'Remove from My ID Only',
                      icon: const Icon(Icons.delete_outline, size: 19),
                      onPressed: () => _deleteClassworkItem(item),
                    ),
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
    final cs = Theme.of(context).colorScheme;
    final marksByExam = <String, List<Map<String, dynamic>>>{};
    for (final m in _marks) {
      final key = '${m['exam_name'] ?? 'Exam'}';
      marksByExam.putIfAbsent(key, () => []).add(m);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Exam Results & Report Cards', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        const SizedBox(height: 10),
        if (marksByExam.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Icon(Icons.assessment_outlined, color: cs.onSurfaceVariant),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('No published results yet. Your marks will appear here once posted by your teacher.')),
                ],
              ),
            ),
          )
        else
          ...marksByExam.entries.map((entry) {
            final rows = entry.value;
            double totalObt = 0;
            double totalMax = 0;
            bool anyFail = false;
            for (final r in rows) {
              final maxM = (r['max_marks'] as num?)?.toDouble() ?? 100;
              final passM = (r['passing_marks'] as num?)?.toDouble() ?? 33;
              final absent = (r['is_absent'] ?? 0) == 1;
              final obt = absent ? 0.0 : ((r['marks_obtained'] as num?)?.toDouble() ?? 0.0);
              totalObt += obt;
              totalMax += maxM;
              if (absent || obt < passM) anyFail = true;
            }
            final pct = totalMax > 0 ? (totalObt / totalMax) * 100 : 0.0;
            final grade = pct >= 90
                ? 'A+'
                : pct >= 80
                    ? 'A'
                    : pct >= 70
                        ? 'B+'
                        : pct >= 60
                            ? 'B'
                            : pct >= 50
                                ? 'C'
                                : pct >= 33
                                    ? 'D'
                                    : 'F';
            final statusColor = anyFail ? const Color(0xFFDC2626) : const Color(0xFF16A34A);

            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                            const SizedBox(height: 2),
                            Text(
                              'Total: ${totalObt.toStringAsFixed(totalObt % 1 == 0 ? 0 : 1)} / ${totalMax.toStringAsFixed(0)}  •  ${pct.toStringAsFixed(1)}%',
                              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text('Grade $grade', style: const TextStyle(fontWeight: FontWeight.w800)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                anyFail ? 'NEEDS IMPROVEMENT' : 'PASS',
                                style: TextStyle(color: statusColor, fontWeight: FontWeight.w800, fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (pct / 100).clamp(0.0, 1.0),
                        minHeight: 7,
                        backgroundColor: cs.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation(statusColor),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 38,
                        dataRowMinHeight: 40,
                        dataRowMaxHeight: 48,
                        columnSpacing: 18,
                        columns: const [
                          DataColumn(label: Text('Subject', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Marks', style: TextStyle(fontWeight: FontWeight.w700)), numeric: true),
                          DataColumn(label: Text('Max', style: TextStyle(fontWeight: FontWeight.w700)), numeric: true),
                          DataColumn(label: Text('Grade', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w700))),
                        ],
                        rows: rows.map((r) {
                          final absent = (r['is_absent'] ?? 0) == 1;
                          final obt = (r['marks_obtained'] as num?)?.toDouble() ?? 0;
                          final maxM = (r['max_marks'] as num?)?.toDouble() ?? 100;
                          final passM = (r['passing_marks'] as num?)?.toDouble() ?? 33;
                          final passed = !absent && obt >= passM;
                          return DataRow(cells: [
                            DataCell(Text('${r['subject_name'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(absent ? 'AB' : obt.toStringAsFixed(obt % 1 == 0 ? 0 : 1))),
                            DataCell(Text(maxM.toStringAsFixed(0))),
                            DataCell(Text('${r['grade'] ?? (absent ? 'AB' : '-')}', style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(
                              Text(
                                absent ? 'Absent' : (passed ? 'Pass' : 'Fail'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: passed ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ]);
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),

        const SizedBox(height: 18),
        const Text('Admit Cards', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        if (_admitCards.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No admit cards issued yet.')))
        else
          ..._admitCards.map((ac) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text('${ac['exam_name'] ?? 'Exam'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('Card: ${ac['admit_card_no'] ?? ac['card_no'] ?? '-'}  •  Seat: ${ac['seat_no'] ?? '-'}'),
                  trailing: FilledButton.tonalIcon(
                    onPressed: () => _downloadAndShowPdf('/exams/admit-cards/${ac['id']}/pdf', 'Admit_Card_${ac['admit_card_no'] ?? ac['id']}.pdf'),
                    icon: const Icon(Icons.open_in_new, size: 17),
                    label: const Text('Open PDF'),
                  ),
                ),
              )),

        const SizedBox(height: 18),
        const Text('Upcoming Exam Schedule', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        if (_exams.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No exams scheduled yet.')))
        else
          ..._exams.map((ex) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.event_note_outlined),
                  title: Text('${ex['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${ex['exam_type'] ?? 'Exam'}  •  ${ex['start_date'] ?? '-'}'),
                ),
              )),
      ],
    );
  }

  Widget _buildNoticesCalendarTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(child: Text('Notifications & Broadcasts', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            if (_notices.isNotEmpty)
              TextButton.icon(
                onPressed: _clearAllStudentNotices,
                icon: const Icon(Icons.clear_all, size: 18),
                label: const Text('Clear All'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_notices.isEmpty)
          const Text('No notifications or broadcasts available.')
        else
          ..._notices.map((n) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => _openStudentNoticeDetail(n),
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text('${n['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${n['body']}\n${n['published_by_name'] != null ? 'From: ${n['published_by_name']} • ' : ''}${n['created_at']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(visualDensity: VisualDensity.compact, label: Text('${n['priority'] ?? 'normal'}')),
                      IconButton(
                        tooltip: 'Delete Notification',
                        icon: const Icon(Icons.delete_outline, size: 19),
                        onPressed: () => _dismissStudentNotice('${n['id']}'),
                      ),
                    ],
                  ),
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
