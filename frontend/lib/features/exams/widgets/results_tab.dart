import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/pdf_generators.dart';
import '../../../shared/widgets/ui_kit.dart';

class ExamResultsTab extends ConsumerStatefulWidget {
  final List<Map<String, dynamic>> exams;
  final List<Map<String, dynamic>> programs;
  final List<Map<String, dynamic>> cohorts;
  final List<Map<String, dynamic>> subjects;
  final String? initialExamId;
  final bool canPostMarks;

  const ExamResultsTab({
    super.key,
    required this.exams,
    required this.programs,
    required this.cohorts,
    required this.subjects,
    this.initialExamId,
    required this.canPostMarks,
  });

  @override
  ConsumerState<ExamResultsTab> createState() => _ExamResultsTabState();
}

class _ExamResultsTabState extends ConsumerState<ExamResultsTab> {
  int _mode = 0; // 0 = Results Overview, 1 = Post / Edit Marks
  String? _examId;
  String? _cohortId;
  String? _subjectId;
  bool _loading = false;
  bool _saving = false;
  String? _bannerMsg;
  bool _bannerIsError = false;

  final _maxMarksCtrl = TextEditingController(text: '100');
  final _passMarksCtrl = TextEditingController(text: '33');
  final _searchCtrl = TextEditingController();

  List<Map<String, dynamic>> _allMarks = [];
  List<Map<String, dynamic>> _students = [];
  final Map<String, TextEditingController> _markCtrls = {};
  final Map<String, TextEditingController> _remarkCtrls = {};
  final Map<String, bool> _absentFlags = {};
  final Map<String, String?> _rowErrors = {};

  @override
  void initState() {
    super.initState();
    _examId = widget.initialExamId ?? (widget.exams.isNotEmpty ? '${widget.exams.first['id']}' : null);
    if (_examId != null) {
      Future.microtask(_loadExamData);
    }
  }

