import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/qr_code_box.dart';
import '../../../shared/widgets/ui_kit.dart';
import 'broadcast_dialog.dart';

class EmployeeWorkspaceCard extends ConsumerStatefulWidget {
  final Map<String, dynamic> workspace;
  final VoidCallback onRefresh;

  const EmployeeWorkspaceCard({
    super.key,
    required this.workspace,
    required this.onRefresh,
  });

  @override
  ConsumerState<EmployeeWorkspaceCard> createState() => _EmployeeWorkspaceCardState();
}

class _EmployeeWorkspaceCardState extends ConsumerState<EmployeeWorkspaceCard> {
  bool _punching = false;
  bool _uploadingNotes = false;

  Future<void> _openQuickUploadNotesDialog() async {
    setState(() => _uploadingNotes = true);
    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait([
        api.get('/academics/programs'),
        api.get('/academics/cohorts'),
        api.get('/academics/subjects'),
      ]);
      final programs = ((results[0]['items'] as List?) ?? []).whereType<Map<String, dynamic>>().toList();
      final cohorts = ((results[1]['items'] as List?) ?? []).whereType<Map<String, dynamic>>().toList();
      final subjects = ((results[2]['items'] as List?) ?? []).whereType<Map<String, dynamic>>().toList();

      if (!mounted) return;
      setState(() => _uploadingNotes = false);

      if (programs.isEmpty) {
        showAppSnack(context, 'No classes assigned to your account yet.', isError: true);
        return;
      }

      String programId = programs.first['id']?.toString() ?? '';
      String? cohortId;
      String? subjectId;
      String resourceType = 'notes';
      final titleCtrl = TextEditingController();
      final descCtrl = TextEditingController();
      String? pickedFileName;
      Uint8List? pickedFileBytes;
      bool submitting = false;

      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) {
            final progCohorts = cohorts.where((c) => c['program_id']?.toString() == programId).toList();
            final progSubjects = subjects.where((s) => s['program_id']?.toString() == programId).toList();
            if (subjectId == null && progSubjects.length == 1) {
              subjectId = progSubjects.first['id']?.toString();
            }
            return AlertDialog(
              insetPadding: AppResponsive.dialogInsetPadding(ctx),
              title: const Text('Upload Notes / Homework PDF'),
              content: AppResponsive.alertContent(
                ctx,
                maxWidth: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: programs.any((p) => p['id']?.toString() == programId) ? programId : null,
                        decoration: const InputDecoration(labelText: 'Class / Program *'),
                        items: programs
                            .map((p) => DropdownMenuItem(
                                  value: p['id']?.toString() ?? '',
                                  child: Text(p['display_name']?.toString() ?? p['name']?.toString() ?? ''),
                                ))
                            .toList(),
                        onChanged: submitting
                            ? null
                            : (v) => setS(() {
                                  programId = v ?? '';
                                  cohortId = null;
                                  subjectId = null;
                                }),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String?>(
                              initialValue: progCohorts.any((c) => c['id']?.toString() == cohortId) ? cohortId : null,
                              decoration: const InputDecoration(labelText: 'Section (Optional)'),
                              items: [
                                const DropdownMenuItem<String?>(value: null, child: Text('All Sections')),
                                ...progCohorts.map((c) => DropdownMenuItem<String?>(
                                      value: c['id']?.toString(),
                                      child: Text(c['name']?.toString() ?? ''),
                                    )),
                              ],
                              onChanged: submitting ? null : (v) => setS(() => cohortId = v),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Builder(builder: (_) {
                              final auth = ref.read(authProvider);
                              final isSubjectRestricted =
                                  auth.isClassScoped && auth.teachingScopes.any((s) => s.subjectId != null);
                              if (isSubjectRestricted &&
                                  progSubjects.isNotEmpty &&
                                  (subjectId == null || !progSubjects.any((s) => s['id']?.toString() == subjectId))) {
                                subjectId = progSubjects.first['id']?.toString();
                              }
                              return DropdownButtonFormField<String?>(
                                initialValue: progSubjects.any((s) => s['id']?.toString() == subjectId) ? subjectId : null,
                                decoration: InputDecoration(labelText: isSubjectRestricted ? 'Subject *' : 'Subject'),
                                items: [
                                  if (!isSubjectRestricted && (progSubjects.isEmpty || progSubjects.length > 1))
                                    const DropdownMenuItem<String?>(value: null, child: Text('Select Subject')),
                                  ...progSubjects.map((s) => DropdownMenuItem<String?>(
                                        value: s['id']?.toString(),
                                        child: Text(s['name']?.toString() ?? ''),
                                      )),
                                ],
                                onChanged: submitting ? null : (v) => setS(() => subjectId = v),
                              );
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: resourceType,
                        decoration: const InputDecoration(labelText: 'Resource Type'),
                        items: const [
                          DropdownMenuItem(value: 'notes', child: Text('Class Notes (PDF)')),
                          DropdownMenuItem(value: 'homework', child: Text('Homework')),
                          DropdownMenuItem(value: 'material', child: Text('Study Material')),
                          DropdownMenuItem(value: 'result', child: Text('Class Result Sheet')),
                        ],
                        onChanged: submitting ? null : (v) => setS(() => resourceType = v ?? 'notes'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: titleCtrl,
                        enabled: !submitting,
                        decoration: const InputDecoration(labelText: 'Title *', hintText: 'e.g. Chapter 4 Grammar Notes'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: descCtrl,
                        enabled: !submitting,
                        maxLines: 2,
                        decoration: const InputDecoration(labelText: 'Instructions / Notes (Optional)'),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: submitting
                            ? null
                            : () async {
                                final f = await FilePicker.pickFile(
                                  type: FileType.custom,
                                  allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg'],
                                );
                                if (f != null) {
                                  final bytes = await f.readAsBytes();
                                  if (ctx.mounted) {
                                    setS(() {
                                      pickedFileName = f.name;
                                      pickedFileBytes = bytes;
                                    });
                                  }
                                }
                              },
                        icon: const Icon(Icons.upload_file_outlined),
                        label: Text(pickedFileName ?? 'Attach PDF / Image'),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: submitting ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
                FilledButton.icon(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (titleCtrl.text.trim().length < 2) {
                            showAppSnack(ctx, 'Enter a valid title', isError: true);
                            return;
                          }
                          setS(() => submitting = true);
                          try {
                            final fields = <String, dynamic>{
                              'programId': programId,
                              if (cohortId != null) 'cohortId': cohortId,
                              if (subjectId != null) 'subjectId': subjectId,
                              'resourceType': resourceType,
                              'title': titleCtrl.text.trim(),
                              if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
                            };
                            if (pickedFileName != null && pickedFileBytes != null) {
                              await api.uploadMultipart(
                                '/academics/classwork',
                                fields: fields.map((k, v) => MapEntry(k, '$v')),
                                fileName: pickedFileName!,
                                bytes: pickedFileBytes!,
                              );
                            } else {
                              await api.post('/academics/classwork', data: fields);
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) showAppSnack(context, 'Notes published to selected class!');
                            widget.onRefresh();
                          } catch (e) {
                            if (ctx.mounted) {
                              setS(() => submitting = false);
                              showAppSnack(ctx, e.toString(), isError: true);
                            }
                          }
                        },
                  icon: const Icon(Icons.publish_outlined, size: 18),
                  label: Text(submitting ? 'Publishing...' : 'Publish'),
                ),
              ],
            );
          },
        ),
      );
      titleCtrl.dispose();
      descCtrl.dispose();
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingNotes = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<({double? lat, double? lng, bool isMocked, String? warn})> _captureLocation(bool geofenceRequired) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return (
          lat: null,
          lng: null,
          isMocked: false,
          warn: geofenceRequired ? 'Location services are disabled. Please enable GPS.' : null,
        );
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return (
          lat: null,
          lng: null,
          isMocked: false,
          warn: geofenceRequired ? 'Location permission denied. Campus GPS verification is required.' : null,
        );
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      return (lat: pos.latitude, lng: pos.longitude, isMocked: pos.isMocked, warn: null);
    } catch (e) {
      return (
        lat: null,
        lng: null,
        isMocked: false,
        warn: geofenceRequired ? 'Could not acquire GPS fix: $e' : null,
      );
    }
  }

