import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/date_time_picker_fields.dart';
import '../../../shared/widgets/ui_kit.dart';

class InquiryWorkspace extends ConsumerStatefulWidget {
  final String scope; // 'leads' | 'admissions'
  final String title;
  final String subtitle;
  final List<String> stages;
  final String defaultNewStage;
  final String createButtonLabel;
  final bool allowPromote;
  final bool allowEnroll;
  final bool canEdit;

  const InquiryWorkspace({
    super.key,
    required this.scope,
    required this.title,
    required this.subtitle,
    required this.stages,
    required this.defaultNewStage,
    required this.createButtonLabel,
    required this.allowPromote,
    required this.allowEnroll,
    required this.canEdit,
  });

  @override
  ConsumerState<InquiryWorkspace> createState() => _InquiryWorkspaceState();
}

class _InquiryWorkspaceState extends ConsumerState<InquiryWorkspace> {
  bool _loading = true;
  bool _boardView = false;
  bool _dueOnly = false;
  String? _stageFilter;
  String? _sourceFilter;
  int _page = 1;
  int _total = 0;
  int _totalPages = 1;
  final _searchCtrl = TextEditingController();

  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _cohorts = [];
  List<Map<String, dynamic>> _counselors = [];
  List<Map<String, dynamic>> _feeStructures = [];

  static const _sources = ['walk_in', 'website', 'referral', 'social', 'campaign'];

