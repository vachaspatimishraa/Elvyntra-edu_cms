import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../shared/utils/pdf_opener.dart';
import '../../../core/auth/active_scope_provider.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/date_time_picker_fields.dart';
import '../../../shared/widgets/ui_kit.dart';

class AcademicCalendarTab extends ConsumerStatefulWidget {
  final List<Map<String, dynamic>> programs;
  final List<Map<String, dynamic>> cohorts;
  const AcademicCalendarTab({super.key, this.programs = const [], this.cohorts = const []});

  @override
  ConsumerState<AcademicCalendarTab> createState() => _AcademicCalendarTabState();
}

class _AcademicCalendarTabState extends ConsumerState<AcademicCalendarTab> {
  bool _loading = true;
  List<Map<String, dynamic>> _events = [];
  String? _filterType;
  String? _filterProgramId;

  static const _eventTypes = <(String id, String label)>[
    ('holiday', 'Holiday'),
    ('pt1', 'PT 1'),
    ('pt2', 'PT 2'),
    ('pt3', 'PT 3'),
    ('half_term_exam', 'Half-Term Exam'),
    ('annual_exam', 'Annual Exam'),
    ('annual_function', 'Annual Function'),
    ('freshers', 'Freshers Day'),
    ('farewell', 'Farewell'),
    ('sports_day', 'Sports Day'),
    ('other', 'Other Event'),
  ];

