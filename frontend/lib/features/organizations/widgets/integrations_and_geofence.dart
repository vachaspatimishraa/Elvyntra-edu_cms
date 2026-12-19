import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/config/app_config.dart';
import '../../../shared/widgets/ui_kit.dart';

class OrgIntegrationsTab extends ConsumerStatefulWidget {
  const OrgIntegrationsTab({super.key});

  @override
  ConsumerState<OrgIntegrationsTab> createState() => _OrgIntegrationsTabState();
}

class _OrgIntegrationsTabState extends ConsumerState<OrgIntegrationsTab> {
  bool _loading = true;
  bool _saving = false;

  String _waProvider = 'none';
  final _waUrlCtrl = TextEditingController();
  final _waTokenCtrl = TextEditingController();
  final _waPhoneIdCtrl = TextEditingController();
  final _waSenderCtrl = TextEditingController();
  String? _waTokenMasked;
  bool _waEnabled = false;
  bool _notifyAbsent = true;
  bool _notifyFeeDue = true;
  bool _notifyAdmission = true;

  String _payProvider = 'none';
  final _upiIdCtrl = TextEditingController();
  final _upiNameCtrl = TextEditingController();
  final _payKeyCtrl = TextEditingController();
  final _payWebhookCtrl = TextEditingController();
  bool _publicPortalEnabled = true;

