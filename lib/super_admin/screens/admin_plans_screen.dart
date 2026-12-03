import 'package:flutter/material.dart';

import '../services/admin_plan_service.dart';
import '../widgets/plan_card.dart';

class AdminPlansScreen extends StatelessWidget {
  const AdminPlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: AdminPlanService.instance.plansStream(),
      builder: (context, snapshot) {
        final plans = snapshot.data ?? [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Plans Management', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final plan in plans)
              PlanCard(
                plan: plan,
                onToggle: () => AdminPlanService.instance.setPlanActive(plan.id, !plan.isActive),
              ),
            if (plans.isEmpty)
              const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No plans found. Add plan documents in Firestore plans collection.'))),
          ],
        );
      },
    );
  }
}
