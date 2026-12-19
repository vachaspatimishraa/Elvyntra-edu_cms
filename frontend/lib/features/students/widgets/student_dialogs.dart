import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/date_time_picker_fields.dart';
import '../../../shared/widgets/document_manager_widget.dart';
import '../../../shared/widgets/ui_kit.dart';

class StudentDialogs {
  StudentDialogs._();

  static Future<bool> openStudentFormDialog({
    required BuildContext context,
    required WidgetRef ref,
    required List<Map<String, dynamic>> programs,
    required List<Map<String, dynamic>> cohorts,
    Map<String, dynamic>? existing,
    VoidCallback? onChanged,
  }) async {
    final isEdit = existing != null;
    final auth = ref.read(authProvider);
    final vocab = auth.vocab;
    final sessions = auth.sessions;

    final first = TextEditingController(text: existing?['first_name']?.toString() ?? '');
    final last = TextEditingController(text: existing?['last_name']?.toString() ?? '');
    final admissionNo = TextEditingController(text: existing?['admission_no']?.toString() ?? '');
    final admissionDate = TextEditingController(
      text: existing?['admission_date']?.toString() ?? DateTime.now().toIso8601String().substring(0, 10),
    );
    final rollNo = TextEditingController(text: existing?['roll_no']?.toString() ?? '');
    final academicYear = TextEditingController(text: existing?['academic_year']?.toString() ?? '');
    final semester = TextEditingController(text: existing?['semester']?.toString() ?? '');
    final dob = TextEditingController(text: existing?['dob']?.toString() ?? '');
    final bloodGroup = TextEditingController(text: existing?['blood_group']?.toString() ?? '');
    final govId = TextEditingController(text: existing?['gov_id_number']?.toString() ?? '');
    final phone = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final email = TextEditingController(text: existing?['email']?.toString() ?? '');
    final address = TextEditingController(text: existing?['address']?.toString() ?? '');
    final city = TextEditingController(text: existing?['city']?.toString() ?? '');
    final stateCtrl = TextEditingController(text: existing?['state']?.toString() ?? '');
    final postalCode = TextEditingController(text: existing?['postal_code']?.toString() ?? '');
    final prevInst = TextEditingController(text: existing?['previous_institution']?.toString() ?? '');
    final prevScore = TextEditingController(text: existing?['previous_score']?.toString() ?? '');
    final guardianName = TextEditingController();
    final guardianRelation = TextEditingController(text: 'Parent');
    final guardianPhone = TextEditingController();
    final guardianEmail = TextEditingController();

    String? sessionId = existing?['session_id']?.toString() ??
        (sessions.isNotEmpty ? '${sessions.first['id']}' : null);
    if (sessionId != null && !sessions.any((s) => '${s['id']}' == sessionId)) {
      sessionId = sessions.isNotEmpty ? '${sessions.first['id']}' : null;
    }

    String? cohortId = existing?['cohort_id']?.toString() ??
        (cohorts.isNotEmpty ? '${cohorts.first['id']}' : null);
    if (cohortId != null && !cohorts.any((c) => '${c['id']}' == cohortId)) {
      cohortId = cohorts.isNotEmpty ? '${cohorts.first['id']}' : null;
    }

    String? programId = existing?['program_id']?.toString() ??
        cohorts.where((c) => '${c['id']}' == cohortId).firstOrNull?['program_id']?.toString() ??
        (programs.isNotEmpty ? '${programs.first['id']}' : null);
    if (programId != null && !programs.any((p) => '${p['id']}' == programId)) {
      programId = programs.isNotEmpty ? '${programs.first['id']}' : null;
    }

    String gender = existing?['gender']?.toString() ?? 'Male';
    if (!['Male', 'Female', 'Other'].contains(gender)) gender = 'Male';
    String status = existing?['status']?.toString() ?? 'active';

    bool saved = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final filteredCohorts = programId == null
              ? cohorts
              : cohorts.where((c) => '${c['program_id']}' == programId).toList();
          final cohortOptions = filteredCohorts.isNotEmpty ? filteredCohorts : cohorts;
          final effectiveCohortId =
              cohortOptions.any((c) => '${c['id']}' == cohortId)
                  ? cohortId
                  : (cohortOptions.isNotEmpty ? '${cohortOptions.first['id']}' : null);

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: Text(isEdit ? 'Edit Student Details' : 'Admit New Student'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 580,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ResponsiveFormRow(
                    children: [
                      TextField(controller: first, decoration: const InputDecoration(labelText: 'First Name *')),
                      TextField(controller: last, decoration: const InputDecoration(labelText: 'Last Name *')),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Academic & Enrollment Details', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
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
                        controller: admissionDate,
                        labelText: 'Admission Date',
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    children: [
                      if (programs.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue: programId,
                          isExpanded: true,
                          decoration: InputDecoration(labelText: vocab.programLabel),
                          items: programs
                              .map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}', overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (v) => setS(() {
                            programId = v;
                            final matching = cohorts.where((c) => '${c['program_id']}' == v).toList();
                            if (matching.isNotEmpty) {
                              cohortId = '${matching.first['id']}';
                            }
                          }),
                        ),
                      if (cohortOptions.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue: effectiveCohortId,
                          isExpanded: true,
                          decoration: InputDecoration(labelText: vocab.cohortLabel),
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
                        decoration: const InputDecoration(
                          labelText: 'Year / Class Level',
                          hintText: 'e.g. 1st Year, Class 10',
                        ),
                      ),
                      TextField(
                        controller: semester,
                        decoration: const InputDecoration(
                          labelText: 'Semester / Term',
                          hintText: 'e.g. Semester 1, Term 2',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    children: [
                      TextField(
                        controller: admissionNo,
                        decoration: const InputDecoration(
                          labelText: 'Admission No. / Student ID',
                          hintText: 'Leave blank to auto-generate (e.g. lps20260001)',
                        ),
                      ),
                      TextField(controller: rollNo, decoration: const InputDecoration(labelText: 'Roll No.')),
                    ],
                  ),
                  const SizedBox(height: 10),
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
                      TextField(
                        controller: bloodGroup,
                        decoration: const InputDecoration(labelText: 'Blood Group', hintText: 'O+'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    children: [
                      TextField(controller: phone, decoration: const InputDecoration(labelText: 'Student Phone')),
                      TextField(controller: email, decoration: const InputDecoration(labelText: 'Student Email')),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    children: [
                      TextField(controller: govId, decoration: const InputDecoration(labelText: 'Gov ID / Aadhar No.')),
                      if (isEdit)
                        DropdownButtonFormField<String>(
                          initialValue: status,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Status'),
                          items: const [
                            DropdownMenuItem(value: 'active', child: Text('Active')),
                            DropdownMenuItem(value: 'alumni', child: Text('Alumni')),
                            DropdownMenuItem(value: 'transferred', child: Text('Transferred')),
                            DropdownMenuItem(value: 'suspended', child: Text('Suspended')),
                          ],
                          onChanged: (v) => setS(() => status = v ?? status),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Address Details', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: address,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Street / House Address'),
                  ),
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
                  if (!isEdit) ...[
                    const SizedBox(height: 14),
                    Text('Primary Parent / Guardian', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ResponsiveFormRow(
                      flexes: const [2, 1],
                      children: [
                        TextField(controller: guardianName, decoration: const InputDecoration(labelText: 'Guardian Name')),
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
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (first.text.trim().isEmpty || last.text.trim().isEmpty) {
                    showAppSnack(context, 'First and Last Name are required', isError: true);
                    return;
                  }
                  final selectedCohort = cohortOptions.where((c) => '${c['id']}' == effectiveCohortId).firstOrNull;
                  final payload = <String, dynamic>{
                    'firstName': first.text.trim(),
                    'lastName': last.text.trim(),
                    if (admissionNo.text.trim().isNotEmpty) 'admissionNo': admissionNo.text.trim(),
                    if (admissionDate.text.trim().isNotEmpty) 'admissionDate': admissionDate.text.trim(),
                    'rollNo': rollNo.text.trim(),
                    'academicYear': academicYear.text.trim(),
                    'semester': semester.text.trim(),
                    'dob': dob.text.trim(),
                    'gender': gender,
                    'bloodGroup': bloodGroup.text.trim(),
                    'govIdNumber': govId.text.trim(),
                    'phone': phone.text.trim(),
                    'email': email.text.trim(),
                    'address': address.text.trim(),
                    'city': city.text.trim(),
                    'state': stateCtrl.text.trim(),
                    'postalCode': postalCode.text.trim(),
                    'previousInstitution': prevInst.text.trim(),
                    'previousScore': prevScore.text.trim(),
                    if (isEdit) 'status': status,
                    if (sessionId != null)
                      'sessionId': sessionId
                    else if (selectedCohort != null)
                      'sessionId': selectedCohort['session_id'],
                    if (programId != null)
                      'programId': programId
                    else if (selectedCohort != null)
                      'programId': selectedCohort['program_id'],
                    if (selectedCohort != null) 'cohortId': selectedCohort['id'],
                    if (!isEdit && guardianName.text.trim().isNotEmpty) 'guardianName': guardianName.text.trim(),
                    if (!isEdit && guardianRelation.text.trim().isNotEmpty) 'guardianRelation': guardianRelation.text.trim(),
                    if (!isEdit && guardianPhone.text.trim().isNotEmpty) 'guardianPhone': guardianPhone.text.trim(),
                    if (!isEdit && guardianEmail.text.trim().isNotEmpty) 'guardianEmail': guardianEmail.text.trim(),
                  };
                  try {
                    final api = ref.read(apiClientProvider);
                    if (isEdit) {
                      await api.patch('/students/${existing['id']}', data: payload);
                    } else {
                      await api.post('/students', data: payload);
                    }
                    saved = true;
                    if (ctx.mounted) Navigator.pop(ctx);
                    onChanged?.call();
                    if (context.mounted) {
                      showAppSnack(context, isEdit ? 'Student details updated' : 'Student admitted successfully');
                    }
                  } catch (e) {
                    if (context.mounted) showAppSnack(context, e.toString(), isError: true);
                  }
                },
                child: Text(isEdit ? 'Save Changes' : 'Admit Student'),
              ),
            ],
          );
        },
      ),
    );
    return saved;
  }

  static Future<void> _addGuardianDialog(BuildContext context, WidgetRef ref, String studentId) async {
    final fullName = TextEditingController();
    final relation = TextEditingController(text: 'Parent');
    final phone = TextEditingController();
    final email = TextEditingController();
    final occupation = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: const Text('Add Parent / Guardian'),
        content: AppResponsive.alertContent(
          ctx,
          maxWidth: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: fullName, decoration: const InputDecoration(labelText: 'Full Name *')),
              const SizedBox(height: 10),
              TextField(controller: relation, decoration: const InputDecoration(labelText: 'Relation *')),
              const SizedBox(height: 10),
              TextField(controller: phone, decoration: const InputDecoration(labelText: 'Phone *')),
              const SizedBox(height: 10),
              TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
              const SizedBox(height: 10),
              TextField(controller: occupation, decoration: const InputDecoration(labelText: 'Occupation')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(apiClientProvider).post('/students/$studentId/guardians', data: {
                  'fullName': fullName.text.trim(),
                  'relation': relation.text.trim(),
                  'phone': phone.text.trim(),
                  'email': email.text.trim(),
                  'occupation': occupation.text.trim(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) showAppSnack(context, 'Guardian added');
              } catch (e) {
                if (context.mounted) showAppSnack(context, e.toString(), isError: true);
              }
            },
            child: const Text('Add Guardian'),
          ),
        ],
      ),
    );
  }

  static Future<bool> confirmAndDeleteStudent({
    required BuildContext context,
    required WidgetRef ref,
    required Map<String, dynamic> student,
    VoidCallback? onChanged,
  }) async {
    final fullName = '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.trim();
    final admNo = student['admission_no']?.toString() ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: AppResponsive.dialogInsetPadding(ctx),
        title: const Text('Delete Student?'),
        content: Text(
          'Are you sure you want to permanently delete $fullName${admNo.isNotEmpty ? ' ($admNo)' : ''}? '
          'This will also remove their guardians, documents, attendance, and fee invoices.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.onSurface, foregroundColor: Theme.of(context).colorScheme.surface),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return false;
    try {
      await ref.read(apiClientProvider).delete('/students/${student['id']}');
      onChanged?.call();
      if (context.mounted) showAppSnack(context, 'Student deleted');
      return true;
    } catch (e) {
      if (context.mounted) showAppSnack(context, e.toString(), isError: true);
      return false;
    }
  }

  static Future<void> openStudentDetail({
    required BuildContext context,
    required WidgetRef ref,
    required String studentId,
    required List<Map<String, dynamic>> programs,
    required List<Map<String, dynamic>> cohorts,
    VoidCallback? onChanged,
  }) async {
    final res = await ref.read(apiClientProvider).get('/students/$studentId');
    if (!context.mounted) return;
    final auth = ref.read(authProvider);
    final canManage = auth.user?.canManageStudents == true;
    final stu = res['student'] as Map<String, dynamic>;
    final guardians = ((res['guardians'] as List?) ?? []).cast<Map<String, dynamic>>();
    final invoices = ((res['invoices'] as List?) ?? []).cast<Map<String, dynamic>>();
    final att = (res['attendanceSummary'] as Map<String, dynamic>?) ?? {};

    final addressLine = [
      stu['address'],
      stu['city'],
      stu['state'],
      stu['postal_code'],
    ].where((v) => v != null && v.toString().trim().isNotEmpty).join(', ');

    bool reopenAfterEdit = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialogShell(
        maxWidth: 840,
        maxHeight: 700,
        child: DefaultTabController(
          length: 4,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const CircleAvatar(radius: 20, child: Icon(Icons.person)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${stu['first_name']} ${stu['last_name']}',
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${stu['admission_no']} • Roll: ${stu['roll_no'] ?? '-'} • ${stu['program_name'] ?? '-'} • ${stu['cohort_name'] ?? '-'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge('${stu['status']}'),
                        if (canManage) ...[
                          OutlinedButton.icon(
                            onPressed: () async {
                              final changed = await openStudentFormDialog(
                                context: context,
                                ref: ref,
                                programs: programs,
                                cohorts: cohorts,
                                existing: stu,
                                onChanged: onChanged,
                              );
                              if (changed && ctx.mounted) {
                                reopenAfterEdit = true;
                                Navigator.pop(ctx);
                              }
                            },
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: const Text('Edit Details'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                            onPressed: () async {
                              final deleted = await confirmAndDeleteStudent(
                                context: context,
                                ref: ref,
                                student: stu,
                                onChanged: onChanged,
                              );
                              if (deleted && ctx.mounted) {
                                Navigator.pop(ctx);
                              }
                            },
                            icon: const Icon(Icons.delete_outline, size: 17),
                            label: const Text('Delete'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Profile & Guardians'),
                  Tab(text: 'Documents'),
                  Tab(text: 'Fees'),
                  Tab(text: 'Attendance'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        ListTile(
                          title: const Text('Academic & Enrollment'),
                          subtitle: Text(
                            '${auth.vocab.programLabel}: ${stu['program_name'] ?? '-'} • '
                            '${auth.vocab.cohortLabel}: ${stu['cohort_name'] ?? '-'} • '
                            'Session: ${stu['session_name'] ?? '-'}\n'
                            'Year: ${stu['academic_year'] ?? '-'} • Semester / Term: ${stu['semester'] ?? '-'}\n'
                            'Admission No.: ${stu['admission_no'] ?? '-'} • Roll No.: ${stu['roll_no'] ?? '-'} • Admission Date: ${stu['admission_date'] ?? '-'}',
                          ),
                        ),
                        const Divider(),
                        ListTile(title: const Text('Email'), subtitle: Text('${stu['email'] ?? '-'}')),
                        ListTile(title: const Text('Phone'), subtitle: Text('${stu['phone'] ?? '-'}')),
                        ListTile(
                          title: const Text('Personal Details'),
                          subtitle: Text(
                            'DOB: ${stu['dob'] ?? '-'} • Gender: ${stu['gender'] ?? '-'} • Blood Group: ${stu['blood_group'] ?? '-'} • Gov ID: ${stu['gov_id_number'] ?? '-'}',
                          ),
                        ),
                        ListTile(
                          title: const Text('Address'),
                          subtitle: Text(addressLine.isEmpty ? '-' : addressLine),
                        ),
                        ListTile(
                          title: const Text('Previous Institution'),
                          subtitle: Text('${stu['previous_institution'] ?? '-'} (${stu['previous_score'] ?? '-'})'),
                        ),
                        const Divider(),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text('Guardians', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            if (canManage)
                              TextButton.icon(
                                onPressed: () async {
                                  await _addGuardianDialog(context, ref, studentId);
                                  if (ctx.mounted) {
                                    reopenAfterEdit = true;
                                    Navigator.pop(ctx);
                                  }
                                },
                                icon: const Icon(Icons.person_add_alt_1, size: 17),
                                label: const Text('Add Guardian'),
                              ),
                          ],
                        ),
                        ...guardians.map((g) => ListTile(
                              title: Text('${g['full_name']} (${g['relation']})'),
                              subtitle: Text('${g['phone']} • ${g['email'] ?? ''} ${g['occupation'] != null ? '• ${g['occupation']}' : ''}'),
                            )),
                      ],
                    ),
                    SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: DocumentManagerWidget(
                        entityType: 'student',
                        entityId: studentId,
                        canUpload: auth.user?.canManageStudentDocs == true,
                        canVerify: auth.user?.canVerifyStudentDocs == true,
                      ),
                    ),
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: invoices.isEmpty
                          ? [const EmptyState(icon: Icons.receipt_long, message: 'No fee invoices assigned.')]
                          : invoices
                              .map((inv) => ResponsiveEntityCard(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    title: Text('${inv['invoice_no']} — ${inv['title']}'),
                                    subtitle: Text('Total: ${formatCurrency(inv['total_amount'] as num?)} • Paid: ${formatCurrency(inv['paid_amount'] as num?)} • Due: ${inv['due_date']}'),
                                    trailingWidgets: [StatusBadge('${inv['status']}')],
                                  ))
                              .toList(),
                    ),
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.fact_check_outlined),
                            title: const Text('Attendance Summary'),
                            subtitle: Text('Attended ${att['attended_days'] ?? 0} of ${att['total_days'] ?? 0} recorded sessions (Absent: ${att['absent_days'] ?? 0})'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    onChanged?.call();
    if (reopenAfterEdit && context.mounted) {
      await openStudentDetail(
        context: context,
        ref: ref,
        studentId: studentId,
        programs: programs,
        cohorts: cohorts,
        onChanged: onChanged,
      );
    }
  }
}
