import 'package:flutter/material.dart';

import '../services/admin_config_service.dart';

class AdminAppConfigScreen extends StatelessWidget {
  const AdminAppConfigScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: AdminConfigService.instance.configStream(),
      builder: (context, snapshot) {
        final config = snapshot.data;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('App Control', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            SwitchListTile(
              title: const Text('Maintenance Mode'),
              value: config?.maintenanceMode ?? false,
              onChanged: (value) => AdminConfigService.instance.updateConfig({'maintenanceMode': value}),
            ),
            SwitchListTile(
              title: const Text('Force Update'),
              value: config?.forceUpdate ?? false,
              onChanged: (value) => AdminConfigService.instance.updateConfig({'forceUpdate': value}),
            ),
            ListTile(title: const Text('Support Phone'), subtitle: Text(config?.supportPhone ?? '-')),
            ListTile(title: const Text('Support Email'), subtitle: Text(config?.supportEmail ?? '-')),
          ],
        );
      },
    );
  }
}
