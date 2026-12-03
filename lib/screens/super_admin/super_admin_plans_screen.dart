import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../services/super_admin_service.dart';
import 'super_admin_models.dart';
import 'super_admin_widgets.dart';

class SuperAdminPlansScreen extends StatelessWidget {
  const SuperAdminPlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: SuperAdminService.instance.plansStream(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SuperAdminSectionTitle(
              title: 'Plans',
              subtitle: 'Create configurable SaaS plans in Firestore.',
            ),
            const SizedBox(height: 12),
            if (docs.isEmpty)
              const SuperAdminEmptyState(
                title: 'No plans yet',
                message: 'Create plan documents in the plans collection.',
                icon: Icons.workspace_premium_rounded,
              ),
            for (final doc in docs)
              Builder(builder: (context) {
                final plan = SuperAdminPlan.fromMap(doc.id, doc.data());
                return Card(
                  child: ListTile(
                    title: Text(plan.name),
                    subtitle: Text(
                      'Monthly: ${plan.monthlyPrice.toStringAsFixed(0)} | Yearly: ${plan.yearlyPrice.toStringAsFixed(0)}',
                    ),
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}
