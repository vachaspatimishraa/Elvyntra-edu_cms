import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth/auth_provider.dart';
import '../../shared/widgets/ui_kit.dart';
import 'widgets/integrations_and_geofence.dart';

/// Dedicated Org Admin & Super Admin hub for BYO WhatsApp API, UPI Payments, and Branch GPS Geofencing.
class OrgIntegrationsScreen extends ConsumerWidget {
  const OrgIntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    if (auth.activeOrg == null) {
      return const EmptyState(
        icon: Icons.hub_outlined,
        message: 'Select an active school or college first.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          title: 'WhatsApp, UPI & Geofencing',
          subtitle: 'Configure your organization WhatsApp API, UPI fee collection, and campus GPS attendance boundaries',
        ),
        const SizedBox(height: 12),
        if (auth.branches.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Campus GPS Geofences', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 8),
                  ...auth.branches.map((b) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.location_on_outlined),
                        title: Text('${b['name']} (${b['code']})'),
                        subtitle: Text(
                          b['geofence_enabled'] == 1
                              ? 'Enabled • Radius ${b['geofence_radius_meters'] ?? 150}m (${b['latitude']}, ${b['longitude']})'
                              : 'Geofencing disabled (open check-in)',
                        ),
                        trailing: OutlinedButton(
                          onPressed: () => openBranchGeofenceDialog(
                            context: context,
                            ref: ref,
                            branch: b,
                            onSaved: () => ref.read(authProvider.notifier).refreshSession(),
                          ),
                          child: const Text('Configure GPS'),
                        ),
                      )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        const Expanded(child: OrgIntegrationsTab()),
      ],
    );
  }
}
