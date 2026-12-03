import 'package:flutter/material.dart';

import 'super_admin_widgets.dart';

class SuperAdminReportsScreen extends StatelessWidget {
  const SuperAdminReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.all(16),
      children: [
        const SuperAdminSectionTitle(
          title: 'Reports',
          subtitle: 'Revenue, renewal, churn and growth reports.',
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.show_chart_rounded),
            title: Text('Revenue, renewal, churn and growth reports'),
            subtitle: Text(
              'Use aggregated report documents. Avoid full collection scans.',
            ),
          ),
        ),
      ],
    );
  }
}
