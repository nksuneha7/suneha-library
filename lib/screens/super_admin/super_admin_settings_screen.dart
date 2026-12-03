import 'package:flutter/material.dart';

import 'super_admin_widgets.dart';

class SuperAdminSettingsScreen extends StatelessWidget {
  const SuperAdminSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.all(16),
      children: [
        const SuperAdminSectionTitle(
          title: 'Super Admin Settings',
          subtitle: 'Manage platform admin access and backend controls.',
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.security_rounded),
            title: Text('Admin access'),
            subtitle: Text(
              'Add only trusted admin UIDs in platform_admins collection.',
            ),
          ),
        ),
      ],
    );
  }
}