  Future<void> _punch(String action) async {
    final geofence = (widget.workspace['geofence'] as Map<String, dynamic>?) ?? {};
    final emp = (widget.workspace['employee'] as Map<String, dynamic>?) ?? {};
    final geoRequired = geofence['enabled'] == true && emp['geofenceExempt'] != true;

    setState(() => _punching = true);
    try {
      final loc = await _captureLocation(geoRequired);
      if (loc.warn != null && geoRequired) {
        if (mounted) showAppSnack(context, loc.warn!, isError: true);
        return;
      }
      final res = await ref.read(apiClientProvider).post('/attendance/employees/check-in-out', data: {
        'action': action,
        if (loc.lat != null) 'lat': loc.lat,
        if (loc.lng != null) 'lng': loc.lng,
        if (loc.isMocked) 'isMocked': true,
      });
      final geo = (res['geofence'] as Map<String, dynamic>?) ?? {};
      final dist = geo['distanceMeters'];
      if (mounted) {
        showAppSnack(
          context,
          action == 'check_in'
              ? 'Checked In${dist != null ? ' (${dist}m from campus)' : ''}'
              : 'Checked Out${dist != null ? ' (${dist}m from campus)' : ''}',
        );
      }
      widget.onRefresh();
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _punching = false);
    }
  }

  Future<void> _openMyAttendanceDialog() async {
    String month = '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}';
    Map<String, dynamic>? payload;
    bool loading = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Future<void> loadMonth(String targetMonth) async {
            setS(() {
              month = targetMonth;
              loading = true;
            });
            try {
              final res = await ref.read(apiClientProvider).get('/attendance/employees/my', query: {'month': targetMonth});
              if (ctx.mounted) setS(() { payload = res; loading = false; });
            } catch (e) {
              if (ctx.mounted) {
                setS(() => loading = false);
                showAppSnack(context, e.toString(), isError: true);
              }
            }
          }

          if (loading && payload == null) {
            Future.microtask(() => loadMonth(month));
          }

          final sum = (payload?['summary'] as Map<String, dynamic>?) ?? {};
          final items = ((payload?['items'] as List?) ?? []).cast<Map<String, dynamic>>();

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('My Attendance Tracker'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 560,
              child: SizedBox(
                height: 420,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () {
                            final p = month.split('-');
                            final prev = DateTime(int.parse(p[0]), int.parse(p[1]) - 1);
                            loadMonth('${prev.year}-${prev.month.toString().padLeft(2, '0')}');
                          },
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text(month, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        IconButton(
                          onPressed: () {
                            final p = month.split('-');
                            final next = DateTime(int.parse(p[0]), int.parse(p[1]) + 1);
                            loadMonth('${next.year}-${next.month.toString().padLeft(2, '0')}');
                          },
                          icon: const Icon(Icons.chevron_right),
                        ),
                        const Spacer(),
                        if (payload != null) StatusBadge('${sum['percentage'] ?? 0}% Present'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (payload != null)
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Chip(label: Text('Present: ${sum['present'] ?? 0}')),
                          Chip(label: Text('Absent: ${sum['absent'] ?? 0}')),
                          Chip(label: Text('Half Day: ${sum['halfDay'] ?? 0}')),
                          Chip(label: Text('Leave: ${sum['onLeave'] ?? 0}')),
                        ],
                      ),
                    const Divider(),
                    Expanded(
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : items.isEmpty
                              ? const Center(child: Text('No attendance records for this month.'))
                              : ListView.separated(
                                  itemCount: items.length,
                                  separatorBuilder: (_, _) => const Divider(height: 1),
                                  itemBuilder: (_, i) {
                                    final r = items[i];
                                    return ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      title: Text('${r['attendance_date']}'),
                                      subtitle: Text(
                                        'In: ${r['check_in_time'] ?? '-'}  •  Out: ${r['check_out_time'] ?? '-'}'
                                        '${r['check_in_distance_meters'] != null ? '  •  ${r['check_in_distance_meters']}m' : ''}',
                                      ),
                                      trailing: StatusBadge('${r['status']}'),
                                    );
                                  },
                                ),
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

  void _showQrIdDialog(Map<String, dynamic> emp) {
    final org = ref.read(authProvider).activeOrg;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Employee Digital ID Card'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrCodeBox(data: 'ELVYNTRA-EMP:${org?.id ?? ''}:${emp['employeeCode'] ?? ''}', size: 150),
            const SizedBox(height: 12),
            Text('${emp['fullName'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text('${emp['designation'] ?? ''} • ${emp['department'] ?? ''}'),
            const SizedBox(height: 4),
            Text('ID: ${emp['employeeCode'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final emp = (widget.workspace['employee'] as Map<String, dynamic>?) ?? {};
    final geo = (widget.workspace['geofence'] as Map<String, dynamic>?) ?? {};
    final todayAtt = widget.workspace['todayAttendance'] as Map<String, dynamic>?;
    final monthSum = (widget.workspace['monthSummary'] as Map<String, dynamic>?) ?? {};
    final payslip = widget.workspace['latestPayslip'] as Map<String, dynamic>?;
    final events = ((widget.workspace['upcomingEvents'] as List?) ?? []).cast<Map<String, dynamic>>();

    final checkedIn = (todayAtt?['check_in_time']?.toString() ?? '').isNotEmpty;
    final checkedOut = (todayAtt?['check_out_time']?.toString() ?? '').isNotEmpty;
    final geoEnabled = geo['enabled'] == true;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.verified_user_outlined, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'My Workspace • ${emp['fullName'] ?? ''}',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${emp['employeeCode'] ?? ''} • ${emp['designation'] ?? ''} (${emp['department'] ?? ''})'
                      '${emp['branchName'] != null ? ' • ${emp['branchName']}' : ''}',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                    ),
                    if (ref.watch(authProvider).isClassScoped && ref.watch(authProvider).teachingScopes.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: ref.watch(authProvider).teachingScopes.map((sc) {
                          final parts = [
                            sc.programName ?? 'Class',
                            if (sc.cohortName != null && sc.cohortName!.isNotEmpty) sc.cohortName!,
                            if (sc.subjectName != null && sc.subjectName!.isNotEmpty) sc.subjectName!,
                          ];
                          return Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.class_outlined, size: 14),
                            label: Text(parts.join(' • '), style: const TextStyle(fontSize: 11.5)),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusBadge(
                      geoEnabled
                          ? (emp['geofenceExempt'] == true
                              ? 'Geofence Exempt'
                              : 'GPS Geofence (${geo['radiusMeters'] ?? 150}m)')
                          : 'Open Check-In',
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showQrIdDialog(emp),
                      icon: const Icon(Icons.qr_code_2, size: 18),
                      label: const Text('My QR ID'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openMyAttendanceDialog,
                      icon: const Icon(Icons.calendar_month_outlined, size: 18),
                      label: const Text('My Attendance Tracker'),
                    ),
                    if ((user?.canManageClasswork == true) ||
                        ref.watch(authProvider).teachingScopes.any((s) => s.canPostNotes))
                      FilledButton.tonalIcon(
                        onPressed: _uploadingNotes ? null : _openQuickUploadNotesDialog,
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                        label: Text(_uploadingNotes ? 'Loading...' : 'Upload Notes / PDF'),
                      ),
                    if ((user?.isAdmin == true) ||
                        (user?.canManageClasswork == true) ||
                        (user?.canManageStudents == true) ||
                        ref.watch(authProvider).teachingScopes.isNotEmpty)
                      FilledButton.tonalIcon(
                        onPressed: () => showBroadcastDialog(context, ref, onSent: widget.onRefresh),
                        icon: const Icon(Icons.campaign_outlined, size: 18),
                        label: const Text('Broadcast'),
                      ),
                  ],
                ),
              ],
            ),
            const Divider(height: 22),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: (_punching || checkedIn) ? null : () => _punch('check_in'),
                  icon: _punching
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.login_rounded, size: 18),
                  label: Text(checkedIn ? 'Checked In (${todayAtt?['check_in_time']})' : 'GPS Check In'),
                ),
                OutlinedButton.icon(
                  onPressed: (_punching || !checkedIn || checkedOut) ? null : () => _punch('check_out'),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: Text(checkedOut ? 'Checked Out (${todayAtt?['check_out_time']})' : 'GPS Check Out'),
                ),
                Chip(label: Text('This Month: ${monthSum['presentDays'] ?? 0} Present (${monthSum['percentage'] ?? 0}%)')),
                if (monthSum['leaveDays'] != null && (monthSum['leaveDays'] as num) > 0)
                  Chip(label: Text('Leaves: ${monthSum['leaveDays']}')),
                if (payslip != null)
                  Chip(
                    avatar: const Icon(Icons.payments_outlined, size: 16),
                    label: Text('Latest Pay (${payslip['month']}/${payslip['year']}): ${formatCurrency(payslip['net_pay'] as num?)}'),
                  ),
              ],
            ),
            if (events.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  const Text('Upcoming:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                  ...events.take(3).map(
                        (e) => Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text('${e['start_date']}: ${e['title']}', style: const TextStyle(fontSize: 11)),
                        ),
                      ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
