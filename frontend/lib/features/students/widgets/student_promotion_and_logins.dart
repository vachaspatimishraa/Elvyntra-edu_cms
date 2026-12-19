import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/ui_kit.dart';

class StudentBulkTools {
  StudentBulkTools._();

  static Future<void> openPromoteStudentsDialog({
    required BuildContext context,
    required WidgetRef ref,
    required List<Map<String, dynamic>> programs,
    required List<Map<String, dynamic>> cohorts,
    required VoidCallback onChanged,
  }) async {
    final sessions = ref.read(authProvider).sessions;
    if (programs.isEmpty || sessions.isEmpty) {
      showAppSnack(context, 'Ensure sessions and classes exist before promoting students.', isError: true);
      return;
    }

    String? fromSessionId = ref.read(authProvider).activeSessionId ?? sessions.first['id']?.toString();
    String? toSessionId = sessions.last['id']?.toString();
    String? fromProgramId = programs.first['id']?.toString();
    String? toProgramId = programs.length > 1 ? programs[1]['id']?.toString() : programs.first['id']?.toString();
    String? fromCohortId;
    String? toCohortId;
    String unselectedAction = 'keep';

    bool loadingStu = true;
    bool submitting = false;
    List<Map<String, dynamic>> roster = [];
    final selectedIds = <String>{};

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Future<void> fetchRoster() async {
            setS(() => loadingStu = true);
            try {
              final res = await ref.read(apiClientProvider).get('/students', query: {
                'limit': 500,
                if (fromProgramId != null) 'programId': fromProgramId,
                if (fromCohortId != null) 'cohortId': fromCohortId,
              });
              final list = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
              if (ctx.mounted) {
                setS(() {
                  roster = list;
                  selectedIds
                    ..clear()
                    ..addAll(list.map((s) => '${s['id']}'));
                  loadingStu = false;
                });
              }
            } catch (e) {
              if (ctx.mounted) {
                setS(() => loadingStu = false);
                showAppSnack(ctx, e.toString(), isError: true);
              }
            }
          }

          if (loadingStu && roster.isEmpty) {
            Future.microtask(fetchRoster);
          }

          final fromCohorts = cohorts.where((c) => '${c['program_id']}' == fromProgramId).toList();
          final toCohorts = cohorts.where((c) => '${c['program_id']}' == toProgramId).toList();

          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('Promote Students (Bulk / Selective)'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 640,
              child: SizedBox(
                height: 480,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<String?>(
                            initialValue: fromSessionId,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'From Session'),
                            items: sessions.map((s) => DropdownMenuItem<String?>(value: '${s['id']}', child: Text('${s['name']}'))).toList(),
                            onChanged: (v) => setS(() => fromSessionId = v),
                          ),
                        ),
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<String?>(
                            initialValue: fromProgramId,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'From Class'),
                            items: programs.map((p) => DropdownMenuItem<String?>(value: '${p['id']}', child: Text('${p['name']}'))).toList(),
                            onChanged: (v) {
                              setS(() {
                                fromProgramId = v;
                                fromCohortId = null;
                              });
                              fetchRoster();
                            },
                          ),
                        ),
                        if (fromCohorts.isNotEmpty)
                          SizedBox(
                            width: 160,
                            child: DropdownButtonFormField<String?>(
                              initialValue: fromCohortId,
                              isDense: true,
                              decoration: const InputDecoration(labelText: 'From Section'),
                              items: [
                                const DropdownMenuItem<String?>(value: null, child: Text('All')),
                                ...fromCohorts.map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                              ],
                              onChanged: (v) {
                                setS(() => fromCohortId = v);
                                fetchRoster();
                              },
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<String?>(
                            initialValue: toSessionId,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Target Session *'),
                            items: sessions.map((s) => DropdownMenuItem<String?>(value: '${s['id']}', child: Text('${s['name']}'))).toList(),
                            onChanged: (v) => setS(() => toSessionId = v),
                          ),
                        ),
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<String?>(
                            initialValue: toProgramId,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Target Class *'),
                            items: programs.map((p) => DropdownMenuItem<String?>(value: '${p['id']}', child: Text('${p['name']}'))).toList(),
                            onChanged: (v) => setS(() {
                              toProgramId = v;
                              toCohortId = null;
                            }),
                          ),
                        ),
                        if (toCohorts.isNotEmpty)
                          SizedBox(
                            width: 160,
                            child: DropdownButtonFormField<String?>(
                              initialValue: toCohortId,
                              isDense: true,
                              decoration: const InputDecoration(labelText: 'Target Section'),
                              items: [
                                const DropdownMenuItem<String?>(value: null, child: Text('None')),
                                ...toCohorts.map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                              ],
                              onChanged: (v) => setS(() => toCohortId = v),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text('Selected: ${selectedIds.length} / ${roster.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        const Spacer(),
                        TextButton(
                          onPressed: () => setS(() => selectedIds.addAll(roster.map((s) => '${s['id']}'))),
                          child: const Text('Select All'),
                        ),
                        TextButton(
                          onPressed: () => setS(() => selectedIds.clear()),
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                    Expanded(
                      child: loadingStu
                          ? const Center(child: CircularProgressIndicator())
                          : roster.isEmpty
                              ? const Center(child: Text('No students in selected source class.'))
                              : ListView.builder(
                                  itemCount: roster.length,
                                  itemBuilder: (_, i) {
                                    final s = roster[i];
                                    final sid = '${s['id']}';
                                    return CheckboxListTile(
                                      dense: true,
                                      value: selectedIds.contains(sid),
                                      title: Text('${s['first_name']} ${s['last_name']} (${s['admission_no']})'),
                                      subtitle: Text('Roll: ${s['roll_no'] ?? '-'} • Status: ${s['status']}'),
                                      onChanged: (v) => setS(() {
                                        if (v == true) {
                                          selectedIds.add(sid);
                                        } else {
                                          selectedIds.remove(sid);
                                        }
                                      }),
                                    );
                                  },
                                ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: unselectedAction,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'For Unchecked Students'),
                      items: const [
                        DropdownMenuItem(value: 'keep', child: Text('Keep untouched in current class/session')),
                        DropdownMenuItem(value: 'retained', child: Text('Retain in same class for target session')),
                        DropdownMenuItem(value: 'alumni', child: Text('Mark as Graduated / Alumni')),
                      ],
                      onChanged: (v) { if (v != null) setS(() => unselectedAction = v); },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: submitting ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: submitting
                    ? null
                    : () async {
                        if (toSessionId == null || toProgramId == null) return;
                        setS(() => submitting = true);
                        try {
                          final res = await ref.read(apiClientProvider).post('/students/promote', data: {
                            'studentIds': selectedIds.toList(),
                            'fromSessionId': fromSessionId,
                            'toSessionId': toSessionId,
                            'fromProgramId': fromProgramId,
                            'toProgramId': toProgramId,
                            'fromCohortId': fromCohortId,
                            'toCohortId': toCohortId,
                            'unselectedAction': unselectedAction,
                          });
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            showAppSnack(
                              context,
                              'Promoted: ${res['promotedCount'] ?? 0}, Retained: ${res['retainedCount'] ?? 0}, Alumni: ${res['alumniCount'] ?? 0}',
                            );
                          }
                          onChanged();
                        } catch (e) {
                          if (ctx.mounted) {
                            setS(() => submitting = false);
                            showAppSnack(ctx, e.toString(), isError: true);
                          }
                        }
                      },
                child: const Text('Confirm Promotion'),
              ),
            ],
          );
        },
      ),
    );
  }

  static Future<void> openGenerateStudentLoginsDialog({
    required BuildContext context,
    required WidgetRef ref,
    required List<Map<String, dynamic>> programs,
    required VoidCallback onChanged,
  }) async {
    String? programId = programs.isNotEmpty ? programs.first['id']?.toString() : null;
    final commonPassCtrl = TextEditingController();
    bool resetExisting = true;
    String? generatedCommonPass;
    List<Map<String, dynamic>> createdCreds = [];
    bool running = false;

    String buildReadablePassword() {
      final code = 1000 + (DateTime.now().microsecondsSinceEpoch % 9000);
      return 'Class@$code';
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Class Student Logins & Common Password'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 540,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Assigns each student their unique Admission ID (e.g. lps20260001) and sets ONE common password for the selected class. Students can reset their own password after signing in.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: programId,
                    decoration: const InputDecoration(labelText: 'Class / Program Scope'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('All Active Students')),
                      ...programs.map((p) => DropdownMenuItem<String?>(value: '${p['id']}', child: Text('${p['name']}'))),
                    ],
                    onChanged: (v) => setS(() => programId = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: commonPassCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Common Class Password (min 6 chars)',
                            hintText: 'Leave blank to auto-generate one',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: OutlinedButton(
                          onPressed: running ? null : () => setS(() => commonPassCtrl.text = buildReadablePassword()),
                          child: const Text('Auto-Generate'),
                        ),
                      ),
                    ],
                  ),
                  CheckboxListTile(
                    value: resetExisting,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Also apply to students in this class who already have logins'),
                    onChanged: running ? null : (v) => setS(() => resetExisting = v ?? true),
                  ),
                  if (generatedCommonPass != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.primaryContainer.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        'Common Password for Class: $generatedCommonPass',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ),
                  ],
                  if (createdCreds.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text('Student Login IDs:', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border.all(color: Theme.of(ctx).dividerColor),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        createdCreds
                            .map((c) => '${c['studentName']}  |  ID: ${c['loginId']}  |  Pass: ${c['password']}')
                            .join('\n'),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: running ? null : () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton(
              onPressed: running
                  ? null
                  : () async {
                      final trimmedPass = commonPassCtrl.text.trim();
                      if (trimmedPass.isNotEmpty && trimmedPass.length < 6) {
                        showAppSnack(ctx, 'Common password must be at least 6 characters', isError: true);
                        return;
                      }
                      setS(() => running = true);
                      try {
                        final res = await ref.read(apiClientProvider).post('/students/bulk-portal-accounts', data: {
                          if (programId != null) 'programId': programId,
                          if (trimmedPass.isNotEmpty) 'commonPassword': trimmedPass,
                          'resetExisting': resetExisting,
                        });
                        if (ctx.mounted) {
                          setS(() {
                            generatedCommonPass = res['commonPassword']?.toString();
                            createdCreds = ((res['credentials'] as List?) ?? []).cast<Map<String, dynamic>>();
                            running = false;
                          });
                          showAppSnack(
                            ctx,
                            'Created: ${res['createdCount'] ?? 0}, Updated: ${res['updatedCount'] ?? 0}',
                          );
                        }
                        onChanged();
                      } catch (e) {
                        if (ctx.mounted) {
                          setS(() => running = false);
                          showAppSnack(ctx, e.toString(), isError: true);
                        }
                      }
                    },
              child: const Text('Generate Class Logins'),
            ),
          ],
        ),
      ),
    );
    commonPassCtrl.dispose();
  }

  static Future<void> openImportCsvDialog({
    required BuildContext context,
    required WidgetRef ref,
    required List<Map<String, dynamic>> programs,
    required List<Map<String, dynamic>> cohorts,
    required VoidCallback onChanged,
  }) async {
    final csvCtrl = TextEditingController(text: 'admission_no,roll_no,first_name,last_name,phone,guardian_name,guardian_phone\n');
    String? programId = programs.isNotEmpty ? programs.first['id']?.toString() : null;
    String? cohortId;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final cohortOpts = cohorts.where((c) => '${c['program_id']}' == programId).toList();
          return AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: const Text('Import Students via CSV'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String?>(
                      initialValue: programId,
                      decoration: const InputDecoration(labelText: 'Target Class / Program'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('Unassigned')),
                        ...programs.map((p) => DropdownMenuItem<String?>(value: '${p['id']}', child: Text('${p['name']}'))),
                      ],
                      onChanged: (v) => setS(() {
                        programId = v;
                        cohortId = null;
                      }),
                    ),
                    if (cohortOpts.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String?>(
                        initialValue: cohortId,
                        decoration: const InputDecoration(labelText: 'Target Section / Batch'),
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('None')),
                          ...cohortOpts.map((c) => DropdownMenuItem<String?>(value: '${c['id']}', child: Text('${c['name']}'))),
                        ],
                        onChanged: (v) => setS(() => cohortId = v),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final f = await FilePicker.pickFile(
                            type: FileType.custom,
                            allowedExtensions: ['csv', 'txt'],
                          );
                          if (f != null) {
                            final bytes = await f.readAsBytes();
                            csvCtrl.text = utf8.decode(bytes);
                          }
                        },
                        icon: const Icon(Icons.upload_file, size: 18),
                        label: const Text('Load .CSV File'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: csvCtrl,
                      maxLines: 7,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      decoration: const InputDecoration(labelText: 'CSV Data'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setS(() => busy = true);
                        try {
                          final res = await ref.read(apiClientProvider).post('/students/import-csv', data: {
                            'csvText': csvCtrl.text,
                            if (programId != null) 'programId': programId,
                            if (cohortId != null) 'cohortId': cohortId,
                            if (ref.read(authProvider).activeSessionId != null)
                              'sessionId': ref.read(authProvider).activeSessionId,
                          });
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            showAppSnack(context, 'Imported ${res['importedCount'] ?? 0} students');
                          }
                          onChanged();
                        } catch (e) {
                          if (ctx.mounted) {
                            setS(() => busy = false);
                            showAppSnack(ctx, e.toString(), isError: true);
                          }
                        }
                      },
                child: const Text('Import Students'),
              ),
            ],
          );
        },
      ),
    );
    csvCtrl.dispose();
  }
}
