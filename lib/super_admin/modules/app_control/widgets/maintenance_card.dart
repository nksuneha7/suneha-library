import 'package:flutter/material.dart';

class MaintenanceCard extends StatelessWidget {
  final bool maintenanceMode;
  final bool forceUpdate;
  final ValueChanged<bool> onMaintenanceChanged;
  final ValueChanged<bool> onForceUpdateChanged;

  const MaintenanceCard({
    super.key,
    required this.maintenanceMode,
    required this.forceUpdate,
    required this.onMaintenanceChanged,
    required this.onForceUpdateChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Emergency Controls',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Maintenance Mode'),
              subtitle: const Text('Temporarily restrict app access.'),
              value: maintenanceMode,
              onChanged: onMaintenanceChanged,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Force Update'),
              subtitle: const Text('Require users to update app version.'),
              value: forceUpdate,
              onChanged: onForceUpdateChanged,
            ),
          ],
        ),
      ),
    );
  }
}