  @override
  void didUpdateWidget(covariant ExamResultsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialExamId != null && widget.initialExamId != oldWidget.initialExamId && widget.initialExamId != _examId) {
      setState(() => _examId = widget.initialExamId);
      _loadExamData();
    } else if (_examId == null && widget.exams.isNotEmpty) {
      _examId = '${widget.exams.first['id']}';
      _loadExamData();
    }
  }

  @override
  void dispose() {
    _maxMarksCtrl.dispose();
    _passMarksCtrl.dispose();
    _searchCtrl.dispose();
    for (final c in _markCtrls.values) {
      c.dispose();
    }
    for (final c in _remarkCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? get _selectedExam {
    for (final e in widget.exams) {
      if ('${e['id']}' == _examId) return e;
    }
    return null;
  }

  List<Map<String, dynamic>> get _filteredCohorts {
    final progId = _selectedExam?['program_id']?.toString();
    if (progId == null) return const [];
    return widget.cohorts.where((c) => '${c['program_id']}' == progId).toList();
  }

  List<Map<String, dynamic>> get _filteredSubjects {
    final progId = _selectedExam?['program_id']?.toString();
    if (progId == null) return widget.subjects;
    final matched = widget.subjects.where((s) => '${s['program_id']}' == progId).toList();
    return matched.isEmpty ? widget.subjects : matched;
  }

  Future<void> _loadExamData() async {
    final exam = _selectedExam;
    if (exam == null) return;
    setState(() {
      _loading = true;
      _bannerMsg = null;
    });
    final api = ref.read(apiClientProvider);
    try {
      final progId = '${exam['program_id']}';
      final effectiveCohort = _cohortId ?? exam['cohort_id']?.toString();
      final res = await Future.wait([
        api.get('/exams/$_examId/marks', query: {
          if (effectiveCohort != null) 'cohortId': effectiveCohort,
        }),
        api.get('/students', query: {
          'programId': progId,
          if (effectiveCohort != null) 'cohortId': effectiveCohort,
          'limit': 200,
        }),
      ]);

      final marks = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
      final students = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();

      String? nextSubject = _subjectId;
      final subs = _filteredSubjects;
      if (nextSubject == null || !subs.any((s) => '${s['id']}' == nextSubject)) {
        nextSubject = subs.isNotEmpty ? '${subs.first['id']}' : null;
      }

      if (!mounted) return;
      setState(() {
        _allMarks = marks;
        _students = students;
        _subjectId = nextSubject;
        _loading = false;
      });
      _hydrateEntryControllers();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _bannerMsg = e.toString().replaceFirst(RegExp(r'^(ApiException|Exception):\s*'), '');
          _bannerIsError = true;
        });
      }
    }
  }

  void _hydrateEntryControllers() {
    for (final c in _markCtrls.values) {
      c.dispose();
    }
    for (final c in _remarkCtrls.values) {
      c.dispose();
    }
    _markCtrls.clear();
    _remarkCtrls.clear();
    _absentFlags.clear();
    _rowErrors.clear();

    final subId = _subjectId;
    if (subId == null) return;

    double? detectedMax;
    double? detectedPass;
    for (final s in _students) {
      final sid = '${s['id']}';
      Map<String, dynamic>? existing;
      for (final m in _allMarks) {
        if ('${m['student_id']}' == sid && '${m['subject_id']}' == subId) {
          existing = m;
          break;
        }
      }
      final absent = (existing?['is_absent'] ?? 0) == 1;
      final obt = existing?['marks_obtained'];
      if (existing != null) {
        detectedMax ??= (existing['max_marks'] as num?)?.toDouble();
        detectedPass ??= (existing['passing_marks'] as num?)?.toDouble();
      }
      _markCtrls[sid] = TextEditingController(
        text: absent || obt == null ? '' : (obt is num && obt % 1 == 0 ? '${obt.toInt()}' : '$obt'),
      );
      _remarkCtrls[sid] = TextEditingController(text: existing?['remarks']?.toString() ?? '');
      _absentFlags[sid] = absent;
    }
    if (detectedMax != null) {
      _maxMarksCtrl.text = detectedMax % 1 == 0 ? '${detectedMax.toInt()}' : '$detectedMax';
    }
    if (detectedPass != null) {
      _passMarksCtrl.text = detectedPass % 1 == 0 ? '${detectedPass.toInt()}' : '$detectedPass';
    }
  }

  String _computeGrade(double obt, double maxM, bool isAbsent) {
    if (isAbsent) return 'AB';
    final pct = maxM > 0 ? (obt / maxM) * 100 : 0;
    if (pct >= 90) return 'A+';
    if (pct >= 80) return 'A';
    if (pct >= 70) return 'B+';
    if (pct >= 60) return 'B';
    if (pct >= 50) return 'C';
    if (pct >= 33) return 'D';
    return 'F';
  }

  String? _validateMarkText(String sid, String text, double maxM) {
    if (_absentFlags[sid] == true) return null;
    if (text.trim().isEmpty) return null;
    final val = double.tryParse(text.trim());
    if (val == null) return 'Invalid number';
    if (val < 0) return 'Must be ≥ 0';
    if (val > maxM) return 'Max $maxM';
    return null;
  }

  Future<void> _saveMarks(String status) async {
    if (_examId == null || _subjectId == null) return;
    final maxM = double.tryParse(_maxMarksCtrl.text.trim());
    final passM = double.tryParse(_passMarksCtrl.text.trim());
    if (maxM == null || maxM <= 0) {
      setState(() {
        _bannerMsg = 'Enter a valid Max Marks value greater than 0.';
        _bannerIsError = true;
      });
      return;
    }
    if (passM == null || passM < 0 || passM > maxM) {
      setState(() {
        _bannerMsg = 'Passing Marks must be between 0 and Max Marks ($maxM).';
        _bannerIsError = true;
      });
      return;
    }

    final entries = <Map<String, dynamic>>[];
    bool hasInvalid = false;
    for (final s in _students) {
      final sid = '${s['id']}';
      final absent = _absentFlags[sid] == true;
      final txt = _markCtrls[sid]?.text.trim() ?? '';
      final err = _validateMarkText(sid, txt, maxM);
      _rowErrors[sid] = err;
      if (err != null) {
        hasInvalid = true;
        continue;
      }
      if (!absent && txt.isEmpty) continue;
      final numVal = absent ? null : double.parse(txt);
      entries.add({
        'studentId': sid,
        'subjectId': _subjectId,
        'marksObtained': numVal,
        'maxMarks': maxM,
        'passingMarks': passM,
        'isAbsent': absent,
        'grade': _computeGrade(numVal ?? 0, maxM, absent),
        'remarks': _remarkCtrls[sid]?.text.trim() ?? '',
        'status': status,
      });
    }

    if (hasInvalid) {
      setState(() {
        _bannerMsg = 'Fix highlighted invalid marks before saving.';
        _bannerIsError = true;
      });
      return;
    }
    if (entries.isEmpty) {
      setState(() {
        _bannerMsg = 'Enter marks for at least one student (or mark Absent).';
        _bannerIsError = true;
      });
      return;
    }

    setState(() {
      _saving = true;
      _bannerMsg = null;
    });
    try {
      await ref.read(apiClientProvider).post('/exams/$_examId/marks', data: {
        'status': status,
        'entries': entries,
      });
      await _loadExamData();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _bannerMsg = status == 'published'
            ? 'Published marks for ${entries.length} student(s)!'
            : 'Saved draft marks for ${entries.length} student(s).';
        _bannerIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _bannerMsg = e.toString().replaceFirst(RegExp(r'^(ApiException|Exception):\s*'), '');
        _bannerIsError = true;
      });
    }
  }

  Future<void> _openReportCardPdf(String studentId, List<Map<String, dynamic>> studentMarks) async {
    final auth = ref.read(authProvider);
    final org = auth.activeOrg;
    final exam = _selectedExam;
    if (org == null || exam == null) return;
    Map<String, dynamic> stu = {};
    for (final s in _students) {
      if ('${s['id']}' == studentId) {
        stu = s;
        break;
      }
    }
    final first = studentMarks.isNotEmpty ? studentMarks.first : <String, dynamic>{};
    stu = {
      'first_name': stu['first_name'] ?? first['first_name'] ?? 'Student',
      'last_name': stu['last_name'] ?? first['last_name'] ?? '',
      'admission_no': stu['admission_no'] ?? first['admission_no'] ?? '-',
      'program_name': exam['program_name'] ?? '-',
      'cohort_name': stu['cohort_name'] ?? first['cohort_name'] ?? '-',
    };
    double totalObt = 0;
    double totalMax = 0;
    bool fail = false;
    for (final m in studentMarks) {
      final mm = (m['max_marks'] as num?)?.toDouble() ?? 100;
      final pm = (m['passing_marks'] as num?)?.toDouble() ?? 33;
      final ab = (m['is_absent'] ?? 0) == 1;
      final mo = ab ? 0.0 : ((m['marks_obtained'] as num?)?.toDouble() ?? 0);
      totalObt += mo;
      totalMax += mm;
      if (ab || mo < pm) fail = true;
    }
    final pct = totalMax > 0 ? (totalObt / totalMax) * 100 : 0.0;
    await PdfGenerators.printReportCard(
      brand: PdfBrandingHeader(
        institutionName: org.name,
        crmTitle: org.crmTitle,
        address: org.address,
        phone: org.phone,
        affiliationBoard: org.affiliationBoard,
        receiptFooter: org.receiptFooter,
        showVendorBranding: auth.shouldShowVendorFooter,
        poweredByText: auth.vendor.poweredByText,
      ),
      report: {
        'exam': exam,
        'student': stu,
        'subjects': studentMarks,
        'summary': {
          'totalObtained': totalObt.toStringAsFixed(totalObt % 1 == 0 ? 0 : 1),
          'totalMax': totalMax.toStringAsFixed(0),
          'percentage': pct.toStringAsFixed(1),
          'result': fail ? 'FAIL' : 'PASS',
        },
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (widget.exams.isEmpty) {
      return const EmptyState(
        icon: Icons.assessment_outlined,
        message: 'No exams created yet. Create an exam first to post marks or view results.',
      );
    }

    final maxM = double.tryParse(_maxMarksCtrl.text.trim()) ?? 100.0;
    final cohortOptions = _filteredCohorts;
    final subjectOptions = _filteredSubjects;

    // Group marks by student for Overview
    final q = _searchCtrl.text.trim().toLowerCase();
    final marksByStudent = <String, List<Map<String, dynamic>>>{};
    for (final m in _allMarks) {
      final name = '${m['first_name'] ?? ''} ${m['last_name'] ?? ''} ${m['admission_no'] ?? ''}'.toLowerCase();
      if (q.isNotEmpty && !name.contains(q)) continue;
      marksByStudent.putIfAbsent('${m['student_id']}', () => []).add(m);
    }

    int passCount = 0;
    double pctSum = 0;
    double highestPct = 0;
    int draftCount = 0;
    for (final rows in marksByStudent.values) {
      double obt = 0;
      double tot = 0;
      bool fail = false;
      for (final r in rows) {
        if ((r['status']?.toString() ?? 'published') == 'draft') draftCount++;
        final rm = (r['max_marks'] as num?)?.toDouble() ?? 100;
        final rp = (r['passing_marks'] as num?)?.toDouble() ?? 33;
        final ab = (r['is_absent'] ?? 0) == 1;
        final ro = ab ? 0.0 : ((r['marks_obtained'] as num?)?.toDouble() ?? 0);
        obt += ro;
        tot += rm;
        if (ab || ro < rp) fail = true;
      }
      final pct = tot > 0 ? (obt / tot) * 100 : 0.0;
      pctSum += pct;
      if (pct > highestPct) highestPct = pct;
      if (!fail) passCount++;
    }
    final gradedStudents = marksByStudent.length;
    final avgPct = gradedStudents > 0 ? pctSum / gradedStudents : 0.0;
    final passPct = gradedStudents > 0 ? (passCount / gradedStudents) * 100 : 0.0;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Mode Switcher + Selectors Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedButton<int>(
                      segments: [
                        const ButtonSegment(value: 0, icon: Icon(Icons.analytics_outlined, size: 16), label: Text('Results Overview')),
                        if (widget.canPostMarks)
                          const ButtonSegment(value: 1, icon: Icon(Icons.edit_note_outlined, size: 16), label: Text('Post / Edit Marks')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (s) => setState(() {
                        _mode = s.first;
                        _bannerMsg = null;
                      }),
                    ),
                    SizedBox(
                      width: 240,
                      child: DropdownButtonFormField<String?>(
                        initialValue: widget.exams.any((e) => '${e['id']}' == _examId) ? _examId : null,
                        isExpanded: true,
                        isDense: true,
                        decoration: const InputDecoration(labelText: 'Exam *'),
                        items: widget.exams
                            .map((e) => DropdownMenuItem<String?>(
                                  value: '${e['id']}',
                                  child: Text('${e['name']} • ${e['program_name'] ?? ''}', overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) {
                          setState(() {
                            _examId = v;
                            _cohortId = null;
                            _subjectId = null;
                          });
                          _loadExamData();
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
                          decoration: const InputDecoration(labelText: 'Section'),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('All Sections')),
                            ...cohortOptions.map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                          ],
                          onChanged: (v) {
                            setState(() => _cohortId = v);
                            _loadExamData();
                          },
                        ),
                      ),
                    if (_mode == 1)
                      SizedBox(
                        width: 200,
                        child: DropdownButtonFormField<String?>(
                          initialValue: subjectOptions.any((s) => '${s['id']}' == _subjectId) ? _subjectId : null,
                          isExpanded: true,
                          isDense: true,
                          decoration: const InputDecoration(labelText: 'Subject *'),
                          items: subjectOptions
                              .map((s) => DropdownMenuItem<String?>(
                                    value: '${s['id']}',
                                    child: Text('${s['name']}', overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            setState(() => _subjectId = v);
                            _hydrateEntryControllers();
                            setState(() {});
                          },
                        ),
                      ),
                    if (_mode == 0)
                      SizedBox(
                        width: 200,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: 'Search student...',
                            prefixIcon: Icon(Icons.search, size: 18),
                            isDense: true,
                          ),
                        ),
                      ),
                  ],
                ),
                if (_mode == 1) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 115,
                        child: TextField(
                          controller: _maxMarksCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Max Marks', isDense: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      SizedBox(
                        width: 115,
                        child: TextField(
                          controller: _passMarksCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Pass Marks', isDense: true),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : () => _saveMarks('draft'),
                        icon: const Icon(Icons.save_outlined, size: 17),
                        label: const Text('Save Draft'),
                      ),
                      FilledButton.icon(
                        onPressed: _saving ? null : () => _saveMarks('published'),
                        icon: _saving
                            ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.publish_outlined, size: 17),
                        label: Text(_saving ? 'Saving...' : 'Publish Results'),
                      ),
                    ],
                  ),
                ],
                if (_bannerMsg != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: (_bannerIsError ? const Color(0xFFDC2626) : const Color(0xFF16A34A)).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _bannerMsg!,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: _bannerIsError ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        if (_loading)
          const Center(child: Padding(padding: EdgeInsets.all(36), child: CircularProgressIndicator()))
        else if (_mode == 0) ...[
          // Overview KPIs
          ResponsiveKpiGrid(
            minTileWidth: 155,
            maxColumns: 4,
            children: [
              KpiCard(title: 'Students Graded', value: '$gradedStudents', icon: Icons.people_outline),
              KpiCard(title: 'Class Average', value: '${avgPct.toStringAsFixed(1)}%', icon: Icons.trending_up_outlined),
              KpiCard(title: 'Pass Rate', value: '${passPct.toStringAsFixed(0)}%', icon: Icons.check_circle_outline, color: const Color(0xFF16A34A)),
              KpiCard(
                title: draftCount > 0 ? 'Highest / Drafts' : 'Highest Score',
                value: draftCount > 0 ? '${highestPct.toStringAsFixed(0)}% / $draftCount' : '${highestPct.toStringAsFixed(1)}%',
                icon: Icons.emoji_events_outlined,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (marksByStudent.isEmpty)
            const EmptyState(icon: Icons.assignment_late_outlined, message: 'No marks posted for this exam yet.')
          else
            ...marksByStudent.entries.map((entry) {
              final rows = entry.value;
              final first = rows.first;
              double totObt = 0;
              double totMax = 0;
              bool fail = false;
              bool hasDraft = false;
              for (final r in rows) {
                if ((r['status']?.toString() ?? 'published') == 'draft') hasDraft = true;
                final rm = (r['max_marks'] as num?)?.toDouble() ?? 100;
                final rp = (r['passing_marks'] as num?)?.toDouble() ?? 33;
                final ab = (r['is_absent'] ?? 0) == 1;
                final ro = ab ? 0.0 : ((r['marks_obtained'] as num?)?.toDouble() ?? 0);
                totObt += ro;
                totMax += rm;
                if (ab || ro < rp) fail = true;
              }
              final pct = totMax > 0 ? (totObt / totMax) * 100 : 0.0;
              final grade = _computeGrade(totObt, totMax, false);
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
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
                              Text(
                                '${first['first_name'] ?? ''} ${first['last_name'] ?? ''} (${first['admission_no'] ?? '-'})',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                              ),
                              Text(
                                'Total: ${totObt.toStringAsFixed(totObt % 1 == 0 ? 0 : 1)} / ${totMax.toStringAsFixed(0)}  •  ${pct.toStringAsFixed(1)}%  •  Grade $grade',
                                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (hasDraft) const StatusBadge('draft'),
                              StatusBadge(fail ? 'fail' : 'pass'),
                              OutlinedButton.icon(
                                onPressed: () => _openReportCardPdf(entry.key, rows),
                                icon: const Icon(Icons.open_in_new, size: 15),
                                label: const Text('Result PDF'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: rows.map((r) {
                          final ab = (r['is_absent'] ?? 0) == 1;
                          final mo = r['marks_obtained'];
                          return Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${r['subject_name']}: ${ab ? 'AB' : '$mo/${r['max_marks']}'} (${r['grade'] ?? '-'})',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ] else ...[
          // Streamlined Marks Entry Table
          if (_students.isEmpty)
            const EmptyState(icon: Icons.people_outline, message: 'No students found for this exam/section.')
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Enter Marks (${_students.length} students • Max: ${maxM.toStringAsFixed(0)})',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 10),
                    ..._students.map((s) {
                      final sid = '${s['id']}';
                      final absent = _absentFlags[sid] == true;
                      final ctrl = _markCtrls.putIfAbsent(sid, () => TextEditingController());
                      final remCtrl = _remarkCtrls.putIfAbsent(sid, () => TextEditingController());
                      final parsed = double.tryParse(ctrl.text.trim());
                      final liveErr = _validateMarkText(sid, ctrl.text, maxM);
                      final grade = absent
                          ? 'AB'
                          : (parsed != null && liveErr == null ? _computeGrade(parsed, maxM, false) : '-');
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          border: Border(top: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.4))),
                        ),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 210,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${s['first_name']} ${s['last_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text('Roll: ${s['roll_no'] ?? s['admission_no']}', style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 115,
                              child: TextField(
                                controller: ctrl,
                                enabled: !absent && !_saving,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText: 'Marks / ${maxM.toStringAsFixed(0)}',
                                  errorText: liveErr ?? _rowErrors[sid],
                                  isDense: true,
                                ),
                                onChanged: (_) => setState(() => _rowErrors.remove(sid)),
                              ),
                            ),
                            SizedBox(
                              width: 165,
                              child: TextField(
                                controller: remCtrl,
                                enabled: !_saving,
                                decoration: const InputDecoration(labelText: 'Remarks (optional)', isDense: true),
                              ),
                            ),
                            FilterChip(
                              selected: absent,
                              label: const Text('Absent'),
                              onSelected: _saving
                                  ? null
                                  : (v) => setState(() {
                                        _absentFlags[sid] = v;
                                        if (v) ctrl.clear();
                                        _rowErrors.remove(sid);
                                      }),
                            ),
                            SizedBox(
                              width: 52,
                              child: Center(
                                child: Text(
                                  grade,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                ),
                              ),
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
      ],
    );
  }
}