  @override
  void initState() {
    super.initState();
    final scope = ref.read(activeTeachingScopeProvider);
    if (scope != null) _filterProgramId = scope.programId;
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ref.read(apiClientProvider).get('/academics/calendar', query: {
        if (_filterType != null) 'eventType': _filterType,
        if (_filterProgramId != null) 'programId': _filterProgramId,
      });
      if (mounted) {
        setState(() {
          _events = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  Future<void> _downloadPdf() async {
    try {
      final bytes = await ref.read(apiClientProvider).downloadBytes('/academics/calendar/pdf');
      await openPdfBytes(bytes, 'Academic_Calendar.pdf');
    } catch (e) {
      if (mounted) showAppSnack(context, 'Failed to download PDF: $e', isError: true);
    }
  }

  Future<void> _openAddEventDialog() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String eventType = 'holiday';
    final todayStr = DateTime.now().toIso8601String().slice(0, 10);
    final startCtrl = TextEditingController(text: todayStr);
    final endCtrl = TextEditingController(text: todayStr);
    bool isHoliday = true;
    final sessions = ref.read(authProvider).sessions;
    String? sessionId = ref.read(authProvider).activeSessionId;
    final authState = ref.read(authProvider);
    final isScoped = authState.isClassScoped;
    final isSectionScoped = isScoped && authState.teachingScopes.any((s) => s.cohortId != null);
    String? programId = isScoped && widget.programs.isNotEmpty
        ? widget.programs.first['id']?.toString()
        : _filterProgramId;
    String? cohortId;
    if (isSectionScoped && programId != null) {
      final matches = widget.cohorts.where((c) => '${c['program_id']}' == programId);
      if (matches.isNotEmpty) {
        cohortId = matches.first['id']?.toString();
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Add Academic Calendar Event'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Event Title *')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: eventType,
                    decoration: const InputDecoration(labelText: 'Event Type'),
                    items: _eventTypes.map((t) => DropdownMenuItem(value: t.$1, child: Text(t.$2))).toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setS(() {
                          eventType = v;
                          isHoliday = v == 'holiday';
                        });
                      }
                    },
                  ),
                  if (widget.programs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      initialValue: widget.programs.any((p) => '${p['id']}' == programId) ? programId : null,
                      decoration: InputDecoration(
                        labelText: isScoped ? 'Class / Program *' : 'Class / Program (Optional)',
                      ),
                      items: [
                        if (!isScoped)
                          const DropdownMenuItem<String?>(value: null, child: Text('All Classes (Campus-Wide)')),
                        ...widget.programs.map((p) => DropdownMenuItem<String?>(
                              value: '${p['id']}',
                              child: Text('${p['display_name'] ?? p['name']}'),
                            )),
                      ],
                      onChanged: (v) => setS(() {
                        programId = v;
                        cohortId = null;
                      }),
                    ),
                  ],
                  if (programId != null && widget.cohorts.any((c) => '${c['program_id']}' == programId)) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      initialValue: widget.cohorts.any((c) => '${c['id']}' == cohortId && '${c['program_id']}' == programId)
                          ? cohortId
                          : null,
                      decoration: InputDecoration(
                        labelText: isSectionScoped ? 'Section *' : 'Section (Optional)',
                      ),
                      items: [
                        if (!isSectionScoped)
                          const DropdownMenuItem<String?>(value: null, child: Text('All Sections')),
                        ...widget.cohorts
                            .where((c) => '${c['program_id']}' == programId)
                            .map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                      ],
                      onChanged: (v) => setS(() => cohortId = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (sessions.isNotEmpty)
                    DropdownButtonFormField<String?>(
                      initialValue: sessionId,
                      decoration: const InputDecoration(labelText: 'Academic Session'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All Sessions')),
                        ...sessions.map((s) => DropdownMenuItem<String?>(value: '${s['id']}', child: Text('${s['name']}'))),
                      ],
                      onChanged: (v) => setS(() => sessionId = v),
                    ),
                  const SizedBox(height: 10),
                  DatePickerField(
                    controller: startCtrl,
                    labelText: 'Start Date',
                    onChanged: (v) {
                      if (endCtrl.text.compareTo(v) < 0) endCtrl.text = v;
                    },
                  ),
                  const SizedBox(height: 10),
                  DatePickerField(
                    controller: endCtrl,
                    labelText: 'End Date',
                  ),
                  CheckboxListTile(
                    value: isHoliday,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mark as Campus Holiday (skips absentee alerts)'),
                    onChanged: (v) => setS(() => isHoliday = v ?? false),
                  ),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Description / Notes'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().length < 2) {
                  showAppSnack(ctx, 'Enter a valid event title', isError: true);
                  return;
                }
                try {
                  await ref.read(apiClientProvider).post('/academics/calendar', data: {
                    'title': titleCtrl.text.trim(),
                    'eventType': eventType,
                    'sessionId': sessionId,
                    if (programId != null) 'programId': programId,
                    if (cohortId != null) 'cohortId': cohortId,
                    'startDate': startCtrl.text.trim(),
                    'endDate': endCtrl.text.trim(),
                    'isHoliday': isHoliday,
                    'description': descCtrl.text.trim(),
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                } catch (e) {
                  if (ctx.mounted) showAppSnack(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Save Event'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    descCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
  }

  Future<void> _deleteEvent(Map<String, dynamic> ev) async {
    final ok = await confirmDeleteDialog(context, title: 'Delete Event', message: 'Remove "${ev['title']}" from the Academic Calendar?');
    if (!ok) return;
    try {
      await ref.read(apiClientProvider).delete('/academics/calendar/${ev['id']}');
      await _load();
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManage = ref.watch(authProvider).user?.canManageCalendar == true;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 210,
              child: DropdownButtonFormField<String?>(
                initialValue: _filterType,
                isDense: true,
                decoration: const InputDecoration(labelText: 'Filter Event Type'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('All Events')),
                  ..._eventTypes.map((t) => DropdownMenuItem<String?>(value: t.$1, child: Text(t.$2))),
                ],
                onChanged: (v) {
                  setState(() => _filterType = v);
                  _load();
                },
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _downloadPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('Calendar PDF'),
                ),
                if (canManage)
                  FilledButton.icon(
                    onPressed: _openAddEventDialog,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Event'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
        else if (_events.isEmpty)
          const EmptyState(icon: Icons.event_note_outlined, message: 'No academic calendar events scheduled yet.')
        else
          ..._events.map((ev) => ResponsiveEntityCard(
                margin: const EdgeInsets.only(bottom: 8),
                leading: Icon(ev['is_holiday'] == 1 ? Icons.beach_access_outlined : Icons.event_outlined),
                title: Text('${ev['title']}'),
                subtitle: Text(
                  '${ev['start_date']}${ev['end_date'] != ev['start_date'] ? ' to ${ev['end_date']}' : ''}'
                  '${ev['session_name'] != null ? ' â€¢ ${ev['session_name']}' : ''}'
                  '${(ev['description']?.toString() ?? '').isNotEmpty ? '\n${ev['description']}' : ''}',
                ),
                trailingWidgets: [
                  StatusBadge('${ev['event_type']}'),
                  if (ev['is_holiday'] == 1) const StatusBadge('holiday'),
                  if (canManage)
                    IconButton(
                      tooltip: 'Delete event',
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () => _deleteEvent(ev),
                    ),
                ],
              )),
      ],
    );
  }

}

class ClassworkNotesTab extends ConsumerStatefulWidget {
  final List<Map<String, dynamic>> programs;
  final List<Map<String, dynamic>> cohorts;
  final List<Map<String, dynamic>> subjects;

  const ClassworkNotesTab({
    super.key,
    required this.programs,
    required this.cohorts,
    required this.subjects,
  });

  @override
  ConsumerState<ClassworkNotesTab> createState() => _ClassworkNotesTabState();
}

class _ClassworkNotesTabState extends ConsumerState<ClassworkNotesTab> {
  bool _loading = true;
  List<Map<String, dynamic>> _items = [];
  String? _programFilter;
  String? _typeFilter;

  @override
  void initState() {
    super.initState();
    final scope = ref.read(activeTeachingScopeProvider);
    if (scope != null) _programFilter = scope.programId;
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final scope = ref.read(activeTeachingScopeProvider);
      final res = await ref.read(apiClientProvider).get('/academics/classwork', query: {
        if (_programFilter != null) 'programId': _programFilter,
        if (_typeFilter != null) 'resourceType': _typeFilter,
        if (scope?.cohortId != null) 'cohortId': scope!.cohortId,
        if (scope?.subjectId != null) 'subjectId': scope!.subjectId,
      });
      if (mounted) {
        setState(() {
          _items = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  Future<void> _openPostDialog() async {
    if (widget.programs.isEmpty) {
      showAppSnack(context, 'Create a Class/Program first before posting homework.', isError: true);
      return;
    }
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final dueCtrl = TextEditingController();
    String programId = widget.programs.first['id'].toString();
    String? cohortId;
    String? subjectId;
    String resourceType = 'homework';
    bool notifyWhatsapp = false;
    String? pickedFileName;
    Uint8List? pickedFileBytes;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final cohortOpts = widget.cohorts.where((c) => '${c['program_id']}' == programId).toList();
          final subOpts = widget.subjects.where((s) => '${s['program_id']}' == programId).toList();
          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('Post Homework / Study Notes'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: resourceType,
                      decoration: const InputDecoration(labelText: 'Type'),
                      items: const [
                        DropdownMenuItem(value: 'homework', child: Text('Homework')),
                        DropdownMenuItem(value: 'classwork', child: Text('Classwork')),
                        DropdownMenuItem(value: 'notes', child: Text('Study Notes')),
                        DropdownMenuItem(value: 'assignment', child: Text('Assignment')),
                        DropdownMenuItem(value: 'material', child: Text('Study Material')),
                        DropdownMenuItem(value: 'result', child: Text('Class Result Sheet')),
                      ],
                      onChanged: (v) { if (v != null) setS(() => resourceType = v); },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: programId,
                      decoration: const InputDecoration(labelText: 'Class / Program *'),
                      items: widget.programs.map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}'))).toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setS(() {
                            programId = v;
                            cohortId = null;
                            subjectId = null;
                          });
                        }
                      },
                    ),
                    if (cohortOpts.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String?>(
                        initialValue: cohortId,
                        decoration: const InputDecoration(labelText: 'Section / Batch (Optional)'),
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('All Sections')),
                          ...cohortOpts.map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                        ],
                        onChanged: (v) => setS(() => cohortId = v),
                      ),
                    ],
                    if (subOpts.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Builder(builder: (_) {
                        final authState = ref.read(authProvider);
                        final isSubjectRestricted =
                            authState.isClassScoped && authState.teachingScopes.any((s) => s.subjectId != null);
                        if (isSubjectRestricted && (subjectId == null || !subOpts.any((s) => '${s['id']}' == subjectId))) {
                          subjectId = '${subOpts.first['id']}';
                        }
                        return DropdownButtonFormField<String?>(
                          initialValue: subOpts.any((s) => '${s['id']}' == subjectId) ? subjectId : null,
                          decoration: InputDecoration(
                            labelText: isSubjectRestricted ? 'Subject *' : 'Subject (Optional)',
                          ),
                          items: [
                            if (!isSubjectRestricted)
                              const DropdownMenuItem<String?>(value: null, child: Text('General / All Subjects')),
                            ...subOpts.map((s) => DropdownMenuItem<String?>(value: '${s['id']}', child: Text('${s['name']}'))),
                          ],
                          onChanged: (v) => setS(() => subjectId = v),
                        );
                      }),
                    ],
                    const SizedBox(height: 10),
                    TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Instructions / Homework Details'),
                    ),
                    const SizedBox(height: 10),
                    DatePickerField(
                      controller: dueCtrl,
                      labelText: 'Due Date (Optional)',
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final f = await FilePicker.pickFile(
                              type: FileType.custom,
                              allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'doc', 'docx'],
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
                          icon: const Icon(Icons.attach_file, size: 18),
                          label: Text(pickedFileName ?? 'Attach PDF / Image'),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      value: notifyWhatsapp,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Also notify parents/students via WhatsApp'),
                      onChanged: (v) => setS(() => notifyWhatsapp = v ?? false),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (titleCtrl.text.trim().length < 2) {
                    showAppSnack(ctx, 'Enter a valid title', isError: true);
                    return;
                  }
                  try {
                    final api = ref.read(apiClientProvider);
                    final fields = <String, dynamic>{
                      'programId': programId,
                      if (cohortId != null) 'cohortId': cohortId,
                      if (subjectId != null) 'subjectId': subjectId,
                      'resourceType': resourceType,
                      'title': titleCtrl.text.trim(),
                      if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
                      if (dueCtrl.text.trim().isNotEmpty) 'dueDate': dueCtrl.text.trim(),
                      'notifyWhatsapp': notifyWhatsapp,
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
                    await _load();
                  } catch (e) {
                    if (ctx.mounted) showAppSnack(ctx, e.toString(), isError: true);
                  }
                },
                child: const Text('Publish'),
              ),
            ],
          );
        },
      ),
    );
    titleCtrl.dispose();
    descCtrl.dispose();
    dueCtrl.dispose();
  }

  Future<void> _deleteItem(Map<String, dynamic> item) async {
    final ok = await confirmDeleteDialog(context, title: 'Delete Resource', message: 'Remove "${item['title']}"?');
    if (!ok) return;
    try {
      await ref.read(apiClientProvider).delete('/academics/classwork/${item['id']}');
      await _load();
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeTeachingScopeProvider, (prev, next) {
      if (prev?.id != next?.id) {
        setState(() => _programFilter = next?.programId);
        _load();
      }
    });
    final canManage = ref.watch(authProvider).user?.canManageClasswork == true;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String?>(
                    initialValue: _programFilter,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Class / Program'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('All Classes')),
                      ...widget.programs.map((p) => DropdownMenuItem<String?>(value: '${p['id']}', child: Text('${p['name']}'))),
                    ],
                    onChanged: (v) {
                      setState(() => _programFilter = v);
                      _load();
                    },
                  ),
                ),
                SizedBox(
                  width: 165,
                  child: DropdownButtonFormField<String?>(
                    initialValue: _typeFilter,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: const [
                      DropdownMenuItem<String?>(value: null, child: Text('All Types')),
                      DropdownMenuItem<String?>(value: 'homework', child: Text('Homework')),
                      DropdownMenuItem<String?>(value: 'classwork', child: Text('Classwork')),
                      DropdownMenuItem<String?>(value: 'notes', child: Text('Notes')),
                      DropdownMenuItem<String?>(value: 'assignment', child: Text('Assignment')),
                      DropdownMenuItem<String?>(value: 'material', child: Text('Study Material')),
                      DropdownMenuItem<String?>(value: 'result', child: Text('Class Results')),
                    ],
                    onChanged: (v) {
                      setState(() => _typeFilter = v);
                      _load();
                    },
                  ),
                ),
              ],
            ),
            if (canManage)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _openPublishResultSheetDialog,
                    icon: const Icon(Icons.assessment_outlined, size: 18),
                    label: const Text('Publish Result Sheet (PDF)'),
                  ),
                  FilledButton.icon(
                    onPressed: _openPostDialog,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Post Homework / Notes / Result'),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
        else if (_items.isEmpty)
          const EmptyState(icon: Icons.menu_book_outlined, message: 'No homework or study notes posted yet.')
        else
          ..._items.map((item) => ResponsiveEntityCard(
                margin: const EdgeInsets.only(bottom: 8),
                leading: const Icon(Icons.menu_book_outlined),
                title: Text('${item['title']}'),
                subtitle: Text(
                  '${item['program_name'] ?? ''}${item['cohort_name'] != null ? ' â€¢ ${item['cohort_name']}' : ''}'
                  '${item['subject_name'] != null ? ' â€¢ ${item['subject_name']}' : ''}'
                  '${item['due_date'] != null ? ' â€¢ Due ${item['due_date']}' : ''}'
                  '${(item['description']?.toString() ?? '').isNotEmpty ? '\n${item['description']}' : ''}',
                ),
                trailingWidgets: [
                  StatusBadge('${item['resource_type']}'),
                  Chip(label: Text('${item['completion_count'] ?? 0} Done', style: const TextStyle(fontSize: 11))),
                  if (canManage)
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () => _deleteItem(item),
                    ),
                ],
              )),
      ],
    );
  }

  Future<void> _openPublishResultSheetDialog() async {
    if (widget.programs.isEmpty) {
      showAppSnack(context, 'No classes available to publish results.', isError: true);
      return;
    }
    String programId = _programFilter ?? widget.programs.first['id'].toString();
    String? cohortId;
    final titleCtrl = TextEditingController(text: 'Class Result Sheet');
    final maxMarksCtrl = TextEditingController(text: '100');
    List<Map<String, dynamic>> students = [];
    final Map<String, TextEditingController> scoreCtrls = {};
    final Map<String, TextEditingController> remCtrls = {};
    bool loadingStudents = false;
    bool publishing = false;
    bool initialized = false;

    Future<void> loadStudents(StateSetter setS) async {
      setS(() => loadingStudents = true);
      try {
        final res = await ref.read(apiClientProvider).get('/students', query: {
          'programId': programId,
          if (cohortId != null) 'cohortId': cohortId,
          'status': 'active',
          'limit': 200,
        });
        final list = ((res['items'] as List?) ?? []).whereType<Map<String, dynamic>>().toList();
        for (final st in list) {
          final id = '${st['id']}';
          scoreCtrls.putIfAbsent(id, () => TextEditingController());
          remCtrls.putIfAbsent(id, () => TextEditingController());
        }
        setS(() {
          students = list;
          loadingStudents = false;
        });
      } catch (e) {
        setS(() => loadingStudents = false);
        if (mounted) showAppSnack(context, e.toString(), isError: true);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          if (!initialized) {
            initialized = true;
            Future.microtask(() => loadStudents(setS));
          }
          final cohortOpts = widget.cohorts.where((c) => '${c['program_id']}' == programId).toList();
          final maxMarks = double.tryParse(maxMarksCtrl.text.trim()) ?? 100;
          final schoolName = ref.read(authProvider).effectiveTitle;
          final progName = widget.programs
                  .where((p) => '${p['id']}' == programId)
                  .map((p) => '${p['display_name'] ?? p['name']}')
                  .firstOrNull ??
              'Class';

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('Publish Consolidated Class Result Sheet (PDF)'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 720,
              child: SizedBox(
                height: 460,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: 200,
                          child: DropdownButtonFormField<String>(
                            initialValue: programId,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Class *'),
                            items: widget.programs
                                .map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}')))
                                .toList(),
                            onChanged: publishing
                                ? null
                                : (v) {
                                    if (v != null) {
                                      setS(() {
                                        programId = v;
                                        cohortId = null;
                                      });
                                      loadStudents(setS);
                                    }
                                  },
                          ),
                        ),
                        if (cohortOpts.isNotEmpty)
                          SizedBox(
                            width: 170,
                            child: DropdownButtonFormField<String?>(
                              initialValue: cohortId,
                              isDense: true,
                              decoration: const InputDecoration(labelText: 'Section'),
                              items: [
                                const DropdownMenuItem<String?>(value: null, child: Text('All Sections')),
                                ...cohortOpts.map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                              ],
                              onChanged: publishing
                                  ? null
                                  : (v) {
                                      setS(() => cohortId = v);
                                      loadStudents(setS);
                                    },
                            ),
                          ),
                        SizedBox(
                          width: 210,
                          child: TextField(
                            controller: titleCtrl,
                            enabled: !publishing,
                            decoration: const InputDecoration(labelText: 'Result Title *', isDense: true),
                          ),
                        ),
                        SizedBox(
                          width: 100,
                          child: TextField(
                            controller: maxMarksCtrl,
                            enabled: !publishing,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Max Marks', isDense: true),
                            onChanged: (_) => setS(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'All students below will be compiled into one single Class Result Sheet PDF (not separate mark sheets).',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const Divider(),
                    Expanded(
                      child: loadingStudents
                          ? const Center(child: CircularProgressIndicator())
                          : students.isEmpty
                              ? const Center(child: Text('No active students found in this class/section.'))
                              : ListView.separated(
                                  itemCount: students.length,
                                  separatorBuilder: (_, _) => const Divider(height: 1),
                                  itemBuilder: (_, idx) {
                                    final st = students[idx];
                                    final id = '${st['id']}';
                                    final rawScore = double.tryParse(scoreCtrls[id]?.text.trim() ?? '');
                                    final pct = (rawScore != null && maxMarks > 0)
                                        ? '${((rawScore / maxMarks) * 100).toStringAsFixed(1)}%'
                                        : '-';
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 6),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 95,
                                            child: Text(
                                              '${st['roll_no'] ?? st['admission_no'] ?? '-'}',
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text('${st['first_name']} ${st['last_name']}', style: const TextStyle(fontSize: 13)),
                                          ),
                                          SizedBox(
                                            width: 95,
                                            child: TextField(
                                              controller: scoreCtrls[id],
                                              enabled: !publishing,
                                              keyboardType: TextInputType.number,
                                              decoration: const InputDecoration(labelText: 'Marks', isDense: true),
                                              onChanged: (_) => setS(() {}),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          SizedBox(width: 52, child: Text(pct, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600))),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: TextField(
                                              controller: remCtrls[id],
                                              enabled: !publishing,
                                              decoration: const InputDecoration(labelText: 'Remarks', isDense: true),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: publishing ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton.icon(
                onPressed: publishing || students.isEmpty
                    ? null
                    : () async {
                        if (titleCtrl.text.trim().length < 2) {
                          showAppSnack(ctx, 'Enter a valid Result Title', isError: true);
                          return;
                        }
                        setS(() => publishing = true);
                        try {
                          final doc = pw.Document();
                          final rows = <List<String>>[
                            ['Roll / ID', 'Student Name', 'Obtained', 'Max', '%', 'Remarks'],
                            ...students.map((st) {
                              final id = '${st['id']}';
                              final raw = scoreCtrls[id]?.text.trim() ?? '';
                              final val = double.tryParse(raw);
                              final pct = (val != null && maxMarks > 0) ? '${((val / maxMarks) * 100).toStringAsFixed(1)}%' : '-';
                              return [
                                '${st['roll_no'] ?? st['admission_no'] ?? '-'}',
                                '${st['first_name']} ${st['last_name']}',
                                raw.isEmpty ? '-' : raw,
                                maxMarks.toStringAsFixed(0),
                                pct,
                                remCtrls[id]?.text.trim() ?? '',
                              ];
                            }),
                          ];
                          doc.addPage(
                            pw.MultiPage(
                              pageFormat: PdfPageFormat.a4,
                              build: (_) => [
                                pw.Text(schoolName, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                                pw.SizedBox(height: 4),
                                pw.Text('${titleCtrl.text.trim()} â€” $progName', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                                pw.SizedBox(height: 12),
                                pw.TableHelper.fromTextArray(
                                  data: rows,
                                  headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
                                  cellStyle: const pw.TextStyle(fontSize: 9.5),
                                  headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
                                ),
                              ],
                            ),
                          );
                          final pdfBytes = await doc.save();
                          final safeTitle = titleCtrl.text.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
                          await ref.read(apiClientProvider).uploadMultipart(
                            '/academics/classwork',
                            fields: {
                              'programId': programId,
                              if (cohortId != null) 'cohortId': cohortId!,
                              'resourceType': 'result',
                              'title': titleCtrl.text.trim(),
                              'description': 'Consolidated Class Result Sheet ($progName â€¢ ${students.length} students)',
                            },
                            fileName: '${safeTitle}_Result_Sheet.pdf',
                            bytes: pdfBytes,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _load();
                          if (mounted) showAppSnack(context, 'Consolidated Class Result Sheet PDF published!');
                        } catch (e) {
                          if (ctx.mounted) {
                            setS(() => publishing = false);
                            showAppSnack(ctx, e.toString(), isError: true);
                          }
                        }
                      },
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: Text(publishing ? 'Publishing...' : 'Generate & Publish Result PDF'),
              ),
            ],
          );
        },
      ),
    );
    titleCtrl.dispose();
    maxMarksCtrl.dispose();
    for (final c in scoreCtrls.values) {
      c.dispose();
    }
    for (final c in remCtrls.values) {
      c.dispose();
    }
  }
}

extension _StringSlice on String {
  String slice(int start, int end) => length >= end ? substring(start, end) : this;
}
