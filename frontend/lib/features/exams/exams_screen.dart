import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/active_scope_provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/date_time_picker_fields.dart';
import '../../shared/widgets/pdf_generators.dart';
import '../../shared/widgets/ui_kit.dart';
import 'widgets/results_tab.dart';

const Map<String, String> kExamTypeLabels = {
  'half_yearly': 'Half Yearly',
  'annual': 'Annual Exam',
  'unit_test': 'Unit Test',
  'pre_board': 'Pre-Board',
  'ct_1': 'CT-1',
  'ct_2': 'CT-2',
  'sessional_1': 'Sessional 1',
  'sessional_2': 'Sessional 2',
  'mid_sem': 'Mid-Semester',
  'final_exam': 'Final Exam',
  'practical': 'Practical',
  'other': 'Other',
};

class ExamsScreen extends ConsumerStatefulWidget {
  const ExamsScreen({super.key});

  @override
  ConsumerState<ExamsScreen> createState() => _ExamsScreenState();
}

class _ExamsScreenState extends ConsumerState<ExamsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;

  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _cohorts = [];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _exams = [];
  List<Map<String, dynamic>> _slots = [];
  List<Map<String, dynamic>> _admitCards = [];

  String? _filterProgramId;
  String? _selectedExamId;
  String? _filterCardExamId;
  String _cardSearch = '';
  int _cardPage = 1;
  int _cardTotal = 0;
  int _cardTotalPages = 1;
  final TextEditingController _cardSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    final activeScope = ref.read(activeTeachingScopeProvider);
    if (activeScope != null) {
      _filterProgramId = activeScope.programId;
    }
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _cardSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (ref.read(authProvider).activeOrg == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final api = ref.read(apiClientProvider);
    try {
      final res = await Future.wait([
        api.get('/academics/programs'),
        api.get('/academics/cohorts'),
        api.get('/academics/subjects'),
        api.get('/exams', query: {
          if (_filterProgramId != null) 'programId': _filterProgramId,
        }),
      ]);
      final exams = ((res[3]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      String? nextSelected = _selectedExamId;
      if (nextSelected == null || !exams.any((e) => e['id']?.toString() == nextSelected)) {
        nextSelected = exams.isNotEmpty ? exams.first['id']?.toString() : null;
      }

      if (mounted) {
        setState(() {
          _programs = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _cohorts = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _subjects = ((res[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _exams = exams;
          _selectedExamId = nextSelected;
        });
      }
      await Future.wait([
        _loadExamSlots(),
        _loadAdmitCards(),
      ]);
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _loadExamSlots() async {
    final examId = _selectedExamId;
    if (examId == null) {
      if (mounted) setState(() => _slots = []);
      return;
    }
    try {
      final res = await ref.read(apiClientProvider).get('/exams/$examId/timetable');
      if (mounted) {
        setState(() {
          _slots = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        });
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _loadAdmitCards({int? page}) async {
    final targetPage = page ?? _cardPage;
    try {
      final res = await ref.read(apiClientProvider).get('/exams/admit-cards', query: {
        'page': targetPage,
        'limit': 50,
        if (_filterCardExamId != null) 'examId': _filterCardExamId,
        if (_cardSearch.trim().isNotEmpty) 'search': _cardSearch.trim(),
      });
      final pag = (res['pagination'] as Map?)?.cast<String, dynamic>() ?? const {};
      if (mounted) {
        setState(() {
          _admitCards = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _cardPage = (pag['page'] as num?)?.toInt() ?? targetPage;
          _cardTotal = (pag['total'] as num?)?.toInt() ?? _admitCards.length;
          _cardTotalPages = (pag['totalPages'] as num?)?.toInt() ?? 1;
        });
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Map<String, dynamic>? get _selectedExam {
    for (final e in _exams) {
      if (e['id']?.toString() == _selectedExamId) return e;
    }
    return null;
  }

  Future<void> _createExamDialog() async {
    final auth = ref.read(authProvider);
    final sessions = auth.sessions;
    final vocab = auth.vocab;

    if (_programs.isEmpty || sessions.isEmpty) {
      showAppSnack(context, 'Create at least one ${vocab.programLabel} and Session first.', isError: true);
      return;
    }

    String sessionId = auth.activeSessionId ?? sessions.first['id'].toString();
    String programId = _filterProgramId ?? _programs.first['id'].toString();
    String? cohortId;
    String examType = vocab.isCollege ? 'ct_1' : 'half_yearly';
    final nameCtrl = TextEditingController();
    final yearCtrl = TextEditingController();
    final startCtrl = TextEditingController();
    final endCtrl = TextEditingController();
    final centerCtrl = TextEditingController();
    final instrCtrl = TextEditingController(
      text: 'Bring this Admit Card & Student ID to the exam hall 15 minutes before start time.',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final progCohorts = _cohorts.where((c) => c['program_id']?.toString() == programId).toList();
          if (cohortId != null && !progCohorts.any((c) => c['id']?.toString() == cohortId)) {
            cohortId = null;
          }
          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('Create Exam (Class / Year Wise)'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: examType,
                      decoration: const InputDecoration(labelText: 'Exam Type *'),
                      items: kExamTypeLabels.entries
                          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                          .toList(),
                      onChanged: (v) => setS(() => examType = v ?? examType),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Exam Name *',
                        hintText: 'e.g. CT-1 Autumn 2026 / Half Yearly Exam',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: sessionId,
                      decoration: const InputDecoration(labelText: 'Academic Session *'),
                      items: sessions
                          .map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']}')))
                          .toList(),
                      onChanged: (v) => setS(() => sessionId = v ?? sessionId),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: programId,
                      decoration: InputDecoration(labelText: '${vocab.programLabel} *'),
                      items: _programs
                          .map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text('${p['name']} (${p['code']})')))
                          .toList(),
                      onChanged: (v) => setS(() {
                        programId = v ?? programId;
                        cohortId = null;
                      }),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      initialValue: cohortId,
                      decoration: InputDecoration(labelText: '${vocab.cohortLabel} (Optional — leave blank for all)'),
                      items: [
                        DropdownMenuItem<String?>(value: null, child: Text('All ${vocab.cohortsPlural}')),
                        ...progCohorts.map(
                          (c) => DropdownMenuItem<String?>(value: c['id'].toString(), child: Text('${c['name']}')),
                        ),
                      ],
                      onChanged: (v) => setS(() => cohortId = v),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: yearCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Academic Year / Batch (Optional)',
                        hintText: 'e.g. 1st Year, 2nd Year, 2026-27',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: DatePickerField(controller: startCtrl, labelText: 'Start Date')),
                        const SizedBox(width: 10),
                        Expanded(child: DatePickerField(controller: endCtrl, labelText: 'End Date')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: centerCtrl,
                      decoration: const InputDecoration(labelText: 'Exam Center / Block (Optional)'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: instrCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Admit Card Instructions'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().length < 2) {
                    showAppSnack(context, 'Enter an exam name', isError: true);
                    return;
                  }
                  try {
                    final created = await ref.read(apiClientProvider).post('/exams', data: {
                      'sessionId': sessionId,
                      'programId': programId,
                      'cohortId': ?cohortId,
                      if (yearCtrl.text.trim().isNotEmpty) 'academicYear': yearCtrl.text.trim(),
                      'name': nameCtrl.text.trim(),
                      'examType': examType,
                      if (startCtrl.text.trim().isNotEmpty) 'startDate': startCtrl.text.trim(),
                      if (endCtrl.text.trim().isNotEmpty) 'endDate': endCtrl.text.trim(),
                      if (centerCtrl.text.trim().isNotEmpty) 'examCenter': centerCtrl.text.trim(),
                      if (instrCtrl.text.trim().isNotEmpty) 'instructions': instrCtrl.text.trim(),
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    final newId = (created['item'] as Map?)?['id']?.toString();
                    if (newId != null && mounted) {
                      setState(() => _selectedExamId = newId);
                    }
                    await _load();
                  } catch (e) {
                    if (mounted) showAppSnack(context, e.toString(), isError: true);
                  }
                },
                child: const Text('Create Exam'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    yearCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    centerCtrl.dispose();
    instrCtrl.dispose();
  }

  Future<void> _addExamSlotDialog() async {
    final exam = _selectedExam;
    if (exam == null) {
      showAppSnack(context, 'Create or select an exam first', isError: true);
      return;
    }
    final progId = exam['program_id']?.toString() ?? '';
    final progSubjects = _subjects.where((s) => s['program_id']?.toString() == progId).toList();

    bool useNewSubject = progSubjects.isEmpty;
    String? subjectId = progSubjects.isNotEmpty ? progSubjects.first['id'].toString() : null;
    String newSubjectType = 'core';
    final subNameCtrl = TextEditingController();
    final subCodeCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: exam['start_date']?.toString() ?? '');
    final startCtrl = TextEditingController(text: '10:00');
    final endCtrl = TextEditingController(text: '13:00');
    final roomCtrl = TextEditingController();
    final marksCtrl = TextEditingController(text: '100');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text('Add Exam Subject & Time — ${exam['name']}'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${exam['program_name'] ?? ''}'
                    '${exam['cohort_name'] != null ? ' • ${exam['cohort_name']}' : ''}'
                    '${exam['academic_year'] != null ? ' • ${exam['academic_year']}' : ''}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  if (progSubjects.isNotEmpty) ...[
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Existing Subject')),
                        ButtonSegment(value: true, label: Text('New Subject')),
                      ],
                      selected: {useNewSubject},
                      onSelectionChanged: (sel) => setS(() => useNewSubject = sel.first),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (!useNewSubject && progSubjects.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: subjectId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Subject *'),
                      items: progSubjects
                          .map((s) => DropdownMenuItem(
                                value: s['id'].toString(),
                                child: Text('${s['name']} (${s['code']})', overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setS(() => subjectId = v ?? subjectId),
                    )
                  else ...[
                    ResponsiveFormRow(
                      minRowWidth: 320,
                      children: [
                        TextField(
                          controller: subNameCtrl,
                          decoration: const InputDecoration(labelText: 'Subject Name *', hintText: 'e.g. Data Structures'),
                        ),
                        TextField(
                          controller: subCodeCtrl,
                          decoration: const InputDecoration(labelText: 'Subject Code', hintText: 'e.g. CS301'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: newSubjectType,
                      decoration: const InputDecoration(labelText: 'Subject Type'),
                      items: const [
                        DropdownMenuItem(value: 'core', child: Text('Core')),
                        DropdownMenuItem(value: 'elective', child: Text('Elective')),
                        DropdownMenuItem(value: 'lab', child: Text('Lab / Practical')),
                      ],
                      onChanged: (v) => setS(() => newSubjectType = v ?? newSubjectType),
                    ),
                  ],
                  const SizedBox(height: 10),
                  DatePickerField(controller: dateCtrl, labelText: 'Exam Date *'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TimePickerField(controller: startCtrl, labelText: 'Start Time *')),
                      const SizedBox(width: 10),
                      Expanded(child: TimePickerField(controller: endCtrl, labelText: 'End Time *')),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: roomCtrl,
                          decoration: const InputDecoration(labelText: 'Room / Hall'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: marksCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Max Marks'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final marks = double.tryParse(marksCtrl.text.trim()) ?? 100;
                if (useNewSubject && subNameCtrl.text.trim().isEmpty) {
                  showAppSnack(context, 'Enter subject name', isError: true);
                  return;
                }
                if (dateCtrl.text.trim().isEmpty || startCtrl.text.trim().isEmpty || endCtrl.text.trim().isEmpty) {
                  showAppSnack(context, 'Date, start time, and end time are required', isError: true);
                  return;
                }
                try {
                  await ref.read(apiClientProvider).post('/exams/${exam['id']}/timetable', data: {
                    if (!useNewSubject && subjectId != null)
                      'subjectId': subjectId
                    else ...{
                      'subjectName': subNameCtrl.text.trim(),
                      if (subCodeCtrl.text.trim().isNotEmpty) 'subjectCode': subCodeCtrl.text.trim(),
                      'subjectType': newSubjectType,
                    },
                    'examDate': dateCtrl.text.trim(),
                    'startTime': startCtrl.text.trim(),
                    'endTime': endCtrl.text.trim(),
                    if (roomCtrl.text.trim().isNotEmpty) 'roomNo': roomCtrl.text.trim(),
                    'maxMarks': marks,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadExamSlots();
                  await _load();
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Add to Timetable'),
            ),
          ],
        ),
      ),
    );
    subNameCtrl.dispose();
    subCodeCtrl.dispose();
    dateCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    roomCtrl.dispose();
    marksCtrl.dispose();
  }

  Future<void> _generateAdmitCardsDialog({bool initialBulkMode = true}) async {
    if (_exams.isEmpty) {
      showAppSnack(context, 'Create an exam first', isError: true);
      return;
    }

    String examId = _filterCardExamId ?? _selectedExamId ?? _exams.first['id'].toString();
    String? cohortId;
    String? singleStudentId;
    bool bulkMode = initialBulkMode;
    final roomCtrl = TextEditingController();
    final seatPrefixCtrl = TextEditingController();
    List<Map<String, dynamic>> students = [];

    try {
      final stuRes = await ref.read(apiClientProvider).get('/students', query: {'limit': 500});
      students = ((stuRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
    } catch (_) {}

    if (!mounted) {
      roomCtrl.dispose();
      seatPrefixCtrl.dispose();
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final examObj = _exams.firstWhere((e) => e['id'].toString() == examId, orElse: () => _exams.first);
          final progId = examObj['program_id']?.toString();
          final progCohorts = _cohorts.where((c) => c['program_id']?.toString() == progId).toList();
          final progStudents = students.where((s) => s['program_id']?.toString() == progId).toList();
          final selectableStudents = progStudents.isNotEmpty
              ? [
                  ...progStudents,
                  ...students.where((s) => s['program_id']?.toString() != progId),
                ]
              : students;
          if (singleStudentId != null && !selectableStudents.any((s) => s['id'].toString() == singleStudentId)) {
            singleStudentId = null;
          }
          if (cohortId != null && !progCohorts.any((c) => c['id'].toString() == cohortId)) {
            cohortId = null;
          }

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('Generate Admit Cards'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: examId,
                      decoration: const InputDecoration(labelText: 'Select Exam *'),
                      items: _exams
                          .map((e) => DropdownMenuItem(
                                value: e['id'].toString(),
                                child: Text('${e['name']} (${e['program_name']})', overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setS(() {
                        examId = v ?? examId;
                        cohortId = null;
                        singleStudentId = null;
                      }),
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('Bulk (Class/Batch)')),
                        ButtonSegment(value: false, label: Text('Single Student')),
                      ],
                      selected: {bulkMode},
                      onSelectionChanged: (sel) => setS(() => bulkMode = sel.first),
                    ),
                    const SizedBox(height: 10),
                    if (bulkMode)
                      DropdownButtonFormField<String?>(
                        initialValue: cohortId,
                        decoration: InputDecoration(
                          labelText: '${ref.read(authProvider).vocab.cohortLabel} (Optional)',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('All matching students')),
                          ...progCohorts.map(
                            (c) => DropdownMenuItem<String?>(value: c['id'].toString(), child: Text('${c['name']}')),
                          ),
                        ],
                        onChanged: (v) => setS(() => cohortId = v),
                      )
                    else
                      DropdownButtonFormField<String?>(
                        initialValue: singleStudentId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Select Student *'),
                        items: selectableStudents
                            .map((s) => DropdownMenuItem<String?>(
                                  value: s['id'].toString(),
                                  child: Text(
                                    '${s['first_name']} ${s['last_name']} (${s['admission_no']})'
                                    '${s['program_name'] != null ? ' — ${s['program_name']}' : ''}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) => setS(() => singleStudentId = v),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: roomCtrl,
                            decoration: const InputDecoration(labelText: 'Default Hall / Room'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: seatPrefixCtrl,
                            decoration: const InputDecoration(labelText: 'Seat Prefix (e.g. A)'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!bulkMode && singleStudentId == null) {
                    showAppSnack(context, 'Select a student', isError: true);
                    return;
                  }
                  try {
                    final res = await ref.read(apiClientProvider).post('/exams/$examId/admit-cards/generate', data: {
                      if (!bulkMode && singleStudentId != null) 'studentId': singleStudentId,
                      if (bulkMode && cohortId != null) 'cohortId': cohortId,
                      if (roomCtrl.text.trim().isNotEmpty) 'roomNo': roomCtrl.text.trim(),
                      if (seatPrefixCtrl.text.trim().isNotEmpty) 'seatPrefix': seatPrefixCtrl.text.trim(),
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      showAppSnack(
                        context,
                        'Generated ${res['generatedCount']} admit card(s) (skipped ${res['skippedCount']} existing).',
                      );
                    }
                    await _loadAdmitCards(page: 1);
                    await _load();
                  } catch (e) {
                    if (mounted) showAppSnack(context, e.toString(), isError: true);
                  }
                },
                child: const Text('Generate'),
              ),
            ],
          );
        },
      ),
    );
    roomCtrl.dispose();
    seatPrefixCtrl.dispose();
  }

  Future<void> _previewAdmitCard(String cardId) async {
    try {
      final res = await ref.read(apiClientProvider).get('/exams/admit-cards/$cardId');
      final card = (res['admitCard'] as Map).cast<String, dynamic>();
      final timetable = ((res['timetable'] as List?) ?? []).cast<Map<String, dynamic>>();
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text('Admit Card — ${card['admit_card_no']}'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${card['exam_name']}', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text('Student: ${card['student_name']} (${card['admission_no']})'),
                  Text('Roll No: ${card['roll_no'] ?? '-'}  •  Class/Course: ${card['program_name'] ?? '-'} (${card['cohort_name'] ?? '-'})'),
                  Text('Seat: ${card['seat_no'] ?? '-'}  •  Room: ${card['room_no'] ?? '-'}  •  Status: ${card['status']}'),
                  if (card['exam_center'] != null) Text('Center: ${card['exam_center']}'),
                  const Divider(height: 20),
                  Text('Exam Timetable', style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (timetable.isEmpty)
                    const Text('No subject timetable slots added yet.')
                  else
                    ...timetable.map(
                      (slot) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Text('${slot['exam_date']}  ${slot['start_time']}-${slot['end_time']}'),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text('${slot['subject_name']} (${slot['subject_code']})', style: const TextStyle(fontWeight: FontWeight.w600)),
                            ),
                            Text('Rm: ${slot['room_no'] ?? '-'}'),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton.icon(
              onPressed: () async {
                try {
                  await PdfGenerators.generateAdmitCardPdf(
                    admitCard: card,
                    timetable: timetable,
                    brand: ref.read(authProvider).pdfHeader,
                  );
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Open PDF'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load();
    });
    ref.listen(activeTeachingScopeProvider, (prev, next) {
      if (prev?.id != next?.id) {
        setState(() => _filterProgramId = next?.programId);
        _load();
      }
    });

    final auth = ref.watch(authProvider);
    final user = auth.user;
    if (auth.activeOrg == null) {
      return const EmptyState(
        icon: Icons.assignment_outlined,
        message: 'No Organization Selected\nSelect or create an institution first.',
      );
    }

    final canManageExams = user?.canManageExams ?? false;
    final canManageCards = user?.canManageAdmitCards ?? false;
    final vocab = auth.vocab;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Exams & Admit Cards',
          subtitle: 'Class/year-wise exam schedules (Half Yearly, Annual, CT-1/CT-2, Sessional, Final) & printable Admit Cards.',
          actions: [
            if (canManageExams)
              FilledButton.icon(
                onPressed: _createExamDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New Exam'),
              ),
            if (canManageCards)
              OutlinedButton.icon(
                onPressed: () => _generateAdmitCardsDialog(initialBulkMode: true),
                icon: const Icon(Icons.badge_outlined, size: 18),
                label: const Text('Bulk Admit Cards'),
              ),
            if (canManageCards)
              OutlinedButton.icon(
                onPressed: () => _generateAdmitCardsDialog(initialBulkMode: false),
                icon: const Icon(Icons.person_outline, size: 18),
                label: const Text('Student Admit Card'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: 'Exams (Class / Year Wise)'),
            Tab(text: 'Exam Timetable (Date & Time)'),
            Tab(text: 'Admit Cards'),
            Tab(text: 'Results & Marks'),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabs,
                  children: [
                    // Tab 1: Exams
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String?>(
                                initialValue: _filterProgramId,
                                decoration: InputDecoration(labelText: 'Filter by ${vocab.programLabel}', isDense: true),
                                items: [
                                  DropdownMenuItem<String?>(value: null, child: Text('All ${vocab.programsPlural}')),
                                  ..._programs.map((p) => DropdownMenuItem<String?>(
                                        value: p['id'].toString(),
                                        child: Text('${p['name']} (${p['code']})'),
                                      )),
                                ],
                                onChanged: (v) {
                                  setState(() => _filterProgramId = v);
                                  _load();
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: _exams.isEmpty
                              ? const EmptyState(
                                  icon: Icons.event_note_outlined,
                                  message: 'No Exams Scheduled\nCreate an exam for a Class/Course or Year to build its timetable and admit cards.',
                                )
                              : ListView.separated(
                                  itemCount: _exams.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                                  itemBuilder: (_, i) {
                                    final ex = _exams[i];
                                    final typeLabel = kExamTypeLabels[ex['exam_type']?.toString() ?? ''] ?? '${ex['exam_type']}';
                                    return Card(
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Wrap(
                                        spacing: 12,
                                        runSpacing: 8,
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${ex['name']}',
                                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '$typeLabel  •  ${ex['program_name']}'
                                                '${ex['cohort_name'] != null ? ' (${ex['cohort_name']})' : ''}'
                                                '${ex['academic_year'] != null ? '  •  ${ex['academic_year']}' : ''}',
                                              ),
                                              Text(
                                                'Session: ${ex['session_name']}  •  Slots: ${ex['slot_count'] ?? 0}  •  Admit Cards: ${ex['admit_card_count'] ?? 0}',
                                                style: Theme.of(context).textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                          Wrap(
                                            spacing: 8,
                                            children: [
                                              OutlinedButton.icon(
                                                onPressed: () {
                                                  setState(() => _selectedExamId = ex['id'].toString());
                                                  _loadExamSlots();
                                                  _tabs.animateTo(1);
                                                },
                                                icon: const Icon(Icons.schedule, size: 16),
                                                label: const Text('Timetable'),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: () {
                                                  setState(() => _filterCardExamId = ex['id'].toString());
                                                  _loadAdmitCards(page: 1);
                                                  _tabs.animateTo(2);
                                                },
                                                icon: const Icon(Icons.badge_outlined, size: 16),
                                                label: const Text('Admit Cards'),
                                              ),
                                              FilledButton.tonalIcon(
                                                onPressed: () {
                                                  setState(() => _selectedExamId = ex['id'].toString());
                                                  _tabs.animateTo(3);
                                                },
                                                icon: const Icon(Icons.assessment_outlined, size: 16),
                                                label: const Text('Results / Marks'),
                                              ),
                                              if (canManageExams)
                                                IconButton(
                                                  tooltip: 'Delete Exam',
                                                  onPressed: () async {
                                                    final ok = await confirmDeleteDialog(
                                                      context,
                                                      title: 'Delete Exam?',
                                                      message: 'Permanently delete "${ex['name']}"?',
                                                    );
                                                    if (!ok || !context.mounted) return;
                                                    try {
                                                      await ref.read(apiClientProvider).delete('/exams/${ex['id']}');
                                                      await _load();
                                                    } catch (e) {
                                                      if (!context.mounted) return;
                                                      showAppSnack(context, e.toString(), isError: true);
                                                    }
                                                  },
                                                  icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),

                    // Tab 2: Exam Timetable (Subject + Date + Time)
                    Column(
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 210,
                              child: DropdownButtonFormField<String?>(
                                initialValue: _filterProgramId,
                                isExpanded: true,
                                decoration: InputDecoration(labelText: 'Filter ${vocab.programLabel}', isDense: true),
                                items: [
                                  DropdownMenuItem<String?>(value: null, child: Text('All ${vocab.programsPlural}')),
                                  ..._programs.map((p) => DropdownMenuItem<String?>(
                                        value: p['id'].toString(),
                                        child: Text('${p['name']} (${p['code']})', overflow: TextOverflow.ellipsis),
                                      )),
                                ],
                                onChanged: (v) {
                                  setState(() => _filterProgramId = v);
                                  _load();
                                },
                              ),
                            ),
                            SizedBox(
                              width: 300,
                              child: DropdownButtonFormField<String?>(
                                initialValue: _selectedExamId,
                                isExpanded: true,
                                decoration: const InputDecoration(labelText: 'Select Exam (Class / Section / Year)', isDense: true),
                                items: _exams
                                    .map((e) => DropdownMenuItem<String?>(
                                          value: e['id'].toString(),
                                          child: Text(
                                            '${e['name']} • ${e['program_name']}'
                                            '${e['cohort_name'] != null ? ' (${e['cohort_name']})' : ''}'
                                            '${e['academic_year'] != null ? ' • ${e['academic_year']}' : ''}',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  setState(() => _selectedExamId = v);
                                  _loadExamSlots();
                                },
                              ),
                            ),
                            if (canManageExams)
                              FilledButton.icon(
                                onPressed: _addExamSlotDialog,
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Add Subject & Time'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: _slots.isEmpty
                              ? const EmptyState(
                                  icon: Icons.calendar_month_outlined,
                                  message: 'No Subject Slots Scheduled\nAdd subject-wise dates and times for the selected exam.',
                                )
                              : ListView.separated(
                                  itemCount: _slots.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                                  itemBuilder: (_, i) {
                                    final sl = _slots[i];
                                    return Card(
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Row(
                                        children: [
                                          CircleAvatar(
                                            child: Text(safeInitial(sl['subject_code'], fallback: 'S')),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${sl['subject_name']} (${sl['subject_code']})',
                                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                                ),
                                                Text(
                                                  'Date: ${sl['exam_date']}  •  Time: ${sl['start_time']} - ${sl['end_time']}'
                                                  '${sl['room_no'] != null ? '  •  Room: ${sl['room_no']}' : ''}'
                                                  '  •  Max Marks: ${sl['max_marks']}',
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (canManageExams)
                                            IconButton(
                                              tooltip: 'Remove Slot',
                                              onPressed: () async {
                                                final ok = await confirmDeleteDialog(
                                                  context,
                                                  title: 'Remove Timetable Slot?',
                                                  message: 'Remove "${sl['subject_name']}" from this exam timetable?',
                                                  confirmLabel: 'Remove',
                                                );
                                                if (!ok || !context.mounted) return;
                                                try {
                                                  await ref.read(apiClientProvider).delete('/exams/timetable/${sl['id']}');
                                                  await _loadExamSlots();
                                                  await _load();
                                                } catch (e) {
                                                  if (!context.mounted) return;
                                                  showAppSnack(context, e.toString(), isError: true);
                                                }
                                              },
                                              icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                                            ),
                                        ],
                                      ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),

                    // Tab 3: Admit Cards
                    Column(
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 240,
                              child: DropdownButtonFormField<String?>(
                                initialValue: _filterCardExamId,
                                decoration: const InputDecoration(labelText: 'Filter by Exam', isDense: true),
                                items: [
                                  const DropdownMenuItem<String?>(value: null, child: Text('All Exams')),
                                  ..._exams.map((e) => DropdownMenuItem<String?>(
                                        value: e['id'].toString(),
                                        child: Text('${e['name']}', overflow: TextOverflow.ellipsis),
                                      )),
                                ],
                                onChanged: (v) {
                                  setState(() => _filterCardExamId = v);
                                  _loadAdmitCards(page: 1);
                                },
                              ),
                            ),
                            SizedBox(
                              width: 240,
                              child: TextField(
                                controller: _cardSearchCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Search student / admit card #',
                                  prefixIcon: Icon(Icons.search, size: 18),
                                  isDense: true,
                                ),
                                onSubmitted: (v) {
                                  _cardSearch = v;
                                  _loadAdmitCards(page: 1);
                                },
                              ),
                            ),
                            if (canManageCards)
                              FilledButton.icon(
                                onPressed: () => _generateAdmitCardsDialog(initialBulkMode: false),
                                icon: const Icon(Icons.person_outline, size: 18),
                                label: const Text('Student Admit Card'),
                              ),
                            if (canManageCards)
                              OutlinedButton.icon(
                                onPressed: () => _generateAdmitCardsDialog(initialBulkMode: true),
                                icon: const Icon(Icons.groups_outlined, size: 18),
                                label: const Text('Bulk Admit Cards'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: _admitCards.isEmpty
                              ? const EmptyState(
                                  icon: Icons.badge_outlined,
                                  message: 'No Admit Cards Generated\nUse "Generate Admit Cards" to issue cards with each student\'s exam timetable.',
                                )
                              : ListView.separated(
                                  itemCount: _admitCards.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                                  itemBuilder: (_, i) {
                                    final ac = _admitCards[i];
                                    final isRevoked = ac['status'] == 'revoked';
                                    return Card(
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Wrap(
                                        spacing: 12,
                                        runSpacing: 8,
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${ac['student_name']}  •  ${ac['admit_card_no']}',
                                                style: const TextStyle(fontWeight: FontWeight.w700),
                                              ),
                                              Text(
                                                '${ac['exam_name']}  •  ${ac['program_name'] ?? '-'}'
                                                '${ac['cohort_name'] != null ? ' (${ac['cohort_name']})' : ''}'
                                                '  •  Adm: ${ac['admission_no']}',
                                              ),
                                              Text(
                                                'Seat: ${ac['seat_no'] ?? '-'}  •  Room: ${ac['room_no'] ?? '-'}  •  Subjects: ${ac['slot_count'] ?? 0}  •  Status: ${ac['status']}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: isRevoked ? Theme.of(context).colorScheme.onSurface : null,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Wrap(
                                            spacing: 8,
                                            children: [
                                              FilledButton.tonalIcon(
                                                onPressed: () => _previewAdmitCard(ac['id'].toString()),
                                                icon: const Icon(Icons.visibility_outlined, size: 16),
                                                label: const Text('Preview / PDF'),
                                              ),
                                              if (canManageCards)
                                                OutlinedButton(
                                                  onPressed: () async {
                                                    try {
                                                      await ref.read(apiClientProvider).patch(
                                                        '/exams/admit-cards/${ac['id']}',
                                                        data: {'status': isRevoked ? 'issued' : 'revoked'},
                                                      );
                                                      await _loadAdmitCards();
                                                    } catch (e) {
                                                      if (!context.mounted) return;
                                                      showAppSnack(context, e.toString(), isError: true);
                                                    }
                                                  },
                                                  child: Text(isRevoked ? 'Re-issue' : 'Revoke'),
                                                ),
                                              if (canManageCards)
                                                IconButton(
                                                  tooltip: 'Delete Admit Card',
                                                  onPressed: () async {
                                                    final ok = await confirmDeleteDialog(
                                                      context,
                                                      title: 'Delete Admit Card?',
                                                      message: 'Permanently delete admit card for "${ac['student_name']}"?',
                                                    );
                                                    if (!ok || !context.mounted) return;
                                                    try {
                                                      await ref.read(apiClientProvider).delete('/exams/admit-cards/${ac['id']}');
                                                      await _loadAdmitCards();
                                                      await _load();
                                                    } catch (e) {
                                                      if (!context.mounted) return;
                                                      showAppSnack(context, e.toString(), isError: true);
                                                    }
                                                  },
                                                  icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        PaginationBar(
                          page: _cardPage,
                          totalPages: _cardTotalPages,
                          total: _cardTotal,
                          onPageChanged: (p) => _loadAdmitCards(page: p),
                        ),
                      ],
                    ),

                    // Tab 4: Results & Teacher Marks Entry
                    ExamResultsTab(
                      exams: _exams,
                      programs: _programs,
                      cohorts: _cohorts,
                      subjects: _subjects,
                      initialExamId: _selectedExamId,
                      canPostMarks: user?.canManageExams == true ||
                          user?.canManageAcademics == true ||
                          user?.canManageClasswork == true ||
                          ref.watch(authProvider).teachingScopes.isNotEmpty,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
