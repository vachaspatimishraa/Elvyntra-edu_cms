import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../shared/widgets/ui_kit.dart';

Future<void> showBroadcastDialog(
  BuildContext context,
  WidgetRef ref, {
  VoidCallback? onSent,
}) async {
  final api = ref.read(apiClientProvider);
  final auth = ref.read(authProvider);
  final isScoped = auth.isClassScoped;

  List<Map<String, dynamic>> programs = [];
  List<Map<String, dynamic>> cohorts = [];
  try {
    final res = await Future.wait([
      api.get('/academics/programs').catchError((_) => <String, dynamic>{'items': const []}),
      api.get('/academics/cohorts').catchError((_) => <String, dynamic>{'items': const []}),
    ]);
    programs = ((res[0]['items'] as List?) ?? []).whereType<Map<String, dynamic>>().toList();
    cohorts = ((res[1]['items'] as List?) ?? []).whereType<Map<String, dynamic>>().toList();
  } catch (_) {}

  if (!context.mounted) return;

  String audience = isScoped ? 'program' : 'students';
  String? programId = programs.isNotEmpty ? '${programs.first['id']}' : null;
  String? cohortId;
  if (isScoped && auth.teachingScopes.any((s) => s.cohortId != null) && cohorts.isNotEmpty) {
    cohortId = '${cohorts.first['id']}';
    audience = 'cohort';
  }
  String priority = 'normal';
  bool isPinned = true;
  bool submitting = false;
  final titleCtrl = TextEditingController();
  final bodyCtrl = TextEditingController();

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final progCohorts = programId == null
            ? const <Map<String, dynamic>>[]
            : cohorts.where((c) => '${c['program_id']}' == programId).toList();
        return AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Row(
            children: [
              Icon(Icons.campaign_outlined, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Broadcast Announcement to Students')),
            ],
          ),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: audience,
                    decoration: const InputDecoration(labelText: 'Target Audience'),
                    items: [
                      if (!isScoped) ...const [
                        DropdownMenuItem(value: 'students', child: Text('All Students')),
                        DropdownMenuItem(value: 'all', child: Text('All Students & Staff')),
                      ],
                      if (programs.isNotEmpty)
                        const DropdownMenuItem(value: 'program', child: Text('Specific Class')),
                      if (cohorts.isNotEmpty)
                        const DropdownMenuItem(value: 'cohort', child: Text('Specific Class & Section')),
                    ],
                    onChanged: submitting
                        ? null
                        : (v) {
                            if (v != null) {
                              setS(() {
                                audience = v;
                                if (v == 'program' && programId == null && programs.isNotEmpty) {
                                  programId = '${programs.first['id']}';
                                }
                                if (v == 'cohort' && cohortId == null && progCohorts.isNotEmpty) {
                                  cohortId = '${progCohorts.first['id']}';
                                }
                              });
                            }
                          },
                  ),
                  if ((audience == 'program' || audience == 'cohort') && programs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: programs.any((p) => '${p['id']}' == programId) ? programId : '${programs.first['id']}',
                      decoration: const InputDecoration(labelText: 'Class / Program *'),
                      items: programs
                          .map((p) => DropdownMenuItem(
                                value: '${p['id']}',
                                child: Text('${p['display_name'] ?? p['name']}'),
                              ))
                          .toList(),
                      onChanged: submitting
                          ? null
                          : (v) => setS(() {
                                programId = v;
                                cohortId = null;
                              }),
                    ),
                  ],
                  if (audience == 'cohort' && progCohorts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: progCohorts.any((c) => '${c['id']}' == cohortId) ? cohortId : '${progCohorts.first['id']}',
                      decoration: const InputDecoration(labelText: 'Section *'),
                      items: progCohorts
                          .map((c) => DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}')))
                          .toList(),
                      onChanged: submitting ? null : (v) => setS(() => cohortId = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: priority,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: const [
                      DropdownMenuItem(value: 'normal', child: Text('Normal')),
                      DropdownMenuItem(value: 'important', child: Text('Important')),
                      DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                    ],
                    onChanged: submitting ? null : (v) => setS(() => priority = v ?? 'normal'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    enabled: !submitting,
                    decoration: const InputDecoration(labelText: 'Title *', hintText: 'e.g. Tomorrow Holiday / Exam Update'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bodyCtrl,
                    enabled: !submitting,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Message *', hintText: 'Write your broadcast message...'),
                  ),
                  CheckboxListTile(
                    value: isPinned,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Pin on Student Dashboard'),
                    onChanged: submitting ? null : (v) => setS(() => isPinned = v ?? true),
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
                      if (titleCtrl.text.trim().length < 2 || bodyCtrl.text.trim().length < 4) {
                        showAppSnack(ctx, 'Enter a valid title and message', isError: true);
                        return;
                      }
                      setS(() => submitting = true);
                      try {
                        await api.post('/communications/notices', data: {
                          'title': titleCtrl.text.trim(),
                          'body': bodyCtrl.text.trim(),
                          'audience': audience,
                          if (audience == 'program' || audience == 'cohort') 'programId': programId,
                          if (audience == 'cohort') 'targetCohortId': cohortId ?? (progCohorts.isNotEmpty ? '${progCohorts.first['id']}' : null),
                          'priority': priority,
                          'isPinned': isPinned,
                        });
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) showAppSnack(context, 'Broadcast sent to students!');
                        onSent?.call();
                      } catch (e) {
                        if (ctx.mounted) {
                          setS(() => submitting = false);
                          showAppSnack(ctx, e.toString(), isError: true);
                        }
                      }
                    },
              icon: const Icon(Icons.send_rounded, size: 18),
              label: Text(submitting ? 'Sending...' : 'Send Broadcast'),
            ),
          ],
        );
      },
    ),
  );
  titleCtrl.dispose();
  bodyCtrl.dispose();
}
