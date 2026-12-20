import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../utils/pdf_opener.dart';
import '../../core/auth/auth_provider.dart';
import 'ui_kit.dart';

class DocumentManagerWidget extends ConsumerStatefulWidget {
  final String entityType; // 'student' | 'employee'
  final String entityId;
  final bool canUpload;
  final bool canVerify;

  const DocumentManagerWidget({
    super.key,
    required this.entityType,
    required this.entityId,
    this.canUpload = true,
    this.canVerify = true,
  });

  @override
  ConsumerState<DocumentManagerWidget> createState() => _DocumentManagerWidgetState();
}

class _DocumentManagerWidgetState extends ConsumerState<DocumentManagerWidget> {
  bool _loading = true;
  List<Map<String, dynamic>> _docs = [];

  static const _studentDocTypes = [
    ('birth_certificate', 'Birth Certificate'),
    ('transfer_certificate', 'Transfer Certificate (TC)'),
    ('previous_marksheet', 'Previous Marksheet'),
    ('id_proof', 'Government ID / Aadhar'),
    ('passport_photo', 'Passport Photo'),
    ('other', 'Other Document'),
  ];

  static const _employeeDocTypes = [
    ('resume', 'Resume / CV'),
    ('degree_certificate', 'Degree / Qualification'),
    ('id_proof', 'Government ID / PAN'),
    ('offer_letter', 'Offer / Appointment Letter'),
    ('experience_letter', 'Experience Certificate'),
    ('other', 'Other Document'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ref.read(apiClientProvider).get(
        '/documents',
        query: {'entityType': widget.entityType, 'entityId': widget.entityId},
      );
      if (mounted) {
        setState(() {
          _docs = ((res['items'] as List?) ?? []).cast<Map<String, dynamic>>();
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

  Future<void> _uploadDialog() async {
    final docTypes = widget.entityType == 'student' ? _studentDocTypes : _employeeDocTypes;
    String selectedType = docTypes.first.$1;
    final titleCtrl = TextEditingController();
    PlatformFile? pickedFile;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Upload Document'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedType,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Document Type'),
                  items: docTypes
                      .map((e) => DropdownMenuItem(value: e.$1, child: Text(e.$2, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setModalState(() => selectedType = v ?? selectedType),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Document Title'),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () async {
                    final res = await FilePicker.pickFile(
                      type: FileType.custom,
                      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'doc', 'docx'],
                    );
                    if (res != null) {
                      setModalState(() {
                        pickedFile = res;
                        if (titleCtrl.text.trim().isEmpty) {
                          titleCtrl.text = pickedFile!.name;
                        }
                      });
                    }
                  },
                  icon: const Icon(Icons.attach_file),
                  label: Text(
                    pickedFile == null ? 'Choose File (PDF/Image/DOC)' : pickedFile!.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (pickedFile == null || titleCtrl.text.trim().isEmpty) {
                  showAppSnack(ctx, 'Select a file and provide a title', isError: true);
                  return;
                }
                final fileLen = await pickedFile!.length();
                if (fileLen != null && fileLen > 10 * 1024 * 1024) {
                  if (ctx.mounted) showAppSnack(ctx, 'File size exceeds 10 MB limit', isError: true);
                  return;
                }
                try {
                  final bytes = await pickedFile!.readAsBytes();
                  await ref.read(apiClientProvider).uploadMultipart(
                        '/documents/upload',
                        fields: {
                          'entityType': widget.entityType,
                          'entityId': widget.entityId,
                          'docType': selectedType,
                          'title': titleCtrl.text.trim(),
                        },
                        fileName: pickedFile!.name,
                        bytes: bytes,
                      );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted) showAppSnack(context, 'Document uploaded');
                } catch (e) {
                  if (mounted) showAppSnack(context, e.toString(), isError: true);
                }
              },
              child: const Text('Upload'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
  }

  Future<void> _verify(String docId, String status) async {
    String? reason;
    if (status == 'rejected') {
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('Reject Document'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 380,
            child: TextField(
              controller: ctrl,
              decoration: const InputDecoration(labelText: 'Rejection Reason'),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reject')),
          ],
        ),
      );
      final entered = ctrl.text.trim();
      ctrl.dispose();
      if (ok != true || entered.isEmpty) return;
      reason = entered;
    }

    try {
      await ref.read(apiClientProvider).patch('/documents/$docId/verify', data: {
        'status': status,
        'rejectionReason': ?reason,
      });
      await _load();
      if (mounted) showAppSnack(context, 'Document marked as $status');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _previewOrDownload(Map<String, dynamic> doc) async {
    try {
      final bytes = await ref.read(apiClientProvider).downloadBytes('/documents/${doc['id']}/download');
      final mime = doc['mime_type']?.toString() ?? '';
      if (!mounted) return;
      if (mime == 'application/pdf') {
        await openPdfBytes(bytes, doc['file_name']?.toString() ?? 'document.pdf');
      } else if (mime.startsWith('image/')) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            insetPadding: AppResponsive.dialogInsetPadding(ctx),
            title: Text(doc['title']?.toString() ?? 'Preview'),
            content: AppResponsive.alertContent(
              ctx,
              maxWidth: 520,
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Unable to render preview for this image file.'),
                ),
              ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
          ),
        );
      } else {
        await openPdfBytes(bytes, doc['file_name']?.toString() ?? 'document.pdf');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  Future<void> _delete(String docId) async {
    try {
      await ref.read(apiClientProvider).delete('/documents/$docId');
      await _load();
      if (mounted) showAppSnack(context, 'Document deleted');
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final verified = _docs.where((d) => d['verification_status'] == 'verified').length;
    final pct = _docs.isEmpty ? 0 : ((verified / _docs.length) * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              Text('Documents ($verified/${_docs.length} verified • $pct%)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              if (widget.canUpload)
                FilledButton.icon(
                  onPressed: _uploadDialog,
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('Upload Document'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(value: _docs.isEmpty ? 0 : verified / _docs.length),
        const SizedBox(height: 14),
        if (_loading)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else if (_docs.isEmpty)
          const EmptyState(icon: Icons.folder_open, message: 'No documents uploaded yet.')
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _docs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, idx) {
              final d = _docs[idx];
              final status = d['verification_status']?.toString() ?? 'pending';
              return ResponsiveEntityCard(
                leading: const Icon(Icons.description_outlined),
                title: Text(d['title']?.toString() ?? ''),
                subtitle: Text(
                  '${d['doc_type']} • ${d['file_name']}'
                  '${d['rejection_reason'] != null ? ' • Rejected: ${d['rejection_reason']}' : ''}',
                ),
                trailingWidgets: [
                  StatusBadge(status),
                  IconButton(
                    tooltip: 'Preview / Download',
                    onPressed: () => _previewOrDownload(d),
                    icon: const Icon(Icons.visibility_outlined),
                  ),
                  if (widget.canVerify && status != 'verified')
                    IconButton(
                      tooltip: 'Verify',
                      onPressed: () => _verify(d['id'].toString(), 'verified'),
                      icon: const Icon(Icons.verified_outlined, color: Color(0xFF15803D)),
                    ),
                  if (widget.canVerify && status == 'pending')
                    IconButton(
                      tooltip: 'Reject',
                      onPressed: () => _verify(d['id'].toString(), 'rejected'),
                      icon: Icon(Icons.cancel_outlined, color: Theme.of(context).colorScheme.onSurface),
                    ),
                  if (widget.canVerify)
                    IconButton(
                      tooltip: 'Delete',
                      onPressed: () => _delete(d['id'].toString()),
                      icon: const Icon(Icons.delete_outline),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}
