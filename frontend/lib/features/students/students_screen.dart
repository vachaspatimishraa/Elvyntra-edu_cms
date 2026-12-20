import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/active_scope_provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/ui_kit.dart';
import 'widgets/student_dialogs.dart';
import 'widgets/student_promotion_and_logins.dart';

class StudentsScreen extends ConsumerStatefulWidget {
  const StudentsScreen({super.key});

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _cohorts = [];
  String? _filterProgramId;
  String? _filterCohortId;
  int _page = 1;
  int _total = 0;
  int _totalPages = 1;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final activeScope = ref.read(activeTeachingScopeProvider);
    if (activeScope != null) {
      _filterProgramId = activeScope.programId;
      _filterCohortId = activeScope.cohortId;
    }
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    final nextPage = page ?? _page;
    setState(() {
      _page = nextPage;
      _loading = true;
    });
    final api = ref.read(apiClientProvider);
    try {
      final query = <String, dynamic>{
        'page': nextPage,
        'limit': 100,
        if (_searchCtrl.text.trim().isNotEmpty) 'search': _searchCtrl.text.trim(),
        'programId': ?_filterProgramId,
        'cohortId': ?_filterCohortId,
      };
      final res = await Future.wait([
        api.get('/students', query: query),
        api.get('/academics/programs'),
        api.get('/academics/cohorts'),
      ]);
      if (mounted) {
        setState(() {
          _students = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _total = (res[0]['total'] as int?) ?? _students.length;
          _totalPages = (res[0]['totalPages'] as int?) ?? 1;
          _programs = ((res[1]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _cohorts = ((res[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load(page: 1);
    });
    ref.listen(activeTeachingScopeProvider, (prev, next) {
      if (prev?.id != next?.id) {
        setState(() {
          _filterProgramId = next?.programId;
          _filterCohortId = next?.cohortId;
        });
        _load(page: 1);
      }
    });
    final auth = ref.watch(authProvider);
    final canManage = auth.user?.canManageStudents == true;
    final cohortFilterOptions = _filterProgramId == null
        ? _cohorts
        : _cohorts.where((c) => '${c['program_id']}' == _filterProgramId).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  title: 'Students & Documents',
                  subtitle: 'Manage student records, addresses, guardians, uploaded documents, fee ledgers & academic progress',
                  actions: [
                    if (canManage) ...[
                      OutlinedButton.icon(
                        onPressed: () => StudentBulkTools.openPromoteStudentsDialog(
                          context: context,
                          ref: ref,
                          programs: _programs,
                          cohorts: _cohorts,
                          onChanged: _load,
                        ),
                        icon: const Icon(Icons.upgrade_outlined, size: 18),
                        label: const Text('Promote Students'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => StudentBulkTools.openGenerateStudentLoginsDialog(
                          context: context,
                          ref: ref,
                          programs: _programs,
                          onChanged: _load,
                        ),
                        icon: const Icon(Icons.vpn_key_outlined, size: 18),
                        label: const Text('Student Logins'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => StudentBulkTools.openImportCsvDialog(
                          context: context,
                          ref: ref,
                          programs: _programs,
                          cohorts: _cohorts,
                          onChanged: _load,
                        ),
                        icon: const Icon(Icons.upload_file_outlined, size: 18),
                        label: const Text('Import CSV'),
                      ),
                      FilledButton.icon(
                        onPressed: () => StudentDialogs.openStudentFormDialog(
                          context: context,
                          ref: ref,
                          programs: _programs,
                          cohorts: _cohorts,
                          onChanged: _load,
                        ),
                        icon: const Icon(Icons.person_add),
                        label: const Text('Add Student'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (_, constraints) {
                    final w = constraints.maxWidth;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_programs.isNotEmpty)
                          SizedBox(
                            width: AppResponsive.filterFieldWidth(w, preferred: 190),
                            child: DropdownButtonFormField<String?>(
                              initialValue: _filterProgramId,
                              isExpanded: true,
                              isDense: true,
                              decoration: InputDecoration(labelText: auth.vocab.programLabel),
                              items: [
                                const DropdownMenuItem<String?>(value: null, child: Text('All')),
                                ..._programs.map((p) => DropdownMenuItem<String?>(
                                      value: '${p['id']}',
                                      child: Text('${p['name']}', overflow: TextOverflow.ellipsis),
                                    )),
                              ],
                                onChanged: (v) {
                                  setState(() {
                                    _filterProgramId = v;
                                    if (v != null &&
                                        _filterCohortId != null &&
                                        !_cohorts.any((c) => '${c['id']}' == _filterCohortId && '${c['program_id']}' == v)) {
                                      _filterCohortId = null;
                                    }
                                  });
                                  _load(page: 1);
                                },
                              ),
                            ),
                          if (cohortFilterOptions.isNotEmpty)
                            SizedBox(
                              width: AppResponsive.filterFieldWidth(w, preferred: 190),
                              child: DropdownButtonFormField<String?>(
                                initialValue: cohortFilterOptions.any((c) => '${c['id']}' == _filterCohortId) ? _filterCohortId : null,
                                isExpanded: true,
                                isDense: true,
                                decoration: InputDecoration(labelText: auth.vocab.cohortLabel),
                                items: [
                                  const DropdownMenuItem<String?>(value: null, child: Text('All')),
                                  ...cohortFilterOptions.map((c) => DropdownMenuItem<String?>(
                                        value: '${c['id']}',
                                        child: Text('${c['name']}', overflow: TextOverflow.ellipsis),
                                      )),
                                ],
                                onChanged: (v) {
                                  setState(() => _filterCohortId = v);
                                  _load(page: 1);
                                },
                              ),
                            ),
                          SizedBox(
                            width: AppResponsive.filterFieldWidth(w, preferred: 260, isSearch: true),
                            child: TextField(
                              controller: _searchCtrl,
                              onSubmitted: (_) => _load(page: 1),
                              decoration: InputDecoration(
                                hintText: 'Search name, ID, phone...',
                                suffixIcon: IconButton(onPressed: () => _load(page: 1), icon: const Icon(Icons.search)),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_students.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(icon: Icons.people_outline, message: 'No students found.'),
            )
          else
            SliverList.separated(
              itemCount: _students.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final s = _students[i];
                final balance = (s['pending_fee_balance'] as num?) ?? 0;
                return ResponsiveEntityCard(
                  onTap: () => StudentDialogs.openStudentDetail(
                    context: context,
                    ref: ref,
                    studentId: '${s['id']}',
                    programs: _programs,
                    cohorts: _cohorts,
                    onChanged: _load,
                  ),
                  leading: CircleAvatar(child: Text(safeInitial(s['first_name'], fallback: 'S'))),
                  title: Text('${s['first_name']} ${s['last_name']} (${s['admission_no']})'),
                  subtitle: Text(
                    '${s['program_name'] ?? '-'} • ${s['cohort_name'] ?? '-'}'
                    '${s['academic_year'] != null && s['academic_year'].toString().isNotEmpty ? ' • ${s['academic_year']}' : ''}'
                    '${s['semester'] != null && s['semester'].toString().isNotEmpty ? ' • ${s['semester']}' : ''}'
                    '${s['total_docs_count'] != null ? ' • Docs: ${s['verified_docs_count']}/${s['total_docs_count']} verified' : ''}'
                    '${s['city'] != null && s['city'].toString().isNotEmpty ? ' • ${s['city']}' : ''}',
                  ),
                  trailingWidgets: [
                    if (balance > 0)
                      Text('Due ${formatCurrency(balance)}',
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w700)),
                    StatusBadge('${s['status']}'),
                    if (canManage) ...[
                      IconButton(
                        tooltip: 'View Profile & Documents',
                        icon: const Icon(Icons.folder_outlined, size: 19),
                        onPressed: () => StudentDialogs.openStudentDetail(
                          context: context,
                          ref: ref,
                          studentId: '${s['id']}',
                          programs: _programs,
                          cohorts: _cohorts,
                          onChanged: _load,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Edit Student Details',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => StudentDialogs.openStudentFormDialog(
                          context: context,
                          ref: ref,
                          programs: _programs,
                          cohorts: _cohorts,
                          existing: s,
                          onChanged: _load,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete Student',
                        icon: Icon(Icons.delete_outline, size: 19, color: Theme.of(context).colorScheme.onSurface),
                        onPressed: () => StudentDialogs.confirmAndDeleteStudent(
                          context: context,
                          ref: ref,
                          student: s,
                          onChanged: _load,
                        ),
                      ),
                    ],
                    const Icon(Icons.chevron_right),
                  ],
                );
              },
            ),
          if (!_loading && _totalPages > 1)
            SliverToBoxAdapter(
              child: PaginationBar(
                page: _page,
                totalPages: _totalPages,
                total: _total,
                onPageChanged: (p) => _load(page: p),
              ),
            ),
        ],
      ),
    );
  }
}