  @override
  void initState() {
    super.initState();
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
    final user = ref.read(authProvider).user;
    final query = <String, dynamic>{
      'scope': widget.scope,
      'page': nextPage,
      'limit': 100,
      if (_stageFilter != null && !_boardView) 'stage': _stageFilter,
      if (_sourceFilter != null) 'source': _sourceFilter,
      if (_searchCtrl.text.trim().isNotEmpty) 'search': _searchCtrl.text.trim(),
      if (_dueOnly) 'dueOnly': 'true',
    };

    try {
      final futures = <Future<Map<String, dynamic>>>[
        api.get('/admissions/inquiries', query: query),
        api.get('/admissions/summary', query: {'scope': widget.scope}),
        api.get('/academics/programs'),
        api.get('/academics/cohorts'),
        api.get('/admissions/counselors'),
        if (widget.allowEnroll && user?.canViewFees == true) api.get('/fees/structures'),
      ];
      final res = await Future.wait(futures);
      if (mounted) {
        setState(() {
          _items = ((res[0]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _total = (res[0]['total'] as int?) ?? _items.length;
          _totalPages = (res[0]['totalPages'] as int?) ?? 1;
          _summary = res[1];
          _programs = ((res[2]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _cohorts = ((res[3]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _counselors = ((res[4]['items'] as List?) ?? []).cast<Map<String, dynamic>>();
          _feeStructures = res.length > 5
              ? ((res[5]['items'] as List?) ?? []).cast<Map<String, dynamic>>()
              : [];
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

  Future<void> _openFormDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final isAdmission = widget.scope == 'admissions';
    final auth = ref.read(authProvider);
    final vocab = auth.vocab;
    final sessions = auth.sessions;

    final name = TextEditingController(text: existing?['applicant_name']?.toString() ?? '');
    final phone = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final email = TextEditingController(text: existing?['email']?.toString() ?? '');
    final dob = TextEditingController(text: existing?['dob']?.toString() ?? '');
    final bloodGroup = TextEditingController(text: existing?['blood_group']?.toString() ?? '');
    final govId = TextEditingController(text: existing?['gov_id_number']?.toString() ?? '');
    final academicYear = TextEditingController(text: existing?['academic_year']?.toString() ?? '');
    final semester = TextEditingController(text: existing?['semester']?.toString() ?? '');
    final address = TextEditingController(text: existing?['address']?.toString() ?? '');
    final city = TextEditingController(text: existing?['city']?.toString() ?? '');
    final stateCtrl = TextEditingController(text: existing?['state']?.toString() ?? '');
    final postalCode = TextEditingController(text: existing?['postal_code']?.toString() ?? '');
    final prevInst = TextEditingController(text: existing?['previous_institution']?.toString() ?? '');
    final prevScore = TextEditingController(text: existing?['previous_score']?.toString() ?? '');
    final guardian = TextEditingController(text: existing?['guardian_name']?.toString() ?? '');
    final guardianRelation = TextEditingController(
      text: existing?['guardian_relation']?.toString() ?? 'Parent',
    );
    final guardianPhone = TextEditingController(text: existing?['guardian_phone']?.toString() ?? '');
    final guardianEmail = TextEditingController(text: existing?['guardian_email']?.toString() ?? '');
    final joinDate = TextEditingController(text: existing?['expected_joining_date']?.toString() ?? '');
    final followupDate = TextEditingController();
    final notes = TextEditingController(text: existing?['notes']?.toString() ?? '');

    String source = existing?['source']?.toString() ?? 'walk_in';
    String stage = existing?['stage']?.toString() ?? widget.defaultNewStage;
    if (!widget.stages.contains(stage) || stage == 'enrolled') {
      stage = widget.defaultNewStage;
    }
    String gender = existing?['gender']?.toString() ?? 'Male';
    if (!['Male', 'Female', 'Other'].contains(gender)) gender = 'Male';

    String? sessionId = existing?['target_session_id']?.toString() ??
        (sessions.isNotEmpty ? '${sessions.first['id']}' : null);
    if (sessionId != null && !sessions.any((s) => '${s['id']}' == sessionId)) {
      sessionId = sessions.isNotEmpty ? '${sessions.first['id']}' : null;
    }
    String? programId = existing?['target_program_id']?.toString() ??
        (_programs.isNotEmpty ? '${_programs.first['id']}' : null);
    if (programId != null && !_programs.any((p) => '${p['id']}' == programId)) {
      programId = _programs.isNotEmpty ? '${_programs.first['id']}' : null;
    }
    String? cohortId = existing?['target_cohort_id']?.toString() ??
        (_cohorts.isNotEmpty ? '${_cohorts.first['id']}' : null);
    if (cohortId != null && !_cohorts.any((c) => '${c['id']}' == cohortId)) {
      cohortId = _cohorts.isNotEmpty ? '${_cohorts.first['id']}' : null;
    }
    String? counselorId = existing?['assigned_counselor_id']?.toString() ??
        (_counselors.isNotEmpty ? '${_counselors.first['id']}' : null);
    if (counselorId != null && !_counselors.any((c) => '${c['id']}' == counselorId)) {
      counselorId = _counselors.isNotEmpty ? '${_counselors.first['id']}' : null;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final filteredCohorts = programId == null
              ? _cohorts
              : _cohorts.where((c) => '${c['program_id']}' == programId).toList();
          final cohortOptions = filteredCohorts.isNotEmpty ? filteredCohorts : _cohorts;
          final effectiveCohortId =
              cohortOptions.any((c) => '${c['id']}' == cohortId)
                  ? cohortId
                  : (cohortOptions.isNotEmpty ? '${cohortOptions.first['id']}' : null);

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: Text(isEdit ? 'Edit — ${existing['inquiry_no']}' : widget.createButtonLabel),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: isAdmission ? 580 : 500,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Applicant Full Name *')),
                  const SizedBox(height: 10),
                  if (isAdmission) ...[
                    Text('Academic & Target Program', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ResponsiveFormRow(
                      children: [
                        if (sessions.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: sessionId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Academic Session'),
                            items: sessions
                                .map((s) => DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}', overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) => setS(() => sessionId = v),
                          ),
                        DatePickerField(
                          controller: joinDate,
                          labelText: 'Expected Joining Date',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        if (_programs.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: programId,
                            isExpanded: true,
                            decoration: InputDecoration(labelText: 'Target ${vocab.programLabel}'),
                            items: _programs
                                .map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}', overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) => setS(() {
                              programId = v;
                              final matching = _cohorts.where((c) => '${c['program_id']}' == v).toList();
                              if (matching.isNotEmpty) cohortId = '${matching.first['id']}';
                            }),
                          ),
                        if (cohortOptions.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: effectiveCohortId,
                            isExpanded: true,
                            decoration: InputDecoration(labelText: 'Target ${vocab.cohortLabel}'),
                            items: cohortOptions
                                .map((c) => DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}', overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) => setS(() => cohortId = v),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        TextField(
                          controller: academicYear,
                          decoration: const InputDecoration(labelText: 'Year / Class Level', hintText: 'e.g. 1st Year, Class 10'),
                        ),
                        TextField(
                          controller: semester,
                          decoration: const InputDecoration(labelText: 'Semester / Term', hintText: 'e.g. Semester 1, Term 2'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text('Personal & Contact Details', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ResponsiveFormRow(
                      children: [
                        DatePickerField(
                          controller: dob,
                          labelText: 'Date of Birth',
                          firstDate: DateTime(1950),
                          lastDate: DateTime.now(),
                        ),
                        DropdownButtonFormField<String>(
                          initialValue: gender,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Gender'),
                          items: const [
                            DropdownMenuItem(value: 'Male', child: Text('Male')),
                            DropdownMenuItem(value: 'Female', child: Text('Female')),
                            DropdownMenuItem(value: 'Other', child: Text('Other')),
                          ],
                          onChanged: (v) => setS(() => gender = v ?? gender),
                        ),
                        TextField(controller: bloodGroup, decoration: const InputDecoration(labelText: 'Blood Group', hintText: 'O+')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        TextField(controller: phone, decoration: const InputDecoration(labelText: 'Applicant Phone *')),
                        TextField(controller: email, decoration: const InputDecoration(labelText: 'Applicant Email')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(controller: govId, decoration: const InputDecoration(labelText: 'Gov ID / Aadhar No.')),
                    const SizedBox(height: 14),
                    Text('Address Details', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    TextField(controller: address, maxLines: 2, decoration: const InputDecoration(labelText: 'Street / House Address')),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        TextField(controller: city, decoration: const InputDecoration(labelText: 'City')),
                        TextField(controller: stateCtrl, decoration: const InputDecoration(labelText: 'State')),
                        TextField(controller: postalCode, decoration: const InputDecoration(labelText: 'PIN / Postal Code')),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text('Previous Academic Record', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ResponsiveFormRow(
                      flexes: const [2, 1],
                      children: [
                        TextField(controller: prevInst, decoration: const InputDecoration(labelText: 'Previous School / College')),
                        TextField(controller: prevScore, decoration: const InputDecoration(labelText: 'Score / %')),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text('Parent / Guardian Details', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ResponsiveFormRow(
                      flexes: const [2, 1],
                      children: [
                        TextField(controller: guardian, decoration: const InputDecoration(labelText: 'Guardian Name')),
                        TextField(controller: guardianRelation, decoration: const InputDecoration(labelText: 'Relation')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        TextField(controller: guardianPhone, decoration: const InputDecoration(labelText: 'Guardian Phone')),
                        TextField(controller: guardianEmail, decoration: const InputDecoration(labelText: 'Guardian Email')),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text('Application Tracking', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ResponsiveFormRow(
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: source,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Source'),
                          items: _sources
                              .map((s) => DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' ').toUpperCase())))
                              .toList(),
                          onChanged: (v) => setS(() => source = v ?? source),
                        ),
                        DropdownButtonFormField<String>(
                          initialValue: stage,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Stage'),
                          items: widget.stages
                              .where((s) => s != 'enrolled')
                              .map((s) => DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' ').toUpperCase())))
                              .toList(),
                          onChanged: (v) => setS(() => stage = v ?? stage),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        if (_counselors.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: counselorId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Assigned Counselor'),
                            items: _counselors
                                .map((c) => DropdownMenuItem(
                                      value: '${c['id']}',
                                      child: Text('${c['full_name']}', overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setS(() => counselorId = v),
                          ),
                        if (!isEdit)
                          DatePickerField(
                            controller: followupDate,
                            labelText: 'Schedule Follow-Up',
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes')),
                  ] else ...[
                    TextField(controller: guardian, decoration: const InputDecoration(labelText: 'Parent / Guardian Name')),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        TextField(controller: phone, decoration: const InputDecoration(labelText: 'Phone *')),
                        TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        if (_programs.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: programId,
                            isExpanded: true,
                            decoration: InputDecoration(labelText: 'Target ${vocab.programLabel}'),
                            items: _programs
                                .map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}', overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) => setS(() => programId = v),
                          ),
                        DropdownButtonFormField<String>(
                          initialValue: source,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Lead Source'),
                          items: _sources
                              .map((s) => DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' ').toUpperCase())))
                              .toList(),
                          onChanged: (v) => setS(() => source = v ?? source),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: stage,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Stage'),
                          items: widget.stages
                              .where((s) => s != 'enrolled')
                              .map((s) => DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' ').toUpperCase())))
                              .toList(),
                          onChanged: (v) => setS(() => stage = v ?? stage),
                        ),
                        if (_counselors.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: counselorId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Assigned Counselor'),
                            items: _counselors
                                .map((c) => DropdownMenuItem(
                                      value: '${c['id']}',
                                      child: Text('${c['full_name']}', overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setS(() => counselorId = v),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFormRow(
                      children: [
                        DatePickerField(
                          controller: joinDate,
                          labelText: 'Expected Joining Date',
                        ),
                        if (!isEdit)
                          DatePickerField(
                            controller: followupDate,
                            labelText: 'Schedule Follow-Up',
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes')),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (name.text.trim().isEmpty || phone.text.trim().length < 6) {
                    showAppSnack(context, 'Enter valid applicant name and phone', isError: true);
                    return;
                  }
                  final payload = <String, dynamic>{
                    'applicantName': name.text.trim(),
                    'guardianName': guardian.text.trim(),
                    'phone': phone.text.trim(),
                    'email': email.text.trim(),
                    'source': source,
                    'stage': stage,
                    'targetProgramId': ?programId,
                    if (isAdmission) 'targetCohortId': ?effectiveCohortId,
                    if (isAdmission) 'targetSessionId': ?sessionId,
                    if (isAdmission) 'academicYear': academicYear.text.trim(),
                    if (isAdmission) 'semester': semester.text.trim(),
                    if (isAdmission) 'dob': dob.text.trim(),
                    if (isAdmission) 'gender': gender,
                    if (isAdmission) 'bloodGroup': bloodGroup.text.trim(),
                    if (isAdmission) 'govIdNumber': govId.text.trim(),
                    if (isAdmission) 'address': address.text.trim(),
                    if (isAdmission) 'city': city.text.trim(),
                    if (isAdmission) 'state': stateCtrl.text.trim(),
                    if (isAdmission) 'postalCode': postalCode.text.trim(),
                    if (isAdmission) 'previousInstitution': prevInst.text.trim(),
                    if (isAdmission) 'previousScore': prevScore.text.trim(),
                    if (isAdmission) 'guardianRelation': guardianRelation.text.trim(),
                    if (isAdmission) 'guardianPhone': guardianPhone.text.trim(),
                    if (isAdmission) 'guardianEmail': guardianEmail.text.trim(),
                    'assignedCounselorId': ?counselorId,
                    if (joinDate.text.trim().isNotEmpty) 'expectedJoiningDate': joinDate.text.trim(),
                    if (!isEdit && followupDate.text.trim().isNotEmpty) 'initialFollowupDate': followupDate.text.trim(),
                    'notes': notes.text.trim(),
                  };
                  try {
                    final api = ref.read(apiClientProvider);
                    if (isEdit) {
                      await api.patch('/admissions/inquiries/${existing['id']}', data: payload);
                    } else {
                      await api.post('/admissions/inquiries', data: payload);
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _load();
                    if (mounted) showAppSnack(context, isEdit ? 'Updated successfully' : 'Created successfully');
                  } catch (e) {
                    if (mounted) showAppSnack(context, e.toString(), isError: true);
                  }
                },
                child: Text(isEdit ? 'Save Changes' : 'Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _promoteToAdmissions(Map<String, dynamic> lead) async {
    try {
      await ref.read(apiClientProvider).post('/admissions/inquiries/${lead['id']}/promote');
      await _load();
      if (mounted) showAppSnack(context, '${lead['applicant_name']} moved to Admissions!');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _openDetail(Map<String, dynamic> inquiry) async {
    final api = ref.read(apiClientProvider);
    List<Map<String, dynamic>> followups = [];
    try {
      final res = await api.get('/admissions/inquiries/${inquiry['id']}/followups');
      followups = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
    } catch (_) {}
    if (!mounted) return;

    final summaryCtrl = TextEditingController();
    final nextDateCtrl = TextEditingController();
    String channel = 'call';
    String currentStage = '${inquiry['stage']}';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => ResponsiveDialogShell(
          maxWidth: 780,
          maxHeight: 680,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const CircleAvatar(radius: 20, child: Icon(Icons.person_search_outlined)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${inquiry['applicant_name']} (${inquiry['inquiry_no']})',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                              Text(
                                'Phone: ${inquiry['phone']} • Target: ${inquiry['target_program_name'] ?? '-'} • Counselor: ${inquiry['counselor_name'] ?? '-'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    StatusBadge(currentStage),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        Chip(avatar: const Icon(Icons.family_restroom, size: 16), label: Text('Guardian: ${inquiry['guardian_name'] ?? '-'}')),
                        Chip(avatar: const Icon(Icons.email_outlined, size: 16), label: Text('Email: ${inquiry['email'] ?? '-'}')),
                        Chip(avatar: const Icon(Icons.campaign_outlined, size: 16), label: Text('Source: ${inquiry['source']}')),
                        if (inquiry['expected_joining_date'] != null)
                          Chip(avatar: const Icon(Icons.event, size: 16), label: Text('Joining: ${inquiry['expected_joining_date']}')),
                      ],
                    ),
                    if (inquiry['notes'] != null && '${inquiry['notes']}'.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.notes),
                          title: const Text('Notes'),
                          subtitle: Text('${inquiry['notes']}'),
                        ),
                      ),
                    ],
                    if (widget.canEdit && currentStage != 'enrolled') ...[
                      const SizedBox(height: 14),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Log Follow-Up Activity',
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 10),
                              ResponsiveFormRow(
                                minRowWidth: 340,
                                children: [
                                  DropdownButtonFormField<String>(
                                    initialValue: channel,
                                    isExpanded: true,
                                    decoration: const InputDecoration(labelText: 'Channel'),
                                    items: const [
                                      DropdownMenuItem(value: 'call', child: Text('Phone Call')),
                                      DropdownMenuItem(value: 'visit', child: Text('Campus Visit')),
                                      DropdownMenuItem(value: 'whatsapp', child: Text('WhatsApp')),
                                      DropdownMenuItem(value: 'email', child: Text('Email')),
                                    ],
                                    onChanged: (v) => setS(() => channel = v ?? channel),
                                  ),
                                  DatePickerField(
                                    controller: nextDateCtrl,
                                    labelText: 'Next Follow-Up Date',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: summaryCtrl,
                                maxLines: 2,
                                decoration: const InputDecoration(labelText: 'Call / Visit Outcome Summary *'),
                              ),
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton.icon(
                                  onPressed: () async {
                                    if (summaryCtrl.text.trim().length < 2) {
                                      showAppSnack(context, 'Enter follow-up notes', isError: true);
                                      return;
                                    }
                                    try {
                                      await api.post('/admissions/inquiries/${inquiry['id']}/followups', data: {
                                        'channel': channel,
                                        'summary': summaryCtrl.text.trim(),
                                        if (nextDateCtrl.text.trim().isNotEmpty) 'nextFollowupAt': nextDateCtrl.text.trim(),
                                      });
                                      final updatedRes = await api.get('/admissions/inquiries/${inquiry['id']}/followups');
                                      summaryCtrl.clear();
                                      nextDateCtrl.clear();
                                      setS(() {
                                        followups = ((updatedRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
                                        if (currentStage == 'new') currentStage = 'contacted';
                                      });
                                      await _load();
                                    } catch (e) {
                                      if (mounted) showAppSnack(context, e.toString(), isError: true);
                                    }
                                  },
                                  icon: const Icon(Icons.add_comment_outlined, size: 17),
                                  label: const Text('Save Follow-Up'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text('Follow-Up Timeline (${followups.length})',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    if (followups.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('No follow-ups logged yet.'))
                    else
                      ...followups.map((f) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const Icon(Icons.history),
                              title: Text('${f['channel'].toString().toUpperCase()} — ${f['summary']}'),
                              subtitle: Text(
                                'By ${f['counselor_name'] ?? 'Staff'} • ${f['created_at'].toString().split('T').first}'
                                '${f['next_followup_at'] != null ? ' • Next: ${f['next_followup_at']}' : ''}',
                              ),
                            ),
                          )),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 8,
                    spacing: 8,
                    children: [
                      if (widget.canEdit && currentStage != 'enrolled')
                        TextButton.icon(
                          onPressed: () async {
                            await api.delete('/admissions/inquiries/${inquiry['id']}');
                            if (ctx.mounted) Navigator.pop(ctx);
                            await _load();
                          },
                          icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurface),
                          label: Text('Delete', style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
                        )
                      else
                        const SizedBox.shrink(),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (widget.canEdit && currentStage != 'enrolled')
                            OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openFormDialog(existing: inquiry);
                              },
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              label: const Text('Edit'),
                            ),
                          if (widget.allowPromote && widget.canEdit && currentStage != 'lost')
                            FilledButton.icon(
                              onPressed: () async {
                                Navigator.pop(ctx);
                                await _promoteToAdmissions(inquiry);
                              },
                              icon: const Icon(Icons.arrow_forward),
                              label: const Text('Send to Admissions'),
                            ),
                          if (widget.allowEnroll &&
                              ref.read(authProvider).user?.canConvertAdmissions == true &&
                              currentStage != 'enrolled' &&
                              currentStage != 'lost')
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _convertDialog(inquiry);
                              },
                              icon: const Icon(Icons.how_to_reg),
                              label: const Text('Convert & Enroll'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _convertDialog(Map<String, dynamic> inquiry) async {
    if (_cohorts.isEmpty) {
      showAppSnack(context, 'Create a Section/Semester cohort first in Academics', isError: true);
      return;
    }
    String selectedCohort = inquiry['target_cohort_id']?.toString() ?? '${_cohorts.first['id']}';
    if (!_cohorts.any((c) => '${c['id']}' == selectedCohort)) {
      selectedCohort = '${_cohorts.first['id']}';
    }
    String? feeStructureId;
    final rollCtrl = TextEditingController();
    final addressCtrl = TextEditingController(text: inquiry['address']?.toString() ?? '');
    final cityCtrl = TextEditingController(text: inquiry['city']?.toString() ?? '');
    String gender = inquiry['gender']?.toString() ?? 'Male';
    if (!['Male', 'Female', 'Other'].contains(gender)) gender = 'Male';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: Text('Enroll ${inquiry['applicant_name']}'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedCohort,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: 'Assign ${ref.read(authProvider).vocab.cohortLabel} *'),
                  items: _cohorts
                      .map((c) => DropdownMenuItem(
                            value: '${c['id']}',
                            child: Text('${c['program_name']} • ${c['name']}', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) => setS(() => selectedCohort = v ?? selectedCohort),
                ),
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  minRowWidth: 320,
                  children: [
                    TextField(controller: rollCtrl, decoration: const InputDecoration(labelText: 'Roll No. (optional)')),
                    DropdownButtonFormField<String>(
                      initialValue: gender,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Gender'),
                      items: const [
                        DropdownMenuItem(value: 'Male', child: Text('Male')),
                        DropdownMenuItem(value: 'Female', child: Text('Female')),
                        DropdownMenuItem(value: 'Other', child: Text('Other')),
                      ],
                      onChanged: (v) => setS(() => gender = v ?? gender),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: addressCtrl, decoration: const InputDecoration(labelText: 'Address (optional)')),
                const SizedBox(height: 10),
                TextField(controller: cityCtrl, decoration: const InputDecoration(labelText: 'City (optional)')),
                if (_feeStructures.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: feeStructureId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Auto-Generate Initial Fee Invoice (optional)'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Do not generate invoice now')),
                      ..._feeStructures.map((f) => DropdownMenuItem<String?>(
                            value: '${f['id']}',
                            child: Text('${f['name']} (${formatCurrency(f['total_amount'] as num?)})', overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) => setS(() => feeStructureId = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  final res = await ref.read(apiClientProvider).post('/admissions/inquiries/${inquiry['id']}/convert', data: {
                    'cohortId': selectedCohort,
                    'gender': gender,
                    if (rollCtrl.text.trim().isNotEmpty) 'rollNo': rollCtrl.text.trim(),
                    if (addressCtrl.text.trim().isNotEmpty) 'address': addressCtrl.text.trim(),
                    if (cityCtrl.text.trim().isNotEmpty) 'city': cityCtrl.text.trim(),
                    'feeStructureId': ?feeStructureId,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) {
                    final hasInv = res['invoice'] != null;
                    showAppSnack(
                      context,
                      hasInv ? 'Enrolled student & generated initial fee invoice!' : 'Applicant enrolled as student!',
                    );
                  }
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Convert & Enroll'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> inq, {bool compact = false}) {
    final stage = '${inq['stage']}';
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(inq),
        child: Padding(
          padding: EdgeInsets.all(compact ? 12 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('${inq['applicant_name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  ),
                  if (!compact) StatusBadge(stage),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${inq['inquiry_no']} • ${inq['phone']} • ${inq['target_program_name'] ?? 'Program TBD'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${inq['source']}'.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(fontSize: 10)),
                  ),
                  Text('Follow-ups: ${inq['followup_count'] ?? 0}', style: Theme.of(context).textTheme.labelSmall),
                  if (inq['next_followup_at'] != null)
                    Text('Next: ${inq['next_followup_at']}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF15803D))),
                ],
              ),
              if (inq['last_followup_summary'] != null) ...[
                const SizedBox(height: 6),
                Text('Last: ${inq['last_followup_summary']}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              ],
              if ((widget.canEdit ||
                      (widget.allowPromote && ref.read(authProvider).user?.canPromoteLeads == true) ||
                      (widget.allowEnroll && ref.read(authProvider).user?.canConvertAdmissions == true)) &&
                  stage != 'enrolled') ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (widget.canEdit)
                        PopupMenuButton<String>(
                          tooltip: 'Move Stage',
                          onSelected: (newStage) async {
                            try {
                              await ref.read(apiClientProvider).patch('/admissions/inquiries/${inq['id']}', data: {'stage': newStage});
                              await _load();
                            } catch (e) {
                              if (mounted) showAppSnack(context, e.toString(), isError: true);
                            }
                          },
                          itemBuilder: (_) => widget.stages
                              .where((s) => s != 'enrolled')
                              .map((s) => PopupMenuItem(value: s, child: Text('Move to ${s.replaceAll('_', ' ')}')))
                              .toList(),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [Icon(Icons.swap_horiz, size: 16), SizedBox(width: 4), Text('Stage', style: TextStyle(fontSize: 12))],
                            ),
                          ),
                        ),
                      if (widget.allowPromote &&
                          ref.read(authProvider).user?.canPromoteLeads == true &&
                          stage != 'lost')
                        FilledButton.tonal(
                          onPressed: () => _promoteToAdmissions(inq),
                          style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                          child: const Text('To Admissions'),
                        ),
                      if (widget.allowEnroll &&
                          ref.read(authProvider).user?.canConvertAdmissions == true &&
                          stage != 'lost')
                        FilledButton.tonal(
                          onPressed: () => _convertDialog(inq),
                          style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                          child: const Text('Enroll'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(authProvider.select((s) => s.activeOrg?.id), (prev, next) {
      if (prev != next) _load(page: 1);
    });
    final total = (_summary['total'] as num?) ?? _items.length;
    final enrolled = (_summary['enrolled'] as num?) ?? 0;
    final approved = (_summary['approved'] as num?) ?? 0;
    final convRate = (_summary['conversionRate'] as num?) ?? 0;
    final dueFollowups = (_summary['dueFollowups'] as num?) ?? 0;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final boardHeight = math.max(360.0, viewportHeight - 280.0);

    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  title: widget.title,
                  subtitle: widget.subtitle,
                  actions: [
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, icon: Icon(Icons.view_list, size: 17), label: Text('List')),
                        ButtonSegment(value: true, icon: Icon(Icons.view_kanban_outlined, size: 17), label: Text('Pipeline')),
                      ],
                      selected: {_boardView},
                      onSelectionChanged: (v) {
                        setState(() => _boardView = v.first);
                        _load();
                      },
                    ),
                    if (widget.canEdit)
                      FilledButton.icon(
                        onPressed: () => _openFormDialog(),
                        icon: const Icon(Icons.add),
                        label: Text(widget.createButtonLabel),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    Chip(
                      avatar: const Icon(Icons.groups_outlined, size: 17),
                      label: Text(widget.scope == 'leads' ? 'Total Leads: $total' : 'Total Applications: $total'),
                    ),
                    if (widget.scope == 'admissions') ...[
                      Chip(avatar: const Icon(Icons.verified_outlined, size: 17), label: Text('Approved: $approved')),
                      Chip(avatar: const Icon(Icons.how_to_reg_outlined, size: 17), label: Text('Enrolled: $enrolled ($convRate%)')),
                    ],
                    ActionChip(
                      avatar: Icon(Icons.notifications_active_outlined, size: 17, color: _dueOnly ? Colors.white : const Color(0xFF15803D)),
                      backgroundColor: _dueOnly ? const Color(0xFF15803D) : null,
                      label: Text('Follow-Ups Due: $dueFollowups', style: TextStyle(color: _dueOnly ? Colors.white : null)),
                      onPressed: () {
                        setState(() => _dueOnly = !_dueOnly);
                        _load();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (_, constraints) {
                    final w = constraints.maxWidth;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 260, isSearch: true),
                          child: TextField(
                            controller: _searchCtrl,
                            onSubmitted: (_) => _load(),
                            decoration: InputDecoration(
                              hintText: 'Search applicant, phone, ID...',
                              suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search)),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: AppResponsive.filterFieldWidth(w, preferred: 185),
                          child: DropdownButtonFormField<String?>(
                            initialValue: _sourceFilter,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Source'),
                            items: [
                              const DropdownMenuItem<String?>(value: null, child: Text('All Sources')),
                              ..._sources.map((s) => DropdownMenuItem<String?>(value: s, child: Text(s.replaceAll('_', ' ').toUpperCase()))),
                            ],
                            onChanged: (v) {
                              setState(() => _sourceFilter = v);
                              _load();
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (!_boardView) ...[
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: const Text('ALL'),
                          selected: _stageFilter == null,
                          onSelected: (_) {
                            setState(() => _stageFilter = null);
                            _load();
                          },
                        ),
                        const SizedBox(width: 8),
                        ...widget.stages.map((s) => Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: FilterChip(
                                label: Text(s.replaceAll('_', ' ').toUpperCase()),
                                selected: _stageFilter == s,
                                onSelected: (_) {
                                  setState(() => _stageFilter = s);
                                  _load();
                                },
                              ),
                            )),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ),
          ),
          if (_loading)
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
          else if (_boardView)
            SliverToBoxAdapter(
              child: LayoutBuilder(
                builder: (_, constraints) {
                  final colWidth = math.min(310.0, math.max(250.0, constraints.maxWidth * 0.84));
                  return SizedBox(
                    height: boardHeight,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: widget.stages.map((stage) {
                        final colItems = _items.where((i) => i['stage'] == stage).toList();
                        return Container(
                          width: colWidth,
                          margin: const EdgeInsets.only(right: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  StatusBadge(stage),
                                  Text('${colItems.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Expanded(
                                child: colItems.isEmpty
                                    ? const Center(child: Text('No items', style: TextStyle(fontSize: 12)))
                                    : ListView.separated(
                                        itemCount: colItems.length,
                                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                                        itemBuilder: (_, idx) => _buildCard(colItems[idx], compact: true),
                                      ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  );
                },
              ),
            )
          else if (_items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: widget.scope == 'leads' ? Icons.phone_in_talk_outlined : Icons.how_to_reg_outlined,
                message: widget.scope == 'leads' ? 'No leads found.' : 'No admission applications found.',
              ),
            )
          else ...[
            SliverList.separated(
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => _buildCard(_items[i]),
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
        ],
      ),
    );
  }
}
