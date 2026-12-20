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
  final bool showExpandedAttendance;

  const EmployeeWorkspaceCard({
    super.key,
    required this.workspace,
    required this.onRefresh,
    this.showExpandedAttendance = false,
  });

  @override
  ConsumerState<EmployeeWorkspaceCard> createState() => _EmployeeWorkspaceCardState();
}

class _EmployeeWorkspaceCardState extends ConsumerState<EmployeeWorkspaceCard> {
  bool _punching = false;
  bool _checkingGps = false;
  bool _uploadingNotes = false;
  String? _geoStatusKind; // 'inside', 'outside', 'denied', 'disabled', 'error'
  String? _geoStatusMsg;

  // Timeline Attendance Filter state (defaults to current month)
  DateTime _filterStart = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _filterEnd = DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
  bool _loadingTimeline = false;
  Map<String, dynamic>? _timelinePayload;

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    if (widget.showExpandedAttendance) {
      Future.microtask(_loadTimeline);
    }
  }

  String _fmtClock(dynamic raw) {
    final s = raw?.toString().trim() ?? '';
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s);
    if (m == null) return s.isEmpty ? '-' : s;
    final h24 = int.tryParse(m.group(1)!) ?? 0;
    final min = m.group(2)!;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:$min $period';
  }

  int? _toMinutes(dynamic raw) {
    final s = raw?.toString().trim() ?? '';
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s);
    if (m == null) return null;
    return (int.tryParse(m.group(1)!) ?? 0) * 60 + (int.tryParse(m.group(2)!) ?? 0);
  }

  ({String label, Color color}) _computeLivePunchZone({
    required Map<String, dynamic> geo,
    required bool checkedIn,
    required bool checkedOut,
  }) {
    final policy = (geo['attendancePolicy'] as Map<String, dynamic>?) ?? geo;
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;

    if (checkedOut) {
      return (label: 'Done for Today', color: const Color(0xFF16A34A));
    }

    if (!checkedIn) {
      final open = _toMinutes(policy['checkInOpen'] ?? geo['checkInStart']);
      final onTimeEnd = _toMinutes(policy['onTimeEnd'] ?? geo['onTimeEnd'] ?? geo['checkInEnd']);
      final lateEnd = _toMinutes(policy['lateEnd'] ?? geo['lateCutoffTime'] ?? geo['checkInEnd']);
      final hdEnabled = (policy['halfDayEnabled'] ?? geo['halfDayEnabled']) == true;
      final hdInEnd = _toMinutes(policy['halfDayInEnd'] ?? geo['halfDayCheckInEnd']);

      if (open != null && nowMin < open) {
        return (label: 'Opens at ${_fmtClock(policy['checkInOpen'] ?? geo['checkInStart'])}', color: const Color(0xFF64748B));
      }
      if (onTimeEnd != null && nowMin <= onTimeEnd) {
        return (label: 'Now: PRESENT', color: const Color(0xFF16A34A));
      }
      if (lateEnd != null && nowMin <= lateEnd) {
        return (label: 'Now: LATE', color: const Color(0xFFD97706));
      }
      if (hdEnabled && hdInEnd != null && nowMin <= hdInEnd) {
        return (label: 'Now: HALF DAY', color: const Color(0xFFEA580C));
      }
      return (label: 'Check-In Closed', color: const Color(0xFFDC2626));
    }

    // Already checked in -> evaluate check-out window
    final hdEnabled = (policy['halfDayEnabled'] ?? geo['halfDayEnabled']) == true;
    final hdOutStart = _toMinutes(policy['halfDayOutStart'] ?? geo['halfDayCheckOutStart']);
    final hdOutEnd = _toMinutes(policy['halfDayOutEnd'] ?? geo['halfDayCheckOutEnd']);
    final outOpen = _toMinutes(policy['checkOutOpen'] ?? geo['checkOutStart']);
    final outClose = _toMinutes(policy['checkOutClose'] ?? geo['checkOutEnd']);

    if (hdEnabled && hdOutStart != null && hdOutEnd != null && nowMin >= hdOutStart && nowMin <= hdOutEnd) {
      return (label: 'Check-Out: HALF DAY', color: const Color(0xFFEA580C));
    }
    if (outOpen != null && outClose != null && nowMin >= outOpen && nowMin <= outClose) {
      return (label: 'Check-Out: OPEN', color: const Color(0xFF16A34A));
    }
    if (outOpen != null && nowMin < outOpen) {
      return (label: 'Check-Out at ${_fmtClock(policy['checkOutOpen'] ?? geo['checkOutStart'])}', color: const Color(0xFF64748B));
    }
    return (label: 'Check-Out Closed', color: const Color(0xFFDC2626));
  }

  Future<void> _loadTimeline() async {
    if (mounted) setState(() => _loadingTimeline = true);
    try {
      final res = await ref.read(apiClientProvider).get('/attendance/employees/my', query: {
        'startDate': _fmtDate(_filterStart),
        'endDate': _fmtDate(_filterEnd),
        'tzOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      });
      if (mounted) {
        setState(() {
          _timelinePayload = res;
          _loadingTimeline = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingTimeline = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _pickTimelineDate({required bool isStart}) async {
    final initial = isStart ? _filterStart : _filterEnd;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _filterStart = picked;
        if (_filterEnd.isBefore(_filterStart)) _filterEnd = _filterStart;
      } else {
        _filterEnd = picked;
        if (_filterStart.isAfter(_filterEnd)) _filterStart = _filterEnd;
      }
    });
    await _loadTimeline();
  }

  void _applyPreset(String preset) {
    final now = DateTime.now();
    setState(() {
      switch (preset) {
        case 'this_month':
          _filterStart = DateTime(now.year, now.month, 1);
          _filterEnd = DateTime(now.year, now.month + 1, 0);
          break;
        case 'mar_dec':
          _filterStart = DateTime(now.year, 3, 1);
          _filterEnd = DateTime(now.year, 12, 31);
          break;
        case 'this_year':
          _filterStart = DateTime(now.year, 1, 1);
          _filterEnd = DateTime(now.year, 12, 31);
          break;
        case 'last_3m':
          _filterStart = DateTime(now.year, now.month - 2, 1);
          _filterEnd = DateTime(now.year, now.month + 1, 0);
          break;
      }
    });
    _loadTimeline();
  }

  Future<void> _verifyGpsStatus() async {
    final geo = (widget.workspace['geofence'] as Map<String, dynamic>?) ?? {};
    final geoEnabled = geo['enabled'] == true;
    final campusLat = (geo['latitude'] as num?)?.toDouble();
    final campusLng = (geo['longitude'] as num?)?.toDouble();
    final radius = (geo['radiusMeters'] as num?)?.toDouble() ?? 150.0;

    setState(() => _checkingGps = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          setState(() {
            _geoStatusKind = 'disabled';
            _geoStatusMsg = 'GPS / Location Services are turned off. Enable location to check in.';
          });
        }
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _geoStatusKind = 'denied';
            _geoStatusMsg = perm == LocationPermission.deniedForever
                ? 'Location permission permanently denied. Open App Settings to allow GPS.'
                : 'Location permission denied. Allow location access to verify campus presence.';
          });
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (geoEnabled && campusLat != null && campusLng != null) {
        final dist = Geolocator.distanceBetween(campusLat, campusLng, pos.latitude, pos.longitude);
        final inside = dist <= radius;
        if (mounted) {
          setState(() {
            _geoStatusKind = inside ? 'inside' : 'outside';
            _geoStatusMsg = inside
                ? 'Inside campus geofence (${dist.round()}m / ${radius.round()}m allowed). Check-in enabled!'
                : 'Outside campus geofence (${dist.round()}m away; max ${radius.round()}m allowed). Check-in blocked.';
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _geoStatusKind = 'inside';
            _geoStatusMsg = 'GPS ready (${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}).';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _geoStatusKind = 'error';
          _geoStatusMsg = 'Could not read GPS location: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _checkingGps = false);
    }
  }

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
        'tzOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
        if (loc.lat != null) 'lat': loc.lat,
        if (loc.lng != null) 'lng': loc.lng,
        if (loc.isMocked) 'isMocked': true,
      });
      final geo = (res['geofence'] as Map<String, dynamic>?) ?? {};
      final dist = geo['distanceMeters'];
      final att = (res['item'] as Map<String, dynamic>?) ?? (res['attendance'] as Map<String, dynamic>?) ?? {};
      final punchClock = action == 'check_in' ? _fmtClock(att['check_in_time']) : _fmtClock(att['check_out_time']);
      if (mounted) {
        showAppSnack(
          context,
          action == 'check_in'
              ? 'Checked In${punchClock != '-' ? ' at $punchClock' : ''}${dist != null ? ' (${dist}m from campus)' : ''}'
              : 'Checked Out${punchClock != '-' ? ' at $punchClock' : ''}${dist != null ? ' (${dist}m from campus)' : ''}',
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
              final res = await ref.read(apiClientProvider).get('/attendance/employees/my', query: {
                'month': targetMonth,
                'tzOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
              });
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
                                        'In: ${_fmtClock(r['check_in_time'])}  •  Out: ${_fmtClock(r['check_out_time'])}'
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
    final yearSum = (widget.workspace['yearlySummary'] as Map<String, dynamic>?) ?? {};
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
            // Organization Operating Hours & Live Punch Zone banner (if configured by Org Admin)
            if (geo['timeWindowEnabled'] == true && emp['geofenceExempt'] != true) ...[
              Builder(builder: (_) {
                final policy = (geo['attendancePolicy'] as Map<String, dynamic>?) ?? geo;
                final zone = _computeLivePunchZone(geo: geo, checkedIn: checkedIn, checkedOut: checkedOut);
                final opStart = geo['operatingStart'] ?? policy['operatingStart'] ?? geo['checkInStart'];
                final opEnd = geo['operatingEnd'] ?? policy['operatingEnd'] ?? geo['checkOutStart'];
                final mode = (geo['attendancePolicyMode'] ?? policy['mode'])?.toString() == 'strict' ? 'Strict' : 'Balanced';
                final onTimeEnd = policy['onTimeEnd'] ?? geo['onTimeEnd'];
                final lateEnd = policy['lateEnd'] ?? geo['lateCutoffTime'] ?? geo['checkInEnd'];
                final hdEnabled = (policy['halfDayEnabled'] ?? geo['halfDayEnabled']) == true;
                final hdInEnd = policy['halfDayInEnd'] ?? geo['halfDayCheckInEnd'];
                final outOpen = policy['checkOutOpen'] ?? geo['checkOutStart'];
                final outClose = policy['checkOutClose'] ?? geo['checkOutEnd'];
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Icon(Icons.schedule_outlined, size: 17),
                          Text(
                            'Org Hours: ${_fmtClock(opStart)} – ${_fmtClock(opEnd)}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: zone.color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: zone.color.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              zone.label,
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: zone.color),
                            ),
                          ),
                          Text(
                            '$mode Mode',
                            style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          if (onTimeEnd != null)
                            Text(
                              'On-Time ≤ ${_fmtClock(onTimeEnd)}',
                              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          if (lateEnd != null)
                            Text(
                              'Late ≤ ${_fmtClock(lateEnd)}',
                              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          if (hdEnabled && hdInEnd != null)
                            Text(
                              'Half-Day In ≤ ${_fmtClock(hdInEnd)}',
                              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          if (outOpen != null && outClose != null)
                            Text(
                              'Check-Out: ${_fmtClock(outOpen)}–${_fmtClock(outClose)}',
                              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],
            // Live Geofence Status Feedback Panel
            if (geoEnabled && emp['geofenceExempt'] != true) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: _geoStatusKind == 'inside'
                      ? const Color(0xFF16A34A).withValues(alpha: 0.12)
                      : (_geoStatusKind == 'outside' || _geoStatusKind == 'denied' || _geoStatusKind == 'disabled' || _geoStatusKind == 'error')
                          ? const Color(0xFFDC2626).withValues(alpha: 0.12)
                          : Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _geoStatusKind == 'inside'
                        ? const Color(0xFF16A34A).withValues(alpha: 0.45)
                        : (_geoStatusKind == 'outside' || _geoStatusKind == 'denied' || _geoStatusKind == 'disabled' || _geoStatusKind == 'error')
                            ? const Color(0xFFDC2626).withValues(alpha: 0.45)
                            : Theme.of(context).dividerColor,
                  ),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      _geoStatusKind == 'inside'
                          ? Icons.verified_outlined
                          : _geoStatusKind == 'outside'
                              ? Icons.location_off_outlined
                              : Icons.my_location_outlined,
                      size: 19,
                      color: _geoStatusKind == 'inside'
                          ? const Color(0xFF16A34A)
                          : (_geoStatusKind != null ? const Color(0xFFDC2626) : null),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Text(
                        _geoStatusMsg ??
                            'Campus geofence active (${geo['radiusMeters'] ?? 150}m radius'
                                '${geo['latitude'] != null && geo['longitude'] != null ? ' • ${(geo['latitude'] as num).toStringAsFixed(4)}, ${(geo['longitude'] as num).toStringAsFixed(4)}' : ''}'
                                '). Tap "Verify GPS" before checking in.',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _checkingGps ? null : _verifyGpsStatus,
                      icon: _checkingGps
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.gps_fixed, size: 15),
                      label: Text(_checkingGps ? 'Checking...' : 'Verify GPS'),
                    ),
                    if (_geoStatusKind == 'disabled')
                      TextButton.icon(
                        onPressed: () => Geolocator.openLocationSettings(),
                        icon: const Icon(Icons.settings_outlined, size: 16),
                        label: const Text('Enable GPS'),
                      ),
                    if (_geoStatusKind == 'denied')
                      TextButton.icon(
                        onPressed: () => Geolocator.openAppSettings(),
                        icon: const Icon(Icons.settings_outlined, size: 16),
                        label: const Text('App Settings'),
                      ),
                  ],
                ),
              ),
            ],
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: (_punching || checkedIn || _geoStatusKind == 'outside') ? null : () => _punch('check_in'),
                  icon: _punching
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.login_rounded, size: 18),
                  label: Text(checkedIn ? 'Checked In (${_fmtClock(todayAtt?['check_in_time'])})' : 'GPS Check In'),
                ),
                OutlinedButton.icon(
                  onPressed: (_punching || !checkedIn || checkedOut) ? null : () => _punch('check_out'),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: Text(checkedOut ? 'Checked Out (${_fmtClock(todayAtt?['check_out_time'])})' : 'GPS Check Out'),
                ),
                Chip(label: Text('This Month: ${monthSum['presentDays'] ?? 0} Present (${monthSum['percentage'] ?? 0}%)')),
                if ((monthSum['lateDays'] as num? ?? 0) > 0)
                  Chip(
                    backgroundColor: const Color(0xFFD97706).withValues(alpha: 0.14),
                    label: Text(
                      'Late: ${monthSum['lateDays']}',
                      style: const TextStyle(color: Color(0xFFB45309), fontWeight: FontWeight.w600),
                    ),
                  ),
                if (monthSum['leaveDays'] != null && (monthSum['leaveDays'] as num) > 0)
                  Chip(label: Text('Leaves: ${monthSum['leaveDays']}')),
                if (payslip != null)
                  Chip(
                    avatar: const Icon(Icons.payments_outlined, size: 16),
                    label: Text('Latest Pay (${payslip['month']}/${payslip['year']}): ${formatCurrency(payslip['net_pay'] as num?)}'),
                  ),
              ],
            ),
            if (widget.showExpandedAttendance) ...[
              const Divider(height: 24),
              Text('My Attendance Summary', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              ResponsiveKpiGrid(
                minTileWidth: 150,
                maxColumns: 4,
                children: [
                  KpiCard(
                    title: 'This Month Present',
                    value: '${monthSum['presentDays'] ?? 0}',
                    subtitle: '${monthSum['lateDays'] ?? 0} late • ${monthSum['percentage'] ?? 0}%',
                    icon: Icons.check_circle_outline,
                    color: const Color(0xFF16A34A),
                  ),
                  KpiCard(
                    title: 'This Month Absent',
                    value: '${monthSum['absentDays'] ?? 0}',
                    subtitle: '${monthSum['leaveDays'] ?? 0} leaves',
                    icon: Icons.cancel_outlined,
                    color: const Color(0xFFDC2626),
                  ),
                  KpiCard(
                    title: 'Yearly Absent (${yearSum['year'] ?? DateTime.now().year})',
                    value: '${yearSum['absentDays'] ?? 0}',
                    subtitle: '${yearSum['presentDays'] ?? 0} present • ${yearSum['lateDays'] ?? 0} late',
                    icon: Icons.event_busy_outlined,
                    color: const Color(0xFFB45309),
                  ),
                  KpiCard(
                    title: 'Yearly Attendance %',
                    value: '${yearSum['percentage'] ?? 0}%',
                    subtitle: 'Full year rate',
                    icon: Icons.percent_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Attendance Timeline Filter', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _pickTimelineDate(isStart: true),
                    icon: const Icon(Icons.date_range, size: 16),
                    label: Text('From: ${_fmtDate(_filterStart)}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _pickTimelineDate(isStart: false),
                    icon: const Icon(Icons.date_range, size: 16),
                    label: Text('To: ${_fmtDate(_filterEnd)}'),
                  ),
                  ActionChip(label: const Text('This Month'), onPressed: () => _applyPreset('this_month')),
                  ActionChip(label: const Text('Mar–Dec'), onPressed: () => _applyPreset('mar_dec')),
                  ActionChip(label: const Text('This Year'), onPressed: () => _applyPreset('this_year')),
                  ActionChip(label: const Text('Last 3M'), onPressed: () => _applyPreset('last_3m')),
                ],
              ),
              const SizedBox(height: 12),
              if (_loadingTimeline)
                const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
              else if (_timelinePayload != null) ...[
                Builder(builder: (_) {
                  final filt = (_timelinePayload!['filteredSummary'] as Map<String, dynamic>?) ??
                      (_timelinePayload!['summary'] as Map<String, dynamic>?) ?? {};
                  final absDates = ((filt['absentDates'] as List?) ?? []).map((e) => e.toString()).toList();
                  final rows = ((_timelinePayload!['items'] as List?) ?? []).cast<Map<String, dynamic>>();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Chip(label: Text('Present: ${filt['present'] ?? 0}')),
                          Chip(
                            backgroundColor: (filt['late'] as num? ?? 0) > 0
                                ? const Color(0xFFD97706).withValues(alpha: 0.14)
                                : null,
                            label: Text('Late: ${filt['late'] ?? 0}'),
                          ),
                          Chip(label: Text('Absent: ${filt['absent'] ?? 0}')),
                          Chip(label: Text('Half Day: ${filt['halfDay'] ?? 0}')),
                          Chip(label: Text('Leave: ${filt['onLeave'] ?? 0}')),
                          Chip(
                            avatar: const Icon(Icons.percent_rounded, size: 15),
                            label: Text('Attendance: ${filt['percentage'] ?? 0}%', style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (absDates.isNotEmpty) ...[
                        Text('Absent Dates (${absDates.length}):', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: Color(0xFFDC2626))),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: absDates
                              .map((d) => Chip(
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: const Color(0xFFDC2626).withValues(alpha: 0.12),
                                    label: Text(d, style: const TextStyle(fontSize: 11.5, color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                                  ))
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                      ] else
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text('No absences recorded in this selected timeline!', style: TextStyle(fontSize: 12.5, color: Color(0xFF16A34A), fontWeight: FontWeight.w600)),
                        ),
                      if (rows.isEmpty)
                        const Text('No attendance records in this date range.', style: TextStyle(fontSize: 12.5))
                      else
                        ...rows.take(31).map((r) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${r['attendance_date']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                'In: ${_fmtClock(r['check_in_time'])}  •  Out: ${_fmtClock(r['check_out_time'])}'
                                '${r['check_in_distance_meters'] != null ? '  •  ${r['check_in_distance_meters']}m' : ''}',
                              ),
                              trailing: StatusBadge('${r['status']}'),
                            )),
                    ],
                  );
                }),
              ],
            ],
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