  List<Map<String, dynamic>> _logs = [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _waUrlCtrl.dispose();
    _waTokenCtrl.dispose();
    _waPhoneIdCtrl.dispose();
    _waSenderCtrl.dispose();
    _upiIdCtrl.dispose();
    _upiNameCtrl.dispose();
    _payKeyCtrl.dispose();
    _payWebhookCtrl.dispose();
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
      final res = await api.get('/organizations/integrations');
      Map<String, dynamic> logsRes = const {'items': []};
      try {
        logsRes = await api.get('/communications/whatsapp/logs');
      } catch (_) {}

      final wa = (res['whatsapp'] as Map<String, dynamic>?) ?? {};
      final pay = (res['payment'] as Map<String, dynamic>?) ?? {};
      if (!mounted) return;
      setState(() {
        _waProvider = wa['provider']?.toString() ?? 'none';
        _waUrlCtrl.text = wa['apiUrl']?.toString() ?? '';
        _waPhoneIdCtrl.text = wa['phoneNumberId']?.toString() ?? '';
        _waSenderCtrl.text = wa['senderNumber']?.toString() ?? '';
        _waTokenMasked = wa['apiTokenMasked']?.toString();
        _waEnabled = wa['enabled'] == true;
        _notifyAbsent = wa['notifyAbsent'] != false;
        _notifyFeeDue = wa['notifyFeeDue'] != false;
        _notifyAdmission = wa['notifyAdmission'] != false;

        _payProvider = pay['provider']?.toString() ?? 'none';
        _upiIdCtrl.text = pay['upiId']?.toString() ?? '';
        _upiNameCtrl.text = pay['upiPayeeName']?.toString() ?? '';
        _payKeyCtrl.text = pay['gatewayKey']?.toString() ?? '';
        _publicPortalEnabled = pay['publicPortalEnabled'] != false;
        _logs = ((logsRes['items'] as List?) ?? []).cast<Map<String, dynamic>>();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _saveWhatsapp() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiClientProvider).put('/organizations/whatsapp-config', data: {
        'provider': _waProvider,
        'apiUrl': _waUrlCtrl.text.trim(),
        if (_waTokenCtrl.text.trim().isNotEmpty) 'apiToken': _waTokenCtrl.text.trim(),
        'phoneNumberId': _waPhoneIdCtrl.text.trim(),
        'senderNumber': _waSenderCtrl.text.trim(),
        'enabled': _waEnabled,
        'notifyAbsent': _notifyAbsent,
        'notifyFeeDue': _notifyFeeDue,
        'notifyAdmission': _notifyAdmission,
      });
      _waTokenCtrl.clear();
      if (mounted) showAppSnack(context, 'WhatsApp API configuration saved');
      await _load();
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePayment() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiClientProvider).put('/organizations/payment-config', data: {
        'provider': _payProvider,
        'upiId': _upiIdCtrl.text.trim(),
        'upiPayeeName': _upiNameCtrl.text.trim(),
        'gatewayKey': _payKeyCtrl.text.trim(),
        if (_payWebhookCtrl.text.trim().isNotEmpty) 'webhookSecret': _payWebhookCtrl.text.trim(),
        'publicPortalEnabled': _publicPortalEnabled,
      });
      _payWebhookCtrl.clear();
      if (mounted) showAppSnack(context, 'UPI & Portal configuration saved');
      await _load();
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testWhatsappDialog() async {
    final phoneCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Send Test WhatsApp Message'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Recipient Phone (+91...)*')),
            const SizedBox(height: 10),
            TextField(controller: msgCtrl, decoration: const InputDecoration(labelText: 'Message (Optional)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                final res = await ref.read(apiClientProvider).post('/organizations/whatsapp-config/test', data: {
                  'phone': phoneCtrl.text.trim(),
                  if (msgCtrl.text.trim().isNotEmpty) 'message': msgCtrl.text.trim(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                final r = (res['result'] as Map<String, dynamic>?) ?? {};
                if (mounted) {
                  showAppSnack(
                    context,
                    'Test Status: ${r['status'] ?? 'done'}${r['error'] != null ? ' — ${r['error']}' : ''}',
                    isError: r['status'] == 'failed',
                  );
                }
                await _load();
              } catch (e) {
                if (ctx.mounted) showAppSnack(ctx, e.toString(), isError: true);
              }
            },
            child: const Text('Send Test'),
          ),
        ],
      ),
    );
    phoneCtrl.dispose();
    msgCtrl.dispose();
  }

  Future<void> _broadcastDialog() async {
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    String audience = 'all';
    String eventType = 'custom';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: AppResponsive.dialogInsetPadding(ctx),
          title: const Text('WhatsApp Occasion / Notice Broadcast'),
          content: AppResponsive.alertContent(
            ctx,
            maxWidth: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: audience,
                    decoration: const InputDecoration(labelText: 'Audience'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All Students & Employees')),
                      DropdownMenuItem(value: 'students', child: Text('All Students & Parents')),
                      DropdownMenuItem(value: 'employees', child: Text('All Employees & Teachers')),
                    ],
                    onChanged: (v) { if (v != null) setS(() => audience = v); },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: eventType,
                    decoration: const InputDecoration(labelText: 'Occasion / Category'),
                    items: const [
                      DropdownMenuItem(value: 'delay', child: Text('Timing / Delay Notice')),
                      DropdownMenuItem(value: 'exam', child: Text('Exam Schedule Alert')),
                      DropdownMenuItem(value: 'republic_day', child: Text('Republic Day')),
                      DropdownMenuItem(value: 'independence_day', child: Text('Independence Day')),
                      DropdownMenuItem(value: 'annual_function', child: Text('Annual Function')),
                      DropdownMenuItem(value: 'occasion', child: Text('Holiday / Occasion')),
                      DropdownMenuItem(value: 'custom', child: Text('Important Circular')),
                    ],
                    onChanged: (v) { if (v != null) setS(() => eventType = v); },
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Headline *')),
                  const SizedBox(height: 10),
                  TextField(controller: msgCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message *')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  final res = await ref.read(apiClientProvider).post('/communications/whatsapp/broadcast', data: {
                    'audience': audience,
                    'eventType': eventType,
                    'title': titleCtrl.text.trim(),
                    'message': msgCtrl.text.trim(),
                    'createNotice': true,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    showAppSnack(
                      context,
                      'Broadcast complete: ${res['sentCount'] ?? 0} sent, ${res['skippedCount'] ?? 0} skipped',
                    );
                  }
                  await _load();
                } catch (e) {
                  if (ctx.mounted) showAppSnack(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Send Broadcast'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    msgCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final org = ref.watch(authProvider).activeOrg;
    if (org == null) {
      return const EmptyState(icon: Icons.business_outlined, message: 'Select an organization first.');
    }
    if (_loading) return const Center(child: CircularProgressIndicator());

    final origin = AppConfig.apiOrigin.isEmpty ? '' : AppConfig.apiOrigin;
    final portalUrl = '$origin/portal/${org.code}';
    final webhookUrl = '$origin/api/v1/public/webhooks/payment/${org.id}';

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Bring-Your-Own WhatsApp API', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    ),
                    OutlinedButton.icon(onPressed: _testWhatsappDialog, icon: const Icon(Icons.send_outlined, size: 17), label: const Text('Test')),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(onPressed: _broadcastDialog, icon: const Icon(Icons.campaign_outlined, size: 17), label: const Text('Broadcast')),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _waProvider,
                  decoration: const InputDecoration(labelText: 'WhatsApp Provider'),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('Disabled / None')),
                    DropdownMenuItem(value: 'meta_cloud', child: Text('Meta WhatsApp Cloud API')),
                    DropdownMenuItem(value: 'twilio', child: Text('Twilio WhatsApp API')),
                    DropdownMenuItem(value: 'custom_webhook', child: Text('Custom Webhook (AiSensy / Wati / Interakt)')),
                  ],
                  onChanged: (v) { if (v != null) setState(() => _waProvider = v); },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _waPhoneIdCtrl,
                  decoration: const InputDecoration(labelText: 'Phone Number ID (or Twilio Account SID)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _waTokenCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'API Token / Bearer Secret',
                    helperText: _waTokenMasked != null ? 'Saved token: $_waTokenMasked (leave blank to keep)' : null,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _waUrlCtrl,
                  decoration: const InputDecoration(labelText: 'Custom API URL (Required for Custom Webhook)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _waSenderCtrl,
                  decoration: const InputDecoration(labelText: 'Sender WhatsApp Number (E.164, e.g. +9198...)'),
                ),
                SwitchListTile(value: _waEnabled, contentPadding: EdgeInsets.zero, title: const Text('Enable WhatsApp Messaging'), onChanged: (v) => setState(() => _waEnabled = v)),
                SwitchListTile(value: _notifyAdmission, contentPadding: EdgeInsets.zero, title: const Text('Auto-Send Academic Calendar PDF on Admission'), onChanged: (v) => setState(() => _notifyAdmission = v)),
                SwitchListTile(value: _notifyAbsent, contentPadding: EdgeInsets.zero, title: const Text('Student Absentee WhatsApp Alerts'), onChanged: (v) => setState(() => _notifyAbsent = v)),
                SwitchListTile(value: _notifyFeeDue, contentPadding: EdgeInsets.zero, title: const Text('Fee Due Reminder Alerts'), onChanged: (v) => setState(() => _notifyFeeDue = v)),
                const SizedBox(height: 8),
                FilledButton(onPressed: _saving ? null : _saveWhatsapp, child: const Text('Save WhatsApp Configuration')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('UPI Fee Collection & Public School Portal', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 8),
                SelectableText('Public School Portal: $portalUrl', style: const TextStyle(fontSize: 12)),
                SelectableText('Payment Webhook URL: $webhookUrl', style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _payProvider,
                  decoration: const InputDecoration(labelText: 'Payment Provider'),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('None')),
                    DropdownMenuItem(value: 'upi_intent', child: Text('Direct UPI Intent (Zero Commission)')),
                    DropdownMenuItem(value: 'razorpay', child: Text('Razorpay (Org Keys)')),
                    DropdownMenuItem(value: 'cashfree', child: Text('Cashfree (Org Keys)')),
                  ],
                  onChanged: (v) { if (v != null) setState(() => _payProvider = v); },
                ),
                const SizedBox(height: 10),
                TextField(controller: _upiIdCtrl, decoration: const InputDecoration(labelText: 'Organization UPI ID (VPA, e.g. school@okaxis)')),
                const SizedBox(height: 10),
                TextField(controller: _upiNameCtrl, decoration: const InputDecoration(labelText: 'UPI Payee Display Name')),
                const SizedBox(height: 10),
                TextField(controller: _payKeyCtrl, decoration: const InputDecoration(labelText: 'Gateway Key ID (Optional)')),
                const SizedBox(height: 10),
                TextField(controller: _payWebhookCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'HMAC Webhook Secret (Optional)')),
                SwitchListTile(value: _publicPortalEnabled, contentPadding: EdgeInsets.zero, title: Text('Enable Public School Portal (/portal/${org.code})'), onChanged: (v) => setState(() => _publicPortalEnabled = v)),
                FilledButton(onPressed: _saving ? null : _savePayment, child: const Text('Save Payment & Portal Config')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Recent WhatsApp Delivery Logs', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const Divider(),
                if (_logs.isEmpty)
                  const Text('No WhatsApp messages logged yet.')
                else
                  ..._logs.take(15).map((l) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${l['recipient_name'] ?? l['recipient_phone']} • ${l['event_type']}'),
                        subtitle: Text('${l['recipient_phone']} • ${l['created_at']}${l['error_message'] != null ? '\n${l['error_message']}' : ''}'),
                        trailing: StatusBadge('${l['status']}'),
                      )),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> openBranchGeofenceDialog({
  required BuildContext context,
  required WidgetRef ref,
  required Map<String, dynamic> branch,
  required VoidCallback onSaved,
}) async {
  final latCtrl = TextEditingController(text: branch['latitude']?.toString() ?? '');
  final lngCtrl = TextEditingController(text: branch['longitude']?.toString() ?? '');
  final radCtrl = TextEditingController(text: (branch['geofence_radius_meters'] ?? 150).toString());
  bool enabled = branch['geofence_enabled'] == 1;
  bool locating = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text('Geofence — ${branch['name']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              value: enabled,
              contentPadding: EdgeInsets.zero,
              title: const Text('Enforce Campus GPS Geofencing'),
              onChanged: (v) => setS(() => enabled = v),
            ),
            TextField(controller: latCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Campus Latitude')),
            const SizedBox(height: 8),
            TextField(controller: lngCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Campus Longitude')),
            const SizedBox(height: 8),
            TextField(controller: radCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Allowed Radius (meters, e.g. 150)')),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: locating
                    ? null
                    : () async {
                        setS(() => locating = true);
                        try {
                          var perm = await Geolocator.checkPermission();
                          if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
                          final pos = await Geolocator.getCurrentPosition();
                          latCtrl.text = pos.latitude.toStringAsFixed(6);
                          lngCtrl.text = pos.longitude.toStringAsFixed(6);
                        } catch (e) {
                          if (ctx.mounted) showAppSnack(ctx, 'GPS failed: $e', isError: true);
                        } finally {
                          if (ctx.mounted) setS(() => locating = false);
                        }
                      },
                icon: const Icon(Icons.my_location, size: 18),
                label: Text(locating ? 'Locating...' : 'Use Current GPS'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final lat = double.tryParse(latCtrl.text.trim());
              final lng = double.tryParse(lngCtrl.text.trim());
              final rad = int.tryParse(radCtrl.text.trim()) ?? 150;
              try {
                await ref.read(apiClientProvider).patch('/organizations/branches/${branch['id']}/geofence', data: {
                  'latitude': lat,
                  'longitude': lng,
                  'geofenceRadiusMeters': rad.clamp(20, 10000),
                  'geofenceEnabled': enabled,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) showAppSnack(context, 'Branch geofence updated');
                onSaved();
              } catch (e) {
                if (ctx.mounted) showAppSnack(ctx, e.toString(), isError: true);
              }
            },
            child: const Text('Save Geofence'),
          ),
        ],
      ),
    ),
  );
  latCtrl.dispose();
  lngCtrl.dispose();
  radCtrl.dispose();
}
