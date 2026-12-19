import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/ui_kit.dart';
import '../students/widgets/student_dialogs.dart';
import 'widgets/calendar_and_classwork_tabs.dart';

class AcademicsScreen extends ConsumerStatefulWidget {
  const AcademicsScreen({super.key});

  @override
  ConsumerState<AcademicsScreen> createState() => _AcademicsScreenState();
}

class _AcademicsScreenState extends ConsumerState<AcademicsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _cohorts = [];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _teachers = [];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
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
        api.get('/employees', query: {'employeeType': 'teaching', 'limit': 500}),
      ]);
      if (mounted) {
        setState(() {
          _programs = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _cohorts = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _subjects = ((res[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _teachers = ((res[3]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  Future<void> _addProgramDialog() async {
    final vocab = ref.read(authProvider).vocab;
    final name = TextEditingController();
    final code = TextEditingController();
    final duration = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: Text('Add ${vocab.programLabel}'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: name, decoration: InputDecoration(labelText: '${vocab.programLabel} Name')),
              const SizedBox(height: 10),
              TextField(controller: code, decoration: const InputDecoration(labelText: 'Code (Optional, e.g., PCM / BCA)')),
              const SizedBox(height: 10),
              TextField(controller: duration, decoration: const InputDecoration(labelText: 'Duration Label')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(apiClientProvider).post('/academics/programs', data: {
                  'name': name.text.trim(),
                  if (code.text.trim().isNotEmpty) 'code': code.text.trim(),
                  'programKind': vocab.isCollege ? 'college_course' : 'school_class',
                  'durationLabel': duration.text.trim(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
                if (mounted) showAppSnack(context, '${vocab.programLabel} created');
              } catch (e) {
                if (mounted) showAppSnack(context, e.toString(), isError: true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _addCohortDialog() async {
    final auth = ref.read(authProvider);
    final sessionId = auth.activeSessionId;
    if (_programs.isEmpty || sessionId == null) {
      showAppSnack(context, 'Create a ${auth.vocab.programLabel} first', isError: true);
      return;
    }
    String selectedProgram = _programs.first['id'].toString();
    final name = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text('Add ${auth.vocab.cohortLabel}'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedProgram,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: auth.vocab.programLabel),
                  items: _programs
                      .map((p) => DropdownMenuItem(
                            value: '${p['id']}',
                            child: Text(formatProgramLabel(p['name'], p['code']), overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) => setS(() => selectedProgram = v ?? selectedProgram),
                ),
                const SizedBox(height: 10),
                TextField(controller: name, decoration: InputDecoration(labelText: '${auth.vocab.cohortLabel} Name')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).post('/academics/cohorts', data: {
                    'programId': selectedProgram,
                    'sessionId': sessionId,
                    'name': name.text.trim(),
                    'cohortKind': auth.vocab.isCollege ? 'semester_batch' : 'section',
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, '${auth.vocab.cohortLabel} created');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addSubjectDialog() async {
    final auth = ref.read(authProvider);
    if (_programs.isEmpty) {
      showAppSnack(context, 'Create a ${auth.vocab.programLabel} first', isError: true);
      return;
    }

    String selectedProgram = '${_programs.first['id']}';
    String? selectedCohort;
    String subjectType = 'core';
    String? teacherId = _teachers.isNotEmpty ? '${_teachers.first['id']}' : null;
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final yearCtrl = TextEditingController();
    final creditsCtrl = TextEditingController(text: '3');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final progCohorts = _cohorts.where((c) => '${c['program_id']}' == selectedProgram).toList();
          if (selectedCohort != null && !progCohorts.any((c) => '${c['id']}' == selectedCohort)) {
            selectedCohort = null;
          }
          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('Add Subject (Class / Section / Year Wise)'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedProgram,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: '${auth.vocab.programLabel} *'),
                    items: _programs
                        .map((p) => DropdownMenuItem(
                              value: '${p['id']}',
                              child: Text('${p['name']} (${p['code']})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) => setS(() {
                      selectedProgram = v ?? selectedProgram;
                      selectedCohort = null;
                    }),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: selectedCohort,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: '${auth.vocab.cohortLabel} (Optional)'),
                    items: [
                      DropdownMenuItem<String?>(value: null, child: Text('All ${auth.vocab.cohortsPlural}')),
                      ...progCohorts.map(
                        (c) => DropdownMenuItem<String?>(
                          value: '${c['id']}',
                          child: Text('${c['name']}', overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (v) => setS(() => selectedCohort = v),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: yearCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Academic Year (Optional)',
                      hintText: 'e.g. 1st Year, 2nd Year, 2026-27',
                    ),
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    minRowWidth: 320,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(labelText: 'Subject Name *'),
                      ),
                      TextField(
                        controller: codeCtrl,
                        decoration: const InputDecoration(labelText: 'Subject Code *', hintText: 'e.g. CS301'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    minRowWidth: 320,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: subjectType,
                        decoration: const InputDecoration(labelText: 'Subject Type'),
                        items: const [
                          DropdownMenuItem(value: 'core', child: Text('Core')),
                          DropdownMenuItem(value: 'elective', child: Text('Elective')),
                          DropdownMenuItem(value: 'lab', child: Text('Lab / Practical')),
                        ],
                        onChanged: (v) => setS(() => subjectType = v ?? subjectType),
                      ),
                      TextField(
                        controller: creditsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Credits'),
                      ),
                    ],
                  ),
                  if (_teachers.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      initialValue: teacherId,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: '${auth.vocab.teacherLabel} (Optional)'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('Unassigned')),
                        ..._teachers.map(
                          (t) => DropdownMenuItem<String?>(
                            value: '${t['id']}',
                            child: Text('${t['first_name']} ${t['last_name']}', overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                      onChanged: (v) => setS(() => teacherId = v),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty || codeCtrl.text.trim().isEmpty) {
                    showAppSnack(context, 'Subject name and code are required', isError: true);
                    return;
                  }
                  try {
                    await ref.read(apiClientProvider).post('/academics/subjects', data: {
                      'programId': selectedProgram,
                      'cohortId': ?selectedCohort,
                      if (yearCtrl.text.trim().isNotEmpty) 'academicYear': yearCtrl.text.trim(),
                      'name': nameCtrl.text.trim(),
                      'code': codeCtrl.text.trim(),
                      'credits': int.tryParse(creditsCtrl.text.trim()) ?? 3,
                      'subjectType': subjectType,
                      'teacherId': ?teacherId,
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _load();
                    if (mounted) showAppSnack(context, 'Subject added');
                  } catch (e) {
                    if (mounted) showAppSnack(context, e.toString(), isError: true);
                  }
                },
                child: const Text('Save Subject'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    codeCtrl.dispose();
    yearCtrl.dispose();
    creditsCtrl.dispose();
  }

  Future<void> _showStudentsDialog({required String title, String? programId, String? cohortId}) async {
    bool loading = true;
    List<Map<String, dynamic>> students = [];
    String? error;
    final filterCtrl = TextEditingController();

    Future<void> fetchStudents(StateSetter setS) async {
      try {
        final query = <String, dynamic>{
          'programId': ?programId,
          'cohortId': ?cohortId,
        };
        final res = await ref.read(apiClientProvider).get('/students', query: query);
        students = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        loading = false;
      } catch (e) {
        error = e.toString();
        loading = false;
      }
      if (mounted) setS(() {});
    }

    bool started = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          if (!started) {
            started = true;
            fetchStudents(setS);
          }
          final user = ref.watch(authProvider).user;
          final canViewStudents = user?.canViewStudents == true;
          final canManageStudents = user?.canManageStudents == true;

          final q = filterCtrl.text.trim().toLowerCase();
          final visible = q.isEmpty
              ? students
              : students.where((s) {
                  final full = canViewStudents
                      ? '${s['first_name']} ${s['last_name']} ${s['admission_no']} ${s['roll_no'] ?? ''} ${s['phone'] ?? ''}'.toLowerCase()
                      : '${s['first_name']} ${s['last_name']}'.toLowerCase();
                  return full.contains(q);
                }).toList();

          return ResponsiveDialogShell(
            maxWidth: 740,
            maxHeight: 620,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.people_outline),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            Text(loading ? 'Loading enrolled students...' : '${students.length} student(s) enrolled',
                                style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: TextField(
                    controller: filterCtrl,
                    onChanged: (_) => setS(() {}),
                    decoration: InputDecoration(
                      hintText: canViewStudents
                          ? 'Filter by name, admission no., roll no., phone...'
                          : 'Filter by student name...',
                      prefixIcon: const Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : error != null
                          ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(error!)))
                          : visible.isEmpty
                              ? const EmptyState(icon: Icons.people_outline, message: 'No students enrolled here yet.')
                              : ListView.separated(
                                  padding: const EdgeInsets.all(14),
                                  itemCount: visible.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                                  itemBuilder: (_, i) {
                                    final s = visible[i];
                                    final fullName = '${s['first_name']} ${s['last_name']}'.trim();
                                    if (!canViewStudents) {
                                      return Card(
                                        child: ListTile(
                                          leading: CircleAvatar(child: Text(safeInitial(s['first_name'], fallback: 'S'))),
                                          title: Text(fullName),
                                        ),
                                      );
                                    }
                                    final details = [
                                      if (s['cohort_name'] != null && s['cohort_name'].toString().isNotEmpty) '${s['cohort_name']}',
                                      if (s['academic_year'] != null && s['academic_year'].toString().isNotEmpty) '${s['academic_year']}',
                                      if (s['semester'] != null && s['semester'].toString().isNotEmpty) '${s['semester']}',
                                      if (s['roll_no'] != null && s['roll_no'].toString().isNotEmpty) 'Roll: ${s['roll_no']}',
                                      if (s['phone'] != null && s['phone'].toString().isNotEmpty) '${s['phone']}',
                                    ].join(' • ');
                                    return ResponsiveEntityCard(
                                      onTap: () => StudentDialogs.openStudentDetail(
                                        context: context,
                                        ref: ref,
                                        studentId: '${s['id']}',
                                        programs: _programs,
                                        cohorts: _cohorts,
                                        onChanged: () {
                                          fetchStudents(setS);
                                          _load();
                                        },
                                      ),
                                      leading: CircleAvatar(child: Text(safeInitial(s['first_name'], fallback: 'S'))),
                                      title: Text('$fullName (${s['admission_no']})'),
                                      subtitle: Text(details.isEmpty ? 'No extra details' : details),
                                      trailingWidgets: [
                                        StatusBadge('${s['status']}'),
                                        if (canManageStudents) ...[
                                          IconButton(
                                            tooltip: 'Edit Student Details',
                                            icon: const Icon(Icons.edit_outlined, size: 19),
                                            onPressed: () => StudentDialogs.openStudentFormDialog(
                                              context: context,
                                              ref: ref,
                                              programs: _programs,
                                              cohorts: _cohorts,
                                              existing: s,
                                              onChanged: () {
                                                fetchStudents(setS);
                                                _load();
                                              },
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Delete Student',
                                            icon: Icon(Icons.delete_outline, size: 19, color: Theme.of(context).colorScheme.onSurface),
                                            onPressed: () => StudentDialogs.confirmAndDeleteStudent(
                                              context: context,
                                              ref: ref,
                                              student: s,
                                              onChanged: () {
                                                fetchStudents(setS);
                                                _load();
                                              },
                                            ),
                                          ),
                                        ],
                                        const Icon(Icons.chevron_right),
                                      ],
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
    filterCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load();
    });
    final auth = ref.watch(authProvider);
    if (auth.activeOrg == null) {
      return const EmptyState(
        icon: Icons.school_outlined,
        message: 'Create or select an organization first before configuring classes, subjects, or timetables.',
      );
    }
    final canEdit = auth.user?.canManageAcademics == true;

    return NestedScrollView(
      headerSliverBuilder: (_, _) => [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: 'Academics',
                subtitle: '${auth.vocab.programsPlural}, ${auth.vocab.cohortsPlural} & subjects',
                actions: [
                  if (canEdit)
                    OutlinedButton.icon(
                      onPressed: _addProgramDialog,
                      icon: const Icon(Icons.add),
                      label: Text('New ${auth.vocab.programLabel}'),
                    ),
                  if (canEdit)
                    OutlinedButton.icon(
                      onPressed: _addCohortDialog,
                      icon: const Icon(Icons.add),
                      label: Text('New ${auth.vocab.cohortLabel}'),
                    ),
                  if (canEdit)
                    OutlinedButton.icon(
                      onPressed: _addSubjectDialog,
                      icon: const Icon(Icons.menu_book_outlined),
                      label: const Text('New Subject'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: auth.vocab.programsPlural),
                  Tab(text: auth.vocab.cohortsPlural),
                  const Tab(text: 'Subjects'),
                  const Tab(text: 'Academic Calendar'),
                  const Tab(text: 'Homework, Notes & Results'),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabs,
              children: [
                ListView.separated(
                  itemCount: _programs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final p = _programs[i];
                    final label = formatProgramLabel(p['name'], p['code']);
                    final canManage = auth.user?.canManageAcademics == true;
                    return ResponsiveEntityCard(
                      onTap: () => _showStudentsDialog(
                        title: '$label — Enrolled Students',
                        programId: '${p['id']}',
                      ),
                      leading: const Icon(Icons.class_outlined),
                      title: Text(label),
                      subtitle: Text(
                        '${p['duration_label'] ?? ''} • Branch: ${p['branch_name'] ?? 'All'} • '
                        'Students: ${p['student_count'] ?? 0}',
                      ),
                      trailingWidgets: [
                        StatusBadge('${p['program_kind']}'),
                        if (canManage)
                          IconButton(
                            tooltip: 'Delete ${auth.vocab.programLabel}',
                            icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                            onPressed: () async {
                              final ok = await confirmDeleteDialog(
                                context,
                                title: 'Delete ${auth.vocab.programLabel}?',
                                message: 'Permanently delete "$label"?',
                              );
                              if (!ok || !context.mounted) return;
                              try {
                                await ref.read(apiClientProvider).delete('/academics/programs/${p['id']}');
                                await _load();
                                if (context.mounted) showAppSnack(context, '${auth.vocab.programLabel} deleted');
                              } catch (e) {
                                if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                              }
                            },
                          ),
                        const Icon(Icons.chevron_right),
                      ],
                    );
                  },
                ),
                ListView.separated(
                  itemCount: _cohorts.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final c = _cohorts[i];
                    final canManage = auth.user?.canManageAcademics == true;
                    return ResponsiveEntityCard(
                      onTap: () => _showStudentsDialog(
                        title: '${c['program_name']} — ${c['name']} — Enrolled Students',
                        cohortId: '${c['id']}',
                      ),
                      leading: const Icon(Icons.groups_outlined),
                      title: Text('${c['program_name']} — ${c['name']}'),
                      subtitle: Text(
                        'Session: ${c['session_name']} • Capacity: ${c['capacity']} • '
                        'Students: ${c['student_count'] ?? 0} • Lead: ${c['class_teacher_name'] ?? 'Unassigned'}',
                      ),
                      trailingWidgets: [
                        StatusBadge('${c['cohort_kind']}'),
                        if (canManage)
                          IconButton(
                            tooltip: 'Delete ${auth.vocab.cohortLabel}',
                            icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                            onPressed: () async {
                              final ok = await confirmDeleteDialog(
                                context,
                                title: 'Delete ${auth.vocab.cohortLabel}?',
                                message: 'Permanently delete "${c['program_name']} — ${c['name']}"?',
                              );
                              if (!ok || !context.mounted) return;
                              try {
                                await ref.read(apiClientProvider).delete('/academics/cohorts/${c['id']}');
                                await _load();
                                if (context.mounted) showAppSnack(context, '${auth.vocab.cohortLabel} deleted');
                              } catch (e) {
                                if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                              }
                            },
                          ),
                        const Icon(Icons.chevron_right),
                      ],
                    );
                  },
                ),
                ListView.separated(
                  itemCount: _subjects.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final s = _subjects[i];
                    final cohortPart = s['cohort_name'] != null ? ' • ${s['cohort_name']}' : '';
                    final yearPart = s['academic_year'] != null ? ' • ${s['academic_year']}' : '';
                    final canManage = auth.user?.canManageAcademics == true;
                    return ResponsiveEntityCard(
                      leading: const Icon(Icons.menu_book_outlined),
                      title: Text('${s['name']} (${s['code']})'),
                      subtitle: Text('${s['program_name']}$cohortPart$yearPart • ${auth.vocab.teacherLabel}: ${s['teacher_name'] ?? '-'} • Credits: ${s['credits']}'),
                      trailingWidgets: [
                        StatusBadge('${s['subject_type']}'),
                        if (canManage)
                          IconButton(
                            tooltip: 'Delete Subject',
                            icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                            onPressed: () async {
                              final ok = await confirmDeleteDialog(
                                context,
                                title: 'Delete Subject?',
                                message: 'Permanently delete "${s['name']} (${s['code']})"?',
                              );
                              if (!ok || !context.mounted) return;
                              try {
                                await ref.read(apiClientProvider).delete('/academics/subjects/${s['id']}');
                                await _load();
                                if (context.mounted) showAppSnack(context, 'Subject deleted');
                              } catch (e) {
                                if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                              }
                            },
                          ),
                      ],
                    );
                  },
                ),
                AcademicCalendarTab(programs: _programs, cohorts: _cohorts),
                ClassworkNotesTab(
                  programs: _programs,
                  cohorts: _cohorts,
                  subjects: _subjects,
                ),
              ],
            ),
    );
  }
}
